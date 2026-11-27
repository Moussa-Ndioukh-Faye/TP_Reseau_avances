# Rapport de travaux pratiques — Configuration et utilisation de VNC et noVNC

**Université Cheikh Anta Diop de Dakar**
**École Supérieure Polytechnique (ESP) — Département Génie Informatique**
Année universitaire 2026-2027 — Licence 3, option GLSI
Cours : Services Réseaux Avancés

- **Professeur :** Dr Keba GUEYE
- **Étudiante :** Seynabou CISSE
- **Classe :** L3-GLSI-C
- **Machine de TP :** Ubuntu Server 24.04 (VirtualBox) – compte `seynabouu`

---

## Objectif et environnement du TP

Configurer un serveur VNC sur une machine Linux pour permettre une prise de contrôle distante sécurisée et efficace, puis donner accès à ce même serveur depuis un simple navigateur web grâce à noVNC, en sécurisant les connexions avec un tunnel SSH.

| Rôle | Machine | Détails |
|---|---|---|
| Serveur VNC et noVNC | VM VirtualBox seynabouuserver (utilisateur seynabouu) | Ubuntu Server 24.04 LTS, XFCE, TigerVNC, noVNC, websockify, IP 192.168.1.18/24 |
| Client | PC portable HP | Windows 11, TigerVNC Viewer, navigateur web, PowerShell (client SSH) |

| Port | Rôle |
|---|---|
| 5901 | Serveur VNC (display :1) |
| 6080 | noVNC / websockify |

---

## I. Partie 1 : Installation et configuration du serveur VNC

### Étape 1.1 — Mise à jour de la machine

**À faire :** Se connecter au serveur et s'assurer qu'il est à jour.

```bash
seynabouu@seynabouuserver:~$ sudo apt update && sudo apt upgrade -y
```

![Figure 1 – Mise à jour du système](captures/figure-01.png)

*Figure 1 – Mise à jour du système*

### Étape 1.2 — Installation du serveur VNC

**À faire :** Installer TigerVNC.

```bash
seynabouu@seynabouuserver:~$ sudo apt install tigervnc-standalone-server -y
```

### Étape 1.3 — Environnement de bureau

**À faire :** Installer un environnement de bureau léger (XFCE) si nécessaire.

La VM n'ayant pas d'interface graphique, XFCE est installé :

```bash
seynabouu@seynabouuserver:~$ sudo apt install xfce4 xfce4-goodies -y
```

![Figure 2 – Installation de XFCE](captures/figure-02.png)

*Figure 2 – Installation de XFCE*

### Étape 1.4 — Initialisation du serveur VNC

**À faire :** Démarrer le serveur VNC pour créer la configuration initiale et définir le mot de passe.

```bash
seynabouu@seynabouuserver:~$ vncserver :1
```

La commande demande de définir le mot de passe VNC (6 caractères minimum), puis propose un mot de passe en lecture seule (réponse : `n`). Le display `:1` correspond au port 5901.

![Figure 3 – Initialisation du serveur VNC et définition du mot de passe](captures/figure-03.png)

*Figure 3 – Initialisation du serveur VNC et définition du mot de passe*

### Étape 1.5 — Arrêt du serveur

**À faire :** Arrêter le serveur VNC pour configurer les fichiers de démarrage.

```bash
seynabouu@seynabouuserver:~$ vncserver -kill :1
```

![Figure 4 – Arrêt du serveur VNC](captures/figure-04.png)

*Figure 4 – Arrêt du serveur VNC*

### Étape 1.6 — Personnalisation du fichier de configuration

**À faire :** Éditer `~/.vnc/xstartup` pour lancer XFCE et le rendre exécutable.

```bash
seynabouu@seynabouuserver:~$ nano ~/.vnc/xstartup
```

Contenu du fichier :

```bash
#!/bin/bash
xrdb $HOME/.Xresources
startxfce4 &
```

![Figure 5 – Fichier xstartup édité avec nano](captures/figure-05.png)

*Figure 5 – Fichier xstartup édité avec nano*

Le script est ensuite rendu exécutable :

```bash
seynabouu@seynabouuserver:~$ chmod +x ~/.vnc/xstartup
```

![Figure 6 – Commande chmod +x sur xstartup](captures/figure-06.png)

*Figure 6 – Commande chmod +x sur xstartup*

### Étape 1.7 — Relance du serveur VNC

**À faire :** Redémarrer le serveur VNC pour appliquer la configuration.

```bash
seynabouu@seynabouuserver:~$ vncserver :1
```

Le serveur démarre sur le port 5901 pour le display :1.

![Figure 7 – Relance du serveur VNC](captures/figure-07.png)

*Figure 7 – Relance du serveur VNC*

---

## II. Partie 2 : Connexion depuis une machine cliente

### Étape 2.1 — Client VNC

**À faire :** Installer un client VNC sur la machine cliente.

Le client utilisé est TigerVNC Viewer (version 1.16.2) sur le PC Windows. Il s'exécute directement, sans installation.

### Étape 2.2 — Connexion au serveur VNC

**À faire :** Entrer l'adresse IP du serveur suivie du port, puis le mot de passe VNC.

L'adresse IP du serveur est relevée sur la VM :

```bash
seynabouu@seynabouuserver:~$ ip a
```

![Figure 8 – Adresse IP du serveur (ip a)](captures/figure-08.png)

*Figure 8 – Adresse IP du serveur (ip a)*

```bash
seynabouu@seynabouuserver:~$ hostname -I
```

![Figure 9 – Adresse IP du serveur (hostname -I)](captures/figure-09.png)

*Figure 9 – Adresse IP du serveur (hostname -I)*

L'adresse du serveur est `192.168.1.18`. Dans le champ VNC server du client, on saisit l'adresse suivie du display (`1`) ou du port (`::5901`) :

```text
192.168.1.18:1
```

![Figure 10 – TigerVNC Viewer : adresse avec le display](captures/figure-10.png)

*Figure 10 – TigerVNC Viewer : adresse avec le display*

```text
192.168.1.18::5901
```

![Figure 11 – TigerVNC Viewer : adresse avec le port](captures/figure-11.png)

*Figure 11 – TigerVNC Viewer : adresse avec le port*

Le mot de passe défini lors de la configuration initiale est ensuite demandé. L'avertissement « This connection is not secure » est normal : VNC n'est pas chiffré par défaut, ce que corrige le tunnel SSH de la partie 3.

![Figure 12 – Authentification VNC](captures/figure-12.png)

*Figure 12 – Authentification VNC*

### Étape 2.3 — Test de la connexion

**À faire :** Vérifier que le bureau du serveur apparaît et tester les interactions.

Le bureau XFCE du serveur s'affiche dans la fenêtre du client. Les interactions (fichiers, applications, menus) fonctionnent comme sur la machine locale.

![Figure 13 – Bureau XFCE distant dans TigerVNC Viewer](captures/figure-13.png)

*Figure 13 – Bureau XFCE distant dans TigerVNC Viewer*

---

## III. Partie 3 : Sécurisation de la connexion VNC avec un tunnel SSH

### Étape 3.1 — Configuration du tunnel SSH

**À faire :** Créer un tunnel SSH pour chiffrer le trafic VNC.

Sur la machine cliente (PowerShell) :

```powershell
PS C:\Users\HP> ssh -L 5901:localhost:5901 seynabouu@192.168.1.18
```

Cette commande crée un tunnel entre le port 5901 du client et le port 5901 du serveur : le trafic VNC passe dans une connexion SSH chiffrée. La fenêtre doit rester ouverte pendant toute la session.

![Figure 14 – Tunnel SSH ouvert vers le serveur](captures/figure-14.png)

*Figure 14 – Tunnel SSH ouvert vers le serveur*

### Étape 3.2 — Connexion au serveur VNC via le tunnel

**À faire :** Se connecter à `localhost:5901` au lieu de l'adresse IP du serveur.

Dans le client VNC, on se connecte à `localhost:5901`. Le client envoie alors son trafic dans le tunnel SSH.

### Étape 3.3 — Vérification du chiffrement

**À faire :** Vérifier que la connexion passe par SSH.

Les journaux du service SSH sur le serveur montrent la connexion de l'utilisateur `seynabouu` (Accepted password, session opened).

![Figure 15 – Journaux SSH sur le serveur](captures/figure-15.png)

*Figure 15 – Journaux SSH sur le serveur*

---

## IV. Partie 4 : Accès noVNC via un navigateur web

Le navigateur se connecte en WebSocket sur le port 6080 ; websockify convertit ce flux en TCP et le transmet au serveur VNC sur le port 5901.

### Étape 4.1 — Installation de noVNC

**À faire :** Cloner le dépôt noVNC dans `/opt`.

La mise à jour du système et l'installation de TigerVNC ont été réalisées aux étapes 1.1 et 1.2.

```bash
seynabouu@seynabouuserver:~$ sudo apt install git -y

seynabouu@seynabouuserver:~$ cd /opt

seynabouu@seynabouuserver:/opt$ sudo git clone https://github.com/novnc/noVNC.git
```

![Figure 16 – Clonage du dépôt noVNC](captures/figure-16.png)

*Figure 16 – Clonage du dépôt noVNC*

```bash
seynabouu@seynabouuserver:/opt$ cd /opt/noVNC

seynabouu@seynabouuserver:/opt/noVNC$ ls
```

![Figure 17 – Contenu du dossier /opt/noVNC](captures/figure-17.png)

*Figure 17 – Contenu du dossier /opt/noVNC*

### Étape 4.2 — Installation de websockify

**À faire :** Installer websockify, requis pour servir noVNC.

```bash
seynabouu@seynabouuserver:/opt/noVNC$ sudo apt install websockify -y
```

![Figure 18 – Installation de websockify](captures/figure-18.png)

*Figure 18 – Installation de websockify*

### Étape 4.3 — Configuration du serveur VNC

**À faire :** Lancer une session VNC et configurer xstartup pour XFCE.

La session VNC (`vncserver :1`), le fichier `xstartup` rendu exécutable et le redémarrage du serveur ont été réalisés aux étapes 1.4 à 1.7. Le serveur VNC écoute sur le port 5901.

### Étape 4.4 — Lancement de noVNC

**À faire :** Lancer websockify pour établir la connexion entre le serveur VNC et le navigateur.

```bash
seynabouu@seynabouuserver:~$ cd /opt/noVNC

seynabouu@seynabouuserver:/opt/noVNC$ ./utils/novnc_proxy --vnc localhost:5901
```

Ici, `localhost:5901` désigne le serveur VNC. Le proxy écoute sur le port 6080, sert les fichiers web de `/opt/noVNC` et transmet le trafic de `:6080` vers `localhost:5901`.

![Figure 19 – Lancement de novnc_proxy](captures/figure-19.png)

*Figure 19 – Lancement de novnc_proxy*

### Étape 4.5 — Accès à noVNC via le navigateur

**À faire :** Ouvrir noVNC dans un navigateur web.

Dans le navigateur du client, on ouvre l'adresse :

```text
http://192.168.1.18:6080/vnc.html
```

La page noVNC s'affiche avec le bouton Connecter. Le navigateur signale que la page est servie sans HTTPS (« Lancer sans HTTPS n'est pas recommandé ») : l'accès direct n'est pas chiffré, d'où l'intérêt du tunnel SSH.

![Figure 20 – Accès direct à noVNC](captures/figure-20.png)

*Figure 20 – Accès direct à noVNC*

### Étape 4.6 — Sécurisation avec un tunnel SSH

**À faire :** Créer un tunnel SSH entre le client et le serveur, puis accéder à noVNC via localhost.

Sur la machine cliente (PowerShell) :

```powershell
PS C:\Users\HP> ssh -L 6080:localhost:6080 seynabouu@192.168.1.18
```

![Figure 21 – Tunnel SSH vers le port 6080](captures/figure-21.png)

*Figure 21 – Tunnel SSH vers le port 6080*

Dans le navigateur, on ouvre ensuite :

```text
http://localhost:6080/vnc.html
```

Le trafic passe désormais par le tunnel SSH, ce qui chiffre les données échangées.

![Figure 22 – noVNC via le tunnel SSH](captures/figure-22.png)

*Figure 22 – noVNC via le tunnel SSH*

### Étape 4.7 — Tests et vérification

**À faire :** Tester la connexion VNC depuis le navigateur et la stabilité du service.

Dans la page noVNC, un clic sur Connecter puis la saisie du mot de passe VNC ouvrent le bureau XFCE du serveur dans le navigateur. Les fonctionnalités (terminal, gestionnaire de fichiers, applications) sont utilisables comme en local.

Les services lancés à la main (`vncserver :1` et `novnc_proxy`) ne redémarrent pas automatiquement après un redémarrage de la machine : il faut les relancer, ou les déclarer comme services systemd pour un démarrage automatique.

---

## V. Questions de réflexion

### Question 1 — Utilité de websockify

**À faire :** Quelle est l'utilité de Websockify dans l'architecture de noVNC ?

Un navigateur ne peut pas ouvrir de connexion TCP brute, alors que le protocole VNC (RFB) fonctionne sur TCP. Websockify fait le pont : il reçoit les connexions WebSocket du navigateur et les convertit en TCP vers le serveur VNC (et inversement). Il peut aussi servir les fichiers web de noVNC, comme dans ce TP.

### Question 2 — noVNC et clients standards

**À faire :** Quelles sont les différences entre noVNC et les autres clients VNC standards ?

noVNC est un client écrit en HTML5 et JavaScript qui s'exécute dans le navigateur, sans installation, et qui passe par websockify. Un client standard (TigerVNC Viewer, RealVNC Viewer, Remmina) est une application native installée sur la machine, qui parle directement le protocole VNC au serveur.

### Question 3 — Avantages et inconvénients

**À faire :** Quels sont les avantages et inconvénients de noVNC par rapport à une application VNC native ?

| | noVNC | Application VNC native |
|---|---|---|
| **Avantages** | Aucun logiciel à installer, accessible depuis n'importe quel navigateur et système, pratique sur des postes verrouillés | Meilleures performances, plus de fonctionnalités (options de compression et de qualité, raccourcis clavier, selon le client), connexion directe |
| **Inconvénients** | Composant supplémentaire à maintenir (websockify), performances et fonctionnalités plus limitées, nécessite HTTPS ou un tunnel SSH pour être sécurisé | Logiciel à installer et à mettre à jour sur chaque poste |

---

## Conclusion

Ce TP a permis d'installer et de configurer un serveur VNC (TigerVNC) avec le bureau XFCE sur Ubuntu Server, de s'y connecter depuis un client Windows, puis de rendre ce même bureau accessible depuis un navigateur grâce à noVNC et websockify. VNC et noVNC ne chiffrent pas le trafic par eux-mêmes : le tunnel SSH apporte la confidentialité nécessaire dans les deux cas.
