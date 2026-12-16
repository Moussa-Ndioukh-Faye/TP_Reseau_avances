# Projet TP DNS — groupe 50 : matrice des machines, script et tests

Domaine `groupe50.lab`, réseau `192.168.50.0/24`. Binôme : Moussa Ndioukh FAYE et Mouhamed AW.

| Fichier | Rôle |
|---|---|
| `machines.csv` | La **matrice** : une ligne par machine (`nom;IP;MAC;alias`). C'est le seul fichier à modifier pour ajouter une machine. |
| `groupe.conf` | Paramètres du groupe (domaine, réseau, IP de ns1, ns2, dhcp, pool DHCP, nom de la clé TSIG). |
| `deploy.sh` | Génère les zones, `named.conf.local` (ns1 et ns2) et `kea-dhcp4.conf`, les vérifie, puis les installe. Relançable sans effet si rien n'a changé. |
| `tests.sh` | Vérifie tout le TP. Il lit la matrice, donc une machine ajoutée est testée automatiquement. |
| `configs/` | Les fichiers réellement installés sur les VM (versionnés dans Git). |

Aucun mot de passe ni secret dans ce dossier : la clé TSIG reste dans `/etc/bind/ns1-ns2.key` (droits `640 root:bind`) et les fichiers de configuration ne contiennent que son chemin. Le `.gitignore` refuse les `*.key`.

## Machines

| Rôle | IP | VM |
|---|---|---|
| dhcp (Kea) | 192.168.50.5 | dhcp |
| ns1 (primaire) | 192.168.50.10 | ns1 |
| ns2 (secondaire) | 192.168.50.11 | ns2 |
| srv-web (SSH + noVNC) | 192.168.50.20 | srv-web |
| client1 (réservation Kea) | 192.168.50.50 | mussanf |

Les scripts se lancent **sur ns1**, dans `~/projet`. ns1 se connecte à ns2 et à dhcp par clé SSH (pas de mot de passe).

---

## Démonstration

### 0. Avant d'entrer

1. Démarrer ns1, ns2, dhcp et srv-web (client1 en dernier si la machine le supporte).
2. Sur ns1 : `cd ~/projet && ./tests.sh`. Si un test échoue, **ne pas l'annoncer comme réussi** : corriger d'abord.
3. Ouvrir un second terminal sur ns1 avec `sudo journalctl -u named -f`.

### 1. Exécution des tests devant le prof

```bash
cd ~/projet
./tests.sh
```

Le bilan doit afficher `0 ÉCHEC`. Une machine éteinte apparaît en `IGNORÉ` avec la raison : ce n'est pas un échec caché.

### 2. Ajout en direct d'une machine dans la matrice

Le prof donne un nom et une adresse (par exemple `imprimante`, `192.168.50.30`, alias `print`) :

```bash
nano machines.csv
# ajouter à la fin :
imprimante;192.168.50.30;;print
```

Avec une adresse MAC, Kea lui réserve l'IP :

```
pc-prof;192.168.50.60;00:0c:29:aa:bb:cc;
```

Puis :

```bash
./deploy.sh                 # serial +1, rechargement de ns1, NOTIFY vers ns2, Kea si une MAC a été ajoutée
./tests.sh                  # les tests de la nouvelle machine apparaissent tout seuls
dig @192.168.50.11 imprimante.groupe50.lab +short   # déjà présente sur ns2
dig @192.168.50.10 -x 192.168.50.30 +short          # PTR créé automatiquement
./deploy.sh                 # 2e fois : « déjà à jour », le serial ne bouge pas
```

Erreurs refusées **avant** toute installation (rien n'est cassé) :

- IP hors de `192.168.50.0/24` ;
- nom déjà présent ;
- IP déjà attribuée ;
- MAC mal écrite.

Chaque fichier est aussi passé par `named-checkzone`, `named-checkconf` et `kea-dhcp4 -t` avant d'être installé.

### 3. Tests à la main (si le prof les demande)

```bash
dig @192.168.50.10 srv-web.groupe50.lab          # flag aa = réponse faisant autorité
dig @192.168.50.10 groupe50.lab MX +short
dig @192.168.50.10 -x 192.168.50.20 +short
dig @192.168.50.11 groupe50.lab SOA +short       # même serial que ns1
dig @192.168.50.10 groupe50.lab AXFR             # Transfer failed : pas de clé
sudo dig @192.168.50.10 groupe50.lab AXFR -k /etc/bind/ns1-ns2.key   # accepté avec la clé
dig @192.168.50.10 version.bind TXT CH +short    # "non communiquee"
ssh moussa@ssh.groupe50.lab                      # SSH par le nom (alias)
sudo ufw status numbered
sudo systemctl stop named      # puis, depuis client1 : dig srv-web.groupe50.lab -> répond via ns2
sudo systemctl start named
```

---

## Questions probables et réponses

**Pourquoi le serial au format AAAAMMJJnn ?**
ns2 ne recopie la zone que si le serial de ns1 est plus grand que le sien. `deploy.sh` ne l'augmente que si le contenu a changé : il compare la zone installée à la nouvelle, sans la ligne du serial.

**Comment ns2 est-il prévenu ?**
`notify yes` + `also-notify { 192.168.50.11; }` dans les zones de ns1. Au rechargement, ns1 envoie un NOTIFY. ns2 demande alors le SOA, voit un serial plus grand et fait un transfert (IXFR/AXFR) signé avec la clé TSIG.

**À quoi sert TSIG ?**
`allow-transfer { key "ns1-ns2"; }` : seul celui qui possède la clé peut copier la zone. Une machine qui prendrait l'IP de ns2 sans la clé est refusée. Côté ns2, le bloc `server 192.168.50.10 { keys { "ns1-ns2"; }; }` signe ses requêtes.

**Pourquoi le point final dans `ns1.groupe50.lab.` ?**
Sans le point, BIND ajoute le nom de la zone : on obtiendrait `ns1.groupe50.lab.groupe50.lab`.

**Pourquoi le MX pointe vers srv-web et pas vers un alias ?**
La RFC interdit qu'un MX (ou un NS) pointe vers un CNAME.

**Nom de la zone inverse ?**
Les trois premiers octets à l'envers + `.in-addr.arpa` : `50.168.192.in-addr.arpa`. Le PTR utilise le dernier octet (`20 IN PTR srv-web.groupe50.lab.`).

**Rôle de l'ACL `lan` ?**
`allow-query` et `allow-recursion` limités à `localhost` et `192.168.50.0/24` : ns1 n'est pas un résolveur ouvert (sinon il pourrait servir à des attaques par amplification).

**Que donne Kea au client ?**
Option 6 `domain-name-servers` (ns1, ns2), option 15 `domain-name` et option 119 `domain-search` (`groupe50.lab`). C'est ce qui permet `ping srv-web` avec le nom court. La réservation lie la MAC de client1 à `192.168.50.50`.

**Pourquoi `set -euo pipefail` dans deploy.sh ?**
Le script s'arrête à la première erreur (`-e`), refuse une variable non définie (`-u`) et voit l'échec d'une commande au milieu d'un tube (`pipefail`). Un `trap ... ERR` affiche la ligne en faute.

**Comment le script reste-t-il relançable ?**
Il compare chaque fichier généré au fichier installé (`cmp -s`). S'ils sont identiques, il ne copie rien et ne recharge rien. Le serial ne change que si la zone change.

**Où sont les mots de passe ?**
Nulle part dans le dépôt : connexion entre VM par clé SSH, `sudo` local, clé TSIG hors de Git (`*.key` dans `.gitignore`). Vérification : `git grep -n -i -E "secret|password"`.

**Ports ouverts par ufw sur ns1 ?**
22/tcp (SSH) et 53/udp + 53/tcp (DNS : UDP pour les requêtes, TCP pour les grosses réponses et les transferts de zone), seulement depuis le LAN.
