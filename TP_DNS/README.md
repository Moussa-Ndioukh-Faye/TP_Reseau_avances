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
4. [Zone directe groupe5.lab](#4-zone-directe-groupe5lab)
5. [Zone inverse](#5-zone-inverse)
6. [Intégration avec Kea](#6-intégration-avec-kea)
7. [Serveur secondaire ns2](#7-serveur-secondaire-ns2)
8. [Sécurisation](#8-sécurisation)
9. [Difficultés rencontrées](#9-difficultés-rencontrées)
10. [Conclusion](#10-conclusion)

---

## 1. Introduction

Le **DNS** (*Domain Name System*) traduit les noms de machines en adresses IP (résolution directe) et les adresses en noms (résolution inverse). Il fonctionne sur le **port 53**, en **UDP** pour les requêtes courantes et en **TCP** pour les réponses volumineuses et les transferts de zone.

Un serveur DNS peut jouer deux rôles :

- **résolveur récursif** (cache) : il cherche la réponse pour le client, ici auprès de redirecteurs, et la garde en cache pendant la durée du TTL ;
- **serveur faisant autorité** : il détient les enregistrements d'une zone. Le **primaire** possède l'original, le **secondaire** en reçoit une copie par **transfert de zone** (AXFR/IXFR).

**BIND9** est le serveur DNS de l'ISC, le plus répandu sous Linux. **Kea**, également développé par l'ISC, est le serveur DHCP utilisé pour distribuer automatiquement aux clients les serveurs DNS et le nom de domaine.

> **Objectif du TP**
> Mettre en place le DNS du domaine `groupe5.lab` : un cache récursif avec ACL, les zones directe et inverse, la distribution des paramètres DNS par Kea, un serveur secondaire synchronisé, puis la sécurisation du service (TSIG, version masquée, pare-feu, journaux).

---

## 2. Environnement de travail

Le TP a été réalisé avec le **groupe 5** : domaine `groupe5.lab`, réseau `192.168.5.0/24`.

Quatre machines virtuelles **Ubuntu Server 24.04.5** ont été installées dans VMware Workstation à partir de l'ISO officielle. Une première VM a été installée, puis clonée trois fois, et chaque clone a reçu son propre nom, son propre `machine-id` et ses propres clés SSH. Le rôle de **client1** est tenu par notre VM Ubuntu Desktop `mussanf`.

| Machine | Rôle | Adresse LAN (`ens34`) | Logiciels |
|---|---|---|---|
| `dhcp` | Serveur DHCP | `192.168.5.5/24` | Kea 2.4.1 |
| `ns1` | DNS primaire + cache | `192.168.5.10/24` | BIND 9.18.39 |
| `ns2` | DNS secondaire | `192.168.5.11/24` | BIND 9.18.39 |
| `srv-web` | SSH + noVNC | `192.168.5.20/24` | OpenSSH, TigerVNC, noVNC |
| `client1` (`mussanf`) | Poste de test | `192.168.5.50` (réservée par Kea) | dig, ssh, wget |

Chaque VM a deux cartes : `ens34` sur un **segment LAN VMware** isolé (équivalent du « réseau interne labX ») et `ens33` en **NAT** pour l'accès Internet (installation des paquets et redirecteurs de ns1).

```
                         Segment LAN 192.168.5.0/24 (ens34)
   ┌──────────┬──────────────┬──────────────┬──────────────┬─────────────────┐
   │          │              │              │              │                 │
 dhcp .5    ns1 .10        ns2 .11      srv-web .20      client1 .50
 Kea      BIND primaire   BIND second.  SSH :22          (mussanf, DHCP)
          + cache         (copie AXFR)  noVNC :6080
            │
            └── ens33 (NAT) ──▶ redirecteurs 8.8.8.8 / 1.1.1.1
```

<p align="center"><img src="captures/00_ip_machines.png" alt="Adresses des machines" width="800"></p>
<p align="center"><i>Figure 1 – Nom et adresses de chaque machine, test de connectivité sur le LAN</i></p>

> **Remarque**
> Le guide utilise les noms de cartes VirtualBox `enp0s3` (LAN) et `enp0s8` (NAT). Sous VMware, les mêmes cartes s'appellent `ens34` et `ens33`. Les fichiers de configuration finaux sont dans le dossier [`configs/`](configs/).

---

## 3. Cache récursif sur ns1

### 3.1 Installation de BIND9

```bash
sudo apt install -y bind9 bind9-utils bind9-dnsutils bind9-doc
systemctl status named --no-pager
sudo ss -tulnp | grep named
```

<p align="center"><img src="captures/01_installation_bind9.png" alt="Installation de BIND9" width="800"></p>
<p align="center"><i>Figure 2 – BIND 9.18 installé, service <code>named</code> actif et en écoute sur le port 53 (UDP et TCP)</i></p>

### 3.2 Configuration : redirecteurs et ACL

Le fichier `/etc/bind/named.conf.options` est remplacé par la configuration suivante (une copie `.old` est conservée) :

```c
// ACL : les seules machines autorisées à interroger ns1
acl "lan" {
    localhost;
    192.168.5.0/24;
};

options {
    directory "/var/cache/bind";            // cache et fichiers de travail

    listen-on { 127.0.0.1; 192.168.5.10; }; // adresses où named écoute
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

<p align="center"><img src="captures/02_named_conf_options.png" alt="named.conf.options" width="800"></p>
<p align="center"><i>Figure 3 – Fichier <code>named.conf.options</code>, vérification par <code>named-checkconf</code> et redémarrage</i></p>

`named-checkconf` ne renvoie rien : la syntaxe est correcte. Le journal se termine par `all zones loaded` et `running`.

### 3.3 Test du cache : comparaison du *Query time*

On interroge deux fois de suite ns1 pour le même nom :

```bash
dig @192.168.5.10 wikipedia.org
dig @192.168.5.10 wikipedia.org
sudo rndc dumpdb -cache
```

<p align="center"><img src="captures/03_cache_query_time.png" alt="Query time" width="800"></p>
<p align="center"><i>Figure 4 – Première requête en 417 ms, deuxième en 1 ms</i></p>

| Requête | Query time | TTL de l'enregistrement |
|---|---|---|
| 1ʳᵉ | **417 ms** | 180 s |
| 2ᵉ (5 s plus tard) | **1 ms** | 174 s |

La première fois, ns1 a dû interroger un redirecteur sur Internet. La deuxième fois, il répond directement depuis son **cache** : le temps tombe à 1 ms et le TTL a diminué de 6 secondes, le temps écoulé entre les deux requêtes. Le contenu du cache, écrit sur disque par `rndc dumpdb -cache`, contient bien l'enregistrement :

<p align="center"><img src="captures/03b_cache_dump.png" alt="Dump du cache" width="800"></p>
<p align="center"><i>Figure 5 – L'enregistrement A de wikipedia.org présent dans le cache de ns1</i></p>

### 3.4 Vérification de l'ACL

Pour prouver que l'ACL filtre bien les clients, client1 en est temporairement exclu. Le `!` doit être placé **avant** le réseau qui contient l'adresse :

```c
acl "lan" {
    !192.168.5.50;          // TEST : client1 exclu
    localhost;
    192.168.5.0/24;
};
```

<p align="center"><img src="captures/03c_acl_refused.png" alt="ACL REFUSED" width="800"></p>
<p align="center"><i>Figure 6 – client1 exclu de l'ACL : <code>status: REFUSED</code> et requête notée <code>denied</code> dans le journal</i></p>

ns1 répond `REFUSED` et journalise la requête refusée. La ligne de test a ensuite été retirée et `named` redémarré.

---

## 4. Zone directe groupe5.lab

### 4.1 Déclaration et fichier de zone

La zone est déclarée dans `/etc/bind/named.conf.local`, et son fichier est placé dans `/etc/bind/zones/` :

```c
zone "groupe5.lab" {
    type primary;                               // = master : ns1 détient l'original
    file "/etc/bind/zones/db.groupe5.lab";
};
```

```dns
; Zone directe groupe5.lab - ns1
$TTL 86400
@   IN  SOA ns1.groupe5.lab. admin.groupe5.lab. (
        2026121501  ; Serial (AAAAMMJJnn) : +1 a chaque modification
        3600        ; Refresh : ns2 verifie toutes les heures
        900         ; Retry
        604800      ; Expire : ns2 repond encore 7 jours sans ns1
        86400 )     ; TTL negatif

; Serveurs de noms
@           IN  NS      ns1.groupe5.lab.
@           IN  NS      ns2.groupe5.lab.

; Messagerie et texte
@           IN  MX  10  mail.groupe5.lab.
@           IN  TXT     "TP DNS groupe 5 - L3 GLSI ESP"
@           IN  TXT     "v=spf1 mx -all"

; Machines
dhcp        IN  A       192.168.5.5
ns1         IN  A       192.168.5.10
ns2         IN  A       192.168.5.11
srv-web     IN  A       192.168.5.20
mail        IN  A       192.168.5.20
client1     IN  A       192.168.5.50

; Alias
ssh         IN  CNAME   srv-web
novnc       IN  CNAME   srv-web
```

| Enregistrement | Rôle |
|---|---|
| **SOA** | Début de l'autorité : serveur primaire, contact (`admin.groupe5.lab.` = admin@groupe5.lab), numéro de série et minuteries de synchronisation du secondaire |
| **NS** | Serveurs faisant autorité pour la zone : ns1 et ns2 |
| **A** | Nom → adresse IPv4, une ligne par machine |
| **CNAME** | Alias : `ssh` et `novnc` renvoient vers `srv-web` |
| **MX** | Serveur de messagerie du domaine, priorité 10. Il pointe vers `mail`, qui a un enregistrement A (un MX ne doit pas viser un CNAME) |
| **TXT** | Texte libre : une description et une politique SPF |

`@` désigne la zone elle-même. Les noms sans point final (`srv-web`) sont complétés par `.groupe5.lab.`.

<p align="center"><img src="captures/04_zone_directe_fichiers.png" alt="Fichiers de la zone directe" width="800"></p>
<p align="center"><i>Figure 7 – Déclaration de la zone et fichier <code>db.groupe5.lab</code></i></p>

### 4.2 Validation

```bash
sudo named-checkconf
sudo named-checkzone groupe5.lab /etc/bind/zones/db.groupe5.lab
sudo systemctl restart named
```

<p align="center"><img src="captures/05_zone_directe_validation.png" alt="named-checkzone" width="800"></p>
<p align="center"><i>Figure 8 – <code>named-checkzone</code> : <code>loaded serial 2026121501</code> puis <code>OK</code></i></p>

### 4.3 Tests avec dig

<p align="center"><img src="captures/06_zone_directe_dig.png" alt="Tests dig" width="800"></p>
<p align="center"><i>Figure 9 – Interrogation des enregistrements SOA, NS, A, CNAME, MX et TXT</i></p>

Tous les enregistrements répondent. La ligne `flags: qr aa rd ra` contient **`aa`** (*authoritative answer*) : ns1 répond pour sa propre zone, sans passer par un cache. Pour `ssh.groupe5.lab`, la réponse contient le CNAME **puis** l'enregistrement A de `srv-web`.

### 4.4 Connexion par nom en SSH et noVNC

Sur srv-web, le serveur SSH est actif. On y démarre aussi un serveur VNC limité à l'interface locale, ainsi que **websockify**, qui publie le client web noVNC sur le port 6080 :

```bash
tigervncserver :1 -localhost yes -geometry 1280x800 -xstartup /usr/bin/xterm
websockify --web=/usr/share/novnc/ 6080 localhost:5901
```

<p align="center"><img src="captures/09_srvweb_vnc_novnc.png" alt="VNC et noVNC" width="800"></p>
<p align="center"><i>Figure 10 – VNC n'écoute que sur 127.0.0.1:5901 ; websockify publie noVNC sur le port 6080</i></p>

> **Point de sécurité**
> Avec `-localhost yes`, le port VNC 5901 n'est pas exposé au réseau : seul websockify, qui tourne sur la même machine, y accède. Les clients passent par la page noVNC (port 6080).

Depuis client1, on se connecte ensuite **par nom**, grâce aux alias CNAME :

```bash
ssh moussa@ssh.groupe5.lab hostname
wget -S --spider http://novnc.groupe5.lab:6080/vnc.html
```

<p align="center"><img src="captures/09b_ssh_novnc_par_nom.png" alt="SSH et noVNC par nom" width="800"></p>
<p align="center"><i>Figure 11 – <code>ssh.groupe5.lab</code> mène bien sur srv-web, et <code>novnc.groupe5.lab</code> est résolu en 192.168.5.20 et répond <code>HTTP/1.1 200 OK</code></i></p>

---

## 5. Zone inverse

La zone inverse porte le nom de la partie réseau écrite à l'envers, suivie de `in-addr.arpa` : `192.168.5` devient `5.168.192.in-addr.arpa`.

```c
zone "5.168.192.in-addr.arpa" {
    type primary;
    file "/etc/bind/zones/db.192.168.5";
};
```

```dns
@       IN  NS      ns1.groupe5.lab.
@       IN  NS      ns2.groupe5.lab.

5       IN  PTR     dhcp.groupe5.lab.
10      IN  PTR     ns1.groupe5.lab.
11      IN  PTR     ns2.groupe5.lab.
20      IN  PTR     srv-web.groupe5.lab.
50      IN  PTR     client1.groupe5.lab.
```

Il n'y a pas de PTR pour `mail`, `ssh` ni `novnc` : l'adresse `.20` a déjà son nom principal, `srv-web`. Une adresse correspond à un seul PTR.

<p align="center"><img src="captures/07_zone_inverse.png" alt="Zone inverse" width="800"></p>
<p align="center"><i>Figure 12 – Fichier de la zone inverse et validation par <code>named-checkzone</code></i></p>

<p align="center"><img src="captures/08_dig_x.png" alt="dig -x" width="800"></p>
<p align="center"><i>Figure 13 – Résolution inverse des cinq machines avec <code>dig -x</code></i></p>

La section QUESTION montre le mécanisme : `dig -x 192.168.5.20` retourne l'adresse et ajoute `in-addr.arpa`, ce qui donne une question de type **PTR** sur `20.5.168.192.in-addr.arpa.`

---

## 6. Intégration avec Kea

### 6.1 Configuration de Kea

Le serveur `dhcp` distribue les adresses du réseau 192.168.5.0/24, les **deux serveurs DNS** (ns1 puis ns2) et le **nom de domaine**. client1 reçoit toujours `192.168.5.50` grâce à une réservation sur son adresse MAC.

```json
"option-data": [
  { "name": "domain-name-servers", "data": "192.168.5.10, 192.168.5.11" },
  { "name": "domain-name",         "data": "groupe5.lab" },
  { "name": "domain-search",       "data": "groupe5.lab" }
],
"reservations": [
  { "hw-address": "00:0c:29:41:f6:a4", "ip-address": "192.168.5.50", "hostname": "client1" }
]
```

<p align="center"><img src="captures/10_kea_conf.png" alt="kea-dhcp4.conf" width="800"></p>
<p align="center"><i>Figure 14 – Adresse MAC de client1 et fichier <code>/etc/kea/kea-dhcp4.conf</code> complet</i></p>

- **`renew-timer`** (T1 = 50 % du bail) et **`rebind-timer`** (T2 = 87,5 %) règlent le renouvellement du bail.
- **`domain-search`** (option 119) donne au client la liste des domaines à essayer pour compléter un nom court.
- La réservation `.50` est **hors de la plage** `.100 – .200` : elle ne peut pas entrer en conflit avec une adresse dynamique.

<p align="center"><img src="captures/11_kea_demarrage.png" alt="Démarrage de Kea" width="800"></p>
<p align="center"><i>Figure 15 – Configuration vérifiée par <code>kea-dhcp4 -t</code> (0 erreur), service actif et en écoute sur le port UDP 67</i></p>

### 6.2 Échange DHCP et vérification sur client1

La carte LAN de client1 a été déconnectée puis reconnectée pendant que `tcpdump` écoutait sur le serveur DHCP :

<p align="center"><img src="captures/12_echange_dhcp_tcpdump.png" alt="Échange DHCP" width="800"></p>
<p align="center"><i>Figure 16 – Échange DHCP capturé : Request → NACK, puis Discover, Offer, Request, ACK</i></p>

Le client redemande d'abord son ancienne adresse (**Request**). Nous avions vidé la base des baux juste avant, et Kea, déclaré `authoritative`, répond donc **NACK**. Le client repart alors du début avec le cycle complet **Discover → Offer → Request → ACK**. L'Offer et l'ACK contiennent `Your-IP 192.168.5.50`, les options **Domain-Name-Server** (`192.168.5.10, 192.168.5.11`) et **Domain-Name** (`groupe5.lab`).

<p align="center"><img src="captures/13_client1_dhcp_ping.png" alt="Vérification sur client1" width="800"></p>
<p align="center"><i>Figure 17 – client1 a reçu 192.168.5.50, les deux DNS et le domaine ; bail enregistré par Kea</i></p>

`resolvectl` montre bien les serveurs `192.168.5.10 192.168.5.11` et le domaine `groupe5.lab`. Le premier `ping srv-web` a toutefois échoué ; l'explication est donnée à la [section 9](#9-difficultés-rencontrées).

---

## 7. Serveur secondaire ns2

### 7.1 Autoriser et prévenir ns2

Sur ns1, chaque zone autorise désormais le transfert vers ns2 et le prévient (NOTIFY) à chaque modification :

```c
zone "groupe5.lab" {
    type primary;
    file "/etc/bind/zones/db.groupe5.lab";
    allow-transfer { 192.168.5.11; };       // seul ns2 peut copier la zone
    also-notify { 192.168.5.11; };          // ns2 est prévenu de chaque changement
    notify yes;
};
```

<p align="center"><img src="captures/14_ns1_allow_transfer.png" alt="allow-transfer sur ns1" width="800"></p>
<p align="center"><i>Figure 18 – <code>allow-transfer</code> et <code>also-notify</code> sur les deux zones de ns1</i></p>

### 7.2 Configuration de ns2

ns2 reçoit le même `named.conf.options` que ns1 (seule l'adresse de `listen-on` change), ce qui en fait aussi un résolveur pour le LAN. Ses zones sont de type **secondary** :

```c
zone "groupe5.lab" {
    type secondary;                     // = slave
    primaries { 192.168.5.10; };        // = masters : où chercher la zone
    file "/var/cache/bind/db.groupe5.lab";
    masterfile-format text;             // copie lisible avec cat
};
```

Les copies sont écrites dans `/var/cache/bind`, car AppArmor interdit à `named` d'écrire dans `/etc/bind`.

<p align="center"><img src="captures/15_ns2_secondaire.png" alt="ns2 secondaire" width="800"></p>
<p align="center"><i>Figure 19 – Premier transfert des deux zones : <code>Transfer status: success</code></i></p>

### 7.3 Propagation d'une modification

Sur ns1, on ajoute l'enregistrement `test IN A 192.168.5.99` et on **incrémente le serial** (2026121501 → 2026121502), puis on recharge la zone :

<p align="center"><img src="captures/16_propagation_serial.png" alt="Propagation" width="800"></p>
<p align="center"><i>Figure 20 – NOTIFY envoyé, transfert vers ns2 ; les deux serveurs ont le serial 2026121502 et ns2 connaît <code>test</code></i></p>

ns1 envoie un NOTIFY. ns2 compare les numéros de série, voit que le sien est plus ancien et redemande la zone. Sans incrémentation du serial, ns2 ne récupérerait pas la modification.

### 7.4 Tentative d'AXFR depuis le client

<p align="center"><img src="captures/17_axfr_client.png" alt="AXFR refusé" width="800"></p>
<p align="center"><i>Figure 21 – AXFR depuis client1 refusé par ns1 et par ns2 (<code>Transfer failed</code> / <code>denied</code>)</i></p>

Un transfert de zone livrerait d'un coup la liste complète des machines du réseau : c'est une information précieuse pour un attaquant. ns1 n'accepte que ns2 (puis la clé TSIG, voir section 8), et ns2 n'autorise aucun transfert (`allow-transfer { none; }` hérité des options).

### 7.5 Panne de ns1

<p align="center"><img src="captures/18_panne_ns1.png" alt="Panne de ns1" width="800"></p>
<p align="center"><i>Figure 22 – ns1 arrêté : client1 bascule sur ns2 (<code>Current DNS Server: 192.168.5.11</code>) et la résolution continue</i></p>

Avec `named` arrêté sur ns1, client1 résout toujours les noms : son résolveur bascule automatiquement sur le deuxième serveur distribué par Kea. La réponse de ns2 porte le flag **`aa`** : le secondaire fait autorité au même titre que le primaire. Grâce au champ **Expire** du SOA (604800 s), ns2 continuerait à répondre pendant 7 jours sans ns1.

L'enregistrement `test` a ensuite été retiré (serial 2026121503).

---

## 8. Sécurisation

### 8.1 Clé TSIG pour les transferts de zone

Avec une simple adresse IP dans `allow-transfer`, n'importe quelle machine capable d'usurper l'adresse de ns2 pourrait copier la zone. **TSIG** (*Transaction SIGnature*) signe chaque échange entre ns1 et ns2 avec une clé secrète partagée (HMAC-SHA256). TSIG refuse un message dont l'horodatage s'écarte de plus de 5 minutes : nous avons donc d'abord vérifié la synchronisation des horloges.

```bash
sudo timedatectl set-ntp true
sudo tsig-keygen -a hmac-sha256 ns1-ns2 | sudo tee /etc/bind/ns1-ns2.key
sudo chown root:bind /etc/bind/ns1-ns2.key && sudo chmod 640 /etc/bind/ns1-ns2.key
```

<p align="center"><img src="captures/20_horloges_tsig.png" alt="Génération de la clé TSIG" width="800"></p>
<p align="center"><i>Figure 23 – Horloges synchronisées et génération de la clé <code>ns1-ns2</code> (secret masqué)</i></p>

<p align="center"><img src="captures/21_cle_tsig_ns2.png" alt="Clé sur ns2" width="800"></p>
<p align="center"><i>Figure 24 – La même clé installée sur ns2, lisible seulement par root et le groupe bind</i></p>

Sur **ns1**, le droit de transfert est accordé à la clé et non plus à une adresse. Sur **ns2**, la clause `server` signe toutes les requêtes envoyées à ns1 :

```c
// ns1 : named.conf.local
include "/etc/bind/ns1-ns2.key";
zone "groupe5.lab" {
    ...
    allow-transfer { key "ns1-ns2"; };      // seule la clé donne le droit de transférer
};

// ns2 : named.conf.local
include "/etc/bind/ns1-ns2.key";
server 192.168.5.10 {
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

<p align="center"><img src="captures/22_config_tsig_version.png" alt="Configuration TSIG et version" width="800"></p>
<p align="center"><i>Figure 25 – Configuration TSIG sur ns1 et ns2, version masquée, redémarrage sans erreur</i></p>

### 8.3 Tests

<p align="center"><img src="captures/23_transfert_tsig.png" alt="Transfert signé" width="800"></p>
<p align="center"><i>Figure 26 – Transfert signé <code>TSIG 'ns1-ns2'</code> réussi ; AXFR sans clé refusé, AXFR avec la clé accepté</i></p>

- Après incrémentation du serial (2026121503), ns2 récupère la zone avec un transfert signé : `transferred serial 2026121503: TSIG 'ns1-ns2'`.
- Depuis ns2, un `dig AXFR` **sans** clé échoue (`Transfer failed`), alors que le même transfert **avec** `-k /etc/bind/ns1-ns2.key` renvoie toute la zone.

<p align="center"><img src="captures/24_version_masquee.png" alt="Version masquée" width="800"></p>
<p align="center"><i>Figure 27 – <code>version.bind</code> répond « non communiquee » sur ns1 et ns2</i></p>

Un attaquant ne peut plus identifier la version exacte de BIND pour chercher les vulnérabilités connues de cette version.

### 8.4 Pare-feu : filtrage du port 53

Sur ns1 et ns2, `ufw` n'autorise que le LAN sur le port 53, en **UDP** (requêtes) et en **TCP** (transferts de zone et grandes réponses). La règle SSH est ajoutée **avant** l'activation pour ne pas se couper l'accès. Nous avons aussi autorisé SSH depuis le réseau NAT 192.168.244.0/24, par lequel nous administrons les VM.

```bash
sudo ufw allow from 192.168.5.0/24 to any port 22 proto tcp
sudo ufw allow from 192.168.244.0/24 to any port 22 proto tcp
sudo ufw allow from 192.168.5.0/24 to any port 53 proto udp
sudo ufw allow from 192.168.5.0/24 to any port 53 proto tcp
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw logging on
sudo ufw enable
```

<p align="center"><img src="captures/25_ufw.png" alt="Règles ufw" width="800"></p>
<p align="center"><i>Figure 28 – Règles du pare-feu de ns1 : tout est refusé en entrée sauf SSH et DNS (UDP/TCP 53) depuis le LAN</i></p>

Pour prouver le blocage, client1 est temporairement interdit sur le port 53 :

<p align="center"><img src="captures/26_ufw_blocage.png" alt="Blocage par le pare-feu" width="800"></p>
<p align="center"><i>Figure 29 – Requête de client1 bloquée (<code>timed out</code>) et journalisée <code>[UFW BLOCK]</code>, puis règle de test supprimée</i></p>

> **ACL ou pare-feu ?**
> Avec l'ACL de BIND (section 3.4), le serveur **répond** `REFUSED` : la requête atteint `named`, qui la rejette. Avec le pare-feu, le client n'obtient **aucune réponse** (*timeout*) : le paquet est détruit par le noyau avant même d'atteindre `named`. Les deux protections sont complémentaires.

### 8.5 Analyse des journaux

```bash
sudo rndc querylog on
sudo tail /var/log/named/requetes.log
sudo grep denied /var/log/named/securite.log
sudo grep 'UFW BLOCK' /var/log/ufw.log
```

<p align="center"><img src="captures/27_journaux.png" alt="Journaux" width="800"></p>
<p align="center"><i>Figure 30 – Requêtes de client1, refus enregistrés par BIND et paquet bloqué par ufw</i></p>

Les journaux permettent de retracer toute l'activité du TP :

- **`requetes.log`** : chaque requête avec l'adresse du client, le nom demandé et le type (A, PTR…) ;
- **`securite.log`** : les 6 refus, dont les requêtes de client1 refusées par l'ACL, les AXFR refusés depuis client1 et depuis ns2 sans clé, et les transferts autorisés `TSIG ns1-ns2` ;
- **`ufw.log`** : le paquet `SRC=192.168.5.50 DST=192.168.5.10 PROTO=UDP DPT=53` bloqué par le pare-feu.

---

## 9. Difficultés rencontrées

| Problème | Cause | Solution |
|---|---|---|
| Journal de `named` rempli de `network unreachable` vers des adresses IPv6 | Les VM n'ont pas de route IPv6, mais BIND essayait d'interroger les serveurs racine en IPv6 | `OPTIONS="-u bind -4"` dans `/etc/default/named` |
| La carte LAN de srv-web apparaissait `NO-CARRIER` après le clonage | Carte virtuelle non connectée au démarrage de la VM | Déconnexion puis reconnexion de la carte dans VMware |
| `ping srv-web` (nom court) échoue sur client1, alors que `srv-web.groupe5.lab` et `resolvectl query srv-web` fonctionnent | Sur `mussanf`, `/etc/resolv.conf` était un **fichier figé** (`search localdomain`) au lieu du lien vers le résolveur de systemd : le domaine `groupe5.lab` reçu de Kea n'y était jamais recopié | Remplacer le fichier par le lien `/run/systemd/resolve/stub-resolv.conf` |
| Le refus de l'ACL n'apparaissait pas dans `journalctl` | Depuis l'ajout du bloc `logging`, la catégorie `security` est écrite dans `securite.log` | Lire `/var/log/named/securite.log` |

---

## 10. Conclusion

Ce TP a permis de mettre en place un service DNS complet pour le domaine `groupe5.lab` :

- un **cache récursif** sur ns1, avec redirecteurs et ACL limitée au LAN : la deuxième requête pour un même nom passe de 417 ms à 1 ms ;
- une **zone directe** (SOA, NS, A, CNAME, MX, TXT) et une **zone inverse** (PTR), validées par `named-checkzone`, qui permettent de se connecter par nom en SSH et en noVNC ;
- l'**intégration avec Kea**, qui distribue automatiquement les deux serveurs DNS et le nom de domaine aux clients ;
- un **serveur secondaire** ns2, synchronisé par NOTIFY et transferts de zone, qui assure seul la résolution quand ns1 tombe en panne ;
- la **sécurisation** du service : transferts protégés par TSIG, version masquée, port 53 filtré par le pare-feu et journaux dédiés à l'analyse.

Nous retenons que la fiabilité du DNS repose sur la redondance (primaire et secondaire) et sur une discipline simple : incrémenter le serial à chaque modification et valider chaque fichier avant de recharger. Sa sécurité repose sur plusieurs couches complémentaires : ACL, TSIG et pare-feu.

---

<div align="center">
<sub>ESP / UCAD — L3 GLSI · Services Réseaux Avancés · 2026 – 2027</sub>
</div>
