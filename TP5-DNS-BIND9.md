# TP 5 — Serveur DNS BIND9 : cache, zones, secondaire et sécurisation

| | |
|---|---|
| **Étudiant** | Falilou DIOUF |
| **Classe** | L3 GLSI A |
| **Module** | Services Réseaux Avancés |
| **Enseignant** | Dr Keba GUEYE |
| **Établissement** | École Supérieure Polytechnique de Dakar (ESP), Département Génie Informatique |
| **Année** | 2026-2027 |

**Objectif :** mettre en place le service DNS d'un petit réseau d'entreprise avec **BIND9** : un cache récursif, une zone directe et une zone inverse, l'intégration avec le serveur DHCP **Kea** du TP 4, un serveur **secondaire** qui prend le relais si le primaire tombe, et enfin la **sécurisation** (clé TSIG, version masquée, pare-feu, journaux). Ce TP réutilise aussi les services des TP précédents : SSH (TP 1) et noVNC (TP 2) sont désormais joints **par leur nom**.

**Énoncé (suite du TP DNS) :** domaine `groupeX.lab`, réseau `192.168.X.0/24` ; nous avons pris **X = 50**, le numéro de notre réseau privé hôte VirtualBox.

1. **Cache récursif** : BIND9 sur ns1 avec redirecteur et ACL limitée au LAN ; comparer le `Query time` de deux `dig` identiques.
2. **Zone directe** : SOA, NS, A (toutes les machines), CNAME (`ssh`, `novnc` → `srv-web`), MX, TXT ; valider avec `named-checkzone`, tester avec `dig`, se connecter par nom en SSH et en noVNC.
3. **Zone inverse** : PTR des machines fixes ; tester avec `dig -x`.
4. **Intégration Kea** : distribuer les serveurs DNS et le nom de domaine ; vérifier sur client1 puis `ping srv-web`.
5. **Secondaire** : ns2 avec `allow-transfer` et `notify` ; incrémenter le serial et vérifier la propagation ; tenter un AXFR depuis le client ; arrêter ns1 et vérifier que la résolution continue.
6. **Sécurisation** : TSIG pour le transfert de zone, masquer la version de BIND, filtrer le port 53 TCP/UDP, analyser les journaux.

## Environnement

| Nom DNS | Rôle | Machine | Système | Adresse |
|---------|------|---------|---------|---------|
| `gw` | Passerelle du réseau | VM1 « Pentester » | Ubuntu 24.04 LTS | `192.168.50.254` |
| `dhcp` | Serveur DHCP Kea (TP 4) | VM1 « Pentester » | Kea 2.4.1 | `192.168.50.5` |
| `ns1` | DNS **primaire** + cache récursif | VM1 « Pentester » | BIND 9.18.39 | `192.168.50.10` |
| `srv-web` (`ssh`, `novnc`, `www`, `mail`) | Serveur SSH (TP 1) et noVNC (TP 2) | VM1 « Pentester » | OpenSSH, noVNC | `192.168.50.20` |
| `ns2` | DNS **secondaire** | VM2 « Kali » | Kali Linux, BIND 9.20.31 | `192.168.50.11` (réservée dans Kea) |
| `client1` | Poste client | Dell Precision 3571 (hôte) | Windows 11 Professionnel | `192.168.50.30` (réservée dans Kea) |

Nous n'avions que deux machines virtuelles. VM1 joue donc quatre rôles, avec **quatre adresses sur la même carte** `enp0s8`. Chaque service écoute **seulement sur son adresse** : named sur `.10`, Kea sur `.5`, noVNC sur `.20`. Ainsi, chaque nom DNS correspond bien à un service précis, comme s'il s'agissait de machines différentes.

```
                 Réseau privé hôte VirtualBox 192.168.50.0/24
   ┌──────────────────────────────┬──────────────────────┬────────────────────┐
VM1 « Pentester » (enp0s8)       VM2 « Kali »           Dell (Windows)
  .254 gw    .5  dhcp (Kea)      .11 ns2 (secondaire)   .30 client1
  .10  ns1 (primaire + cache)          ▲
  .20  srv-web (SSH, noVNC)            │ transfert de zone (AXFR) signé TSIG
   │          └────────────────────────┘
   └── enp0s3 : pont Wi-Fi (accès Internet pour les redirecteurs 8.8.8.8 / 1.1.1.1)
```

> **Rappel :** le DNS (*Domain Name System*) traduit un nom (`srv-web.groupe50.lab`) en adresse IP, et inversement. Il fonctionne sur le **port 53**, en **UDP** pour les questions courtes et en **TCP** pour les gros échanges comme le transfert de zone. On distingue deux rôles :
> - un serveur **récursif** (ou cache) cherche la réponse pour le client, sur Internet si besoin, puis la garde en mémoire ;
> - un serveur **autoritaire** connaît lui-même la réponse, car il héberge la **zone**. Dans `dig`, on le reconnaît au drapeau **`aa`** (*authoritative answer*).
>
> ns1 joue les deux rôles. ns2 est seulement autoritaire.

Les fichiers de configuration complets sont versionnés dans [`config/tp5-dns-bind9/`](config/tp5-dns-bind9/). La clé TSIG n'y figure pas : c'est un secret.

---

## Partie 1 — Cache DNS récursif

### 1. Adresses de VM1

Nous avons ajouté les adresses `.5`, `.10` et `.20` à la carte `enp0s8` dans `/etc/netplan/50-cloud-init.yaml`, puis désactivé la gestion du réseau par cloud-init pour qu'elle n'écrase pas le fichier au redémarrage (`/etc/cloud/cloud.cfg.d/99-disable-network-config.cfg`).

```yaml
network:
  version: 2
  renderer: networkd
  ethernets:
    enp0s3:
      dhcp4: true
    enp0s8:
      addresses:
        - 192.168.50.254/24
        - 192.168.50.5/24
        - 192.168.50.10/24
        - 192.168.50.20/24
      dhcp4: no
```

![Les quatre adresses de enp0s8](captures/tp5-dns-bind9/01-adresses-enp0s8.png)

### 2. Configuration du cache : named.conf.options

```
acl "lan" {
    127.0.0.1;
    192.168.50.0/24;
};

options {
    directory "/var/cache/bind";

    listen-on { 127.0.0.1; 192.168.50.10; };
    listen-on-v6 { none; };

    recursion yes;
    allow-query { lan; };
    allow-recursion { lan; };

    forwarders { 8.8.8.8; 1.1.1.1; };
    forward only;

    dnssec-validation auto;
};
```

| Directive | Rôle |
|-----------|------|
| `acl "lan"` | Donne un nom à la liste des adresses de confiance (le serveur lui-même et notre réseau) |
| `listen-on` | named écoute seulement sur `.10` (son adresse de ns1) et en local |
| `recursion yes` + `allow-recursion { lan; }` | ns1 cherche les réponses pour les clients, mais **seulement pour ceux du LAN** : un serveur récursif ouvert à tous peut servir à des attaques par amplification |
| `forwarders` + `forward only` | Les questions sur Internet sont transmises à Google (`8.8.8.8`) et Cloudflare (`1.1.1.1`) au lieu de parcourir toute l'arborescence DNS depuis la racine |
| `dnssec-validation auto` | Vérifie les signatures DNSSEC des réponses reçues |

![named.conf.options](captures/tp5-dns-bind9/02-named-conf-options.png)

![named écoute sur 192.168.50.10:53](captures/tp5-dns-bind9/03-named-ecoute.png)

Le pare-feu `ufw` était déjà actif sur VM1. Nous avons ouvert le port 53 **seulement pour le LAN** :

```bash
sudo ufw allow from 192.168.50.0/24 to any port 53 proto udp
sudo ufw allow from 192.168.50.0/24 to any port 53 proto tcp
```

### 3. Effet du cache : le Query time

Nous avons lancé deux fois la même requête vers un nom extérieur :

```bash
dig @192.168.50.10 www.esp.sn
dig @192.168.50.10 www.esp.sn
```

![Deux requêtes identiques](captures/tp5-dns-bind9/04-cache-query-time.png)

| | 1re requête | 2e requête |
|---|---|---|
| Query time | **244 ms** | **1 ms** |
| TTL de la réponse | 86400 | 86364 |
| Origine | ns1 a interrogé `8.8.8.8` sur Internet | ns1 a répondu **depuis son cache** |

La deuxième réponse est environ 240 fois plus rapide. Le TTL a baissé de 36 secondes, le temps écoulé entre les deux requêtes : c'est le compte à rebours avant que ns1 n'oublie la réponse et redemande à Internet. Le drapeau `aa` est absent, car ns1 n'est **pas** autoritaire pour `esp.sn` : il ne fait que relayer.

### 4. L'ACL en action

Depuis VM1, nous avons envoyé une requête en prenant comme source l'adresse Wi-Fi de la machine (`dig -b`), qui n'est pas dans l'ACL, puis la même requête depuis Kali, qui est dans le LAN :

![Requête hors LAN : REFUSED](captures/tp5-dns-bind9/05a-acl-hors-lan-refuse.png)

![Requête depuis le LAN : réponse](captures/tp5-dns-bind9/05b-acl-lan-accepte.png)

Hors LAN, BIND **reçoit** la question mais répond `status: REFUSED`.

---

## Partie 2 — Zone directe groupe50.lab

### 1. Déclaration de la zone

Dans `/etc/bind/named.conf.local` :

```
zone "groupe50.lab" {
    type master;
    file "/etc/bind/db.groupe50.lab";
};
```

![named.conf.local](captures/tp5-dns-bind9/06-named-conf-local.png)

### 2. Le fichier de zone

```
$TTL 86400
@   IN  SOA  ns1.groupe50.lab. admin.groupe50.lab. (
             2026121601  ; serial (AAAAMMJJnn)
             3600        ; refresh : ns2 verifie toutes les heures
             900         ; retry   : nouvel essai apres 15 min si echec
             604800      ; expire  : ns2 abandonne la zone apres 7 jours sans ns1
             86400 )     ; TTL negatif : duree de cache d'un "n'existe pas"

; Serveurs de noms
@        IN  NS     ns1.groupe50.lab.
@        IN  NS     ns2.groupe50.lab.

; Serveur de mail (priorite 10)
@        IN  MX 10  mail.groupe50.lab.

; Texte libre
@        IN  TXT    "Groupe 50 - TP DNS BIND9 - L3 GLSI ESP Dakar"

; Machines (A)
gw       IN  A      192.168.50.254
dhcp     IN  A      192.168.50.5
ns1      IN  A      192.168.50.10
ns2      IN  A      192.168.50.11
srv-web  IN  A      192.168.50.20
mail     IN  A      192.168.50.20
client1  IN  A      192.168.50.30

; Alias (CNAME)
ssh      IN  CNAME  srv-web
novnc    IN  CNAME  srv-web
```

![Fichier de zone directe](captures/tp5-dns-bind9/07-zone-directe.png)

| Enregistrement | Signification |
|----------------|---------------|
| **SOA** (*Start Of Authority*) | La carte d'identité de la zone : le serveur primaire (`ns1`), l'adresse du responsable (`admin.groupe50.lab.` = `admin@groupe50.lab`, le premier point remplace le `@`) et les minuteries du secondaire |
| **NS** | Les serveurs qui font autorité pour la zone |
| **A** | Nom → adresse IPv4 |
| **CNAME** | Alias vers un autre nom. `ssh` et `novnc` désignent le **même serveur** que `srv-web` : si l'adresse de `srv-web` change, une seule ligne est à modifier |
| **MX** | Le serveur de mail du domaine, avec une priorité (le plus petit nombre est essayé en premier). Un MX doit pointer vers un nom qui a un enregistrement **A**, jamais vers un CNAME : c'est pour cela que nous avons créé `mail` en A plutôt qu'en alias |
| **TXT** | Texte libre. En pratique, il sert à SPF, DKIM ou à prouver la propriété d'un domaine |

Deux détails de syntaxe : `@` désigne le domaine lui-même (`groupe50.lab.`), et un nom qui **se termine par un point** est complet. Sans le point final, BIND ajoute le nom de la zone : `ns1.groupe50.lab` deviendrait `ns1.groupe50.lab.groupe50.lab.`

Le serial suit le format `AAAAMMJJnn` : la date, puis un numéro de version dans la journée.

### 3. Validation et tests

```bash
sudo named-checkzone groupe50.lab /etc/bind/db.groupe50.lab
sudo systemctl restart named
```

![named-checkzone : OK](captures/tp5-dns-bind9/08-checkzone-directe.png)

![dig A, NS et SOA](captures/tp5-dns-bind9/09-dig-a-ns-soa.png)

![dig CNAME, MX et TXT](captures/tp5-dns-bind9/10-dig-cname-mx-txt.png)

Les réponses portent le drapeau **`aa`** : cette fois, ns1 répond en tant qu'autorité de la zone. Pour `ssh.groupe50.lab`, `dig` renvoie d'abord le CNAME vers `srv-web.groupe50.lab.`, puis l'adresse de celui-ci (`192.168.50.20`).

### 4. Connexion par nom : SSH (TP 1) et noVNC (TP 2)

Depuis client1, nous nous sommes connectés en SSH avec le nom `ssh.groupe50.lab` au lieu de l'adresse IP :

![SSH par nom](captures/tp5-dns-bind9/11-ssh-par-nom.png)

Pour noVNC, nous avons fait écouter le proxy **sur l'adresse de srv-web** (`--listen 192.168.50.20:6080`), modifié en conséquence la ligne `@reboot` de la crontab qui le démarre, et ouvert le port 6080 au LAN :

```bash
sudo ufw allow from 192.168.50.0/24 to any port 6080 proto tcp
```

```
@reboot sleep 15 && /opt/noVNC/utils/novnc_proxy --vnc localhost:5902 --listen 192.168.50.20:6080 >> /home/falilou/novnc.log 2>&1
```

Le bureau distant s'ouvre alors dans le navigateur à l'adresse `http://novnc.groupe50.lab:6080/vnc.html` :

![noVNC par nom](captures/tp5-dns-bind9/12-novnc-par-nom.png)

---

## Partie 3 — Zone inverse

La zone inverse répond à la question contraire : quel est le **nom** de l'adresse `192.168.50.20` ? Son nom s'écrit avec les octets du réseau **à l'envers**, suivis de `in-addr.arpa` : `50.168.192.in-addr.arpa`. On lit de droite à gauche, comme les noms DNS, du plus général au plus précis.

```
zone "50.168.192.in-addr.arpa" {
    type master;
    file "/etc/bind/db.192.168.50";
};
```

```
$TTL 86400
@   IN  SOA  ns1.groupe50.lab. admin.groupe50.lab. (
             2026121601 3600 900 604800 86400 )

@     IN  NS   ns1.groupe50.lab.
@     IN  NS   ns2.groupe50.lab.

5     IN  PTR  dhcp.groupe50.lab.
10    IN  PTR  ns1.groupe50.lab.
11    IN  PTR  ns2.groupe50.lab.
20    IN  PTR  srv-web.groupe50.lab.
254   IN  PTR  gw.groupe50.lab.
```

![Zone inverse](captures/tp5-dns-bind9/13-zone-inverse.png)

Chaque **PTR** associe le dernier octet de l'adresse à un nom complet. Une adresse n'a qu'un seul nom « officiel » : `.20` pointe vers `srv-web`, pas vers ses alias. Nous n'avons pas mis de PTR pour client1, car c'est un poste client et non une machine fixe d'infrastructure.

```bash
sudo named-checkzone 50.168.192.in-addr.arpa /etc/bind/db.192.168.50
dig -x 192.168.50.20 +short
```

![named-checkzone de la zone inverse](captures/tp5-dns-bind9/14-checkzone-inverse.png)

![dig -x](captures/tp5-dns-bind9/15-dig-x.png)

La zone inverse sert surtout aux **journaux** (afficher des noms plutôt que des adresses) et à certains contrôles : par exemple, de nombreux serveurs de mail refusent un expéditeur dont l'adresse n'a pas de nom inverse.

---

## Partie 4 — Intégration avec Kea (TP 4)

Le serveur DHCP du TP 4 donne maintenant aux clients nos serveurs DNS et notre domaine. Extrait de `/etc/kea/kea-dhcp4.conf` (la partie base de données, avec son mot de passe, n'est pas reproduite) :

```json
"interfaces-config": {
  "interfaces": [ "enp0s8/192.168.50.5" ]
},
...
"option-data": [
  { "name": "routers",                "data": "192.168.50.254" },
  { "name": "domain-name-servers",    "data": "192.168.50.10, 192.168.50.11" },
  { "name": "domain-name",            "data": "groupe50.lab" },
  { "name": "domain-search",          "data": "groupe50.lab" },
  { "name": "dhcp-server-identifier", "data": "192.168.50.5" }
],
"reservations": [
  { "hw-address": "08:00:27:4a:f3:6e", "ip-address": "192.168.50.11", "hostname": "ns2" },
  { "hw-address": "0a:00:27:00:00:08", "ip-address": "192.168.50.30", "hostname": "client1" }
]
```

| Option (numéro) | Rôle |
|-----------------|------|
| `domain-name-servers` (6) | Les serveurs DNS du client, **dans l'ordre** : ns1 d'abord, ns2 si ns1 ne répond pas |
| `domain-name` (15) | Le domaine du client |
| `domain-search` (119) | Le suffixe ajouté aux noms courts : `ping srv-web` devient `ping srv-web.groupe50.lab` |
| `dhcp-server-identifier` (54) | L'adresse que le serveur DHCP annonce (`.5`, celle de `dhcp`) |

`"enp0s8/192.168.50.5"` force Kea à répondre **depuis l'adresse `.5`**, et non depuis la première adresse de la carte (`.254`).

```bash
sudo kea-dhcp4 -t /etc/kea/kea-dhcp4.conf
sudo systemctl restart kea-dhcp4-server
```

![Configuration Kea](captures/tp5-dns-bind9/16-kea-config.png)

![Test de syntaxe et redémarrage](captures/tp5-dns-bind9/17-kea-test-redemarrage.png)

Sur client1, après `ipconfig /release "Ethernet 2"` puis `ipconfig /renew "Ethernet 2"` (il faut donner le **nom de la carte**, pas son adresse) :

![ipconfig /all sur client1](captures/tp5-dns-bind9/18-client1-ipconfig.png)

On retrouve l'adresse réservée `192.168.50.30`, le suffixe DNS `groupe50.lab`, le serveur DHCP `192.168.50.5` et les deux serveurs DNS `.10` et `.11`. Le nom court fonctionne :

![ping srv-web](captures/tp5-dns-bind9/19-client1-ping-srv-web.png)

Kali reçoit de même l'adresse réservée de ns2 :

![Kali en 192.168.50.11](captures/tp5-dns-bind9/20-kali-ns2-adresse.png)

---

## Partie 5 — Serveur secondaire ns2

### 1. Sur ns1 : autoriser le transfert et prévenir ns2

```
zone "groupe50.lab" {
    type master;
    file "/etc/bind/db.groupe50.lab";
    allow-transfer { 192.168.50.11; };
    also-notify { 192.168.50.11; };
    notify yes;
};
```

La zone inverse a reçu les mêmes trois lignes.

| Directive | Rôle |
|-----------|------|
| `allow-transfer` | **Qui** a le droit de copier toute la zone : seulement ns2 |
| `notify yes` + `also-notify` | ns1 **prévient** ns2 dès que la zone change, au lieu d'attendre le `refresh` (1 heure) |

![allow-transfer sur ns1](captures/tp5-dns-bind9/21-ns1-allow-transfer.png)

### 2. Sur ns2 : installation et configuration

L'installation de BIND sur Kali a posé plusieurs problèmes, détaillés plus bas (clé de signature des dépôts, conflit de paquets, SSH cassé). Kali a provisoirement eu accès à Internet par VM1, grâce au routage et au NAT, accès retiré ensuite.

```
acl "lan" { 127.0.0.1; 192.168.50.0/24; };

options {
    directory "/var/cache/bind";
    listen-on { 127.0.0.1; 192.168.50.11; };
    listen-on-v6 { none; };
    recursion no;
    allow-query { lan; };
    allow-transfer { none; };
    dnssec-validation auto;
};
```

```
zone "groupe50.lab" {
    type secondary;
    primaries { 192.168.50.10; };
    file "/var/cache/bind/db.groupe50.lab";
};

zone "50.168.192.in-addr.arpa" {
    type secondary;
    primaries { 192.168.50.10; };
    file "/var/cache/bind/db.192.168.50";
};
```

- ns2 **n'a pas de fichier de zone écrit à la main** : il reçoit la zone de ns1 et la range dans `/var/cache/bind/`, où l'utilisateur `bind` a le droit d'écrire.
- `type secondary` et `primaries` sont les noms actuels de `type slave` et `masters` (BIND 9.20 sur Kali). Sur ns1, en 9.18, `type master` est encore accepté.
- `recursion no` : ns2 est **seulement autoritaire**. `allow-transfer { none; }` : personne ne peut copier la zone depuis ns2.

```bash
sudo named-checkconf
sudo systemctl enable --now named
```

![Configuration de ns2](captures/tp5-dns-bind9/22-ns2-config.png)

### 3. Le transfert initial

Dès son démarrage, ns2 a demandé les deux zones à ns1 :

![Transfer completed dans le journal de ns2](captures/tp5-dns-bind9/23-ns2-transfert-initial.png)

`Transfer completed` : 15 enregistrements pour la zone directe, 9 pour l'inverse, serial `2026121601`. ns2 répond alors avec le drapeau **`aa`**, au même titre que ns1 :

![ns2 répond en autorité](captures/tp5-dns-bind9/24-ns2-repond.png)

Le message `recursion requested but not available` est normal : c'est l'effet de `recursion no`. Les fichiers copiés dans `/var/cache/bind/` sont illisibles avec `cat` : BIND 9.20 les enregistre en **format binaire** (`raw`) pour les charger plus vite.

### 4. Incrémenter le serial et vérifier la propagation

Nous avons ajouté un alias `www` et passé le serial à `2026121602`, puis rechargé la zone **sans couper le service** :

```
www      IN  CNAME  srv-web
```

```bash
sudo named-checkzone groupe50.lab /etc/bind/db.groupe50.lab
sudo rndc reload groupe50.lab
```

![Serial 2026121602 sur ns1](captures/tp5-dns-bind9/25-ns1-serial-02.png)

ns2 ne recopie la zone **que si le serial a augmenté**. Une zone modifiée sans changer le serial ne serait jamais propagée.

**Premier essai : NOTIFY refusé.** Le journal de ns2 montrait :

![NOTIFY refusé](captures/tp5-dns-bind9/26a-notify-refuse.png)

`refused notify from non-primary: 192.168.50.254`. La carte `enp0s8` de VM1 porte quatre adresses. Pour envoyer un paquet, le système a choisi la **première**, `.254`. Or ns2 n'accepte les NOTIFY que de son primaire déclaré (`primaries { 192.168.50.10; }`). Cette protection empêche un inconnu de déclencher des transferts. Nous avons donc fixé l'adresse source des NOTIFY dans les options de ns1 :

```
    notify-source 192.168.50.10;
```

```bash
sudo rndc reconfig
sudo rndc notify groupe50.lab
```

ns2 a alors accepté le NOTIFY, comparé les serials, et récupéré la nouvelle version :

![Propagation du serial 2026121602](captures/tp5-dns-bind9/26-ns2-propagation.png)

### 5. Tentative d'AXFR depuis le client

Un transfert de zone (**AXFR**) donne la liste complète des machines et de leurs adresses, une carte du réseau idéale pour un attaquant. Depuis client1 :

```
nslookup
> server 192.168.50.10
> ls -d groupe50.lab
```

![AXFR refusé côté client](captures/tp5-dns-bind9/27-axfr-client-refuse.png)

![zone transfer denied dans le journal de ns1](captures/tp5-dns-bind9/27b-axfr-denied-log.png)

`Query refused` côté client, `zone transfer 'groupe50.lab/AXFR/IN' denied` côté serveur : seul ns2 (`.11`) est autorisé.

### 6. Panne de ns1

```bash
sudo systemctl stop named      # sur ns1
dig srv-web.groupe50.lab       # sur Kali
```

![Résolution par ns2 quand ns1 est arrêté](captures/tp5-dns-bind9/28-panne-ns1.png)

Le client essaie d'abord ns1 (`connection refused` : plus rien n'écoute sur le port 53), puis passe au serveur suivant de sa liste et obtient la réponse de **ns2** (`SERVER: 192.168.50.11`, drapeau `aa`). Sur Windows, après `ipconfig /flushdns` pour vider le cache local, `ping srv-web` fonctionne aussi :

![Résolution sur client1 quand ns1 est arrêté](captures/tp5-dns-bind9/28b-panne-ns1-windows.png)

ns2 continuerait à répondre tant que la zone n'a pas **expiré**, soit 604800 secondes (7 jours) sans contact avec ns1. Au-delà, il considérerait sa copie comme trop ancienne et cesserait de répondre pour la zone.

---

## Partie 6 — Sécurisation

### 1. TSIG : signer les transferts de zone

Jusqu'ici, ns1 autorisait le transfert **selon l'adresse IP** de ns2. Or une adresse IP peut être usurpée. Avec **TSIG** (*Transaction SIGnature*), ns1 et ns2 partagent une **clé secrète**, et chaque échange est **signé** avec elle (HMAC-SHA256). La clé elle-même ne circule jamais : seule la signature est transmise.

Sur ns1 :

```bash
sudo tsig-keygen -a hmac-sha256 transfert-ns1-ns2 | sudo tee /etc/bind/tsig-transfert.key > /dev/null
sudo chown root:bind /etc/bind/tsig-transfert.key
sudo chmod 640 /etc/bind/tsig-transfert.key
```

![Clé TSIG, secret masqué](captures/tp5-dns-bind9/29-tsig-cle-masquee.png)

Le fichier n'est lisible que par `root` et le groupe `bind`. Dans ce rapport, comme dans les captures, le secret est remplacé par des étoiles.

Toujours sur ns1, dans `named.conf.local`, la clé est incluse et exigée pour le transfert :

```
include "/etc/bind/tsig-transfert.key";

zone "groupe50.lab" {
    type master;
    file "/etc/bind/db.groupe50.lab";
    allow-transfer { key transfert-ns1-ns2; };
    also-notify { 192.168.50.11; };
    notify yes;
};
```

La clé a été copiée vers Kali **par SSH**, donc chiffrée, puis rangée avec les mêmes droits :

```bash
sudo cat /etc/bind/tsig-transfert.key | ssh kali@192.168.50.11 "cat > /tmp/tsig.key"     # sur ns1
sudo mv /tmp/tsig.key /etc/bind/tsig-transfert.key                                       # sur ns2
sudo chown root:bind /etc/bind/tsig-transfert.key && sudo chmod 640 /etc/bind/tsig-transfert.key
```

Sur ns2, le bloc `server` indique : « quand tu parles à ns1, signe avec cette clé ».

```
include "/etc/bind/tsig-transfert.key";

server 192.168.50.10 {
    keys { transfert-ns1-ns2; };
};
```

```bash
sudo rndc reconfig
sudo rndc retransfer groupe50.lab
```

![Transfert signé par TSIG](captures/tp5-dns-bind9/30-ns2-transfert-tsig.png)

Le journal indique `transferred serial 2026121602: TSIG 'transfert-ns1-ns2'`. Depuis Kali, la même demande échoue sans la clé et réussit avec :

```bash
dig @192.168.50.10 groupe50.lab AXFR
sudo dig -k /etc/bind/tsig-transfert.key @192.168.50.10 groupe50.lab AXFR
```

![AXFR sans clé puis avec clé](captures/tp5-dns-bind9/31-axfr-sans-cle-avec-cle.png)

Sans la clé, on obtient `Transfer failed`, alors que la demande vient de `.11`, l'adresse autorisée avant TSIG. Avec la clé, les 16 enregistrements arrivent, suivis d'une ligne `TSIG` qui contient la **signature** du message, et non le secret. On remarque aussi `(TCP)` : un transfert de zone passe toujours par TCP.

### 2. Masquer la version de BIND

N'importe qui peut demander sa version à un serveur BIND par une requête de classe **CHAOS**. Un attaquant s'en sert pour chercher les failles connues de cette version précise.

![Version et nom d'hôte visibles](captures/tp5-dns-bind9/32a-version-visible.png)

La version exacte (`9.18.39-0ubuntu0.24.04.9-Ubuntu`) et le nom de la machine étaient donnés. Dans les options de ns1 :

```
    version "non communiquee";
    hostname none;
    server-id none;
```

![Version masquée](captures/tp5-dns-bind9/32b-version-masquee.png)

### 3. Filtrer le port 53

Le port 53 était déjà ouvert pour le LAN (Partie 1). Nous avons ajouté un refus explicite pour tout le reste :

```bash
sudo ufw deny 53/udp
sudo ufw deny 53/tcp
```

![Règles ufw](captures/tp5-dns-bind9/33-ufw-port53.png)

ufw applique la **première règle qui correspond**. Les autorisations du LAN (règles 5 et 6) sont placées avant les refus (8 et 9), donc le LAN passe et le reste est bloqué. La politique par défaut d'ufw refuse déjà les connexions entrantes, mais la règle explicite documente l'intention et résiste à un changement de cette politique.

![Depuis Kali (LAN) : réponse](captures/tp5-dns-bind9/34a-filtrage-kali-ok.png)

![Depuis le Mac (hors LAN) : timeout](captures/tp5-dns-bind9/34b-filtrage-mac-bloque.png)

| Protection | Où elle agit | Ce que voit l'extérieur |
|------------|--------------|-------------------------|
| ACL BIND (`allow-query`) | Dans named, après réception | `REFUSED` : le serveur répond qu'il refuse (capture 05a) |
| Pare-feu ufw | Dans le noyau, **avant** named | `timed out` : le paquet est jeté, le serveur reste invisible |

Les deux protections se complètent : c'est la **défense en profondeur**. Si l'une est mal configurée, l'autre bloque encore.

### 4. Analyser les journaux

Par défaut, BIND ne note pas chaque requête. Nous avons activé le journal des requêtes le temps du test, puis envoyé depuis Kali une requête A, une requête PTR et un AXFR sans clé :

```bash
sudo rndc querylog on
sudo journalctl -u named --no-pager --since "15 min ago" | grep "192.168.50.11#" | grep -E "query:|denied"
sudo rndc querylog off
```

![Journal des requêtes de Kali](captures/tp5-dns-bind9/35-journaux.png)

| Ligne du journal | Interprétation |
|------------------|----------------|
| `192.168.50.11#35709/key transfert-ns1-ns2 ... IN SOA -SE(0)` | ns2 vérifie le serial de la zone inverse, en signant avec la clé TSIG |
| `query: srv-web.groupe50.lab IN A +E(0)K` | Requête normale : `+` récursion demandée, `E` EDNS, `K` cookie DNS |
| `query: 20.50.168.192.in-addr.arpa IN PTR` | La requête `dig -x 192.168.50.20` |
| `query: groupe50.lab IN AXFR -E(0)TK` puis `zone transfer ... denied` | Tentative de transfert sans clé, par TCP (`T`), refusée |

Le journal indique **qui** a demandé (adresse et port source), **quoi** (nom et type) et **ce qui a été refusé**. Une série de `AXFR denied` venant d'une même adresse est le signe qu'on cherche à cartographier le réseau.

Pendant le test, le journal montrait aussi le poste Windows (`.30`) :
- des requêtes `wpad.groupe50.lab` toutes les 15 secondes : Windows cherche automatiquement un proxy. Si un attaquant pouvait ajouter un enregistrement `wpad` à la zone, il détournerait le trafic web des postes, d'où l'intérêt de protéger les modifications de zone ;
- des noms Internet (autorités de certification, etc.) : c'est la preuve que le cache récursif de ns1 sert réellement les clients du LAN.

Nous avons désactivé le querylog après l'analyse, car il ralentit le serveur et remplit le disque.

---

## Répétition générale

Avant la démonstration, nous avons redémarré les deux machines virtuelles sans rien retoucher, puis vérifié que tout repart seul :

| Vérification | Résultat |
|--------------|----------|
| `systemctl is-active named kea-dhcp4-server ssh` sur ns1 | `active` ×3 |
| named en écoute | `192.168.50.10:53` |
| noVNC (crontab `@reboot`) en écoute | `192.168.50.20:6080` |
| Version de BIND | `"non communiquee"` |
| named sur ns2, `dig @192.168.50.11 www.groupe50.lab` | `active`, `192.168.50.20` |
| client1 : `ipconfig /renew`, `ping srv-web`, `ssh falilou@ssh.groupe50.lab`, noVNC par nom | OK |
| Accès Internet de Kali par VM1 | Fermé (routage désactivé) |

---

## Problèmes rencontrés et solutions

| Problème | Cause | Solution |
|----------|-------|----------|
| Fichier netplan écrasé | Configuration BIND collée par erreur dans `50-cloud-init.yaml` | Réécriture du YAML, vérification avec `netplan generate` |
| `dig` depuis Kali : `timed out` | ufw actif sans règle pour le port 53 | Ouverture du port 53 TCP/UDP pour `192.168.50.0/24` seulement |
| `ipconfig /release "192.168.50.30"` en échec | Windows attend le **nom de la carte** | `ipconfig /release "Ethernet 2"` |
| `apt update` en échec sur Kali | Système de 2023 : la clé de signature des dépôts Kali a changé depuis | Installation de la nouvelle clé `archive-keyring.gpg` depuis `archive.kali.org` |
| `dpkg` : `trying to overwrite legacy.so` | Le fichier est passé de `libssl3` à `openssl-provider-legacy` | `apt -o Dpkg::Options::="--force-overwrite" --fix-broken install` |
| SSH de Kali hors service après la mise à jour | `OpenSSL version mismatch` : sshd compilé pour OpenSSL 3.0, système passé en 3.6 | Mise à jour de `openssh-server` |
| `refused notify from non-primary: 192.168.50.254` | Les NOTIFY partaient de la première adresse de la carte | `notify-source 192.168.50.10;` sur ns1 |
| Kali gardait l'accès à Internet après l'installation | Le routage (`ip_forward=1`) restait activé, même après la suppression de la règle ufw | Suppression de `/etc/sysctl.d/99-routeur.conf` et `sysctl -w net.ipv4.ip_forward=0` |

## Récapitulatif des mécanismes de sécurité

| Menace | Protection mise en place |
|--------|--------------------------|
| Serveur récursif utilisé par des inconnus (amplification) | ACL `lan` sur `allow-query` et `allow-recursion` |
| Récupération de toute la zone (cartographie du réseau) | `allow-transfer` limité à ns2, puis à la clé TSIG |
| Usurpation de l'adresse IP de ns2 | Transfert signé par **TSIG** (HMAC-SHA256) |
| Faux NOTIFY | ns2 n'accepte que ceux de son primaire déclaré |
| Recherche de failles par version | `version "non communiquee"`, `hostname none`, `server-id none` |
| Accès au port 53 depuis l'extérieur | Règles ufw : LAN autorisé, reste refusé |
| Attaque non détectée | `rndc querylog` et analyse des journaux |
| Panne du serveur DNS | Secondaire ns2, distribué par DHCP comme 2e serveur |

## Conclusion

Ce TP nous a permis de construire le service DNS complet d'un petit réseau : ns1 sert à la fois de cache pour Internet et d'autorité pour `groupe50.lab`, avec ses zones directe et inverse. ns2 en garde une copie à jour et prend le relais quand ns1 tombe. Grâce à Kea, les clients reçoivent automatiquement ces serveurs et le suffixe du domaine, ce qui permet d'atteindre les services des TP précédents (SSH et noVNC) par leur nom.

Nous avons surtout compris les mécanismes qui relient les deux serveurs : le **serial** qui décide de la mise à jour, le **NOTIFY** qui la déclenche, et le **transfert de zone**, d'abord limité par adresse IP puis protégé par une clé TSIG. Le refus de NOTIFY venant de `.254` montre que ces protections fonctionnent vraiment : ns2 ne fait confiance qu'à son primaire déclaré.

Enfin, l'installation de BIND sur une Kali de 2023 nous a rappelé qu'une mise à jour de bibliothèque partagée (OpenSSL) peut casser d'autres services. Comme au TP 4, ce sont les journaux (`journalctl`) qui ont permis de trouver chaque cause.
