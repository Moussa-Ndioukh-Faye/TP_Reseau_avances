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

# TP : Utilisation et sécurisation de SSH

**Authentification par clé, transferts SCP et SFTP, tunnel local et protection du serveur**

![Serveur](https://img.shields.io/badge/Serveur-Ubuntu%2024.04.5%20LTS-E95420?logo=ubuntu&logoColor=white)
![Client](https://img.shields.io/badge/Client-Windows%2011%20PowerShell-0078D6?logo=windows&logoColor=white)
![OpenSSH](https://img.shields.io/badge/OpenSSH-9.6p1-2E8B57)
![Fail2ban](https://img.shields.io/badge/Fail2ban-prison%20sshd-C0392B)

| Réalisé par | Sous la direction de | Année universitaire |
|:---:|:---:|:---:|
| **Moussa Ndioukh FAYE**<br>**Seynabou CISSE** | **Dr. GUEYE** | 2026 – 2027 |

</div>

---

## Sommaire

1. [Introduction](#1-introduction)
2. [Environnement de travail](#2-environnement-de-travail)
3. [Installation et état du serveur](#3-installation-et-état-du-serveur)
4. [Authentification par clé publique](#4-authentification-par-clé-publique)
5. [Transfert de fichiers](#5-transfert-de-fichiers)
6. [Tunnel local](#6-tunnel-local)
7. [Sécurisation du serveur](#7-sécurisation-du-serveur)
8. [Conclusion](#8-conclusion)

---

## 1. Introduction

Le premier rapport, [Mise en place du protocole SSH](../TP_SSH/README.md), présente l'installation de SSH, les clés et les tunnels vers Apache et MariaDB. Ce second rapport reprend SSH sur une autre machine virtuelle et va plus loin sur les **transferts de fichiers** et la **sécurisation du serveur**.

> **Objectif du TP**
> Se connecter à un serveur Linux avec une clé, copier des fichiers avec SCP et SFTP, atteindre un service local par un tunnel, puis limiter les accès au serveur et surveiller les échecs de connexion.

---

## 2. Environnement de travail

| Élément | Serveur SSH | Client SSH |
|---|---|---|
| **Système** | Ubuntu 24.04.5 LTS (VM VMware) | Windows 11 Pro |
| **Nom d'hôte** | `mussanf` | `Moussa` |
| **Utilisateur** | `moussa` | `mouss` |
| **Adresse IP** | `192.168.244.138/24` | `192.168.244.1` (VMnet8) |
| **Logiciels** | OpenSSH Server, Fail2ban, Python 3 | Client OpenSSH, navigateur |

```
 ┌──────────────────────┐        SSH chiffré (port 22)        ┌──────────────────────────┐
 │    Client Windows    │ ──────────────────────────────────▶ │      Serveur Ubuntu      │
 │    192.168.244.1     │                                     │     192.168.244.138      │
 │  ssh, scp, sftp      │ ─ ─ tunnel : 8888 → 8000 (HTTP) ──▶ │  sshd :22 · HTTP :8000   │
 └──────────────────────┘                                     └──────────────────────────┘
```

Les deux machines communiquent par le réseau NAT de VMware (VMnet8, `192.168.244.0/24`).

---

## 3. Installation et état du serveur

```bash
sudo apt install openssh-server
sudo systemctl enable --now ssh
```

<p align="center"><img src="captures/01_service_ssh.png" alt="État du service SSH et port d'écoute" width="700"></p>
<p align="center"><i>Figure 1 – État du service SSH et port d'écoute</i></p>

Le service est **actif** et écoute sur le port **22**, en IPv4 (`0.0.0.0:22`) et en IPv6 (`[::]:22`).

<p align="center"><img src="captures/02_sshd_config.png" alt="Directives actives de sshd_config" width="700"></p>
<p align="center"><i>Figure 2 – Directives actives de <code>sshd_config</code></i></p>

Les directives de `/etc/ssh/sshd_config` montrent que la connexion par clé est autorisée et que celle par mot de passe est désactivée.

---

## 4. Authentification par clé publique

### 4.1 Mise en place de la clé

Le poste Windows possède une paire de clés **ED25519**, déjà installée sur le serveur avant les captures. La procédure est la suivante. Sur le client :

```powershell
ssh-keygen -t ed25519
scp $env:USERPROFILE\.ssh\id_ed25519.pub moussa@192.168.244.138:~/
```

Puis sur le serveur :

```bash
cat ~/id_ed25519.pub >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
```

<p align="center"><img src="captures/03a_cle_client.png" alt="Empreinte de la clé publique sur le client Windows" width="700"></p>
<p align="center"><i>Figure 3 – Empreinte de la clé publique sur le client Windows</i></p>

<p align="center"><img src="captures/03b_authorized_keys.png" alt="Clé autorisée sur le serveur" width="700"></p>
<p align="center"><i>Figure 4 – Clé autorisée sur le serveur</i></p>

L'empreinte `SHA256:t2XbZywS…` est la même des deux côtés : le serveur a bien enregistré la clé du client. Le fichier `authorized_keys` a les droits **600**, donc seul son propriétaire peut le lire et le modifier.

### 4.2 Connexion avec la clé

```powershell
ssh moussa@192.168.244.138
```

<p align="center"><img src="captures/04_connexion_cle.png" alt="Connexion par clé depuis Windows" width="700"></p>
<p align="center"><i>Figure 5 – Connexion par clé depuis Windows</i></p>

La session s'ouvre sans demander de mot de passe.

### 4.3 Connexion sans la clé

On force le client à ne pas utiliser sa clé :

```powershell
ssh -o PubkeyAuthentication=no moussa@192.168.244.138
```

<p align="center"><img src="captures/05_mot_de_passe_refuse.png" alt="Connexion refusée sans clé" width="700"></p>
<p align="center"><i>Figure 6 – Connexion refusée sans clé</i></p>

Le serveur refuse la connexion : seule la méthode `publickey` est acceptée.

---

## 5. Transfert de fichiers

### 5.1 Copie avec SCP

SCP copie un fichier en une seule commande. On relit ensuite le fichier sur le serveur pour confirmer la copie :

```powershell
scp ssh.txt moussa@192.168.244.138:/tmp/
ssh moussa@192.168.244.138 "ls -l /tmp/ssh.txt; cat /tmp/ssh.txt"
```

<p align="center"><img src="captures/06_scp.png" alt="Envoi de ssh.txt et vérification sur le serveur" width="700"></p>
<p align="center"><i>Figure 7 – Envoi de <code>ssh.txt</code> et vérification sur le serveur</i></p>

### 5.2 Session SFTP

SFTP ouvre une session interactive. On télécharge `serveur.txt` avec `get`, puis on envoie `ssh.txt` avec `put` :

<p align="center"><img src="captures/07_sftp.png" alt="Session SFTP avec téléchargement et envoi" width="700"></p>
<p align="center"><i>Figure 8 – Session SFTP avec téléchargement et envoi</i></p>

> **Remarque**
> SCP convient à une copie rapide. SFTP permet en plus de parcourir les dossiers distants. Les deux passent par le port 22, sans service supplémentaire à ouvrir.

---

## 6. Tunnel local

Un mini-serveur web Python est lancé sur le serveur. Il écoute uniquement sur `127.0.0.1:8000`, donc il n'est pas joignable depuis le réseau :

```bash
python3 -m http.server 8000 --bind 127.0.0.1
```

Depuis le client, l'option `-L` relie le port local **8888** au port **8000** du serveur :

```powershell
ssh -L 8888:localhost:8000 moussa@192.168.244.138
```

<p align="center"><img src="captures/08_tunnel_client.png" alt="Échec de l'accès direct, puis ouverture du tunnel" width="700"></p>
<p align="center"><i>Figure 9 – Échec de l'accès direct, puis ouverture du tunnel</i></p>

L'accès direct au port 8000 échoue. Une fois le tunnel ouvert, la page s'affiche à l'adresse `http://localhost:8888` :

<p align="center"><img src="captures/10_tunnel_navigateur.png" alt="Page du serveur affichée à travers le tunnel" width="700"></p>
<p align="center"><i>Figure 10 – Page du serveur affichée à travers le tunnel</i></p>

<p align="center"><img src="captures/09_tunnel_serveur.png" alt="Requête reçue par le mini-serveur HTTP" width="700"></p>
<p align="center"><i>Figure 11 – Requête reçue par le mini-serveur HTTP</i></p>

Côté serveur, la requête arrive depuis `127.0.0.1` : c'est le service SSH qui contacte le serveur web à la place du client.

---

## 7. Sécurisation du serveur

### 7.1 Restriction des accès

Les mesures sont regroupées dans le fichier `/etc/ssh/sshd_config.d/10-tp.conf` :

| Directive | Effet |
|---|---|
| `PermitRootLogin no` | Interdit la connexion directe de `root` |
| `PasswordAuthentication no` | Empêche les attaques par essais de mots de passe |
| `PubkeyAuthentication yes` | Autorise la connexion par clé |
| `AllowUsers moussa` | N'autorise que le compte `moussa` |
| `MaxAuthTries 3` | Limite à 3 les essais par connexion |

<p align="center"><img src="captures/11_durcissement.png" alt="Configuration de sécurité appliquée et vérifiée" width="700"></p>
<p align="center"><i>Figure 12 – Configuration de sécurité appliquée et vérifiée</i></p>

La commande `sshd -t` contrôle la syntaxe avant le redémarrage, pour ne pas perdre l'accès au serveur. `sshd -T` affiche ensuite les valeurs réellement appliquées.

### 7.2 Surveillance avec Fail2ban

Fail2ban lit les journaux et bannit les adresses qui multiplient les échecs de connexion :

```bash
sudo apt install fail2ban
sudo systemctl enable --now fail2ban
sudo fail2ban-client status sshd
```

<p align="center"><img src="captures/12_fail2ban.png" alt="État de la prison sshd" width="700"></p>
<p align="center"><i>Figure 13 – État de la prison <code>sshd</code></i></p>

La prison `sshd` est active ; aucune adresse n'est bannie pour le moment.

> **Remarque**
> Le port 22 a été conservé. Le changer réduit le bruit des scans automatiques, mais ne remplace pas les mesures ci-dessus.

---

## 8. Conclusion

Ce TP a permis de mettre en œuvre :

- la connexion par clé ED25519 et le refus des mots de passe ;
- la copie de fichiers avec SCP et SFTP ;
- un tunnel local vers un service web qui n'est pas exposé sur le réseau ;
- la restriction des accès au serveur et la surveillance des échecs avec Fail2ban.

Tous ces usages passent par le seul port 22, ce qui limite les services à ouvrir sur le réseau.

---

<div align="center">
<sub>ESP / UCAD — L3 GLSI · Services Réseaux Avancés · 2026 – 2027</sub>
</div>
