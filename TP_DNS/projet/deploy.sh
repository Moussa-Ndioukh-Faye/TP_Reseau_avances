#!/usr/bin/env bash
# deploy.sh — génère et installe la configuration DNS et DHCP à partir de machines.csv
#
# À lancer sur ns1, dans le dossier du projet :   ./deploy.sh
# Le script est relançable : sans modification de machines.csv, il ne change rien
# et ne produit aucune erreur.
#
#  1. génère les zones directe et inverse, named.conf.local de ns1 et de ns2,
#     et kea-dhcp4.conf dans le dossier configs/ (versionné dans Git) ;
#  2. vérifie chaque fichier (named-checkzone, named-checkconf, kea-dhcp4 -t)
#     AVANT de l'installer ;
#  3. installe et recharge : ns1 (rndc reload), ns2 (reçoit la zone par NOTIFY
#     + transfert signé TSIG), dhcp (Kea redémarré).
set -euo pipefail
cd "$(dirname "$0")"
source ./groupe.conf

OUT=configs
mkdir -p "$OUT/ns1" "$OUT/ns2" "$OUT/dhcp"
INV="$(echo "$RESEAU" | awk -F. '{print $3"."$2"."$1}').in-addr.arpa"   # 50.168.192.in-addr.arpa
SSH="ssh -o BatchMode=yes -o ConnectTimeout=5"

ok()   { printf '  \e[32m[OK]\e[0m %s\n' "$*"; }
info() { printf '\e[1m== %s\e[0m\n' "$*"; }
err()  { printf '  \e[31m[ERREUR]\e[0m %s\n' "$*"; exit 1; }
trap 'printf "  \e[31m[ERREUR]\e[0m ligne %s : %s\n" "$LINENO" "$BASH_COMMAND"' ERR

# ---------------------------------------------------------------- 1. lecture de la matrice
info "Lecture de machines.csv"
declare -a NOMS IPS MACS ALIAS
while IFS=';' read -r nom ip mac alias; do
  [[ -z "$nom" || "$nom" == \#* ]] && continue
  [[ "$ip" =~ ^${RESEAU//./\\.}\.([0-9]{1,3})$ ]] || err "$nom : adresse $ip hors du réseau $RESEAU.0/24"
  for n in "${NOMS[@]:-}"; do [[ "$n" == "$nom" ]] && err "nom en double : $nom"; done
  for a in "${IPS[@]:-}";  do [[ "$a" == "$ip" ]]  && err "adresse en double : $ip ($nom)"; done
  NOMS+=("$nom"); IPS+=("$ip"); MACS+=("$mac"); ALIAS+=("$alias")
done < machines.csv
ok "${#NOMS[@]} machines : ${NOMS[*]}"

# ---------------------------------------------------------------- 2. génération des zones
# Le serial n'augmente que si le contenu de la zone a changé (script relançable).
serial_suivant() {   # $1 = fichier de zone installé, $2 = nouveau contenu sans serial
  local actuel ancien_corps
  actuel=$(sudo awk '/; Serial/{print $1; exit}' "$1" 2>/dev/null || true)
  ancien_corps=$(sudo grep -v '; Serial' "$1" 2>/dev/null || true)
  if [[ -n "$actuel" && "$ancien_corps" == "$(grep -v '; Serial' <<<"$2")" ]]; then
    echo "$actuel"; return            # rien n'a changé : on garde le même serial
  fi
  local jour=$(( $(date +%Y%m%d) * 100 ))
  if [[ -n "$actuel" && "$actuel" -ge "$jour" ]]; then echo $((actuel + 1)); else echo $((jour + 1)); fi
}

entete() {   # $1 = serial
cat <<EOF
; Fichier généré par deploy.sh à partir de machines.csv — ne pas modifier à la main
\$TTL 86400
@   IN  SOA ns1.$DOMAINE. admin.$DOMAINE. (
        $1  ; Serial (AAAAMMJJnn) : +1 à chaque modification
        3600        ; Refresh : ns2 vérifie toutes les heures
        900         ; Retry
        604800      ; Expire : ns2 répond encore 7 jours sans ns1
        86400 )     ; TTL négatif

@           IN  NS      ns1.$DOMAINE.
@           IN  NS      ns2.$DOMAINE.
EOF
}

corps_direct() {
  printf '@           IN  MX  10  %s.%s.\n' "$MAIL" "$DOMAINE"
  printf '@           IN  TXT     "TP DNS groupe %s - L3 GLSI ESP"\n\n; Machines\n' "$GROUPE"
  for i in "${!NOMS[@]}"; do printf '%-12s IN  A       %s\n' "${NOMS[$i]}" "${IPS[$i]}"; done
  printf '\n; Alias\n'
  for i in "${!NOMS[@]}"; do
    IFS=',' read -ra L <<<"${ALIAS[$i]}"
    for a in "${L[@]:-}"; do
      if [[ -n "$a" ]]; then printf '%-12s IN  CNAME   %s\n' "$a" "${NOMS[$i]}"; fi
    done
  done
}

corps_inverse() {
  printf '\n; Pointeurs (dernier octet -> nom)\n'
  for i in "${!NOMS[@]}"; do printf '%-4s IN  PTR     %s.%s.\n' "${IPS[$i]##*.}" "${NOMS[$i]}" "$DOMAINE"; done
}

info "Génération des zones"
D="$(entete SERIAL; corps_direct)";  S=$(serial_suivant "/etc/bind/zones/db.$DOMAINE" "$D")
entete "$S" > "$OUT/ns1/db.$DOMAINE";  corps_direct >> "$OUT/ns1/db.$DOMAINE"
R="$(entete SERIAL; corps_inverse)"; SR=$(serial_suivant "/etc/bind/zones/db.$RESEAU" "$R")
entete "$SR" > "$OUT/ns1/db.$RESEAU";  corps_inverse >> "$OUT/ns1/db.$RESEAU"
sudo named-checkzone "$DOMAINE" "$OUT/ns1/db.$DOMAINE" >/dev/null || err "zone $DOMAINE invalide"
ok "$DOMAINE valide (serial $S)"
sudo named-checkzone "$INV" "$OUT/ns1/db.$RESEAU" >/dev/null || err "zone $INV invalide"
ok "$INV valide (serial $SR)"

# ---------------------------------------------------------------- 3. named.conf.local
cat > "$OUT/ns1/named.conf.local" <<EOF
// Généré par deploy.sh — ns1, serveur primaire
include "/etc/bind/$CLE.key";        // clé TSIG partagée avec ns2 (secret hors de Git)

zone "$DOMAINE" {
    type primary;
    file "/etc/bind/zones/db.$DOMAINE";
    allow-transfer { key "$CLE"; };  // seul le détenteur de la clé peut copier la zone
    also-notify { $NS2; };
    notify yes;
};

zone "$INV" {
    type primary;
    file "/etc/bind/zones/db.$RESEAU";
    allow-transfer { key "$CLE"; };
    also-notify { $NS2; };
    notify yes;
};

logging {
    channel securite {
        file "/var/log/named/securite.log" versions 3 size 5m;
        severity info; print-time yes; print-category yes; print-severity yes;
    };
    channel requetes {
        file "/var/log/named/requetes.log" versions 3 size 5m;
        print-time yes;
    };
    category security { securite; };
    category xfer-in  { securite; };
    category xfer-out { securite; };
    category notify   { securite; };
    category queries  { requetes; };
};
EOF
cat > "$OUT/ns2/named.conf.local" <<EOF
// Généré par deploy.sh — ns2, serveur secondaire
include "/etc/bind/$CLE.key";

server $NS1 {
    keys { "$CLE"; };                // toute requête de ns2 vers ns1 est signée
};

zone "$DOMAINE" {
    type secondary;
    primaries { $NS1; };
    file "/var/cache/bind/db.$DOMAINE";
    masterfile-format text;
};

zone "$INV" {
    type secondary;
    primaries { $NS1; };
    file "/var/cache/bind/db.$RESEAU";
    masterfile-format text;
};
EOF

# ---------------------------------------------------------------- 4. kea-dhcp4.conf
info "Génération de kea-dhcp4.conf"
RES=""
for i in "${!NOMS[@]}"; do
  [[ -z "${MACS[$i]}" ]] && continue
  [[ "${MACS[$i]}" =~ ^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$ ]] || err "${NOMS[$i]} : MAC ${MACS[$i]} invalide"
  RES+="${RES:+,}
          { \"hw-address\": \"${MACS[$i],,}\", \"ip-address\": \"${IPS[$i]}\", \"hostname\": \"${NOMS[$i]}\" }"
done
cat > "$OUT/dhcp/kea-dhcp4.conf" <<EOF
{
  "Dhcp4": {
    "interfaces-config": { "interfaces": [ "ens34" ] },
    "lease-database": {
      "type": "memfile", "persist": true,
      "name": "/var/lib/kea/kea-leases4.csv", "lfc-interval": 3600
    },
    "valid-lifetime": 86400,
    "renew-timer": 43200,
    "rebind-timer": 75600,
    "authoritative": true,
    "subnet4": [
      {
        "id": $GROUPE,
        "subnet": "$RESEAU.0/24",
        "pools": [ { "pool": "$POOL" } ],
        "option-data": [
          { "name": "domain-name-servers", "data": "$NS1, $NS2" },
          { "name": "domain-name",         "data": "$DOMAINE" },
          { "name": "domain-search",       "data": "$DOMAINE" }
        ],
        "reservations": [$RES
        ]
      }
    ],
    "loggers": [ { "name": "kea-dhcp4",
                   "output_options": [ { "output": "/var/log/kea/kea-dhcp4.log" } ],
                   "severity": "INFO" } ]
  }
}
EOF
ok "$(grep -c hw-address "$OUT/dhcp/kea-dhcp4.conf") réservation(s)"

# ---------------------------------------------------------------- 5. installation
installer() {   # $1 source, $2 destination, $3 machine (vide = locale) ; renvoie 0 si changé
  if [[ -z "${3:-}" ]]; then
    sudo cmp -s "$1" "$2" && return 1
    sudo install -o root -g bind -m 644 "$1" "$2"
  else
    $SSH "$3" "sudo cmp -s - '$2'" < "$1" && return 1
    $SSH "$3" "sudo tee '$2.new' >/dev/null && sudo mv '$2.new' '$2'" < "$1"
  fi
}

info "Installation sur ns1"
sudo mkdir -p /etc/bind/zones /var/log/named && sudo chown bind:bind /var/log/named
CH=0
installer "$OUT/ns1/db.$DOMAINE"     "/etc/bind/zones/db.$DOMAINE" && CH=1
installer "$OUT/ns1/db.$RESEAU"      "/etc/bind/zones/db.$RESEAU"  && CH=1
installer "$OUT/ns1/named.conf.local" /etc/bind/named.conf.local   && CH=1
sudo named-checkconf || err "named-checkconf a échoué sur ns1"
if [[ $CH == 1 ]]; then sudo rndc reconfig >/dev/null; sudo rndc reload >/dev/null; ok "ns1 rechargé, NOTIFY envoyé à ns2"
else ok "ns1 déjà à jour"; fi

info "Installation sur ns2"
if installer "$OUT/ns2/named.conf.local" /etc/bind/named.conf.local "$NS2"; then
  $SSH "$NS2" 'sudo named-checkconf && sudo rndc reconfig >/dev/null' || err "named-checkconf a échoué sur ns2"
  ok "ns2 reconfiguré"
else ok "ns2 déjà à jour (les zones arrivent par transfert)"; fi

info "Installation sur dhcp"
# test dans /etc/kea : le profil AppArmor de Kea lui interdit de lire /tmp
$SSH "$DHCP" 'sudo tee /etc/kea/kea-dhcp4.conf.test >/dev/null' < "$OUT/dhcp/kea-dhcp4.conf"
$SSH "$DHCP" 'sudo kea-dhcp4 -t /etc/kea/kea-dhcp4.conf.test >/dev/null 2>&1; r=$?; sudo rm -f /etc/kea/kea-dhcp4.conf.test; exit $r' \
  || err "kea-dhcp4 -t a refusé la configuration"
ok "kea-dhcp4 -t : configuration valide"
if installer "$OUT/dhcp/kea-dhcp4.conf" /etc/kea/kea-dhcp4.conf "$DHCP"; then
  $SSH "$DHCP" 'sudo systemctl restart kea-dhcp4-server && systemctl is-active --quiet kea-dhcp4-server' || err "Kea ne redémarre pas"
  ok "Kea redémarré"
else ok "Kea déjà à jour"; fi

info "Terminé : lancez ./tests.sh"
