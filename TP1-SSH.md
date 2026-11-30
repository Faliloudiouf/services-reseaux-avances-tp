# TP 1 — Mise en place du protocole SSH

| | |
|---|---|
| **Étudiant** | Falilou DIOUF |
| **Classe** | L3 GLSI A |
| **Module** | Services Réseaux Avancés |
| **Enseignant** | Dr Keba GUEYE |
| **Établissement** | École Supérieure Polytechnique de Dakar (ESP), Département Génie Informatique |
| **Année** | 2026-2027 |

**Objectif :** comprendre comment utiliser SSH pour sécuriser l'accès à une machine distante : connexion par mot de passe, authentification par clés, puis tunnel SSH pour faire passer d'autres protocoles (HTTP, MySQL).

## Environnement

| Machine | Rôle | Système | Adresse IP |
|---------|------|---------|------------|
| VM1 « Pentester » | Serveur SSH | Ubuntu (64 bits) | `192.168.1.7` (Wi-Fi) et `192.168.50.254` (réseau privé hôte) |
| Hôte Windows | Client SSH (PowerShell) | Windows 11 Pro | `192.168.1.6` |
| VM2 « Ethical-Hacker-Kali » | Client SSH Linux | Kali Linux | `192.168.50.11` |

> **Rappel :** SSH (Secure Shell) chiffre toute la session, y compris le mot de passe. Il remplace Telnet et rlogin, qui envoyaient tout en clair. Le serveur écoute par défaut sur le **port TCP 22**.

---

## 1. Installation du serveur SSH (VM1)

On vérifie d'abord si le paquet est déjà présent :

```bash
apt policy openssh-server
```

![Paquet openssh-server déjà installé](captures/tp1-ssh/00-apt-policy.png)

Sur cette machine, `openssh-server` était déjà installé (elle avait servi au module d'administration réseau). La commande d'installation le confirme sans rien réinstaller :

```bash
sudo apt update
sudo apt install openssh-server -y
sudo systemctl enable ssh
sudo systemctl start ssh
sudo systemctl status ssh
```

![Service SSH actif](captures/tp1-ssh/01-service-ssh-actif.png)

### Vérification que le port 22 est ouvert

```bash
sudo ss -tlnp | grep :22
```

`ss` liste les sockets : `-t` pour TCP, `-l` pour les ports en écoute, `-n` pour les numéros sans résolution de nom, `-p` pour le processus. On doit voir `sshd` en écoute sur `0.0.0.0:22`.

![Port 22 en écoute](captures/tp1-ssh/02-port-22-ouvert.png)

### Adresse IP du serveur

```bash
ip a
```

![Adresse IP du serveur](captures/tp1-ssh/03-ip-serveur.png)

---

## 2. Connexion SSH depuis le client Windows

Windows 11 intègre un client OpenSSH. Dans PowerShell :

```bash
ssh falilou@192.168.1.7
```

À la première connexion, SSH affiche l'**empreinte** (fingerprint) de la clé du serveur. On répond `yes` : elle est alors enregistrée dans `~/.ssh/known_hosts`. Si cette empreinte change un jour, SSH avertira d'une possible attaque de l'homme du milieu.

![Connexion SSH depuis Windows](captures/tp1-ssh/04-connexion-depuis-windows.png)

**Observation :** à la première connexion, SSH nous a demandé de confirmer l'empreinte du serveur, puis le mot de passe. Ensuite, le prompt est passé de `PS C:\WINDOWS\system32>` à `falilou@FalilouVB-Pentester:~$` : à partir de là, toutes les commandes tapées dans PowerShell s'exécutent sur la VM et non plus sur Windows.

---

## 3. Authentification par clés SSH

Le principe : au lieu d'un mot de passe, on utilise une **paire de clés**.
- La **clé privée** reste sur la machine qui se connecte et ne doit jamais être partagée.
- La **clé publique** est copiée sur la machine cible, dans `~/.ssh/authorized_keys`.

Ici, le serveur (VM1) se connecte au client Linux (VM2). VM2 doit donc aussi faire tourner un serveur SSH :

```bash
# Sur VM2 (Kali)
sudo apt install openssh-server -y
sudo systemctl enable --now ssh
ip a
```

Sur Kali, nous avons remarqué que le service SSH était déjà installé, mais désactivé par défaut (`preset: disabled`). Il a donc fallu l'activer. Une fois lancé, il écoute bien sur le port 22, et l'interface `eth0` de Kali a l'adresse `192.168.50.11`.

![Serveur SSH actif sur Kali](captures/tp1-ssh/04b-ssh-kali-actif.png)

### Génération de la paire de clés (VM1)

```bash
ssh-keygen -t ed25519
```

Ed25519 est plus récent, plus court et plus rapide que RSA, avec un niveau de sécurité équivalent ou supérieur.

![Génération des clés](captures/tp1-ssh/05-ssh-keygen.png)

### Vérification de la présence du fichier et de son contenu

```bash
ls -l ~/.ssh
cat ~/.ssh/id_ed25519.pub
```

![Clé publique](captures/tp1-ssh/06-cle-publique.png)

### Envoi de la clé publique vers le répertoire home du client Linux (depuis VM1)

`scp` (Secure Copy) copie un fichier à travers une connexion SSH chiffrée :

```bash
scp ~/.ssh/id_ed25519.pub kali@192.168.50.11:/home/kali/
```

![Envoi de la clé avec scp](captures/tp1-ssh/07a-scp-cle.png)

### Vérification de la présence de la clé et installation (sur VM2)

```bash
ls -l /home/kali/id_ed25519.pub
```

La clé est arrivée dans le répertoire home, mais SSH ne la prend en compte que si elle se trouve dans `~/.ssh/authorized_keys`, avec des permissions strictes :

```bash
mkdir -p ~/.ssh
cat ~/id_ed25519.pub >> ~/.ssh/authorized_keys
chmod 700 ~/.ssh
chmod 600 ~/.ssh/authorized_keys
cat ~/.ssh/authorized_keys
```

`>>` **ajoute** la clé à la fin du fichier sans effacer les autres (un seul `>` écraserait le fichier). Les permissions `700` et `600` sont obligatoires : si d'autres utilisateurs peuvent modifier ces fichiers, le serveur SSH refuse la clé par sécurité.

![Clé installée sur le client](captures/tp1-ssh/07-authorized-keys.png)

> **Alternative :** la commande `ssh-copy-id kali@192.168.50.11` fait tout cela en une seule étape (copie, création de `~/.ssh`, ajout dans `authorized_keys`, permissions, sans doublon).

### Test : connexion sans mot de passe

```bash
# Depuis VM1
ssh kali@192.168.50.11
```

![Connexion sans mot de passe](captures/tp1-ssh/08-connexion-sans-mot-de-passe.png)

**Observation :** cette fois, la connexion s'ouvre directement, sans demander de mot de passe. C'est la paire de clés qui prouve notre identité : Kali vérifie que la clé privée de Pentester correspond à la clé publique qu'on a ajoutée dans son `authorized_keys`.

---

## 4. Tunnel SSH

Un tunnel SSH fait passer un autre protocole (HTTP, MySQL, FTP…) **à l'intérieur** de la connexion SSH chiffrée. Seul le port 22 a besoin d'être ouvert.

```
Navigateur Windows ──► localhost:1024 ══════ tunnel SSH (port 22, chiffré) ══════► VM1 ──► localhost:80 (Apache)
```

### Principe de la commande

```
ssh -L  port_local : hôte_destination : port_destination   utilisateur@serveur
```

« Ouvre `port_local` sur **ma** machine. Tout ce qui y entre est transporté par SSH jusqu'à `serveur`, qui le livre à `hôte_destination`, sur `port_destination`. »

Ce qui nous a le plus posé problème au début, c'est le `localhost` : `hôte_destination` est lu **par le serveur**, donc `localhost` désigne le serveur lui-même, pas notre machine. Quant au port local, c'est l'**entrée du tunnel** : le navigateur ou le client MariaDB ne savent pas parler SSH, ils se connectent juste à ce port sur leur propre machine, et c'est SSH qui s'occupe du reste.

### Préparation du serveur (VM1)

```bash
sudo adduser mame
sudo apt install apache2 -y
sudo systemctl enable apache2
sudo systemctl start apache2
```

**Problème rencontré :** Apache refusait de démarrer, avec l'erreur `(98)Address already in use: could not bind to address 0.0.0.0:80`. Le port 80 était donc déjà utilisé par un autre programme, et un port ne peut être utilisé que par un seul service à la fois. Nous avons cherché lequel :

```bash
sudo ss -tlnp | grep :80
```

C'était **Nginx**, un autre serveur web resté installé depuis le module d'administration réseau de l'an passé. Nous l'avons arrêté et désactivé, puis relancé Apache :

```bash
sudo systemctl stop nginx
sudo systemctl disable nginx
sudo systemctl start apache2
sudo systemctl status apache2
```

Apache est alors passé à `active (running)`. Pour reconnaître facilement le site servi par la VM, nous avons mis une page personnelle dans `/var/www/html`.

![Apache actif après l'arrêt de Nginx](captures/tp1-ssh/08b-apache-actif.png)

### Tunnel vers le serveur web (depuis PowerShell sous Windows)

Pour bien voir l'effet du tunnel, nous avons fait le test en trois temps.

**1. Sans tunnel :** dans le navigateur de Windows, `http://localhost:1024` donne une erreur, ce qui est normal puisque rien n'écoute sur le port 1024 de Windows.

**2. Tunnel ouvert :**

```bash
ssh -L 1024:localhost:80 mame@192.168.1.7
```

On laisse cette fenêtre ouverte, puis on recharge `http://localhost:1024` : cette fois, c'est le site de VM1 qui s'affiche, alors qu'on a tapé une adresse de Windows.

```
Navigateur Windows ──► localhost:1024 ══ tunnel SSH (port 22, chiffré) ══► VM1 ──► localhost:80 (Apache)
```

![Site de VM1 affiché via le tunnel](captures/tp1-ssh/09-tunnel-http.png)

**3. Tunnel fermé :** après un `exit` dans la session SSH, la page ne charge plus. Le port 1024 n'existait donc que grâce à la connexion SSH.

> **Remarque :** dans notre cas, Apache était aussi accessible sans tunnel, avec `http://192.168.1.7`. Ici, le tunnel sert donc surtout à **chiffrer** le trafic HTTP. Le test avec MariaDB, juste après, montre l'autre intérêt du tunnel : atteindre un service qui refuse les connexions venant de l'extérieur.

### Tunnel vers la base de données (depuis VM2)

Sur VM1, on installe MariaDB et on crée un utilisateur de test :

```bash
sudo apt install mariadb-server -y
sudo mariadb -e "CREATE USER 'tp'@'localhost' IDENTIFIED BY 'tp2026'; GRANT ALL ON *.* TO 'tp'@'localhost'; FLUSH PRIVILEGES;"
```

On vérifie sur quelle adresse MariaDB écoute :

```bash
sudo ss -tlnp | grep 3306
```

Résultat : `127.0.0.1:3306`. Par défaut, MariaDB n'écoute que sur l'adresse locale, donc seuls les programmes qui tournent sur VM1 peuvent s'y connecter.

![MariaDB n'écoute qu'en local](captures/tp1-ssh/09b-mariadb-ecoute-local.png)

**1. Sans tunnel**, depuis VM2 :

```bash
sudo apt install mariadb-client -y
mariadb -h 192.168.50.254 -u tp -p --connect-timeout=5
```

Résultat : `ERROR 2002 (HY000): Can't connect to server on '192.168.50.254' (110)`. Le code 110 veut dire que le délai de connexion est dépassé : on n'arrive pas à joindre le port 3306 de VM1 depuis l'extérieur. Nous avons compris plus tard, pendant le TP 2, que le pare-feu **ufw** de VM1 était actif et n'autorisait que les ports 22, 80 et 443 : il rejetait donc ces paquets sans répondre. Seul le tunnel, qui passe par le port 22, pouvait arriver jusqu'à MariaDB.

**2. Avec tunnel :**

```bash
ssh -f -N -L 3308:localhost:3306 mame@192.168.50.254
mariadb -h 127.0.0.1 -P 3308 -u tp -p
```

`-f` passe SSH en arrière-plan, et `-N` ouvre le tunnel sans lancer de shell. Le client MariaDB se connecte à `127.0.0.1:3308`, c'est-à-dire à l'entrée du tunnel sur VM2 ; VM1 livre ensuite la requête à son propre port 3306.

> **Remarque :** notre premier essai sur le port 3307 a échoué (`bind [127.0.0.1]:3307: Address already in use`), parce qu'un tunnel lancé plus tôt en arrière-plan occupait déjà ce port. Comme le port local est au choix, nous avons simplement pris 3308.

Cette fois, la connexion fonctionne : on arrive sur le prompt `MariaDB [(none)]>`, et `SHOW DATABASES;` affiche les bases du serveur.

![Refus sans tunnel, puis connexion MariaDB via le tunnel](captures/tp1-ssh/10-tunnel-mariadb.png)

Pour fermer le tunnel en arrière-plan :

```bash
pkill -f "ssh -f -N -L"
```

---

## Conclusion

Ce TP nous a permis de voir trois utilisations de SSH. D'abord, il sert à administrer une machine à distance avec une session entièrement chiffrée, mot de passe compris. Ensuite, on peut remplacer le mot de passe par une paire de clés : la clé privée reste sur la machine qui se connecte, et seule la clé publique est copiée dans le `authorized_keys` du serveur. C'est plus pratique, puisqu'on ne tape plus de mot de passe, et plus sûr.

Enfin, et c'est la partie qui nous a demandé le plus de réflexion, le tunnel SSH permet de faire passer d'autres protocoles dans la connexion chiffrée, en utilisant seulement le port 22. Avec Apache, il a chiffré du trafic HTTP qui passait en clair. Avec MariaDB, il nous a permis d'atteindre un service qui refusait les connexions extérieures, car c'est le serveur lui-même qui livre la requête en local. Les problèmes rencontrés (ports 80 et 3307 déjà occupés) nous ont aussi montré qu'un port ne peut servir qu'à un seul service à la fois.
