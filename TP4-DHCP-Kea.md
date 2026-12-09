# TP 4 — Serveur DHCP Kea : réservation, cycle DORA, MySQL et API REST

| | |
|---|---|
| **Étudiant** | Falilou DIOUF |
| **Classe** | L3 GLSI A |
| **Module** | Services Réseaux Avancés |
| **Enseignant** | Dr Keba GUEYE |
| **Établissement** | École Supérieure Polytechnique de Dakar (ESP), Département Génie Informatique |
| **Année** | 2026-2027 |

**Objectif :** installer et configurer le serveur DHCP **Kea**, observer l'attribution d'une adresse avec Wireshark, réserver une adresse à une machine par son adresse MAC, puis stocker les baux dans **MySQL** et les consulter par l'**API REST** de Kea.

**Énoncé (TP du 3 décembre) :**

1. Installer `kea-dhcp4-server` et configurer un subnet avec pool d'adresses et une réservation par adresse MAC.
2. Valider la syntaxe (`kea-dhcp4 -t`) puis redémarrer le service.
3. Depuis un poste client, provoquer une demande d'adresse et observer le cycle DORA avec Wireshark (filtre `bootp`).
4. Vérifier que le poste dont le MAC est réservé reçoit systématiquement l'adresse fixée.
5. Basculer le backend vers MySQL (`kea-admin db-init`) et interroger les baux actifs via l'API REST (`lease4-get-all`).

## Environnement

| Machine | Rôle | Système | Adresse sur le réseau du TP | Adresse MAC |
|---------|------|---------|-----------------------------|-------------|
| VM1 « Pentester » | Serveur DHCP Kea + MariaDB | Ubuntu 24.04 LTS, Kea 2.4.1, MariaDB 10.11 | `192.168.50.254` (fixe, carte `enp0s8`) | `08:00:27:eb:54:ee` |
| VM2 « Ethical-Hacker-Kali » | Client DHCP **avec réservation** + Wireshark | Kali Linux | `192.168.50.50` (réservée) | `08:00:27:4a:f3:6e` |
| Dell Precision 3571 | Hôte VirtualBox, client DHCP **sans réservation** | Windows 11 Professionnel | `192.168.50.100` (prise dans la plage) | `0a:00:27:00:00:08` |

```
            Réseau privé hôte VirtualBox 192.168.50.0/24
   ┌───────────────────────┬─────────────────────────┬───────────────────────┐
VM1 « Pentester »        VM2 « Kali »              Dell (Windows, hôte)
serveur Kea (enp0s8)     réservation MAC → .50     plage .100 à .200 → .100
192.168.50.254
   │
   └── MariaDB (base kea) + kea-ctrl-agent (API REST sur 127.0.0.1:8000)
```

> **Rappel :** DHCP (*Dynamic Host Configuration Protocol*) donne automatiquement à chaque machine son adresse IP, son masque, sa passerelle et ses serveurs DNS. Il fonctionne en **UDP** : le serveur écoute sur le **port 67**, le client sur le **port 68**. L'adresse est **prêtée** pour une durée limitée : c'est le **bail** (*lease*). **Kea** est le serveur DHCP moderne de l'ISC (Internet Systems Consortium) : sa configuration est en **JSON**, il peut ranger ses baux dans un fichier ou dans une base de données, et il se pilote par une API.

> **Adaptations par rapport à la séance de cours :**
> - En cours, la configuration utilisait la carte `enp0s3` et le réseau `192.168.10.0/24`. Chez nous, `enp0s3` est la carte en **mode pont sur le Wi-Fi de la maison**. Y lancer un serveur DHCP « autoritaire » serait dangereux : il entrerait en concurrence avec celui de la box et pourrait couper le réseau de toute la maison. Nous avons donc utilisé la deuxième carte, `enp0s8`, branchée sur le **réseau privé hôte** de VirtualBox (`192.168.50.0/24`), partagé avec Kali et le Dell. La plage et les options du cours ont été gardées, adaptées à ce réseau.
> - La base MySQL `kea` avait déjà été créée et initialisée pendant la séance du 3 décembre. Pour suivre l'ordre de l'énoncé, nous avons d'abord fait tourner Kea avec ses baux dans un **fichier** (`memfile`), puis nous avons **basculé vers MySQL** à l'étape 5.

---

## Partie 0 — État des lieux et préparation

Avant de commencer, nous avons vérifié ce qui restait de la séance de cours :

| Élément | État constaté |
|---------|---------------|
| Paquets `kea-dhcp4-server`, `kea-admin`, `mariadb-server` | Installés (Kea **2.4.1**) |
| Base `kea` et utilisateur `kea` | Créés, **58 tables**, schéma version **19.0** |
| Service `kea-dhcp4-server` | **En échec** au démarrage de la VM |
| Port 67 | Occupé par un **autre** serveur : `dhcpd` (ISC DHCP) |

### 1. Un ancien serveur ISC DHCP occupait le port 67

`ss -lunp` montrait que le port 67 était tenu par `dhcpd`, l'ancien serveur **ISC DHCP**, installé lors d'un précédent travail sur la même carte `enp0s8`. Sa configuration :

![Ancienne configuration ISC DHCP](captures/tp4-dhcp-kea/06c-ancien-dhcpd-conf.png)

On y retrouve déjà les mêmes notions que dans Kea, avec une autre syntaxe : une plage (`range 192.168.50.10 192.168.50.50`) et une **réservation par adresse MAC** pour le Dell (`host client-vip { hardware ethernet ...; fixed-address 192.168.50.100; }`). C'est d'ailleurs ce serveur qui avait donné à Kali son ancienne adresse `192.168.50.11`.

L'ISC a **arrêté la maintenance d'ISC DHCP fin 2022** : Kea est son successeur officiel. Deux serveurs DHCP ne pouvant pas partager le port 67, nous avons arrêté l'ancien et désactivé son démarrage automatique :

```bash
sudo systemctl disable --now isc-dhcp-server
systemctl is-active isc-dhcp-server; sudo ss -lunp | grep ':67 ' || echo "port 67 libre"
```

![Arrêt d'ISC DHCP](captures/tp4-dhcp-kea/01-arret-isc-dhcp.png)

### 2. Pas d'autre serveur DHCP sur le réseau

VirtualBox peut lui aussi distribuer des adresses sur un réseau privé hôte. Nous avons vérifié dans **Fichier > Outils > Gestionnaire de réseau** que son serveur DHCP est bien **désactivé** : sinon, deux serveurs répondraient aux clients.

![Serveur DHCP de VirtualBox désactivé](captures/tp4-dhcp-kea/02-virtualbox-dhcp-desactive.png)

---

## Partie 1 — Subnet, pool d'adresses et réservation MAC

Nous avons sauvegardé la configuration du cours (`kea-dhcp4.conf.mysql-cours`), puis écrit la nouvelle dans `/etc/kea/kea-dhcp4.conf` :

```json
{
  "Dhcp4": {
    "interfaces-config": {
      "interfaces": [ "enp0s8" ]
    },

    "lease-database": {
      "type": "memfile",
      "persist": true,
      "name": "/var/lib/kea/kea-leases4.csv"
    },

    "valid-lifetime": 3600,
    "renew-timer": 900,
    "rebind-timer": 1800,

    "authoritative": true,

    "subnet4": [
      {
        "id": 1,
        "subnet": "192.168.50.0/24",

        "pools": [
          { "pool": "192.168.50.100 - 192.168.50.200" }
        ],

        "option-data": [
          { "name": "routers", "data": "192.168.50.254" },
          { "name": "domain-name-servers", "data": "1.1.1.1, 8.8.8.8" },
          { "name": "domain-name", "data": "glsi.local" }
        ],

        "reservations": [
          {
            "hw-address": "08:00:27:4a:f3:6e",
            "ip-address": "192.168.50.50",
            "hostname": "kali"
          }
        ]
      }
    ]
  }
}
```

| Paramètre | Rôle |
|-----------|------|
| `interfaces` | Carte sur laquelle Kea écoute (`enp0s8`, le réseau privé hôte) |
| `lease-database` | Où sont rangés les baux : ici un fichier CSV (`memfile`) |
| `valid-lifetime` | Durée du bail : 3600 s (1 heure) |
| `renew-timer` (T1) | Après 900 s, le client demande à **renouveler** son bail auprès de son serveur |
| `rebind-timer` (T2) | Après 1800 s sans réponse, il s'adresse à **n'importe quel** serveur |
| `authoritative` | Kea est le **seul** serveur légitime du réseau : il refuse (NAK) les demandes d'adresses qui ne sont pas valables chez lui |
| `pools` | Plage d'adresses distribuées aux clients ordinaires : `.100` à `.200` |
| `option-data` | Passerelle, DNS et nom de domaine envoyés aux clients |
| `reservations` | La MAC de Kali reçoit **toujours** `192.168.50.50` |

L'adresse réservée `.50` est volontairement **en dehors de la plage** : ainsi, aucun autre client ne peut la recevoir par hasard.

Le fichier contiendra un mot de passe à l'étape 5 : nous l'avons rendu lisible seulement par `root` et par le groupe `_kea`, qui fait tourner le service.

```bash
sudo chown root:_kea /etc/kea/kea-dhcp4.conf && sudo chmod 640 /etc/kea/kea-dhcp4.conf
```

![Configuration de Kea et droits du fichier](captures/tp4-dhcp-kea/03-config-kea.png)

---

## Partie 2 — Validation de la syntaxe et redémarrage

```bash
sudo -u _kea kea-dhcp4 -t /etc/kea/kea-dhcp4.conf
```

L'option `-t` vérifie la configuration **sans lancer** le serveur. Nous l'avons exécutée en tant qu'utilisateur `_kea`, comme le vrai service, pour vérifier aussi qu'il a le droit de lire le fichier. Résultat : le subnet est ajouté, Kea écoutera sur `enp0s8`, aucune erreur.

![Test de syntaxe](captures/tp4-dhcp-kea/04-test-syntaxe.png)

```bash
sudo systemctl restart kea-dhcp4-server && systemctl is-active kea-dhcp4-server
sudo journalctl -u kea-dhcp4-server -n 15 --no-pager
sudo ss -lunp | grep ':67 '
```

Le service est `active`, le journal se termine par `DHCP4_STARTED`, et c'est maintenant `kea-dhcp4` qui écoute sur `192.168.50.254:67`. On voit aussi que les baux sont lus depuis le fichier `/var/lib/kea/kea-leases4.csv`.

![Démarrage de Kea](captures/tp4-dhcp-kea/05-demarrage-kea.png)

---

## Partie 3 — Le cycle DORA observé avec Wireshark

Un client sans adresse obtient sa configuration en **quatre messages** :

| Message | De → vers | Sens |
|---------|-----------|------|
| **D**iscover | client `0.0.0.0` → diffusion `255.255.255.255` | « Y a-t-il un serveur DHCP ? » |
| **O**ffer | serveur → client | « Je te propose cette adresse et ces options » |
| **R**equest | client → diffusion | « J'accepte cette offre » (en diffusion, pour que les autres serveurs éventuels sachent que leur offre est refusée) |
| **A**ck | serveur → client | « Confirmé : l'adresse est à toi pour 3600 s » |

Kali était déjà configurée en DHCP (`ipv4.method: auto`) :

![Kali en DHCP automatique](captures/tp4-dhcp-kea/06-kali-dhcp-auto.png)

### 1. Premier essai : seulement Request et ACK (INIT-REBOOT)

En redémarrant la connexion de Kali (`nmcli connection down/up`), Wireshark n'affichait que **deux** messages : Request puis ACK. Kali se souvenait de l'adresse obtenue juste avant et demandait directement à la **reprendre**, sans Discover ni Offer. Cet état s'appelle **INIT-REBOOT**, et le journal de Kea le confirme :

```
DHCP4_INIT_REBOOT [hwtype=1 08:00:27:4a:f3:6e] ... client is in INIT-REBOOT state and requests address 192.168.50.50
```

### 2. Cycle complet avec un client DHCP « neuf »

Pour voir les quatre messages, nous avons retiré la carte à NetworkManager et demandé une adresse avec `dhclient`, en lui donnant un fichier de baux **vide** : n'ayant aucun bail à reprendre, il repart de zéro.

```bash
sudo nmcli device disconnect eth0 && sudo ip addr flush dev eth0
sudo dhclient -v -lf /tmp/bail-vide.leases eth0
```

Wireshark (filtre `bootp`) affiche les quatre messages, qui portent tous le **même Transaction ID** (`0xf22c8452`) : c'est ce numéro qui relie les messages d'une même demande. La sortie de `dhclient -v`, au premier plan, montre les mêmes étapes et se termine par `bound to 192.168.50.50`.

![Cycle DORA dans Wireshark et dhclient](captures/tp4-dhcp-kea/07-wireshark-dora.png)

> **À propos du filtre :** depuis Wireshark 3.0, le protocole est nommé `dhcp` ; l'ancien nom `bootp` demandé par l'énoncé reste accepté. DHCP est en effet une extension de **BOOTP**, un protocole plus ancien : c'est pour ça que Wireshark affiche « Message type: Boot Reply » et « Bootp flags ».

Détail de l'**Offer** :

![Détail de l'Offer](captures/tp4-dhcp-kea/08-wireshark-offer-detail.png)

| Champ / option | Valeur | Origine dans la config |
|----------------|--------|------------------------|
| Your (client) IP address | `192.168.50.50` | Réservation de la MAC de Kali |
| Option 1 — Subnet Mask | `255.255.255.0` | Subnet `/24` |
| Option 3 — Router | `192.168.50.254` | `routers` |
| Option 6 — Domain Name Server | `1.1.1.1`, `8.8.8.8` | `domain-name-servers` |
| Option 12 — Host Name | `kali` | `hostname` de la réservation |
| Option 15 — Domain Name | `glsi.local` | `domain-name` |
| Option 51 — Lease Time | 3600 s | `valid-lifetime` |
| Option 54 — Server Identifier | `192.168.50.254` | Adresse du serveur |
| Options 58 / 59 — T1 / T2 | 900 s / 1800 s | `renew-timer` / `rebind-timer` |

Kali a bien reçu son adresse :

![Adresse obtenue par Kali](captures/tp4-dhcp-kea/09-kali-adresse-obtenue.png)

Côté serveur, le journal et le fichier des baux racontent toute la séquence : `LEASE_ADVERT` (l'Offer), `LEASE_ALLOC` (l'Ack), puis `DHCP4_RELEASE` quand Kali a rendu son adresse avec `dhclient -r`. Le fichier CSV montre le fonctionnement du `memfile` : Kea **ajoute une ligne** à chaque changement ; après le *release*, la durée passe à 0 et l'état à 2 (« récupérée »). On y voit aussi le Dell, qui a reçu `192.168.50.100`, la première adresse de la plage.

![Journal de Kea et fichier des baux](captures/tp4-dhcp-kea/10-serveur-bail.png)

---

## Partie 4 — La réservation donne toujours la même adresse

### 1. Trois demandes de suite

Kali a demandé une adresse trois fois de suite, en rendant son bail entre chaque demande (`dhclient -r`) :

![Trois fois la même adresse](captures/tp4-dhcp-kea/11-reservation-repetee.png)

Les trois réponses sont `DHCPACK of 192.168.50.50` : la MAC réservée reçoit **systématiquement** l'adresse fixée.

### 2. Comparaison avec un client sans réservation

Le Dell, dont la MAC n'est pas réservée, reçoit une adresse **prise dans la plage** (`192.168.50.100`) :

![Le Dell reçoit une adresse de la plage](captures/tp4-dhcp-kea/14-serveur-reservation.png)

### 3. Limite rencontrée : le test avec une autre MAC

Nous avons voulu prouver que la réservation est liée à **la MAC** et non à la machine, en donnant temporairement une autre MAC à Kali (`08:00:27:11:22:33`). Kali n'a alors reçu **aucune offre** :

![Aucune offre avec une MAC modifiée](captures/tp4-dhcp-kea/12-autre-mac-plage.png)

Ce n'est pas Kea qui bloque, mais **VirtualBox** : par sécurité, la carte virtuelle n'accepte que les trames correspondant à la MAC déclarée dans la configuration de la VM, ce qui empêche une VM d'usurper l'adresse d'une autre. Le test aurait demandé de changer la MAC **dans les paramètres VirtualBox** de la VM. La comparaison Kali / Dell ci-dessus montre déjà la différence entre client réservé et client ordinaire.

---

## Partie 5 — Bascule vers MySQL et API REST

### 1. La base MySQL (préparée en cours)

Pendant la séance, la base avait été créée puis initialisée avec les tables de Kea :

```sql
CREATE DATABASE kea;
CREATE USER 'kea'@'localhost' IDENTIFIED BY '********';
GRANT ALL ON kea.* TO 'kea'@'localhost';
SET GLOBAL log_bin_trust_function_creators = 1;
FLUSH PRIVILEGES;
```

```bash
sudo kea-admin db-init mysql -u kea -p '********' -n kea
```

> **Pourquoi `log_bin_trust_function_creators` ?** `kea-admin db-init` crée, en plus des tables, des **déclencheurs** (*triggers*) et des **procédures** qui tiennent à jour des statistiques sur les baux. Quand la journalisation binaire de MariaDB est active, un utilisateur ordinaire comme `kea` n'a pas le droit d'en créer, sauf si cette variable vaut 1. `SET GLOBAL` ne dure que jusqu'au prochain redémarrage de MariaDB : ce n'est pas gênant, car ce réglage ne sert qu'au moment du `db-init`.

La base contient bien les **58 tables** de Kea :

![Base kea prête](captures/tp4-dhcp-kea/15-base-mysql-prete.png)

### 2. Nouvelle configuration

Par rapport à la partie 1, trois blocs changent ou s'ajoutent :

```json
"lease-database": {
  "type": "mysql",
  "name": "kea",
  "user": "kea",
  "password": "********",
  "host": "127.0.0.1",
  "port": 3306
},

"control-socket": {
  "socket-type": "unix",
  "socket-name": "/run/kea/kea4-ctrl-socket"
},

"hooks-libraries": [
  { "library": "/usr/lib/x86_64-linux-gnu/kea/hooks/libdhcp_lease_cmds.so" }
],
```

| Bloc | Rôle |
|------|------|
| `lease-database` | Les baux sont maintenant rangés dans la base MySQL `kea` |
| `control-socket` | Kea accepte des **commandes** par un fichier socket local, que l'agent de l'API utilisera |
| `hooks-libraries` | Le module `lease_cmds` ajoute les commandes de gestion des baux, dont `lease4-get-all` |

Avec Kea 2.4.1 (Ubuntu 24.04), le support de MySQL est **intégré** au serveur : il n'y a pas besoin de charger la bibliothèque `libdhcp_mysql.so` utilisée dans certaines configurations, qui n'existe qu'à partir de Kea 2.6.

![Configuration MySQL](captures/tp4-dhcp-kea/16-config-mysql.png)

### 3. Deux problèmes de connexion à MySQL

**Problème 1 — Kea plantait au démarrage de la VM.** Le journal du cours montrait `Can't connect to local MySQL server through socket '/var/run/mysqld/mysqld.sock' (2)`. Le code **2** veut dire « fichier introuvable » : Kea démarrait **avant** MariaDB. Nous avons ajouté une règle d'ordre de démarrage à systemd :

```ini
# /etc/systemd/system/kea-dhcp4-server.service.d/apres-mariadb.conf
[Unit]
After=mariadb.service
Wants=mariadb.service
```

**Problème 2 — permission refusée.** Avec `"host": "localhost"`, la même erreur revenait, mais avec le code **13**, « permission refusée » :

![Erreur de connexion par le socket](captures/tp4-dhcp-kea/17a-erreur-socket.png)

Avec `localhost`, le client MySQL ne passe pas par le réseau mais par le **fichier socket** de MariaDB. Or, sur Ubuntu, Kea est confiné par **AppArmor**, qui limite les fichiers qu'un service a le droit d'ouvrir. Le journal du noyau le confirme : le profil `kea-dhcp4` a refusé (`DENIED`) l'accès à `run/mysqld/mysqld.sock`.

![Refus d'AppArmor](captures/tp4-dhcp-kea/17b-apparmor.png)

La solution a été d'écrire `"host": "127.0.0.1"` : Kea se connecte alors par **TCP sur le port 3306**, ce que son profil AppArmor autorise. Le service démarre : `opening MySQL lease database: host=127.0.0.1`, puis `DHCP4_STARTED`. On voit aussi que le module `lease_cmds` est chargé et que le socket de commande est ouvert.

![Kea démarré avec MySQL](captures/tp4-dhcp-kea/17-demarrage-mysql.png)

### 4. Les baux dans MySQL

Après un renouvellement sur le Dell (`ipconfig /renew`) et sur Kali, la table `lease4` contient les deux baux :

```bash
sudo mysql kea -e "SELECT INET_NTOA(address) AS ip, HEX(hwaddr) AS mac, hostname, expire FROM lease4;"
```

![Baux dans MySQL](captures/tp4-dhcp-kea/18-baux-dans-mysql.png)

MySQL range l'adresse IP comme un **nombre** (d'où `INET_NTOA` pour la rendre lisible) et la MAC en binaire (d'où `HEX`). On retrouve Kali avec son adresse **réservée** et le Dell avec une adresse de la **plage**.

### 5. L'API REST : kea-ctrl-agent

Le serveur DHCP ne parle pas HTTP : c'est un programme séparé, **`kea-ctrl-agent`**, qui reçoit les requêtes HTTP et les transmet au serveur par le socket de commande.

```
curl (client HTTP) ──HTTP 127.0.0.1:8000──► kea-ctrl-agent ──socket /run/kea/kea4-ctrl-socket──► kea-dhcp4 ──► MySQL
```

Nous l'avons installé (`apt install kea-ctrl-agent`) et configuré dans `/etc/kea/kea-ctrl-agent.conf` :

```json
{
  "Control-agent": {
    "http-host": "127.0.0.1",
    "http-port": 8000,
    "authentication": {
      "type": "basic",
      "realm": "kea-control-agent",
      "clients": [ { "user": "kea-api", "password": "********" } ]
    },
    "control-sockets": {
      "dhcp4": { "socket-type": "unix", "socket-name": "/run/kea/kea4-ctrl-socket" }
    }
  }
}
```

Pour la sécurité, l'API écoute **seulement sur `127.0.0.1`** (on ne peut l'appeler que depuis le serveur lui-même) et demande un **identifiant et un mot de passe** (authentification HTTP *basic*). L'agent est actif et écoute sur le port 8000 :

![kea-ctrl-agent actif](captures/tp4-dhcp-kea/19-ctrl-agent.png)

### 6. Interroger les baux actifs : lease4-get-all

```bash
curl -u kea-api:******** -H 'Content-Type: application/json' \
  -d '{"command": "lease4-get-all", "service": ["dhcp4"]}' http://127.0.0.1:8000/
```

Une commande Kea est un objet JSON : `command` donne l'action, et `service` indique à quel serveur l'agent doit la transmettre (`dhcp4`).

![Réponse de lease4-get-all](captures/tp4-dhcp-kea/20-api-lease4-get-all.png)

La réponse se termine par `"result": 0` (succès) et `"text": "2 IPv4 lease(s) found."`. Pour chaque bail, on retrouve l'adresse IP, la MAC (`hw-address`), le nom d'hôte, la durée (`valid-lft`), le moment du dernier échange (`cltt`, en secondes depuis 1970) et l'état (`0` = bail actif). Ce sont les mêmes informations que dans la table MySQL, mais obtenues **sans accéder à la base** : l'API permet d'administrer le serveur à distance, depuis un script ou une interface web.

---

## Problèmes rencontrés et solutions

| Problème | Cause | Solution |
|----------|-------|----------|
| Port 67 occupé par `dhcpd` | Ancien serveur ISC DHCP encore actif | `systemctl disable --now isc-dhcp-server` |
| Kea en échec au démarrage de la VM (erreur 2) | Kea démarrait avant MariaDB | Règle systemd `After=mariadb.service` |
| Connexion MySQL refusée (erreur 13) | AppArmor interdit à Kea le socket de MariaDB | `"host": "127.0.0.1"` (connexion TCP) |
| Wireshark ne montrait que Request / ACK | Le client reprenait son ancien bail (INIT-REBOOT) | `dhclient` avec un fichier de baux vide |
| Aucune offre avec une MAC modifiée | VirtualBox filtre les MAC non déclarées | Comparaison avec le Dell, client sans réservation |

## Comparaison ISC DHCP / Kea

| Critère | ISC DHCP (`dhcpd`) | Kea |
|---------|--------------------|-----|
| Format de configuration | Syntaxe propre (accolades et `;`) | JSON |
| Plage d'adresses | `range 192.168.50.10 192.168.50.50;` | `"pools": [ { "pool": "..." } ]` |
| Réservation MAC | `host x { hardware ethernet ...; fixed-address ...; }` | `"reservations": [ { "hw-address": ..., "ip-address": ... } ]` |
| Stockage des baux | Fichier texte uniquement | Fichier (`memfile`), MySQL ou PostgreSQL |
| Administration | Modifier le fichier puis redémarrer | API REST (commandes JSON) |
| Maintenance | Arrêtée fin 2022 | Activement maintenu |

## Conclusion

Ce TP nous a permis de mettre en place un serveur DHCP complet avec Kea : une plage d'adresses pour les clients ordinaires, une réservation par adresse MAC, puis un stockage des baux dans MySQL consultable par une API REST. Avec Wireshark, nous avons vu concrètement les quatre messages du cycle DORA et le rôle de chaque option envoyée par le serveur ; nous avons aussi découvert qu'un client qui se souvient de son bail saute les deux premières étapes (INIT-REBOOT).

Le TP nous a surtout appris à diagnostiquer : un autre serveur occupait le port 67, Kea démarrait avant sa base de données, et AppArmor bloquait l'accès au socket de MariaDB. Dans chaque cas, ce sont les journaux (`journalctl`, `dmesg`) et les codes d'erreur (2 « introuvable », 13 « permission refusée ») qui ont permis de trouver la cause. Enfin, adapter la configuration du cours à notre réseau nous a rappelé qu'un serveur DHCP n'est jamais anodin : mal placé, il peut perturber tout un réseau.

## Annexe — Scripts utilisés

Les étapes 4 et 5 ont été automatisées avec de petits scripts, qui s'arrêtent avant chaque capture : [`scripts/tp4-dhcp-kea/`](scripts/tp4-dhcp-kea/).

| Script | Machine | Rôle |
|--------|---------|------|
| `k4.sh` | Kali | Trois demandes de suite, puis test avec une autre MAC |
| `s4.sh` | VM Ubuntu | Baux attribués selon le journal de Kea |
| `s5.sh` | VM Ubuntu | Bascule vers MySQL, installation de l'API et requête `lease4-get-all` |
