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

# TP : Configuration et utilisation de VNC et noVNC

**Bureau Linux à distance avec TigerVNC, accès par navigateur et tunnel SSH**

![Serveur](https://img.shields.io/badge/Serveur-Ubuntu%2024.04.5%20LTS-E95420?logo=ubuntu&logoColor=white)
![Client](https://img.shields.io/badge/Client-Windows%2011%20PowerShell-0078D6?logo=windows&logoColor=white)
![TigerVNC](https://img.shields.io/badge/TigerVNC-1.13.1-2E8B57)
![noVNC](https://img.shields.io/badge/noVNC-websockify%200.10-F2C200)
![Bureau](https://img.shields.io/badge/Bureau-XFCE%204.18-2284F2?logo=xfce&logoColor=white)

| Réalisé par | Sous la direction de | Année universitaire |
|:---:|:---:|:---:|
| **Moussa Ndioukh FAYE**<br>**Seynabou CISSE** | **Dr. GUEYE** | 2026 – 2027 |

</div>

---

## Sommaire

1. [Introduction](#1-introduction)
2. [Environnement de travail](#2-environnement-de-travail)
3. [Installation du serveur VNC](#3-installation-du-serveur-vnc)
4. [Sécurisation avec un tunnel SSH](#4-sécurisation-avec-un-tunnel-ssh)
5. [Accès par navigateur avec noVNC](#5-accès-par-navigateur-avec-novnc)
6. [Vérification du chiffrement](#6-vérification-du-chiffrement)
7. [Questions de réflexion](#7-questions-de-réflexion)
8. [Conclusion](#8-conclusion)

---

## 1. Introduction

**VNC** (*Virtual Network Computing*) permet de contrôler le bureau graphique d'une machine distante. Il repose sur le protocole **RFB** (*Remote Framebuffer*) : le serveur envoie l'image de l'écran et le client renvoie les actions du clavier et de la souris. Le port par défaut est **5900 + numéro d'affichage**.

**noVNC** est un client VNC écrit en HTML5 et JavaScript. Il fonctionne dans un navigateur, sans logiciel à installer, grâce au proxy **websockify**.

> **Objectif du TP**
> Configurer un serveur VNC sur Ubuntu, y donner accès depuis un navigateur avec noVNC, puis protéger les échanges avec un tunnel SSH, car VNC chiffre peu ou pas son trafic.

---

## 2. Environnement de travail

| Élément | Serveur VNC / noVNC | Client |
|---|---|---|
| **Système** | Ubuntu 24.04.5 LTS (VM VMware) | Windows 11 Pro |
| **Nom d'hôte** | `mussanf` | `Moussa` |
| **Utilisateur** | `moussa` | `mouss` |
| **Adresse IP** | `192.168.244.138/24` | `192.168.244.1` (VMnet8) |
| **Logiciels** | TigerVNC, XFCE, noVNC, websockify | Client OpenSSH, navigateur |

```
 ┌──────────────────────┐        SSH chiffré (port 22)        ┌──────────────────────────┐
 │    Client Windows    │ ──────────────────────────────────▶ │  Serveur Ubuntu mussanf  │
 │  navigateur          │                                     │  websockify :6080        │
 │  localhost:6080      │ ─ ─ tunnel : 6080 → 6080 (noVNC) ─▶ │      │  (local)          │
 │  localhost:5902      │ ─ ─ tunnel : 5902 → 5902 (VNC)  ─▶  │  TigerVNC :2 → port 5902 │
 └──────────────────────┘                                     └──────────────────────────┘
```

---

## 3. Installation du serveur VNC

### 3.1 Installation de TigerVNC et du bureau XFCE

```bash
sudo apt update
sudo apt install tigervnc-standalone-server tigervnc-common xfce4 xfce4-goodies
vncpasswd
```

La commande `vncpasswd` enregistre le mot de passe VNC dans `~/.vnc/passwd`, lisible uniquement par son propriétaire.

### 3.2 Configuration du fichier xstartup

Le fichier `~/.vnc/xstartup` indique le bureau à lancer à l'ouverture de la session :

```bash
#!/bin/bash
unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS
export GDK_BACKEND=x11 XDG_SESSION_TYPE=x11
[ -f "$HOME/.Xresources" ] && xrdb "$HOME/.Xresources"
exec dbus-run-session -- startxfce4
```

```bash
chmod +x ~/.vnc/xstartup
```

<p align="center"><img src="captures/01_paquets_xstartup.png" alt="Paquets installés et fichier xstartup" width="700"></p>
<p align="center"><i>Figure 1 – Paquets installés et fichier <code>xstartup</code></i></p>

> **Problèmes rencontrés**
> Avec la première version du fichier, le bureau ne s'affichait pas. Trois corrections ont été nécessaires :
> - `startxfce4 &` rendait la main aussitôt et fermait la session : `exec` la garde ouverte ;
> - `dbus-launch` était absent : `dbus-run-session` le remplace ;
> - XFCE tentait de s'ouvrir sur le bureau Wayland déjà actif (`cannot open display: wayland-0`) : `GDK_BACKEND=x11` l'oblige à utiliser l'affichage VNC.

### 3.3 Démarrage du serveur

L'affichage `:1` était déjà utilisé par la session Ubuntu locale. On prend donc `:2`, soit le port **5902** :

```bash
vncserver :2 -geometry 1280x800 -depth 24 -localhost yes
vncserver -list
ss -tln | grep 5902
```

<p align="center"><img src="captures/02_vncserver.png" alt="Démarrage du serveur VNC et port d'écoute" width="700"></p>
<p align="center"><i>Figure 2 – Démarrage du serveur VNC et port d'écoute</i></p>

Avec `-localhost yes`, le serveur n'écoute que sur `127.0.0.1` et `::1`. Le bureau XFCE est bien lancé sur l'affichage `:2` :

<p align="center"><img src="captures/09_bureau_serveur.png" alt="Bureau XFCE de l'affichage :2 (capture prise sur le serveur)" width="700"></p>
<p align="center"><i>Figure 3 – Bureau XFCE de l'affichage <code>:2</code> (capture prise sur le serveur)</i></p>

Le terminal confirme le nom de la machine (`mussanf`), l'affichage (`DISPLAY=:2`) et l'adresse `192.168.244.138`.

---

## 4. Sécurisation avec un tunnel SSH

### 4.1 Accès direct impossible

Depuis Windows, on essaie d'abord de joindre directement le port VNC :

```powershell
curl.exe -m 5 telnet://192.168.244.138:5902
```

<p align="center"><img src="captures/03_acces_direct_refuse.png" alt="Échec de la connexion directe au port 5902" width="700"></p>
<p align="center"><i>Figure 4 – Échec de la connexion directe au port 5902</i></p>

La connexion échoue : le serveur VNC n'est pas exposé sur le réseau.

### 4.2 Création du tunnel

Une seule commande redirige le port VNC (5902) et le port noVNC (6080) :

```powershell
ssh -L 5902:localhost:5902 -L 6080:localhost:6080 moussa@192.168.244.138
```

<p align="center"><img src="captures/04_tunnel_ssh.png" alt="Ouverture du tunnel SSH depuis Windows" width="700"></p>
<p align="center"><i>Figure 5 – Ouverture du tunnel SSH depuis Windows</i></p>

La session doit rester ouverte. Un client VNC classique se connecterait alors à `localhost:5902` au lieu de l'adresse du serveur.

---

## 5. Accès par navigateur avec noVNC

### 5.1 Installation de noVNC et de websockify

```bash
sudo apt install git python3-websockify
cd /opt
sudo git clone https://github.com/novnc/noVNC.git
```

### 5.2 Lancement du proxy

```bash
cd /opt/noVNC
./utils/novnc_proxy --vnc localhost:5902 --listen localhost:6080
```

<p align="center"><img src="captures/05_novnc_proxy.png" alt="Lancement du proxy noVNC" width="700"></p>
<p align="center"><i>Figure 6 – Lancement du proxy noVNC</i></p>

Le proxy sert les pages de `/opt/noVNC` sur le port 6080 et transmet le trafic vers `localhost:5902`.

### 5.3 Ouverture dans le navigateur

Sur le client, on ouvre `http://localhost:6080/vnc.html` :

<p align="center"><img src="captures/06_novnc_accueil.png" alt="Page noVNC affichée à travers le tunnel (localhost:6080)" width="700"></p>
<p align="center"><i>Figure 7 – Page noVNC affichée à travers le tunnel (<code>localhost:6080</code>)</i></p>

La page du serveur s'affiche à travers le tunnel. Le bouton **Connecter** demande ensuite le mot de passe VNC, puis ouvre le bureau distant.

Après la saisie du mot de passe VNC, le bureau XFCE de la machine `mussanf` s’affiche dans le navigateur. Le terminal confirme le nom de la machine, l’affichage `:2` et l’adresse 192.168.244.138.

<p align="center"><img src="captures/07_novnc_bureau.png" alt="Bureau distant ouvert dans le navigateur" width="700"></p>
<p align="center"><i>Figure 8 – Bureau distant ouvert dans le navigateur</i></p>

---

## 6. Vérification du chiffrement

Sur le serveur, on enregistre le trafic de la carte réseau `ens33` pendant que le client charge la page noVNC, puis on compte les paquets par port :

```bash
tcpdump -ni ens33 -w /tmp/t.pcap
tcpdump -nr /tmp/t.pcap port 22 | wc -l
journalctl -u ssh | grep 'Accepted publickey'
```

<p align="center"><img src="captures/08_verification_chiffrement.png" alt="Trafic réseau par port et journal SSH" width="700"></p>
<p align="center"><i>Figure 9 – Trafic réseau par port et journal SSH</i></p>

Aucun paquet ne circule sur les ports **5902** et **6080** : tout passe par le port **22**. Le journal SSH montre les connexions de `moussa`, authentifiées par clé publique.

---

## 7. Questions de réflexion

**Quelle est l'utilité de websockify ?**
Un navigateur ne peut pas ouvrir une connexion TCP brute, alors que RFB en a besoin. Websockify reçoit les WebSocket du navigateur et les convertit en TCP vers le serveur VNC, et inversement.

**Quelles différences entre noVNC et un client VNC classique ?**

| Critère | noVNC | Client natif (TigerVNC, RealVNC…) |
|---|---|---|
| **Installation** | Aucune, un navigateur suffit | Logiciel à installer sur chaque poste |
| **Connexion** | WebSocket, par websockify | Directe, en RFB |
| **Performances** | Un peu plus faibles | Meilleures |
| **Sécurité** | HTTPS ou tunnel SSH nécessaire | Dépend du client et du serveur ; tunnel SSH recommandé |

> **Remarque**
> Le serveur VNC et le proxy sont lancés à la main : ils ne redémarrent pas avec la machine. On peut en faire des services `systemd`. Pour arrêter la session : `vncserver -kill :2`.

---

## 8. Conclusion

Ce TP a permis de mettre en œuvre :

- un serveur TigerVNC avec un bureau XFCE, limité à l'écoute locale ;
- un tunnel SSH qui protège à la fois VNC et noVNC ;
- un accès par navigateur grâce à noVNC et websockify ;
- une vérification du trafic, qui montre que seul le port 22 est utilisé.

VNC et noVNC ne protègent pas suffisamment leurs échanges : le tunnel SSH apporte le chiffrement sans ouvrir de port supplémentaire.

---

<div align="center">
<sub>ESP / UCAD — L3 GLSI · Services Réseaux Avancés · 2026 – 2027</sub>
</div>
