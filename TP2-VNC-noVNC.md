# TP 2 — Configuration et utilisation de VNC et noVNC

| | |
|---|---|
| **Étudiant** | Falilou DIOUF |
| **Classe** | L3 GLSI A |
| **Module** | Services Réseaux Avancés |
| **Enseignant** | Dr Keba GUEYE |
| **Établissement** | École Supérieure Polytechnique de Dakar (ESP), Département Génie Informatique |
| **Année** | 2026-2027 |

**Objectif :** configurer un serveur VNC sur une machine Linux pour une prise de contrôle à distance, sécuriser la connexion avec un tunnel SSH, puis rendre le bureau accessible depuis un simple navigateur grâce à noVNC.

## Environnement

| Machine | Rôle | Système | Adresse IP |
|---------|------|---------|------------|
| VM1 « Pentester » | Serveur VNC et noVNC | Ubuntu 24.04 LTS + XFCE | `192.168.1.23` |
| MacBook Pro | Client VNC (Partage d'écran) et navigateur | macOS | `192.168.1.27` |
| Dell (hôte de la VM) | Hyperviseur VirtualBox | Windows 11 Pro | `192.168.1.22` |

Toutes les commandes du serveur ont été tapées **depuis le Mac, en SSH** (`ssh falilou@192.168.1.23`), ce qui réutilise le TP 1. La VM est reliée au réseau Wi-Fi par une carte en mode pont.

> **Rappel :** VNC (Virtual Network Computing) transmet l'image de l'écran et renvoie le clavier et la souris, avec le protocole **RFB**. L'affichage `:n` correspond au **port 5900 + n**. Par défaut, VNC n'est **pas chiffré**, d'où l'intérêt du tunnel SSH.

> **Adaptations par rapport à l'énoncé** (expliquées plus bas) : l'affichage `:1` était déjà réservé par GNOME, on a donc utilisé **`:2` (port 5902)** ; le fichier `xstartup` a dû être complété pour que XFCE démarre à côté de la session GNOME (Wayland) ; et le pare-feu **ufw** de la VM a dû être pris en compte.

---

# Partie A — VNC

## 1. Installation (VM1)

```bash
sudo apt update
sudo apt install tigervnc-standalone-server xfce4 xfce4-goodies -y
```

XFCE est un bureau léger, servi par VNC à côté du bureau GNOME déjà utilisé par la VM. Pendant l'installation, on a gardé **gdm3** comme gestionnaire d'affichage.

> **Remarque :** l'énoncé demande aussi `sudo apt upgrade`. On ne l'a pas fait : plus de 600 mises à jour étaient en attente, dont un nouveau noyau, et un noyau récent avait déjà provoqué un *kernel panic* sur cette VM. Les paquets nécessaires au TP s'installent sans cette étape.

![Installation de TigerVNC et XFCE](captures/tp2-vnc-novnc/01-installation.png)

## 2. Initialisation du serveur VNC

```bash
vncserver :1
```

Résultat : `A X11 server is already running for display :1`. Le dossier `/tmp/.X11-unix/` contenait `X0`, `X1`, `X1024` et `X1025` : sous Ubuntu 24.04, GNOME réserve ces affichages pour sa session et son écran de connexion. On a donc pris l'affichage libre suivant :

```bash
vncserver :2
```

La commande demande un mot de passe VNC (8 caractères au maximum) ; on répond `n` à la question sur le mot de passe « view-only ». Le serveur est créé sur le **port 5902**.

![Initialisation du serveur VNC sur l'affichage :2](captures/tp2-vnc-novnc/02-vncserver-init.png)

Le bureau s'arrête aussitôt (`Session startup ... exited too early`) : aucun fichier `xstartup` n'indique encore à VNC quel bureau lancer.

## 3. Configuration du bureau XFCE

Fichier `~/.vnc/xstartup`, version de l'énoncé :

```bash
#!/bin/bash
unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS
xrdb $HOME/.Xresources
exec startxfce4
```

```bash
touch ~/.Xresources
chmod +x ~/.vnc/xstartup
```

![Fichier xstartup de l'énoncé](captures/tp2-vnc-novnc/03-xstartup.png)

### Problème rencontré : écran noir

Avec cette version, le client affichait un **écran noir**. Seul `xfce4-session` tournait, sans gestionnaire de fenêtres (`xfwm4`), sans bureau (`xfdesktop`) ni panneau (`xfce4-panel`). Le journal `~/.vnc/FalilouVB-Pentester:2.log` donnait deux causes :

1. `Could not request DBus name ... is already taken` : malgré le `unset`, XFCE se branchait sur le **bus D-Bus de la session GNOME** déjà ouverte, et ses services entraient en conflit avec ceux de GNOME.
2. `Unable to open display from environment variable DISPLAY='wayland-0'` : les applications de XFCE héritaient des variables de la session GNOME, qui fonctionne sous **Wayland**, et essayaient de s'afficher sur cet écran au lieu du bureau VNC X11 `:2`.

Correction : donner à XFCE son propre bus D-Bus (paquet `dbus-x11`) et forcer X11.

```bash
sudo apt install dbus-x11 -y
```

```bash
#!/bin/bash
unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS
unset WAYLAND_DISPLAY
export XDG_SESSION_TYPE=x11
export GDK_BACKEND=x11
xrdb $HOME/.Xresources
exec dbus-launch --exit-with-session startxfce4
```

- `dbus-launch --exit-with-session` crée un bus D-Bus réservé à XFCE et le ferme avec la session ;
- `unset WAYLAND_DISPLAY`, `XDG_SESSION_TYPE=x11` et `GDK_BACKEND=x11` obligent les applications à s'afficher sur le bureau VNC.

Après redémarrage du serveur, `xfwm4`, `xfce4-panel` et `xfdesktop` sont bien lancés :

![xstartup corrigé et processus XFCE démarrés](captures/tp2-vnc-novnc/03b-xstartup-corrige.png)

## 4. Relance du serveur VNC

```bash
vncserver :2 -localhost no
vncserver -list
```

> **Remarque :** avec TigerVNC, le serveur n'écoute par défaut que sur `localhost`. L'option `-localhost no` le rend joignable depuis le réseau pour le test direct.

![Serveur VNC lancé sur le port 5902](captures/tp2-vnc-novnc/04-vncserver-list.png)

### Problème rencontré : le pare-feu

Depuis le Mac, la porte 22 répondait, mais pas la 5902 (délai dépassé, sans refus). `sudo ss -tlnp | grep 5902` montrait pourtant VNC en écoute sur `0.0.0.0:5902`. Le coupable était **ufw**, le pare-feu d'Ubuntu, actif sur la VM :

```bash
sudo ufw status
```

Seuls les ports 22, 80 et 443 étaient autorisés : le reste était rejeté en silence.

![Pare-feu ufw : 5902 non autorisé](captures/tp2-vnc-novnc/04b-ufw-status.png)

On a ouvert la porte 5902, **uniquement le temps du test direct** :

```bash
sudo ufw allow 5902/tcp
```

![Règle ufw ajoutée pour 5902](captures/tp2-vnc-novnc/04c-ufw-allow-5902.png)

> Ce pare-feu explique aussi l'erreur `(110)` du TP 1 lors de la connexion directe à MariaDB : ufw jetait les paquets vers le port 3306, et seul le tunnel SSH, passant par le port 22, pouvait aboutir.

## 5. Connexion depuis le client (Mac)

Client utilisé : le **Partage d'écran** intégré à macOS, qui est un client VNC.

```bash
open vnc://192.168.1.23:5902
```

Après le mot de passe VNC, le bureau XFCE de la VM s'affiche :

![Connexion VNC directe](captures/tp2-vnc-novnc/05-connexion-vnc.png)

### Test de la connexion

On ouvre un terminal, le gestionnaire de fichiers et les paramètres dans le bureau distant. Le `ls` du terminal liste bien le dossier personnel de la VM.

![Bureau XFCE à distance](captures/tp2-vnc-novnc/06-bureau-distant.png)

## 6. Sécurisation de la connexion VNC avec un tunnel SSH

On relance VNC pour qu'il n'écoute plus qu'en local, et on referme la porte 5902 :

```bash
vncserver -kill :2
vncserver :2 -localhost yes
sudo ufw delete allow 5902/tcp
```

Sur le Mac, on ouvre le tunnel, puis on se connecte à l'entrée locale du tunnel :

```bash
ssh -L 5902:localhost:5902 falilou@192.168.1.23
open vnc://localhost:5902
```

```
Mac : Partage d'écran ──► localhost:5902 ══ tunnel SSH (port 22, chiffré) ══► VM1 ──► localhost:5902 (VNC)
```

`vnc://192.168.1.23:5902` ne fonctionne plus, pour deux raisons : VNC n'écoute plus que sur l'adresse locale de la VM, et le pare-feu bloque à nouveau la porte 5902. Un test depuis le Mac confirme : porte `192.168.1.23:5902` fermée, porte `localhost:5902` du Mac ouverte (entrée du tunnel).

> Une fenêtre « S'authentifier… périphérique de gestion de couleurs » peut apparaître dans le bureau VNC : c'est le service *colord* d'Ubuntu. On peut l'annuler sans conséquence.

![Connexion VNC via le tunnel SSH](captures/tp2-vnc-novnc/07-vnc-tunnel-ssh.png)

### Vérification du chiffrement

Sur VM1 :

```bash
sudo ss -tnp | grep -E ':22|:5902'
```

![Connexions établies sur les ports 22 et 5902](captures/tp2-vnc-novnc/08-verification-ssh.png)

**Observation :** le Mac (`192.168.1.27`) n'est connecté qu'à la **porte 22**. La connexion vers la porte 5902 vient de `[::1]`, l'adresse locale en IPv6, et elle appartient au **même processus `sshd` (PID 11504)** que la session SSH du tunnel. Aucune connexion n'arrive de l'extérieur sur le port VNC : le serveur SSH reçoit le trafic chiffré et le livre lui-même, en local, au serveur VNC.

---

# Partie B — noVNC

noVNC est un client VNC écrit en HTML5 et JavaScript : il s'utilise **dans un navigateur**, sans rien installer côté client.

## 1. Installation de noVNC et de Websockify

```bash
sudo apt install git websockify -y
cd /opt
sudo git clone https://github.com/novnc/noVNC.git
```

> **Remarque :** l'énoncé installe Websockify avec `sudo pip3 install websockify`. Sur Ubuntu 23.04 et plus, cette commande est refusée (erreur `externally-managed-environment`, règle PEP 668, qui protège le Python du système). Le paquet `websockify` d'Ubuntu donne le même résultat.

![Installation de Websockify et de noVNC](captures/tp2-vnc-novnc/09-installation-novnc.png)

## 2. Lancement de noVNC

Le serveur VNC `:2` doit tourner (voir la partie A).

```bash
cd /opt/noVNC
./utils/novnc_proxy --vnc localhost:5902
```

Le proxy écoute sur le **port 6080** et relaie vers `localhost:5902`. Le message `No SSL/TLS support (no cert file)` indique qu'aucun certificat n'est configuré : la page et le bureau passent en clair (HTTP).

![Lancement de novnc_proxy](captures/tp2-vnc-novnc/10-novnc-proxy.png)

## 3. Accès via le navigateur

Le pare-feu bloquant aussi le port 6080, on l'ouvre le temps du test :

```bash
sudo ufw allow 6080/tcp
```

Depuis le navigateur du Mac : `http://192.168.1.23:6080/vnc.html`, puis **Connecter** et mot de passe VNC.

![Bureau dans le navigateur](captures/tp2-vnc-novnc/11-novnc-navigateur.png)

**Observation :** Chrome affiche « Non sécurisé » : la connexion n'est pas chiffrée.

## 4. Sécurisation avec un tunnel SSH

```bash
sudo ufw delete allow 6080/tcp
```

Sur le Mac :

```bash
ssh -L 6080:localhost:6080 falilou@192.168.1.23
```

Puis dans le navigateur : `http://localhost:6080/vnc.html`

![noVNC via le tunnel SSH](captures/tp2-vnc-novnc/12-novnc-tunnel.png)

> **Remarque :** au premier essai, la page s'est affichée sans mise en forme (« noVNC encountered an error »). Le Wi-Fi était lent et noVNC charge des dizaines de fichiers à travers le tunnel : la page avait démarré avant de les avoir tous reçus. Un rechargement complet (Cmd + Maj + R) a suffi.

## 5. Démarrage automatique après un redémarrage

```bash
crontab -e
```

Lignes ajoutées :

```
@reboot /usr/bin/vncserver :2 -localhost yes
@reboot sleep 15 && /opt/noVNC/utils/novnc_proxy --vnc localhost:5902 --listen localhost:6080 >> /home/falilou/novnc.log 2>&1
```

- `@reboot` remplace les cinq champs de date de cron : la tâche s'exécute à chaque démarrage ;
- `sleep 15` laisse au serveur VNC le temps de démarrer avant noVNC ;
- `--listen localhost:6080` fait écouter noVNC uniquement en local : même si le pare-feu était ouvert par erreur, le port 6080 resterait inaccessible depuis le réseau ;
- `>> /home/falilou/novnc.log 2>&1` enregistre les messages de noVNC, puisque cron s'exécute sans terminal.

![Crontab de l'utilisateur](captures/tp2-vnc-novnc/13a-crontab.png)

```bash
sudo reboot
```

Après le redémarrage, sans rien relancer à la main, on rouvre le tunnel depuis le Mac et on accède à `http://localhost:6080/vnc.html` : le bureau XFCE s'affiche.

![noVNC après redémarrage](captures/tp2-vnc-novnc/13-apres-reboot.png)

---

## Questions de réflexion

**1. Quelle est l'utilité de Websockify dans l'architecture de noVNC ?**

Websockify sert de traducteur entre le navigateur et le serveur VNC. Le problème, c'est qu'un navigateur ne sait pas ouvrir une connexion TCP « brute » vers un serveur VNC : il ne connaît que HTTP et les WebSockets. De son côté, le serveur VNC ne comprend que le protocole RFB. Les deux ne peuvent donc pas se parler directement.

Websockify se place au milieu : il reçoit les WebSockets du navigateur sur le port 6080 et les transforme en connexion TCP vers le serveur VNC (ici le port 5902), et il fait l'inverse pour les réponses. Dans notre cas, il sert aussi les pages web de noVNC (la page `vnc.html` et ses scripts), c'est pour ça qu'on tape directement `http://...:6080/vnc.html` dans le navigateur.

```
Navigateur ──WebSocket (6080)──► Websockify ──TCP/RFB (5902)──► Serveur VNC
```

**2. Quelles sont les différences entre noVNC et les autres clients VNC ?**

La principale différence, c'est que noVNC tourne dans un navigateur alors que les autres clients (TigerVNC Viewer, RealVNC, ou le Partage d'écran de macOS qu'on a utilisé dans la partie A) sont des programmes qu'il faut installer sur la machine.

Ensuite, ils ne se connectent pas de la même façon. Un client natif se connecte directement au serveur VNC en TCP, sur le port 5902. noVNC, lui, passe par les WebSockets et a donc besoin de Websockify au milieu : côté serveur, il y a un composant de plus à installer et à lancer. On l'a bien vu pendant le TP : pour la partie A, il suffisait du serveur VNC, alors que pour la partie B il a fallu installer noVNC, Websockify et ouvrir un deuxième port (6080).

**3. Avantages et inconvénients de noVNC par rapport à une application VNC native ?**

Le gros avantage de noVNC, c'est qu'on n'a rien à installer côté client : n'importe quel appareil avec un navigateur peut afficher le bureau, même un téléphone. Par contre, c'est moins fluide qu'un client natif, et pendant le TP on a remarqué que la page mettait du temps à charger quand le Wi-Fi était lent. Il faut aussi faire attention à la sécurité, car sans certificat le port 6080 n'est pas chiffré (Chrome affichait d'ailleurs « Non sécurisé »).

| Avantages | Inconvénients |
|-----------|---------------|
| Aucune installation côté client | Un composant de plus à installer et maintenir (Websockify) |
| Fonctionne sur tout appareil doté d'un navigateur (PC, téléphone, tablette) | Moins fluide qu'un client natif, et plus lent à charger sur une connexion faible |
| Passe facilement les pare-feu (port web) | Moins de fonctions (transfert de fichiers, multi-écran limités) |
| Facile à intégrer dans une page web ou un portail | Le port 6080 n'est pas chiffré sans tunnel SSH ou HTTPS |

---

## Conclusion

Ce TP nous a permis de prendre le contrôle du bureau d'une machine Linux à distance, d'abord avec un client VNC classique, puis directement depuis un navigateur grâce à noVNC. Nous avons aussi vu que VNC n'est pas chiffré par défaut : en passant par un tunnel SSH, tout le trafic passe par le port 22 de façon sécurisée, et on peut fermer les ports 5902 et 6080 dans le pare-feu.

Le TP ne s'est pas déroulé exactement comme dans l'énoncé, et c'est ce qui nous a le plus appris. L'affichage `:1` était déjà réservé par GNOME, le bureau restait noir parce que XFCE se mélangeait avec la session GNOME (D-Bus et Wayland), et le pare-feu ufw bloquait les connexions. À chaque fois, c'est en lisant les messages d'erreur et les journaux qu'on a trouvé la cause, au lieu de deviner. Enfin, la crontab avec `@reboot` permet de relancer VNC et noVNC automatiquement, ce que nous avons vérifié en redémarrant la machine.
