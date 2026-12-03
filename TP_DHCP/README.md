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

# TP : Mise en place d'un serveur DHCP avec Kea

**Attribution automatique des adresses et stockage des baux dans MariaDB**

![Serveur](https://img.shields.io/badge/Serveur-Ubuntu%2024.04.5%20LTS-E95420?logo=ubuntu&logoColor=white)
![Kea](https://img.shields.io/badge/Kea-2.4.1-2E8B57)
![MariaDB](https://img.shields.io/badge/MariaDB-10.11-003545?logo=mariadb&logoColor=white)

| Réalisé par | Sous la direction de | Année universitaire |
|:---:|:---:|:---:|
| **Moussa Ndioukh FAYE**<br>**Seynabou CISSE** | **Dr. GUEYE** | 2026 – 2027 |

</div>

---

## Sommaire

1. [Introduction](#1-introduction)
2. [Environnement de travail](#2-environnement-de-travail)
3. [Installation et base de données](#3-installation-et-base-de-données)
4. [Réseau de test](#4-réseau-de-test)
5. [Configuration de Kea](#5-configuration-de-kea)
6. [Démarrage et tests](#6-démarrage-et-tests)
7. [Conclusion](#7-conclusion)

---

## 1. Introduction

**DHCP** (*Dynamic Host Configuration Protocol*) attribue automatiquement les paramètres réseau aux machines : adresse IP, masque, passerelle et serveurs DNS. Le serveur utilise le **port UDP 67** et le client le **port UDP 68**. L'échange se fait en quatre messages : **Discover, Offer, Request, Acknowledge**.

**Kea** est le serveur DHCP de l'ISC, successeur d'ISC DHCP. Il peut enregistrer ses baux dans une base de données.

> **Objectif du TP**
> Installer Kea, stocker les baux dans une base MariaDB, configurer un réseau, puis vérifier l'attribution des adresses avec deux clients.

---

## 2. Environnement de travail

| Élément | Serveur DHCP |
|---|---|
| **Système** | Ubuntu 24.04.5 LTS (VM VMware) |
| **Nom d'hôte** | `mussanf` |
| **Interface DHCP** | `veth-srv`, `192.168.10.1/24` |
| **Logiciels** | Kea 2.4.1, MariaDB 10.11 |

| Paramètre distribué | Valeur |
|---|---|
| **Plage** | `192.168.10.100` à `192.168.10.200` |
| **Passerelle** | `192.168.10.1` |
| **DNS** | `1.1.1.1`, `8.8.8.8` |
| **Domaine** | `glsi.local` |
| **Durée du bail** | 3600 s |

```
 ┌─────────────────────────── VM Ubuntu mussanf ───────────────────────────┐
 │  MariaDB :3306 ◀── Kea :67 ── veth-srv (192.168.10.1)                   │
 │                                  │                                      │
 │                               br-tp (pont virtuel)                      │
 │                               ┌──┴───────────┐                          │
 │                         client1 (pc1)   client2 (pc2)                   │
 └─────────────────────────────────────────────────────────────────────────┘
```

> **Adaptations par rapport à l'énoncé**
> - L'interface `enp0s3` n'existe pas dans cette VM. Sa carte `ens33` est sur le réseau NAT de VMware, qui a déjà un serveur DHCP. Kea écoute donc sur une interface virtuelle isolée, `veth-srv`.
> - La bibliothèque `libdhcp_mysql.so` n'est pas fournie avec Kea 2.4.1 : elle est retirée de la configuration ([partie 5](#5-configuration-de-kea)).

---

## 3. Installation et base de données

### 3.1 Installation des paquets

```bash
sudo apt update
sudo apt install -y kea-dhcp4-server kea-admin mariadb-server
sudo systemctl enable --now mariadb
```

<p align="center"><img src="captures/01_installation.png" alt="Paquets installés et service MariaDB actif" width="700"></p>
<p align="center"><i>Figure 1 – Paquets installés et service MariaDB actif</i></p>

### 3.2 Création de la base et de l'utilisateur

```sql
CREATE DATABASE kea;
CREATE USER 'kea'@'localhost' IDENTIFIED BY '*****';
GRANT ALL ON kea.* TO 'kea'@'localhost';
FLUSH PRIVILEGES;
EXIT;
```

<p align="center"><img src="captures/02_base_utilisateur.png" alt="Création de la base et de l'utilisateur kea" width="700"></p>
<p align="center"><i>Figure 2 – Création de la base et de l'utilisateur <code>kea</code></i></p>

L'utilisateur `kea` n'a de droits que sur cette base et ne peut se connecter qu'en local.

### 3.3 Création des tables de Kea

```bash
sudo kea-admin db-init mysql -u kea -p ***** -n kea
sudo kea-admin db-version mysql -u kea -p ***** -n kea
```

<p align="center"><img src="captures/03_tables_kea.png" alt="Initialisation du schéma de Kea" width="700"></p>
<p align="center"><i>Figure 3 – Initialisation du schéma de Kea</i></p>

Le schéma créé est en version **19.0** et contient 58 tables.

### 3.4 Écoute de MariaDB

Dans `/etc/mysql/mariadb.conf.d/50-server.cnf`, on règle `bind-address` sur `0.0.0.0` :

```bash
sudo systemctl restart mariadb
sudo ss -ltn | grep 3306
```

<p align="center"><img src="captures/04_mariadb_ecoute.png" alt="MariaDB en écoute sur le port 3306" width="700"></p>
<p align="center"><i>Figure 4 – MariaDB en écoute sur le port 3306</i></p>

---

## 4. Réseau de test

Le script suivant crée un pont virtuel qui relie le serveur à deux clients. Chaque client est un **espace de noms réseau** Linux : il a sa propre carte et sa propre adresse MAC, comme une machine séparée.

```bash
#!/bin/bash
# Reseau virtuel isole : serveur (veth-srv) <-> clients (espaces de noms)
ip link add br-tp type bridge 2>/dev/null
ip link add veth-srv type veth peer name veth-br
ip link set veth-br master br-tp
ip addr add 192.168.10.1/24 dev veth-srv
for n in 1 2; do
  mac=02:00:00:00:00:1$n; [ $n = 2 ] && mac=02:00:00:00:00:12
  ip netns add client$n
  ip link add veth-c$n type veth peer name eth0 netns client$n
  ip link set veth-c$n master br-tp up
  ip -n client$n link set eth0 address $mac up
  ip -n client$n link set lo up
done
ip link set br-tp up; ip link set veth-br up; ip link set veth-srv up
```

<p align="center"><img src="captures/05_reseau_test.png" alt="Interface du serveur et deux clients sans adresse IPv4" width="700"></p>
<p align="center"><i>Figure 5 – Interface du serveur et deux clients sans adresse IPv4</i></p>

---

## 5. Configuration de Kea

### 5.1 Erreur avec la bibliothèque MySQL

On sauvegarde d'abord le fichier d'origine :

```bash
sudo cp /etc/kea/kea-dhcp4.conf /etc/kea/kea-dhcp4.conf.old
sudo nano /etc/kea/kea-dhcp4.conf
```

Avec la section `hooks-libraries` de l'énoncé, le test de la configuration échoue :

<p align="center"><img src="captures/06_erreur_hook.png" alt="Erreur : libdhcp_mysql.so est introuvable" width="700"></p>
<p align="center"><i>Figure 6 – Erreur : <code>libdhcp_mysql.so</code> est introuvable</i></p>

La bibliothèque n'est pas dans le dossier `hooks`. Dans cette version, la gestion de MySQL est intégrée au serveur : il suffit de supprimer cette section.

### 5.2 Configuration retenue

```json
{
  "Dhcp4": {
    "interfaces-config": {
      "interfaces": [
        "veth-srv"
      ]
    },
    "lease-database": {
      "type": "mysql",
      "name": "kea",
      "user": "kea",
      "password": "*****",
      "host": "127.0.0.1",
      "port": 3306
    },
    "valid-lifetime": 3600,
    "renew-timer": 900,
    "rebind-timer": 1800,
    "authoritative": true,
    "subnet4": [
      {
        "id": 1,
        "subnet": "192.168.10.0/24",
        "pools": [
          {
            "pool": "192.168.10.100 - 192.168.10.200"
          }
        ],
        "option-data": [
          {
            "name": "routers",
            "data": "192.168.10.1"
          },
          {
            "name": "domain-name-servers",
            "data": "1.1.1.1, 8.8.8.8"
          },
          {
            "name": "domain-name",
            "data": "glsi.local"
          }
        ]
      }
    ]
  }
}
```

<p align="center"><img src="captures/07a_kea_conf.png" alt="Fichier kea-dhcp4.conf, première partie" width="700"></p>
<p align="center"><i>Figure 7 – Fichier <code>kea-dhcp4.conf</code>, première partie</i></p>

<p align="center"><img src="captures/07b_kea_conf.png" alt="Fichier kea-dhcp4.conf, fin" width="700"></p>
<p align="center"><i>Figure 8 – Fichier <code>kea-dhcp4.conf</code>, fin</i></p>

### 5.3 Droits et vérification

Le fichier contient le mot de passe de la base : on limite sa lecture à `root` et au groupe `_kea`.

```bash
sudo chown root:_kea /etc/kea/kea-dhcp4.conf
sudo chmod 640 /etc/kea/kea-dhcp4.conf
sudo -u _kea kea-dhcp4 -t /etc/kea/kea-dhcp4.conf
```

<p align="center"><img src="captures/08_droits_test.png" alt="Droits du fichier et test de la configuration" width="700"></p>
<p align="center"><i>Figure 9 – Droits du fichier et test de la configuration</i></p>

Le test se termine avec le code 0 : la configuration est valide.

---

## 6. Démarrage et tests

### 6.1 Démarrage du service

```bash
sudo systemctl enable kea-dhcp4-server
sudo systemctl restart kea-dhcp4-server
systemctl is-active kea-dhcp4-server
sudo journalctl -u kea-dhcp4-server -n 20 --no-pager
```

<p align="center"><img src="captures/09_demarrage.png" alt="Service actif et journal de Kea" width="700"></p>
<p align="center"><i>Figure 10 – Service actif et journal de Kea</i></p>

Le journal contient les deux messages attendus : **`opening MySQL lease database`**, puis **`DHCP4_STARTED`**.

### 6.2 Demande d'adresse par les clients

```bash
sudo ip netns exec client1 busybox udhcpc -i eth0 -n -q -x hostname:pc1 -s /root/tp_dhcp/udhcpc.sh
sudo ip netns exec client2 busybox udhcpc -i eth0 -n -q -x hostname:pc2 -s /root/tp_dhcp/udhcpc.sh
```

Le script `udhcpc.sh` applique sur l'interface du client l'adresse et la passerelle reçues.

<p align="center"><img src="captures/10_clients.png" alt="Attribution des adresses et test de connectivité" width="700"></p>
<p align="center"><i>Figure 11 – Attribution des adresses et test de connectivité</i></p>

Les clients reçoivent **`192.168.10.100`** et **`192.168.10.101`**, les deux premières adresses de la plage, avec la passerelle, les DNS et le domaine configurés. Le client 1 joint ensuite le serveur.

### 6.3 Observation de l'échange DHCP

```bash
sudo tcpdump -lni veth-srv port 67 or port 68
```

<p align="center"><img src="captures/12_echange_tcpdump.png" alt="Échange DHCP entre le client 1 et le serveur" width="700"></p>
<p align="center"><i>Figure 12 – Échange DHCP entre le client 1 et le serveur</i></p>

Les deux requêtes et les deux réponses correspondent aux messages Discover, Offer, Request et Acknowledge.

### 6.4 Vérification des baux dans la base

```bash
sudo mysql kea -e "SELECT INET_NTOA(address) AS ip, HEX(hwaddr) AS mac, hostname, expire FROM lease4;"
```

<p align="center"><img src="captures/11_baux_mysql.png" alt="Baux enregistrés dans MariaDB" width="700"></p>
<p align="center"><i>Figure 13 – Baux enregistrés dans MariaDB</i></p>

Les deux baux sont dans la table `lease4`, avec l'adresse IP, l'adresse MAC, le nom et la date d'expiration.

> **Remarques**
> - Kea se connecte à la base en local. L'écoute de MariaDB sur `0.0.0.0` n'est utile que si un autre serveur doit y accéder.
> - Le réseau de test disparaît au redémarrage : il faut relancer le script, puis redémarrer Kea.

---

## 7. Conclusion

Ce TP a permis de mettre en œuvre :

- l'installation de Kea et la création de sa base dans MariaDB ;
- la configuration d'un réseau avec sa plage, sa passerelle, ses DNS et son domaine ;
- l'attribution d'adresses à deux clients et l'observation de l'échange DHCP ;
- la consultation des baux avec une requête SQL.

L'erreur de bibliothèque montre qu'il faut adapter la configuration à la version installée, et la tester avant de redémarrer le service.

---

<div align="center">
<sub>ESP / UCAD — L3 GLSI · Services Réseaux Avancés · 2026 – 2027</sub>
</div>
