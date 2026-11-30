# TP 3 — Configuration et utilisation de Remote Desktop Protocol (RDP)

| | |
|---|---|
| **Étudiant** | Falilou DIOUF |
| **Classe** | L3 GLSI A |
| **Module** | Services Réseaux Avancés |
| **Enseignant** | Dr Keba GUEYE |
| **Établissement** | École Supérieure Polytechnique de Dakar (ESP), Département Génie Informatique |
| **Année** | 2026-2027 |

**Objectif :** configurer et utiliser RDP pour accéder à un ordinateur Windows à distance de manière sécurisée, depuis un client macOS et un client Linux, puis activer l'accès RDP à une machine virtuelle VirtualBox.

## Environnement

| Machine | Rôle | Système | Adresse IP |
|---------|------|---------|------------|
| Dell Precision 3571 (`Falilou-Laptop`) | Serveur RDP, hôte VirtualBox | Windows 11 Professionnel | `192.168.1.35` |
| MacBook Pro | Client RDP (application Windows App) | macOS | `192.168.1.27` |
| VM1 « Pentester » | Client RDP Linux (Remmina) | Ubuntu 24.04 LTS + XFCE | `192.168.1.23` |
| VM2 « Ethical-Hacker-Kali » | Machine virtuelle partagée par VRDE | Kali Linux | (accédée via l'IP du Dell) |

> **Rappel :** RDP est le protocole de Microsoft pour le bureau à distance. Il écoute sur le **port 3389** en **TCP et UDP**. Contrairement à VNC, qui envoie des images de l'écran, RDP envoie des ordres de dessin et peut rediriger des ressources (presse-papiers, son, dossiers). Il est **chiffré par défaut** (TLS) et utilise l'authentification **NLA**.

> **Adaptation par rapport à l'énoncé :** un PC ne peut pas ouvrir une session RDP vers lui-même. Comme nous n'avions qu'un seul PC Windows, le client « Windows » de la partie 2 a été remplacé par un **Mac** avec **Windows App**, l'application officielle de Microsoft (l'équivalent de `mstsc` sur macOS).

---

## Partie 1 — Activer le Bureau à distance sur le serveur Windows

### 1. Vérification de la version de Windows

Paramètres > Système > Informations système

La version Famille ne peut pas servir de serveur RDP. Notre Dell est en **Windows 11 Professionnel**, donc c'est bon.

![Édition de Windows](captures/tp3-rdp/01-edition-windows.png)

### 2. Activation du Bureau à distance

Paramètres > Système > Bureau à distance > **Activé**

On voit que l'option « Exiger que les appareils utilisent l'authentification au niveau du réseau » (**NLA**) est cochée par défaut : l'utilisateur doit s'authentifier **avant** que la session graphique ne s'ouvre. Le port utilisé est bien **3389**, et le nom du PC est `Falilou-Laptop`.

![Bureau à distance activé](captures/tp3-rdp/02-bureau-a-distance-active.png)

Adresse IP du serveur :

```powershell
ipconfig
```

L'adresse IPv4 de la carte Wi-Fi est `192.168.1.35`. (Les adresses IPv6 publiques ont été masquées sur la capture, car elles identifient notre connexion Internet.)

![Adresse IP du serveur](captures/tp3-rdp/03-ipconfig.png)

### 3. Configuration de l'accès des utilisateurs

Par défaut, seuls les administrateurs peuvent se connecter en RDP. Plutôt que d'utiliser notre compte principal (qui est un compte Microsoft, avec une adresse e-mail), nous avons créé un compte local réservé au TP, dans PowerShell ouvert **en administrateur** :

```powershell
$mdp = Read-Host -AsSecureString "Mot de passe"
New-LocalUser -Name "tprdp" -Password $mdp
```

Le mot de passe est saisi de façon masquée. Ensuite : Bureau à distance > **Utilisateurs du Bureau à distance** > Ajouter > `tprdp`.

![Utilisateur autorisé](captures/tp3-rdp/04-utilisateurs-autorises.png)

### 4. Vérification du pare-feu

```powershell
Get-NetFirewallRule -DisplayGroup "Bureau à distance" | Select-Object DisplayName, Enabled, Profile
```

Les règles **Bureau à distance - Mode utilisateur (TCP entrant)** et **(UDP entrant)** sont activées (`True`), pour tous les profils réseau (`Any`). Depuis le Mac, nous avons vérifié que le port 3389 du Dell répondait bien.

![Règles du pare-feu](captures/tp3-rdp/05-pare-feu.png)

---

## Partie 2 — Connexion depuis un client (Mac, Windows App)

### 1. Ajout du PC

Dans Windows App : **+** > **Ajouter un PC** > Nom du PC : `192.168.1.35`, puis les identifiants du compte `tprdp`.

![Configuration de la connexion](captures/tp3-rdp/06-connexion-client.png)

### 2. Options de connexion

Les onglets de Windows App correspondent aux options de `mstsc` décrites dans l'énoncé :

| Énoncé (`mstsc`) | Windows App (Mac) |
|------------------|-------------------|
| Affichage : résolution, couleurs | **Display** |
| Ressources locales : son, presse-papiers | **Devices & Audio** |
| Ressources locales : lecteurs | **Folders** |

Dans l'onglet **Folders**, nous avons partagé le dossier `cours_L3` du Mac : il apparaît ensuite dans l'Explorateur de fichiers de la session Windows, ce qui permet de transférer des fichiers dans les deux sens.

![Options : redirection de dossiers](captures/tp3-rdp/07-options.png)

### 3. Le certificat du serveur

À la connexion, Windows App affiche un avertissement : le certificat du serveur n'a pas pu être vérifié. En l'ouvrant, on voit qu'il est délivré à `Falilou-Laptop` **par** `Falilou-Laptop` : c'est un certificat **auto-signé**, que Windows a fabriqué lui-même.

![Certificat auto-signé du serveur](captures/tp3-rdp/07b-certificat.png)

La connexion est quand même chiffrée, mais l'**identité** du serveur n'est pas garantie par une autorité. C'est la même situation que l'empreinte demandée par SSH à la première connexion (TP 1). Comme nous étions sur notre propre réseau, nous avons accepté. En entreprise, il faudrait installer un certificat signé par l'autorité de l'entreprise.

### 4. Prise de contrôle à distance

![Session RDP ouverte depuis le Mac](captures/tp3-rdp/08-session-rdp.png)

Nous avons pu utiliser le bureau Windows depuis le Mac (navigateur, explorateur de fichiers, paramètres).

**Observation :** dès que la connexion depuis le Mac s'ouvre, **l'écran du Dell se verrouille**. Windows 11 Pro n'autorise qu'une seule session active à la fois, et il verrouille la session locale pour que personne devant le PC ne puisse voir ou utiliser ce que fait l'utilisateur distant.

---

## Partie 3 — Connexion depuis un client Linux (Remmina)

L'énoncé installe Remmina sur Ubuntu. Nous l'avons donc installé sur **VM1 (Ubuntu 24.04)**, en SSH depuis le Mac :

```bash
sudo apt update
sudo apt install remmina remmina-plugin-rdp -y
```

Remmina a ensuite été lancé dans le bureau XFCE de VM1, que nous ouvrions depuis le Mac avec noVNC (TP 2). Nouvelle connexion :
- Protocole : **RDP - Remote Desktop Protocol**
- Serveur : `192.168.1.35`
- Nom d'utilisateur : `tprdp`, et son mot de passe

Nous avons aussi regardé les options d'affichage proposées par Remmina (résolution, profondeur de couleur, type de connexion réseau).

![Configuration Remmina](captures/tp3-rdp/09-remmina-config.png)

Après avoir accepté le certificat (le même certificat auto-signé qu'en partie 2), le bureau Windows s'affiche. Le menu Démarrer montre bien que la session est ouverte avec le compte `tprdp`.

![Bureau Windows dans Remmina](captures/tp3-rdp/10-remmina-session.png)

> **Remarque :** sur cette capture, on enchaîne trois protocoles d'accès à distance : le Mac affiche le bureau de VM1 par **noVNC** (à travers un tunnel **SSH**), et dans ce bureau, Remmina affiche le bureau du Dell par **RDP**. Avant de se connecter avec Remmina, il a fallu fermer la session du Mac, puisque Windows n'accepte qu'une seule session à la fois.

---

## Partie 4 — Activation du serveur RDP de VirtualBox (VRDE)

VirtualBox peut partager l'écran d'une machine virtuelle en RDP, grâce à son serveur **VRDE**. On se connecte alors à l'**adresse IP de la machine physique** (le Dell), et non à celle de la VM.

### 1. Installation de l'Extension Pack

Au départ, l'onglet « Bureau à distance » de la VM ne fonctionnait pas, et le Gestionnaire d'extensions de VirtualBox (Fichier > Outils) était vide : le serveur VRDE fait partie de l'**Oracle VirtualBox Extension Pack**, qui n'était pas installé. Nous l'avons téléchargé sur virtualbox.org, dans **la même version que VirtualBox** (7.2.22), puis installé avec le Gestionnaire d'extensions.

![Extension Pack installé](captures/tp3-rdp/10b-extension-pack.png)

### 2. Configuration de la VM

VM Kali éteinte > Configuration > Affichage > onglet **Bureau à distance** :
- **Activer le serveur**
- Port du serveur : **5000**
- Méthode de sécurité : **TLS**
- Méthode d'authentification : **Aucune** (appelée *Null* dans la documentation)

![Paramètres VRDE dans VirtualBox](captures/tp3-rdp/11-virtualbox-vrde.png)

> **Pourquoi le port 5000 ?** Le port 3389 est déjà utilisé par le Bureau à distance de Windows (parties 1 à 3), et un port ne peut servir qu'à un seul service.

> **Sécurité :** la méthode de sécurité **TLS** chiffre la connexion, mais l'authentification **Null** veut dire que n'importe qui sur le réseau peut se connecter sans mot de passe. C'est acceptable pour un test, mais en pratique il faudrait choisir l'authentification **Externe** (qui demande un compte du Windows hôte), et désactiver le serveur après usage.

### 3. Problèmes rencontrés : le port 5000 injoignable

Après avoir démarré Kali, la connexion depuis le Mac ne marchait pas. Depuis le Mac, le port 3389 du Dell répondait, mais pas le port 5000. Nous avons trouvé **deux causes**, l'une après l'autre.

**Première cause : le pare-feu de Windows.** Il n'y avait pas de règle pour le port 5000. Nous l'avons ajoutée, dans PowerShell en administrateur :

```powershell
New-NetFirewallRule -DisplayName "VirtualBox VRDE (TP RDP)" -Direction Inbound -Protocol TCP -LocalPort 5000 -Action Allow
```

**Deuxième cause : VRDE n'écoutait qu'en local.** Le port restait injoignable. La commande `netstat` a montré pourquoi :

```powershell
netstat -ano | findstr :5000
```

Résultat : `127.0.0.1:5000`. Le serveur VRDE n'écoutait que sur l'adresse locale du Dell, comme MariaDB au TP 1 ou `vncserver -localhost yes` au TP 2. Cette adresse d'écoute n'est pas visible dans l'interface graphique de VirtualBox, nous l'avons donc consultée puis modifiée avec l'outil en ligne de commande **VBoxManage** :

```powershell
& "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe" showvminfo "Ethical-Hacker-Kali" | findstr /i "vrde"
```

![Adresse d'écoute de VRDE avant correction](captures/tp3-rdp/11c-vrde-adresse-avant.png)

Cette sortie nous a appris deux autres choses. `MultiConn: off` signifie que VRDE n'accepte qu'**un seul client à la fois**. Et les lignes `Security/ServerCertificate` montrent que VirtualBox a généré lui-même un certificat (`VRDEAutoGeneratedCert.pem`) : comme pour Windows, c'est un certificat auto-signé, d'où l'avertissement à la connexion.

VM éteinte :

```powershell
& "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe" modifyvm "Ethical-Hacker-Kali" --vrde-address "0.0.0.0"
```

Après redémarrage de la VM, `netstat` affiche `0.0.0.0:5000` (toutes les adresses), et le Mac peut enfin joindre le port 5000.

Ce problème nous a rappelé une leçon déjà vue dans les TP précédents : pour qu'un service soit joignable, il faut **à la fois** qu'il écoute sur la bonne adresse **et** que le pare-feu le laisse passer.

### 4. Connexion

Depuis Windows App sur le Mac : Nom du PC `192.168.1.35:5000` (l'adresse du **Dell**, avec le port de VRDE). Avec l'authentification Null, aucun mot de passe n'est demandé.

![Écran de la VM Kali via RDP](captures/tp3-rdp/12-vrde-connexion.png)

**Observation :** en redémarrant Kali pendant la connexion, nous avons vu **tout le démarrage** dans la fenêtre RDP : l'écran de démarrage, le menu GRUB, les messages de Linux, puis l'écran de connexion. C'est parce que VRDE ne passe pas par le système de la VM : c'est VirtualBox qui partage directement la **carte graphique virtuelle** de la VM. À l'inverse, le Bureau à distance de Windows (parties 1 à 3) est un service du système, qui ne fonctionne qu'une fois Windows démarré et l'utilisateur connecté.

### 5. Nettoyage

Une fois le TP terminé, nous avons désactivé le serveur VRDE de la VM (case « Activer le serveur » décochée) et supprimé la règle de pare-feu :

```powershell
Remove-NetFirewallRule -DisplayName "VirtualBox VRDE (TP RDP)"
```

---

## Comparaison RDP / VNC

| Critère | RDP | VNC |
|---------|-----|-----|
| Port par défaut | 3389 | 5900 + numéro d'affichage |
| Chiffrement | Natif (TLS) | Absent par défaut (tunnel SSH conseillé) |
| Principe | Ordres de dessin + redirection de ressources | Images de l'écran (protocole RFB) |
| Plateforme serveur | Windows (Pro et plus) ; VirtualBox via VRDE | Multiplateforme |
| Sessions | Une session par utilisateur, l'écran local se verrouille | Partage d'un affichage |
| Transfert de fichiers | Intégré (redirection de dossiers) | Limité selon le client |

---

## Conclusion

Ce TP nous a permis de prendre le contrôle d'un PC Windows à distance avec RDP, depuis un Mac avec Windows App et depuis Linux avec Remmina. Par rapport à VNC, RDP est plus simple à sécuriser, puisqu'il est chiffré par défaut et demande une authentification avant d'ouvrir la session (NLA). Il apporte aussi des fonctions pratiques, comme le partage de dossiers pour transférer des fichiers. Nous avons quand même vu ses limites : le certificat du serveur est auto-signé, donc son identité n'est pas vérifiée, et le port 3389 ne doit jamais être exposé directement sur Internet.

La partie VirtualBox nous a montré une autre façon d'utiliser RDP : c'est l'hyperviseur qui partage l'écran de la VM, ce qui permet de voir la machine dès son démarrage. C'est aussi la partie où nous avons rencontré le plus de difficultés (Extension Pack absent, pare-feu, adresse d'écoute limitée à 127.0.0.1), et c'est en vérifiant étape par étape, avec `netstat` et le test du port depuis le client, que nous avons trouvé les causes.
