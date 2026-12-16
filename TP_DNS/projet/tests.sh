#!/usr/bin/env bash
# tests.sh — vérifie tout le TP DNS à partir de machines.csv. À lancer sur ns1 : ./tests.sh
# Chaque test affiche OK ou ÉCHEC. Une machine éteinte n'est pas comptée en échec :
# ses tests sont marqués IGNORÉ, avec la raison.
cd "$(dirname "$0")"
source ./groupe.conf
INV="$(echo "$RESEAU" | awk -F. '{print $3"."$2"."$1}').in-addr.arpa"
SSH="ssh -o BatchMode=yes -o ConnectTimeout=3"
NB_OK=0; NB_KO=0; NB_IGN=0

ok()  { printf '  \e[32m[OK]\e[0m     %s\n' "$*"; NB_OK=$((NB_OK+1)); }
ko()  { printf '  \e[31m[ÉCHEC]\e[0m  %s\n' "$*"; NB_KO=$((NB_KO+1)); }
ign() { printf '  \e[33m[IGNORÉ]\e[0m %s\n' "$*"; NB_IGN=$((NB_IGN+1)); }
titre(){ printf '\n\e[1m== %s\e[0m\n' "$*"; }
verifie() { local msg=$1 attendu=$2 obtenu=$3   # compare et affiche
  if [[ "$obtenu" == "$attendu" ]]; then ok "$msg"; else ko "$msg (attendu « $attendu », obtenu « ${obtenu:-rien} »)"; fi; }
allumee() { ping -c1 -W1 "$1" >/dev/null 2>&1; }
q() { dig +short +time=2 +tries=1 "$@" 2>/dev/null | head -1; }

declare -a NOMS IPS MACS ALIAS
while IFS=';' read -r nom ip mac alias; do
  [[ -z "$nom" || "$nom" == \#* ]] && continue
  NOMS+=("$nom"); IPS+=("$ip"); MACS+=("$mac"); ALIAS+=("$alias")
done < machines.csv

NS2_UP=0; allumee "$NS2" && NS2_UP=1

titre "Services et configurations"
systemctl is-active --quiet named && ok "named actif sur ns1" || ko "named inactif sur ns1"
sudo named-checkconf && ok "named-checkconf (ns1)" || ko "named-checkconf (ns1)"
sudo named-checkzone "$DOMAINE" "/etc/bind/zones/db.$DOMAINE" >/dev/null && ok "named-checkzone $DOMAINE" || ko "named-checkzone $DOMAINE"
sudo named-checkzone "$INV" "/etc/bind/zones/db.$RESEAU" >/dev/null && ok "named-checkzone $INV" || ko "named-checkzone $INV"
sudo ufw status | grep -q "Status: active" && ok "pare-feu ufw actif sur ns1" || ko "ufw inactif sur ns1"

titre "Zone directe et inverse : chaque machine de la matrice"
for i in "${!NOMS[@]}"; do
  n=${NOMS[$i]}; ip=${IPS[$i]}
  verifie "$n.$DOMAINE -> $ip (ns1)" "$ip" "$(q @"$NS1" "$n.$DOMAINE" A)"
  verifie "$ip -> $n.$DOMAINE. (PTR, ns1)" "$n.$DOMAINE." "$(q @"$NS1" -x "$ip")"
  if [[ $NS2_UP == 1 ]]; then verifie "$n.$DOMAINE -> $ip (ns2)" "$ip" "$(q @"$NS2" "$n.$DOMAINE" A)"
  else ign "$n.$DOMAINE sur ns2 : ns2 éteinte"; fi
  IFS=',' read -ra L <<<"${ALIAS[$i]}"
  for a in "${L[@]:-}"; do [[ -z "$a" ]] && continue
    verifie "alias $a.$DOMAINE -> $n.$DOMAINE. (CNAME)" "$n.$DOMAINE." "$(q @"$NS1" "$a.$DOMAINE" CNAME)"
  done
done

titre "Autres enregistrements"
verifie "MX de $DOMAINE" "10 $MAIL.$DOMAINE." "$(q @"$NS1" "$DOMAINE" MX)"
[[ -n "$(q @"$NS1" "$DOMAINE" TXT)" ]] && ok "TXT de $DOMAINE présent" || ko "TXT de $DOMAINE absent"
verifie "NS de $DOMAINE" "ns1.$DOMAINE. ns2.$DOMAINE." "$(dig +short @"$NS1" "$DOMAINE" NS | sort | xargs)"
dig @"$NS1" "$DOMAINE" SOA | grep -q 'flags:.* aa' && ok "ns1 fait autorité (flag aa)" || ko "pas de flag aa sur ns1"

titre "Serveur secondaire ns2"
S1=$(q @"$NS1" "$DOMAINE" SOA | awk '{print $3}')
if [[ $NS2_UP == 1 ]]; then
  for k in 1 2 3 4 5; do S2=$(q @"$NS2" "$DOMAINE" SOA | awk '{print $3}'); [[ "$S2" == "$S1" ]] && break; sleep 2; done
  verifie "même serial sur ns1 et ns2 ($S1)" "$S1" "$S2"
  dig @"$NS2" "$DOMAINE" SOA | grep -q 'flags:.* aa' && ok "ns2 fait autorité (flag aa)" || ko "pas de flag aa sur ns2"
else ign "comparaison des serials : ns2 éteinte"; fi

titre "Sécurité"
dig @"$NS1" "$DOMAINE" AXFR | grep -q 'Transfer failed' && ok "AXFR sans clé refusé par ns1" || ko "AXFR sans clé accepté par ns1"
sudo dig @"$NS1" "$DOMAINE" AXFR -k "/etc/bind/$CLE.key" | grep -q "SOA" && ok "AXFR avec la clé TSIG accepté" || ko "AXFR avec la clé TSIG refusé"
[[ $NS2_UP == 1 ]] && { dig @"$NS2" "$DOMAINE" AXFR | grep -q 'Transfer failed' && ok "AXFR refusé par ns2" || ko "AXFR accepté par ns2"; }
V=$(q @"$NS1" version.bind CHAOS TXT); [[ "$V" != *9.* ]] && ok "version de BIND masquée ($V)" || ko "version visible : $V"
[[ -n "$(q @"$NS1" ucad.sn A)" ]] && ok "résolution externe par les redirecteurs (ucad.sn)" || ko "résolution externe impossible"

titre "DHCP (Kea)"
if allumee "$DHCP"; then
  $SSH "$DHCP" 'systemctl is-active --quiet kea-dhcp4-server' && ok "Kea actif" || ko "Kea inactif"
  $SSH "$DHCP" 'sudo kea-dhcp4 -t /etc/kea/kea-dhcp4.conf >/dev/null 2>&1' && ok "kea-dhcp4 -t" || ko "kea-dhcp4 -t"
  CONF=$($SSH "$DHCP" 'cat /etc/kea/kea-dhcp4.conf')
  grep -q "\"$NS1, $NS2\"" <<<"$CONF" && ok "Kea distribue les DNS $NS1 et $NS2" || ko "DNS absents de Kea"
  for i in "${!NOMS[@]}"; do [[ -z "${MACS[$i]}" ]] && continue
    grep -q "${MACS[$i],,}.*${IPS[$i]}" <<<"$CONF" && ok "réservation ${NOMS[$i]} (${IPS[$i]})" || ko "réservation ${NOMS[$i]} absente"
  done
else ign "Kea : machine dhcp éteinte"; fi

titre "Accès par nom"
SRV=$(dig +short @"$NS1" "ssh.$DOMAINE" | tail -1)   # adresse derrière l'alias ssh
if allumee "$SRV"; then
  verifie "ssh moussa@ssh.$DOMAINE" "srv-web" "$($SSH -o StrictHostKeyChecking=accept-new "moussa@ssh.$DOMAINE" hostname 2>/dev/null)"
  timeout 3 bash -c "echo > /dev/tcp/novnc.$DOMAINE/6080" 2>/dev/null && ok "noVNC joignable sur novnc.$DOMAINE:6080" || ko "noVNC injoignable"
else ign "SSH et noVNC : srv-web éteinte"; fi
for i in "${!NOMS[@]}"; do
  [[ "${NOMS[$i]}" == client1 ]] || continue
  if allumee "${IPS[$i]}"; then
    R=$($SSH "moussa@${IPS[$i]}" 'resolvectl status | grep -q groupe && echo dom; getent hosts srv-web | cut -d" " -f1' 2>/dev/null | xargs)
    verifie "client1 : domaine reçu de Kea et nom court srv-web résolu" "dom $(q @"$NS1" "srv-web.$DOMAINE")" "$R"
  else ign "client1 éteinte"; fi
done

printf '\n\e[1mBilan : %d OK, %d ÉCHEC, %d IGNORÉ\e[0m\n' "$NB_OK" "$NB_KO" "$NB_IGN"
[[ $NB_KO == 0 ]]
