<div align="center">

<table>
  <tr>
    <td align="center" width="140"><img src="assets/ucad.png" alt="Logo UCAD" width="110"></td>
    <td align="center">
      <b>Université Cheikh Anta Diop de Dakar</b><br>
      <b>École Supérieure Polytechnique</b><br>
      Département Génie Informatique<br>
      <sub>L3 GLSI — Services Réseaux Avancés</sub>
    </td>
    <td align="center" width="140"><img src="assets/esp.png" alt="Logo ESP" width="105"></td>
  </tr>
</table>

# TP : Mise en place d'un service DNS avec BIND9

**Cache récursif, zones directe et inverse, intégration Kea, serveur secondaire et sécurisation**

![Serveurs](https://img.shields.io/badge/Serveurs-Ubuntu%20Server%2024.04.5%20LTS-E95420?logo=ubuntu&logoColor=white)
![BIND](https://img.shields.io/badge/BIND-9.18.39-2E8B57)
![Kea](https://img.shields.io/badge/Kea-2.4.1-2E8B57)
![VMware](https://img.shields.io/badge/VMware-Workstation%2026-607078?logo=vmware&logoColor=white)

| Réalisé par | Sous la direction de | Année universitaire |
|:---:|:---:|:---:|
| **Moussa Ndioukh FAYE**<br>**Mouhamed AW** | **Dr. GUEYE** | 2026 – 2027 |

</div>

---

## Sommaire

1. [Introduction](#1-introduction)
2. [Environnement de travail](#2-environnement-de-travail)
3. [Cache récursif sur ns1](#3-cache-récursif-sur-ns1)
4. [Zone directe groupe50.lab](#4-zone-directe-groupe50lab)
5. [Zone inverse](#5-zone-inverse)
6. [Intégration avec Kea](#6-intégration-avec-kea)
7. [Serveur secondaire ns2](#7-serveur-secondaire-ns2)
8. [Sécurisation](#8-sécurisation)
9. [Automatisation : matrice des machines et tests](#9-automatisation--matrice-des-machines-et-tests)
10. [Difficultés rencontrées](#10-difficultés-rencontrées)
11. [Conclusion](#11-conclusion)

---

## 1. Introduction

Le **DNS** (*Domain Name System*) traduit les noms de machines en adresses IP (résolution directe) et les adresses en noms (résolution inverse). Il fonctionne sur le **port 53**, en **UDP** pour les requêtes courantes et en **TCP** pour les réponses volumineuses et les transferts de zone.

Un serveur DNS peut jouer deux rôles :

- **résolveur récursif** (cache) : il cherche la réponse pour le client, ici auprès de redirecteurs, et la garde en cache pendant la durée du TTL ;
- **serveur faisant autorité** : il détient les enregistrements d'une zone. Le **primaire** possède l'original, le **secondaire** en reçoit une copie par **transfert de zone** (AXFR/IXFR).

**BIND9** est le serveur DNS de l'ISC, le plus répandu sous Linux. **Kea**, également développé par l'ISC, est le serveur DHCP utilisé pour distribuer automatiquement aux clients les serveurs DNS et le nom de domaine.

> **Objectif du TP**
> Mettre en place le DNS du domaine `groupe50.lab` : un cache récursif avec ACL, les zones directe et inverse, la distribution des paramètres DNS par Kea, un serveur secondaire synchronisé, puis la sécurisation du service (TSIG, version masquée, pare-feu, journaux).

---

## 2. Environnement de travail

Le TP a été réalisé avec le **groupe 50** : domaine `groupe50.lab`, réseau `192.168.50.0/24`.

Quatre machines virtuelles **Ubuntu Server 24.04.5** ont été installées dans VMware Workstation à partir de l'ISO officielle. Une première VM a été installée, puis clonée trois fois, et chaque clone a reçu son propre nom, son propre `machine-id` et ses propres clés SSH. Le rôle de **client1** est tenu par notre VM Ubuntu Desktop `mussanf`.

| Machine | Rôle | Adresse LAN (`ens34`) | Logiciels |
|---|---|---|---|
| `dhcp` | Serveur DHCP | `192.168.50.5/24` | Kea 2.4.1 |
| `ns1` | DNS primaire + cache | `192.168.50.10/24` | BIND 9.18.39 |
| `ns2` | DNS secondaire | `192.168.50.11/24` | BIND 9.18.39 |
| `srv-web` | SSH + noVNC | `192.168.50.20/24` | OpenSSH, TigerVNC, noVNC |
| `client1` (`mussanf`) | Poste de test | `192.168.50.50` (réservée par Kea) | dig, ssh, wget |

Chaque VM a deux cartes : `ens34` sur un **segment LAN VMware** isolé (équivalent du « réseau interne labX ») et `ens33` en **NAT** pour l'accès Internet (installation des paquets et redirecteurs de ns1).

```
                         Segment LAN 192.168.50.0/24 (ens34)
   ┌──────────┬──────────────┬──────────────┬──────────────┬─────────────────┐
   │          │              │              │              │                 │
 dhcp .5    ns1 .10        ns2 .11      srv-web .20      client1 .50
 Kea      BIND primaire   BIND second.  SSH :22          (mussanf, DHCP)
          + cache         (copie AXFR)  noVNC :6080
            │
            └── ens33 (NAT) ──▶ redirecteurs 8.8.8.8 / 1.1.1.1
```

<p align="center"><img src="captures/01_ns1_ip_bind9.png" alt="01_ns1_ip_bind9" width="850"></p>
<p align="center"><i>Figure 1 – Console de ns1 : adresses, connectivité avec les autres machines, paquets BIND 9.18 installés, service <code>named</code> actif et en écoute sur le port 53 (UDP et TCP)</i></p>

> **Remarque**
> Le guide utilise les noms de cartes VirtualBox `enp0s3` (LAN) et `enp0s8` (NAT). Sous VMware, les mêmes cartes s'appellent `ens34` et `ens33`. Les fichiers de configuration finaux sont dans le dossier [`configs/`](configs/).

> **À propos des captures**
> Toutes les figures sont des captures d'écran des consoles des VM dans VMware Workstation : l'onglet en haut de chaque image indique la machine (`TP DNS - ns1`, `TP DNS - ns2`, `TP DNS - dhcp`, `TP DNS - srv-web`, et `Moussa` pour client1). Les commandes y ont été exécutées en direct. Le secret de la clé TSIG est masqué à l'affichage par un `sed`, visible dans la commande.

---

## 3. Cache récursif sur ns1

### 3.1 Installation de BIND9

```bash
sudo apt install -y bind9 bind9-utils bind9-dnsutils bind9-doc
systemctl status named --no-pager
sudo ss -tulnp | grep named
```

### 3.2 Configuration : redirecteurs et ACL

Le fichier `/etc/bind/named.conf.options` est remplacé par la configuration suivante (une copie `.old` est conservée) :

```c
// ACL : les seules machines autorisées à interroger ns1
acl "lan" {
    localhost;
    192.168.50.0/24;
};

options {
    directory "/var/cache/bind";            // cache et fichiers de travail

    listen-on { 127.0.0.1; 192.168.50.10; }; // adresses où named écoute
    listen-on-v6 { none; };

    allow-query { lan; };                   // qui peut poser une question
    recursion yes;                          // ns1 est aussi un résolveur
    allow-recursion { lan; };               // ... mais seulement pour le LAN
    allow-transfer { none; };               // aucun transfert de zone par défaut

    forwarders { 8.8.8.8; 1.1.1.1; };       // redirecteurs pour Internet
    dnssec-validation auto;
};
```

- **`acl "lan"`** regroupe sous un nom les clients autorisés : la machine elle-même et le réseau du TP.
- **`forwarders`** : ns1 ne parcourt pas lui-même l'arborescence DNS depuis les serveurs racine ; il transmet les questions extérieures à Google (8.8.8.8) et Cloudflare (1.1.1.1).
- **`allow-recursion { lan; }`** évite que ns1 devienne un *résolveur ouvert* exploitable pour des attaques par amplification.

Les VM n'ayant pas de route IPv6, le journal affichait des erreurs `network unreachable` vers les serveurs racine IPv6. Nous avons donc lancé `named` en IPv4 seulement, avec `OPTIONS="-u bind -4"` dans `/etc/default/named`.

<p align="center"><img src="captures/02_ns1_named_conf_options.png" alt="02_ns1_named_conf_options" width="850"></p>
<p align="center"><i>Figure 2 – Fichier <code>named.conf.options</code> de ns1, vérifié par <code>named-checkconf</code> ; <code>named</code> lancé en IPv4 seulement</i></p>

`named-checkconf` ne renvoie rien : la syntaxe est correcte. Le journal se termine par `all zones loaded` et `running`.

### 3.3 Test du cache : comparaison du *Query time*

On interroge deux fois de suite ns1 pour le même nom :

```bash
dig @192.168.50.10 wikipedia.org
dig @192.168.50.10 wikipedia.org
sudo rndc dumpdb -cache
```

<p align="center"><img src="captures/03_ns1_cache_query_time.png" alt="03_ns1_cache_query_time" width="850"></p>
<p align="center"><i>Figure 3 – Cache vidé, puis deux requêtes identiques : 425 ms, puis 2 ms ; l'enregistrement est présent dans le cache (<code>rndc dumpdb</code>)</i></p>

| Requête | Query time | TTL de l'enregistrement |
|---|---|---|
| 1ʳᵉ (cache vidé par `rndc flush`) | **425 ms** | 113 s |
| 2ᵉ (quelques secondes plus tard) | **2 ms** | 109 s |

La première fois, ns1 a dû interroger un redirecteur sur Internet. La deuxième fois, il répond directement depuis son **cache** : le temps tombe à 2 ms et le TTL a diminué de 4 secondes, le temps écoulé entre les deux requêtes. Le contenu du cache, écrit sur disque par `rndc dumpdb -cache`, contient bien l'adresse 185.15.59.224 (dernière commande de la figure 3).

### 3.4 Vérification de l'ACL

Pour prouver que l'ACL filtre bien les clients, client1 en est temporairement exclu. Le `!` doit être placé **avant** le réseau qui contient l'adresse :

```c
acl "lan" {
    !192.168.50.50;          // TEST : client1 exclu
    localhost;
    192.168.50.0/24;
};
```

<p align="center"><img src="captures/17_client1_acl_axfr_refuses.png" alt="17_client1_acl_axfr_refuses" width="850"></p>
<p align="center"><i>Figure 4 – Console de client1 exclu de l'ACL : <code>status: REFUSED</code> ; les transferts de zone (AXFR) vers ns1 et ns2 échouent aussi</i></p>
<p align="center"><img src="captures/18_ns1_acl_journal.png" alt="18_ns1_acl_journal" width="850"></p>
<p align="center"><i>Figure 5 – Console de ns1 : ACL de test, refus enregistrés dans <code>securite.log</code>, puis retour à l'ACL normale</i></p>

ns1 répond `REFUSED` et journalise la requête refusée. La ligne de test a ensuite été retirée et `named` redémarré.

---

## 4. Zone directe groupe50.lab

### 4.1 Déclaration et fichier de zone

La zone est déclarée dans `/etc/bind/named.conf.local`, et son fichier est placé dans `/etc/bind/zones/`. Ce fichier est **généré** par notre script `deploy.sh` à partir de la matrice des machines (voir [section 9](#9-automatisation--matrice-des-machines-et-tests)) :

```c
zone "groupe50.lab" {
    type primary;                               // = master : ns1 détient l'original
    file "/etc/bind/zones/db.groupe50.lab";
};
```

```dns
; Fichier généré par deploy.sh à partir de machines.csv — ne pas modifier à la main
$TTL 86400
@   IN  SOA ns1.groupe50.lab. admin.groupe50.lab. (
        2026121606  ; Serial (AAAAMMJJnn) : +1 à chaque modification
        3600        ; Refresh : ns2 vérifie toutes les heures
        900         ; Retry
        604800      ; Expire : ns2 répond encore 7 jours sans ns1
        86400 )     ; TTL négatif

@           IN  NS      ns1.groupe50.lab.
@           IN  NS      ns2.groupe50.lab.
@           IN  MX  10  srv-web.groupe50.lab.
@           IN  TXT     "TP DNS groupe 50 - L3 GLSI ESP"

; Machines
dhcp         IN  A       192.168.50.5
ns1          IN  A       192.168.50.10
ns2          IN  A       192.168.50.11
srv-web      IN  A       192.168.50.20
client1      IN  A       192.168.50.50

; Alias
ssh          IN  CNAME   srv-web
novnc        IN  CNAME   srv-web
```

| Enregistrement | Rôle |
|---|---|
| **SOA** | Début de l'autorité : serveur primaire, contact (`admin.groupe50.lab.` = admin@groupe50.lab), numéro de série et minuteries de synchronisation du secondaire |
| **NS** | Serveurs faisant autorité pour la zone : ns1 et ns2 |
| **A** | Nom → adresse IPv4, une ligne par machine |
| **CNAME** | Alias : `ssh` et `novnc` renvoient vers `srv-web` |
| **MX** | Serveur de messagerie du domaine, priorité 10. Il pointe vers `srv-web`, qui a un enregistrement A (un MX ne doit pas viser un CNAME) |
| **TXT** | Texte libre : une description du domaine |

`@` désigne la zone elle-même. Les noms sans point final (`srv-web`) sont complétés par `.groupe50.lab.`.

<p align="center"><img src="captures/04_ns1_zone_directe.png" alt="04_ns1_zone_directe" width="850"></p>
<p align="center"><i>Figure 6 – Fichier <code>db.groupe50.lab</code> et validation par <code>named-checkzone</code> (<code>OK</code>)</i></p>

### 4.2 Validation

```bash
sudo named-checkconf
sudo named-checkzone groupe50.lab /etc/bind/zones/db.groupe50.lab
sudo systemctl restart named
```

### 4.3 Tests avec dig

<p align="center"><img src="captures/06_ns1_tests_dig.png" alt="06_ns1_tests_dig" width="850"></p>
<p align="center"><i>Figure 7 – Interrogation des enregistrements SOA, NS, A, CNAME, MX, TXT, puis résolution inverse des cinq machines avec <code>dig -x</code></i></p>

Tous les enregistrements répondent. La ligne `flags: qr aa rd ra` contient **`aa`** (*authoritative answer*) : ns1 répond pour sa propre zone, sans passer par un cache. Pour `ssh.groupe50.lab`, la réponse contient le CNAME **puis** l'enregistrement A de `srv-web`.

### 4.4 Connexion par nom en SSH et noVNC

Sur srv-web, le serveur SSH est actif. On y démarre aussi un serveur VNC limité à l'interface locale, ainsi que **websockify**, qui publie le client web noVNC sur le port 6080 :

```bash
tigervncserver :1 -localhost yes -geometry 1280x800 -xstartup /usr/bin/xterm
websockify --web=/usr/share/novnc/ 6080 localhost:5901
```

<p align="center"><img src="captures/12_srvweb_ssh_vnc_novnc.png" alt="12_srvweb_ssh_vnc_novnc" width="850"></p>
<p align="center"><i>Figure 8 – Console de srv-web : SSH actif, VNC limité à 127.0.0.1:5901, websockify publie noVNC sur le port 6080</i></p>

> **Point de sécurité**
> Avec `-localhost yes`, le port VNC 5901 n'est pas exposé au réseau : seul websockify, qui tourne sur la même machine, y accède. Les clients passent par la page noVNC (port 6080).

Depuis client1, on se connecte ensuite **par nom**, grâce aux alias CNAME :

```bash
ssh moussa@ssh.groupe50.lab hostname
wget -S --spider http://novnc.groupe50.lab:6080/vnc.html
```

<p align="center"><img src="captures/16_client1_ping_ssh_novnc.png" alt="16_client1_ping_ssh_novnc" width="850"></p>
<p align="center"><i>Figure 9 – Console de client1 : DNS et domaine reçus de Kea, <code>ping srv-web</code> en nom court, SSH par <code>ssh.groupe50.lab</code> et page noVNC par <code>novnc.groupe50.lab</code> (<code>HTTP/1.1 200 OK</code>)</i></p>

---

## 5. Zone inverse

La zone inverse porte le nom de la partie réseau écrite à l'envers, suivie de `in-addr.arpa` : `192.168.50` devient `50.168.192.in-addr.arpa`.

```c
zone "50.168.192.in-addr.arpa" {
    type primary;
    file "/etc/bind/zones/db.192.168.50";
};
```

```dns
@       IN  NS      ns1.groupe50.lab.
@       IN  NS      ns2.groupe50.lab.

5       IN  PTR     dhcp.groupe50.lab.
10      IN  PTR     ns1.groupe50.lab.
11      IN  PTR     ns2.groupe50.lab.
20      IN  PTR     srv-web.groupe50.lab.
50      IN  PTR     client1.groupe50.lab.
```

Il n'y a pas de PTR pour `ssh` ni `novnc` : l'adresse `.20` a déjà son nom principal, `srv-web`. Une adresse correspond à un seul PTR.

<p align="center"><img src="captures/05_ns1_declarations_zone_inverse.png" alt="05_ns1_declarations_zone_inverse" width="850"></p>
<p align="center"><i>Figure 10 – Déclaration des deux zones dans <code>named.conf.local</code>, enregistrements PTR et validation de la zone inverse</i></p>

La section QUESTION montre le mécanisme : `dig -x 192.168.50.20` retourne l'adresse et ajoute `in-addr.arpa`, ce qui donne une question de type **PTR** sur `20.50.168.192.in-addr.arpa.`

---

## 6. Intégration avec Kea

### 6.1 Configuration de Kea

Le serveur `dhcp` distribue les adresses du réseau 192.168.50.0/24, les **deux serveurs DNS** (ns1 puis ns2) et le **nom de domaine**. client1 reçoit toujours `192.168.50.50` grâce à une réservation sur son adresse MAC.

```json
"option-data": [
  { "name": "domain-name-servers", "data": "192.168.50.10, 192.168.50.11" },
  { "name": "domain-name",         "data": "groupe50.lab" },
  { "name": "domain-search",       "data": "groupe50.lab" }
],
"reservations": [
  { "hw-address": "00:0c:29:41:f6:a4", "ip-address": "192.168.50.50", "hostname": "client1" }
]
```

<p align="center"><img src="captures/13_dhcp_kea_conf.png" alt="13_dhcp_kea_conf" width="850"></p>
<p align="center"><i>Figure 11 – Console du serveur dhcp : fichier <code>/etc/kea/kea-dhcp4.conf</code></i></p>

- **`renew-timer`** (T1 = 50 % du bail) et **`rebind-timer`** (T2 = 87,5 %) règlent le renouvellement du bail.
- **`domain-search`** (option 119) donne au client la liste des domaines à essayer pour compléter un nom court.
- La réservation `.50` est **hors de la plage** `.100 – .200` : elle ne peut pas entrer en conflit avec une adresse dynamique.

### 6.2 Échange DHCP et vérification sur client1

La carte LAN de client1 a été déconnectée puis reconnectée pendant que `tcpdump` écoutait sur le serveur DHCP :

<p align="center"><img src="captures/14_dhcp_echange_dora.png" alt="14_dhcp_echange_dora" width="850"></p>
<p align="center"><i>Figure 12 – Configuration validée, Kea redémarré, puis échange DHCP capturé en direct : Request → NACK, puis Discover, Offer, Request, ACK</i></p>

Le client redemande d'abord son ancienne adresse (**Request**). Nous avions vidé la base des baux juste avant, et Kea, déclaré `authoritative`, répond donc **NACK**. Le client repart alors du début avec le cycle complet **Discover → Offer → Request → ACK**. L'Offer et l'ACK contiennent `Your-IP 192.168.50.50`, les options **Domain-Name-Server** (`192.168.50.10, 192.168.50.11`) et **Domain-Name** (`groupe50.lab`).

<p align="center"><img src="captures/15_dhcp_bail.png" alt="15_dhcp_bail" width="850"></p>
<p align="center"><i>Figure 13 – Bail de client1 enregistré par Kea (192.168.50.50, nom client1)</i></p>

Sur client1 (figure 9), `resolvectl` montre les serveurs `192.168.50.10 192.168.50.11` et le domaine `groupe50.lab` reçus de Kea, et `ping srv-web` fonctionne avec le **nom court** : le domaine de recherche le complète en `srv-web.groupe50.lab`. Il a fallu pour cela corriger `/etc/resolv.conf` sur mussanf (voir [section 10](#10-difficultés-rencontrées)).

---

## 7. Serveur secondaire ns2

### 7.1 Autoriser et prévenir ns2

Sur ns1, chaque zone autorise désormais le transfert vers ns2 et le prévient (NOTIFY) à chaque modification :

```c
zone "groupe50.lab" {
    type primary;
    file "/etc/bind/zones/db.groupe50.lab";
    allow-transfer { 192.168.50.11; };       // seul ns2 peut copier la zone
    also-notify { 192.168.50.11; };          // ns2 est prévenu de chaque changement
    notify yes;
};
```

### 7.2 Configuration de ns2

ns2 reçoit le même `named.conf.options` que ns1 (seule l'adresse de `listen-on` change), ce qui en fait aussi un résolveur pour le LAN. Ses zones sont de type **secondary** :

```c
zone "groupe50.lab" {
    type secondary;                     // = slave
    primaries { 192.168.50.10; };        // = masters : où chercher la zone
    file "/var/cache/bind/db.groupe50.lab";
    masterfile-format text;             // copie lisible avec cat
};
```

Les copies sont écrites dans `/var/cache/bind`, car AppArmor interdit à `named` d'écrire dans `/etc/bind`.

<p align="center"><img src="captures/09_ns2_secondaire.png" alt="09_ns2_secondaire" width="850"></p>
<p align="center"><i>Figure 14 – Console de ns2 : zones secondaires, clause <code>server</code> signée par la clé, copies des zones dans <code>/var/cache/bind</code></i></p>

### 7.3 Propagation d'une modification

Sur ns1, on ajoute la ligne `test;192.168.50.99;;` à la matrice `machines.csv`, puis on lance `deploy.sh` : il régénère la zone, **incrémente le serial** (2026121604 → 2026121605), la valide et la recharge. Relancé une seconde fois, il ne change plus rien :

<p align="center"><img src="captures/10_ns1_modification_serial.png" alt="10_ns1_modification_serial" width="850"></p>
<p align="center"><i>Figure 15 – Sur ns1 : ligne <code>test</code> ajoutée à la matrice, serial porté à 2026121605 ; le journal montre le transfert signé par la clé vers ns2 ; un second <code>deploy.sh</code> ne change rien</i></p>
<p align="center"><img src="captures/11_ns2_propagation_axfr_tsig.png" alt="11_ns2_propagation_axfr_tsig" width="850"></p>
<p align="center"><i>Figure 16 – Sur ns2 : transfert réussi, serial 2026121605 et <code>test</code> connus ; AXFR sans clé refusé, AXFR avec la clé accepté ; version masquée</i></p>

ns1 envoie un NOTIFY. ns2 compare les numéros de série, voit que le sien est plus ancien et redemande la zone. Sans incrémentation du serial, ns2 ne récupérerait pas la modification.

### 7.4 Tentative d'AXFR depuis le client

Les tentatives d'AXFR depuis client1 échouent sur ns1 et sur ns2 (figure 4), et le refus est journalisé sur ns1 (figure 5). Un transfert de zone livrerait d'un coup la liste complète des machines du réseau : c'est une information précieuse pour un attaquant. ns1 n'accepte que ns2 (puis la clé TSIG, voir section 8), et ns2 n'autorise aucun transfert (`allow-transfer { none; }` hérité des options).

### 7.5 Panne de ns1

<p align="center"><img src="captures/19_client1_panne_ns1.png" alt="19_client1_panne_ns1" width="850"></p>
<p align="center"><i>Figure 17 – ns1 arrêté : client1 bascule sur ns2 (<code>Current DNS Server: 192.168.50.11</code>) et la résolution continue</i></p>

Avec `named` arrêté sur ns1, client1 résout toujours les noms : son résolveur bascule automatiquement sur le deuxième serveur distribué par Kea. La réponse de ns2 porte le flag **`aa`** : le secondaire fait autorité au même titre que le primaire. Grâce au champ **Expire** du SOA (604800 s), ns2 continuerait à répondre pendant 7 jours sans ns1.

La ligne `test` a ensuite été retirée de la matrice et `deploy.sh` relancé (serial 2026121606).

---

## 8. Sécurisation

### 8.1 Clé TSIG pour les transferts de zone

Avec une simple adresse IP dans `allow-transfer`, n'importe quelle machine capable d'usurper l'adresse de ns2 pourrait copier la zone. **TSIG** (*Transaction SIGnature*) signe chaque échange entre ns1 et ns2 avec une clé secrète partagée (HMAC-SHA256). TSIG refuse un message dont l'horodatage s'écarte de plus de 5 minutes : nous avons donc d'abord vérifié la synchronisation des horloges.

```bash
sudo timedatectl set-ntp true
sudo tsig-keygen -a hmac-sha256 ns1-ns2 | sudo tee /etc/bind/ns1-ns2.key
sudo chown root:bind /etc/bind/ns1-ns2.key && sudo chmod 640 /etc/bind/ns1-ns2.key
```

<p align="center"><img src="captures/07_ns1_tsig_logging.png" alt="07_ns1_tsig_logging" width="850"></p>
<p align="center"><i>Figure 18 – Sur ns1 : horloge synchronisée, clé <code>ns1-ns2</code> (secret masqué à l'affichage), bloc <code>logging</code>, redémarrage</i></p>

Sur **ns1**, le droit de transfert est accordé à la clé et non plus à une adresse. Sur **ns2**, la clause `server` signe toutes les requêtes envoyées à ns1 :

```c
// ns1 : named.conf.local
include "/etc/bind/ns1-ns2.key";
zone "groupe50.lab" {
    ...
    allow-transfer { key "ns1-ns2"; };      // seule la clé donne le droit de transférer
};

// ns2 : named.conf.local
include "/etc/bind/ns1-ns2.key";
server 192.168.50.10 {
    keys { "ns1-ns2"; };                    // toute requête de ns2 vers ns1 est signée
};
```

### 8.2 Version masquée et journaux dédiés

Dans le bloc `options` de ns1 et ns2 :

```c
version "non communiquee";              // masque la version de BIND
hostname none;
server-id none;
```

Sur ns1, un bloc `logging` envoie les événements de sécurité et de transfert dans `/var/log/named/securite.log`, et les requêtes dans `/var/log/named/requetes.log` (voir [`configs/ns1/named.conf.local`](configs/ns1/named.conf.local)).

### 8.3 Tests

- Lors de la propagation (figure 15), le journal de ns1 montre le transfert demandé par `192.168.50.11/key ns1-ns2` : `AXFR-style IXFR started: TSIG ns1-ns2`.
- Depuis ns2 (figure 16), un `dig AXFR` **sans** clé échoue (`Transfer failed`), alors que le même transfert **avec** `-k /etc/bind/ns1-ns2.key` renvoie toute la zone.

<p align="center"><img src="captures/22_client1_version_masquee.png" alt="22_client1_version_masquee" width="850"></p>
<p align="center"><i>Figure 19 – Depuis client1 : résolution rétablie et <code>version.bind</code> « non communiquee » sur ns1 et ns2</i></p>

Un attaquant ne peut plus identifier la version exacte de BIND pour chercher les vulnérabilités connues de cette version.

### 8.4 Pare-feu : filtrage du port 53

Sur ns1 et ns2, `ufw` n'autorise que le LAN sur le port 53, en **UDP** (requêtes) et en **TCP** (transferts de zone et grandes réponses). La règle SSH est ajoutée **avant** l'activation pour ne pas se couper l'accès. Nous avons aussi autorisé SSH depuis le réseau NAT 192.168.244.0/24, par lequel nous administrons les VM.

```bash
sudo ufw allow from 192.168.50.0/24 to any port 22 proto tcp
sudo ufw allow from 192.168.244.0/24 to any port 22 proto tcp
sudo ufw allow from 192.168.50.0/24 to any port 53 proto udp
sudo ufw allow from 192.168.50.0/24 to any port 53 proto tcp
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw logging on
sudo ufw enable
```

<p align="center"><img src="captures/08_ns1_ufw.png" alt="08_ns1_ufw" width="850"></p>
<p align="center"><i>Figure 20 – Règles du pare-feu de ns1 : tout est refusé en entrée sauf SSH et DNS (UDP/TCP 53) depuis le LAN</i></p>

Pour prouver le blocage, client1 est temporairement interdit sur le port 53 :

<p align="center"><img src="captures/20_client1_bloque_ufw.png" alt="20_client1_bloque_ufw" width="850"></p>
<p align="center"><i>Figure 21 – client1 interdit par le pare-feu : pas de réponse (<code>timed out</code>)</i></p>
<p align="center"><img src="captures/21_ns1_ufw_journaux.png" alt="21_ns1_ufw_journaux" width="850"></p>
<p align="center"><i>Figure 22 – Sur ns1 : règle de test, paquet journalisé <code>[UFW BLOCK]</code>, suppression de la règle, journal des requêtes</i></p>

> **ACL ou pare-feu ?**
> Avec l'ACL de BIND (section 3.4), le serveur **répond** `REFUSED` : la requête atteint `named`, qui la rejette. Avec le pare-feu, le client n'obtient **aucune réponse** (*timeout*) : le paquet est détruit par le noyau avant même d'atteindre `named`. Les deux protections sont complémentaires.

### 8.5 Analyse des journaux

```bash
sudo rndc querylog on
sudo tail /var/log/named/requetes.log
sudo grep denied /var/log/named/securite.log
sudo grep 'UFW BLOCK' /var/log/ufw.log
```

Les journaux permettent de retracer toute l'activité du TP :

- **`requetes.log`** : chaque requête avec l'adresse du client, le nom demandé et le type (A, PTR…) ;
- **`securite.log`** : 19 refus au total, dont les requêtes de client1 refusées par l'ACL, les AXFR refusés depuis client1 et depuis ns2 sans clé, et les transferts autorisés `TSIG ns1-ns2` ;
- **`ufw.log`** : le paquet `SRC=192.168.50.50 DST=192.168.50.10 PROTO=UDP DPT=53` bloqué par le pare-feu.

---

## 9. Automatisation : matrice des machines et tests

Pour la démonstration, la configuration DNS et DHCP n'est plus écrite à la main : elle est produite à partir d'une **matrice des machines**. Les fichiers sont dans le dossier [`projet/`](projet/README.md).

| Fichier | Rôle |
|---|---|
| [`machines.csv`](projet/machines.csv) | Une ligne par machine : `nom;IP;MAC;alias`. La MAC (facultative) crée une réservation Kea, les alias créent des CNAME. |
| [`groupe.conf`](projet/groupe.conf) | Paramètres du groupe : domaine, réseau, adresses de ns1, ns2 et dhcp, plage DHCP, nom de la clé TSIG. |
| [`deploy.sh`](projet/deploy.sh) | Génère les deux zones, `named.conf.local` de ns1 et ns2 et `kea-dhcp4.conf`, les vérifie (`named-checkzone`, `named-checkconf`, `kea-dhcp4 -t`) puis les installe et recharge les services. |
| [`tests.sh`](projet/tests.sh) | Vérifie tout le TP (40 tests) en lisant la matrice : une machine ajoutée est testée automatiquement. |

Le script est **relançable** : il compare chaque fichier généré au fichier installé et n'installe ni ne recharge rien si rien n'a changé. Le serial n'augmente que si le contenu de la zone change. Une ligne fausse (adresse hors du réseau, nom ou adresse en double, MAC mal écrite) est refusée **avant** toute installation.

```bash
cd ~/projet
echo "imprimante;192.168.50.30;;print" >> machines.csv
./deploy.sh        # serial +1, ns1 rechargé, NOTIFY et transfert signé vers ns2
./tests.sh         # Bilan : 44 OK, 0 ÉCHEC
./deploy.sh        # « déjà à jour » : rien ne change
```

Aucun secret n'est versionné : ns1 se connecte à ns2 et à dhcp par clé SSH, la clé TSIG reste dans `/etc/bind/ns1-ns2.key` et le fichier `.gitignore` du dossier refuse les fichiers `*.key`.

---

## 10. Difficultés rencontrées

| Problème | Cause | Solution |
|---|---|---|
| Journal de `named` rempli de `network unreachable` vers des adresses IPv6 | Les VM n'ont pas de route IPv6, mais BIND essayait d'interroger les serveurs racine en IPv6 | `OPTIONS="-u bind -4"` dans `/etc/default/named` |
| La carte LAN de srv-web apparaissait `NO-CARRIER` après le clonage | Carte virtuelle non connectée au démarrage de la VM | Déconnexion puis reconnexion de la carte dans VMware |
| `ping srv-web` (nom court) échouait sur client1, alors que `srv-web.groupe50.lab` fonctionnait | Sur `mussanf`, `/etc/resolv.conf` était un **fichier figé** (`search localdomain`) au lieu du lien vers le résolveur de systemd : le domaine `groupe50.lab` reçu de Kea n'y était jamais recopié | `sudo ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf` ; le nom court fonctionne ensuite (figure 9) |
| Le refus de l'ACL n'apparaissait pas dans `journalctl` | Depuis l'ajout du bloc `logging`, la catégorie `security` est écrite dans `securite.log` | Lire `/var/log/named/securite.log` |

---

## 11. Conclusion

Ce TP a permis de mettre en place un service DNS complet pour le domaine `groupe50.lab` :

- un **cache récursif** sur ns1, avec redirecteurs et ACL limitée au LAN : la deuxième requête pour un même nom passe de 425 ms à 2 ms ;
- une **zone directe** (SOA, NS, A, CNAME, MX, TXT) et une **zone inverse** (PTR), validées par `named-checkzone`, qui permettent de se connecter par nom en SSH et en noVNC ;
- l'**intégration avec Kea**, qui distribue automatiquement les deux serveurs DNS et le nom de domaine aux clients ;
- un **serveur secondaire** ns2, synchronisé par NOTIFY et transferts de zone, qui assure seul la résolution quand ns1 tombe en panne ;
- la **sécurisation** du service : transferts protégés par TSIG, version masquée, port 53 filtré par le pare-feu et journaux dédiés à l'analyse ;
- l'**automatisation** : une matrice des machines, un script de déploiement relançable et 40 tests, sans aucun mot de passe dans le dépôt.

Nous retenons que la fiabilité du DNS repose sur la redondance (primaire et secondaire) et sur une discipline simple : incrémenter le serial à chaque modification et valider chaque fichier avant de recharger. Sa sécurité repose sur plusieurs couches complémentaires : ACL, TSIG et pare-feu.

---

<div align="center">
<sub>ESP / UCAD — L3 GLSI · Services Réseaux Avancés · 2026 – 2027</sub>
</div>
