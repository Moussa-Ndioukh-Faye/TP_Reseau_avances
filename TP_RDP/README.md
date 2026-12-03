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

# TP : Configuration et utilisation de RDP

**Bureau à distance de Linux vers Windows (Remmina) et de Windows vers Linux (xrdp)**

![Hôte](https://img.shields.io/badge/Hôte-Windows%2011%20Pro-0078D6?logo=windows&logoColor=white)
![VM](https://img.shields.io/badge/VM-Ubuntu%2024.04.5%20LTS-E95420?logo=ubuntu&logoColor=white)
![Remmina](https://img.shields.io/badge/Remmina-1.4.43-2E8B57)
![xrdp](https://img.shields.io/badge/xrdp-0.9.24-6A5ACD)

| Réalisé par | Sous la direction de | Année universitaire |
|:---:|:---:|:---:|
| **Moussa Ndioukh FAYE**<br>**Seynabou CISSE** | **Dr. GUEYE** | 2026 – 2027 |

</div>

---

## Sommaire

1. [Introduction](#1-introduction)
2. [Environnement de travail](#2-environnement-de-travail)
3. [Serveur RDP sous Windows](#3-serveur-rdp-sous-windows)
4. [Connexion depuis un client Linux](#4-connexion-depuis-un-client-linux)
5. [Connexion depuis Windows vers Linux](#5-connexion-depuis-windows-vers-linux)
6. [Sécurité de RDP](#6-sécurité-de-rdp)
7. [Conclusion](#7-conclusion)

---

## 1. Introduction

**RDP** (*Remote Desktop Protocol*) est le protocole de bureau à distance de Microsoft. Il utilise le **port 3389** en TCP, et en option en UDP. Il transmet l'affichage, le clavier et la souris, et peut partager le presse-papiers, les lecteurs ou les imprimantes.

> **Objectif du TP**
> Vérifier la configuration d'un serveur RDP sous Windows, le joindre depuis un client Linux, puis rendre une machine Linux accessible depuis le client RDP de Windows.

---

## 2. Environnement de travail

| Élément | PC hôte | Machine virtuelle |
|---|---|---|
| **Système** | Windows 11 Pro | Ubuntu 24.04.5 LTS (VMware) |
| **Nom d'hôte** | `Moussa` | `mussanf` |
| **Utilisateur** | `mouss` | `moussa` |
| **Adresse IP** | `192.168.244.1` (VMnet8) | `192.168.244.138/24` |
| **Rôles** | Serveur RDP, client `mstsc` | Client Remmina, serveur `xrdp` |

```
 ┌──────────────────────┐      Remmina → RDP (port 3389)      ┌──────────────────────────┐
 │   Windows 11 Pro     │ ◀────────────────────────────────── │      Ubuntu mussanf      │
 │   192.168.244.1      │                                     │      192.168.244.138     │
 │   TermService, mstsc │ ──────────────────────────────────▶ │      Remmina, xrdp       │
 └──────────────────────┘       mstsc → xrdp (port 3389)      └──────────────────────────┘
```

> **Remarque**
> Le cours active le serveur RDP intégré à VirtualBox. La machine virtuelle tourne ici sous VMware Workstation, qui n'a pas cette option : on installe donc le serveur `xrdp` dans Ubuntu.

---

## 3. Serveur RDP sous Windows

### 3.1 Activation et port d'écoute

Le Bureau à distance s'active dans **Paramètres > Système > Bureau à distance**. On vérifie ensuite son état dans PowerShell :

```powershell
Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' | Select fDenyTSConnections
Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' | Select PortNumber,UserAuthentication
Get-Service TermService; netstat -an | findstr 3389
```

<p align="center"><img src="captures/01_rdp_etat.png" alt="Activation de RDP, NLA et port 3389 en écoute" width="700"></p>
<p align="center"><i>Figure 1 – Activation de RDP, NLA et port 3389 en écoute</i></p>

- `fDenyTSConnections = 0` : les connexions à distance sont autorisées ;
- `UserAuthentication = 1` : l'authentification au niveau du réseau (**NLA**) est exigée ;
- le service `TermService` est démarré et le port **3389** est en écoute.

### 3.2 Pare-feu et utilisateurs autorisés

```powershell
Get-NetFirewallRule -Group '@FirewallAPI.dll,-28752' | Format-Table DisplayName,Enabled,Direction,Action,Profile -AutoSize
Get-LocalGroupMember -SID S-1-5-32-555
```

<p align="center"><img src="captures/02_rdp_parefeu.png" alt="Règles du pare-feu et utilisateurs du Bureau à distance" width="700"></p>
<p align="center"><i>Figure 2 – Règles du pare-feu et utilisateurs du Bureau à distance</i></p>

Les trois règles entrantes sont actives. Le groupe *Utilisateurs du Bureau à distance* ne contient que le compte `mouss`.

---

## 4. Connexion depuis un client Linux

### 4.1 Installation de Remmina

```bash
sudo apt install remmina remmina-plugin-rdp
remmina -c rdp://mouss@192.168.244.1
```

### 4.2 Vérification du certificat

<p align="center"><img src="captures/03_remmina_certificat.png" alt="Certificat présenté par le serveur Windows" width="700"></p>
<p align="center"><i>Figure 3 – Certificat présenté par le serveur Windows</i></p>

Le certificat est auto-signé (`CN = Moussa`). Avant de l'accepter, on compare son empreinte à celle du certificat RDP enregistré dans Windows : les deux sont identiques, on est donc bien connecté au bon PC.

### 4.3 Authentification

<p align="center"><img src="captures/04_remmina_authentification.png" alt="Demande d'authentification" width="700"></p>
<p align="center"><i>Figure 4 – Demande d'authentification</i></p>

Les identifiants sont demandés avant l'ouverture du bureau, comme l'exige NLA.

> **Limite du test**
> Le test s'arrête volontairement ici. Windows 11 Pro n'accepte qu'une session à la fois : ouvrir la session distante aurait verrouillé le PC qui héberge la machine virtuelle.

---

## 5. Connexion depuis Windows vers Linux

### 5.1 Installation du serveur xrdp

```bash
sudo apt install xrdp
sudo adduser xrdp ssl-cert
sudo systemctl enable --now xrdp
```

Le groupe `ssl-cert` permet à `xrdp` de lire la clé de son certificat. Le fichier `~/.xsession` lance le bureau XFCE.

<p align="center"><img src="captures/05_xrdp_service.png" alt="Configuration et état du service xrdp" width="700"></p>
<p align="center"><i>Figure 5 – Configuration et état du service <code>xrdp</code></i></p>

### 5.2 Connexion avec mstsc

```powershell
mstsc /v:192.168.244.138
```

<p align="center"><img src="captures/06_mstsc_avertissement.png" alt="Avertissement du client Bureau à distance" width="420"></p>
<p align="center"><i>Figure 6 – Avertissement du client Bureau à distance</i></p>

Le serveur répond. Windows signale que le certificat est auto-signé et que son nom (`mussanf`) ne correspond pas à l'adresse IP saisie. C'est normal sur ce réseau de test ; en production, il faudrait un certificat signé par une autorité reconnue.

Après avoir accepté le certificat et ouvert la session avec le compte `moussa`, le bureau XFCE de la machine `mussanf` s’affiche dans la fenêtre Windows.

<p align="center"><img src="captures/07_mstsc_bureau.png" alt="Bureau Ubuntu ouvert depuis Windows" width="700"></p>
<p align="center"><i>Figure 7 – Bureau Ubuntu ouvert depuis Windows</i></p>

---

## 6. Sécurité de RDP

| Mesure | Intérêt |
|---|---|
| Ne pas exposer le port 3389 sur Internet | Évite les attaques par force brute ; passer par un VPN ou une passerelle RDP |
| Garder NLA activée | L'utilisateur s'authentifie avant l'ouverture de la session |
| Limiter les comptes autorisés | Réduit le nombre de comptes attaquables |
| Installer les mises à jour | Corrige les failles connues, comme BlueKeep |

---

## 7. Conclusion

Ce TP a permis de mettre en œuvre :

- la vérification d'un serveur RDP sous Windows : service, NLA, pare-feu et comptes autorisés ;
- la connexion à ce serveur depuis Linux avec Remmina, jusqu'à l'authentification ;
- l'installation de `xrdp` pour rendre la machine Ubuntu joignable avec `mstsc`.

Les avertissements de certificat rappellent qu'il faut vérifier l'identité du serveur avant de saisir un mot de passe.

---

<div align="center">
<sub>ESP / UCAD — L3 GLSI · Services Réseaux Avancés · 2026 – 2027</sub>
</div>
