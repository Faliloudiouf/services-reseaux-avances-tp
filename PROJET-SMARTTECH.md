# Projet de mi-parcours — SMARTTECH INFORMATIQUE

| | |
|---|---|
| **Étudiants** | Falilou DIOUF et Mahuna Olympe ATCHATIN |
| **Classe** | L3 GLSI A |
| **Module** | Services Réseaux Avancés |
| **Enseignant** | Dr Keba GUEYE |
| **Établissement** | École Supérieure Polytechnique de Dakar (ESP), Département Génie Informatique |
| **Année** | 2026-2027 |

**Objectif :** configurer, sécuriser et dépanner les services réseau d’une entreprise (DHCP, DNS, accès distants et partages de fichiers), en utilisant des noms DNS.

**Livrables :** ce compte rendu, sa [version PDF](rapport/Rapport_SMARTTECH_DIOUF_ATCHATIN.pdf), les [fichiers de configuration](config/projet-smarttech/), le [script de la matrice](scripts/projet-smarttech/matrice.sh) et les [captures](captures/projet-smarttech/). Aucun mot de passe n’y figure.

## Sommaire

- [Introduction](#introduction)
- [Mission 1 — Diagnostic initial](#mission-1--diagnostic-initial)
- [Mission 2 — DHCP avec Kea](#mission-2--dhcp-avec-kea)
- [Mission 3 — DNS avec BIND9](#mission-3--dns-avec-bind9)
- [Mission 4 — Accès à distance](#mission-4--accès-à-distance)
- [Mission 5 — Utilisateurs, groupes et partages](#mission-5--utilisateurs-groupes-et-partages)
- [Mission 6 — Matrice des accès](#mission-6--matrice-des-accès)
- [Mission 7 — Un nouveau développeur arrive](#mission-7--un-nouveau-développeur-arrive)
- [Mission 8 — Fiches d’incidents](#mission-8--fiches-dincidents)
- [Conclusion](#conclusion)

---

## Introduction

SMARTTECH INFORMATIQUE est une entreprise fictive de 25 personnes, avec des postes Windows et Linux. Elle veut distribuer automatiquement ses paramètres réseau, utiliser des noms plutôt que des adresses, administrer ses machines à distance et partager des fichiers sans que tout le monde voie tout.

Les services étaient déjà installés. Notre travail a été de les vérifier, de les configurer, de les relier entre eux et de les dépanner. Nous avons suivi trois règles : **sauvegarder avant de modifier**, **tester la syntaxe avant de redémarrer**, et **accéder à chaque service par son nom DNS**.

### Organisation du binôme

| Membre | Travail principal |
|---|---|
| Falilou Diouf | Kea, zone directe, groupes et comptes, configuration Samba, tests sur les clients Windows et Linux, incidents |
| Mahuna Olympe Atchatin | Diagnostic du serveur, zone inverse, compte d’administration, dossiers et ACL, comptes Samba, journaux et pare-feu |

Nous étions dans deux endroits différents. Olympe s’est connecté au serveur en SSH à travers Tailscale, un VPN privé : aucun port du laboratoire n’a été ouvert sur Internet. Le DHCP ne traverse pas ce VPN, donc les tests des clients ont été faits sur place.

---

## Mission 1 — Diagnostic initial

*Relever l’état réel des machines, avant toute modification.*

### Inventaire des machines

| Machine | Système | Adresse relevée | Passerelle et DNS | Rôle |
|---|---|---|---|---|
| Serveur | Ubuntu 24.04.5 | Quatre adresses sur `enp0s8` : .254, .5, .10 et .20 | Sortie par le Wi-Fi, 192.168.1.1 | DHCP, DNS, SSH, VNC, Samba |
| PC Windows | Windows | 192.168.50.100/24, par DHCP | DNS .10 et .11 | Poste de la direction |
| Kali | Kali Linux | 192.168.50.11/24, réservée | DNS .10 et .11, domaine `groupe50.lab` | Client Linux |

Le masque est `255.255.255.0` partout sur le réseau du laboratoire.

![Système, adresses, routes et DNS du serveur](captures/projet-smarttech/m1-01-serveur-reseau.jpg)

*Figure 1. Système, adresses, routes et DNS du serveur*

![Adresse, DNS et services du poste Windows avant le projet](captures/projet-smarttech/m1-07-windows.jpg)

*Figure 2. Adresse, DNS et services du poste Windows avant le projet*

Relevé de Kali, fait en SSH avant toute modification :

```text
$ ip -4 -br a
eth0             UP             192.168.50.11/24

$ cat /etc/resolv.conf
search groupe50.lab
nameserver 192.168.50.10
nameserver 192.168.50.11
```

### Services et ports

![Les quatre services sont actifs, avec leurs ports d’écoute](captures/projet-smarttech/m1-02-services-et-ports.jpg)

*Figure 3. Les quatre services sont actifs, avec leurs ports d’écoute*

| Service | Port relevé | Observation |
|---|---|---|
| Kea DHCPv4 | UDP 67 sur .5 | Pas sur l’adresse prévue pour `srv-glsi` |
| BIND9 | TCP et UDP 53 sur .10 | Correct, limité au réseau du laboratoire |
| OpenSSH | TCP 22 | Écoute sur toutes les interfaces |
| Samba | TCP 445 | Écoute sur toutes les interfaces, filtré par le pare-feu |
| TigerVNC | TCP 5902, en local | Correct, il n’est pas exposé |
| noVNC | Aucun | **Ne tourne pas**, voir la fiche 5 |

### Pare-feu et journaux

![Règles du pare-feu et unités en échec au départ](captures/projet-smarttech/m1-03-parefeu.jpg)

*Figure 4. Règles du pare-feu et unités en échec au départ*

![Journal des quatre services depuis le démarrage : un seul avertissement, sans gravité](captures/projet-smarttech/m1-04-journaux.jpg)

*Figure 5. Journal des quatre services depuis le démarrage : un seul avertissement, sans gravité*

### Comparaison avec le plan proposé

| Paramètre | Plan de l’énoncé | Trouvé | Décision |
|---|---|---|---|
| Serveur DHCP | .10 | .5 | Passer en .10 |
| DNS distribué | .10 | .10 et .11 | Garder .10 seul |
| Domaine | `glsi.local` | `groupe50.lab` | Créer `glsi.local` |
| Plage | .100 à .200 | .100 à .200 | Garder |
| Passerelle | .1 | .254 | Garder, l’énoncé permet d’adapter |
| Poste Windows | Dynamique | Réservation cassée | Réserver .30, nom stable pour le RDP |

La réservation du poste Windows ne s’appliquait plus : l’adresse MAC de sa carte virtuelle avait changé, et une réservation dépend justement de la MAC.

![Architecture du laboratoire à la fin du projet](captures/projet-smarttech/schema-architecture.png)

*Figure 6. Architecture du laboratoire à la fin du projet*

### Sauvegarde

![Archive des configurations, conservée dans le dossier de root](captures/projet-smarttech/m1-05-sauvegarde.jpg)

*Figure 7. Archive des configurations, conservée dans le dossier de root*

---

## Mission 2 — DHCP avec Kea

*Donner automatiquement à chaque client une adresse, une passerelle, un DNS et un domaine.*

### Configuration commentée

Fichier complet, sans le mot de passe : [`kea-dhcp4.conf`](config/projet-smarttech/kea-dhcp4.conf).

![Configuration de Kea, mot de passe de la base masqué](captures/projet-smarttech/m2-01-kea-config.jpg)

*Figure 8. Configuration de Kea, mot de passe de la base masqué*

| Paramètre | Rôle |
|---|---|
| `interfaces` | Kea écoute seulement sur `enp0s8`, avec l’adresse de `srv-glsi` |
| `lease-database` | Les baux sont enregistrés dans une base MySQL locale |
| `valid-lifetime` | Un bail dure une heure, le client le renouvelle après 15 minutes |
| `pools` | Adresses dynamiques de .100 à .200 |
| `option-data` | Passerelle, DNS et domaine envoyés aux clients |
| `reservations` | Le poste Windows, reconnu par sa MAC, reçoit toujours .30 |

### Validation, puis redémarrage

```bash
sudo kea-dhcp4 -t /etc/kea/kea-dhcp4.conf
sudo systemctl restart kea-dhcp4-server
systemctl is-active kea-dhcp4-server; sudo ss -lunp | grep kea
```

Kea lit son fichier au démarrage. Avec une erreur dedans, il ne redémarre pas et plus aucun client ne reçoit d’adresse. Nous testons donc toujours le fichier avant.

![Test de la configuration : aucune ligne ERROR](captures/projet-smarttech/m2-02b-kea-test.jpg)

*Figure 9. Test de la configuration : aucune ligne ERROR*

![Kea est actif et écoute sur 192.168.50.10, port 67](captures/projet-smarttech/m2-02-kea-valide.jpg)

*Figure 10. Kea est actif et écoute sur 192.168.50.10, port 67*

### Baux des clients

```powershell
ipconfig /release "Ethernet 2"
ipconfig /renew "Ethernet 2"
Get-NetIPConfiguration -InterfaceAlias "Ethernet 2"
```

![Windows après renouvellement : adresse .30, passerelle et DNS corrects](captures/projet-smarttech/m2-03-bail-windows.jpg)

*Figure 11. Windows après renouvellement : adresse .30, passerelle et DNS corrects*

![Kali reçoit une adresse de la plage et le domaine glsi.local](captures/projet-smarttech/m2-04-bail-kali.jpg)

*Figure 12. Kali reçoit une adresse de la plage et le domaine glsi.local*

![Les attributions vues par le serveur](captures/projet-smarttech/m2-05-baux-serveur.jpg)

*Figure 13. Les attributions vues par le serveur*

| Paramètre distribué | Windows | Kali |
|---|---|---|
| Adresse | 192.168.50.30, réservée | 192.168.50.100, dynamique |
| Masque | 255.255.255.0 | 255.255.255.0 |
| Passerelle | 192.168.50.254 | 192.168.50.254 |
| DNS | 192.168.50.10 | 192.168.50.10 |
| Domaine de recherche | glsi.local | glsi.local |

### Réponses aux questions

### Quelle différence entre une adresse statique et une adresse dynamique ?

Une adresse statique est réglée à la main sur la machine et ne change pas. Une adresse dynamique est prêtée par le serveur DHCP, dans une plage, pour une durée limitée. La réservation est entre les deux : l’adresse vient du DHCP, mais elle reste toujours la même grâce à la MAC.

### Pourquoi distribuer le DNS interne par DHCP ?

Parce que seul notre BIND9 connaît `glsi.local`. Un DNS public ne trouverait pas `projets.glsi.local`. En passant par le DHCP, tous les postes reçoivent le bon serveur sans réglage à la main, et le domaine dans lequel chercher les autres machines.

### Quels risques avec un serveur DHCP non autorisé ?

Il peut répondre avant le vrai serveur et donner une fausse passerelle ou un faux DNS. Son propriétaire peut alors observer ou détourner le trafic. Il peut aussi créer des conflits d’adresses et couper le réseau.

---

## Mission 3 — DNS avec BIND9

*Remplacer les adresses par des noms, dans une zone que seul notre serveur connaît.*

| Nom complet | Type | Cible | Usage |
|---|---|---|---|
| srv-glsi.glsi.local | A | 192.168.50.10 | SSH, noVNC, nom principal du serveur |
| dns.glsi.local | A | 192.168.50.10 | Serveur DNS |
| dhcp.glsi.local | A | 192.168.50.10 | Serveur Kea |
| fichiers.glsi.local | A | 192.168.50.10 | Accès général aux partages |
| projets.glsi.local | A | 192.168.50.10 | Partage Projets |
| comptabilite.glsi.local | A | 192.168.50.10 | Partage Comptabilite |
| administratif.glsi.local | A | 192.168.50.10 | Partage Administratif |
| pc-direction.glsi.local | A | 192.168.50.30 | Poste Windows, pour le RDP |

### Zone directe, `/etc/bind/db.glsi.local`

```text
$TTL 86400
@   IN  SOA  dns.glsi.local. admin.glsi.local. (
             2026123001 3600 900 604800 86400 )
@              IN  NS  dns.glsi.local.
srv-glsi       IN  A   192.168.50.10
dns            IN  A   192.168.50.10
dhcp           IN  A   192.168.50.10
fichiers       IN  A   192.168.50.10
projets        IN  A   192.168.50.10
comptabilite   IN  A   192.168.50.10
administratif  IN  A   192.168.50.10
pc-direction   IN  A   192.168.50.30
```

### Zone inverse, `/etc/bind/db.192.168.50`

```text
$TTL 86400
@   IN  SOA  dns.glsi.local. admin.glsi.local. (
             2026123001 3600 900 604800 86400 )
@     IN  NS   dns.glsi.local.
10    IN  PTR  srv-glsi.glsi.local.
30    IN  PTR  pc-direction.glsi.local.
```

Le numéro `2026123001` est la version de la zone : il faut l’augmenter à chaque modification. Le point à la fin des noms est obligatoire, sinon BIND9 ajoute le domaine une deuxième fois. La zone est déclarée sans transfert autorisé, et BIND9 ne répond qu’au réseau du laboratoire.

![Vérification de la configuration et des deux zones, puis rechargement](captures/projet-smarttech/m3-01-zones-validees.jpg)

*Figure 14. Vérification de la configuration et des deux zones, puis rechargement*

### Tests sur les trois machines

```bash
sudo named-checkconf
sudo named-checkzone glsi.local /etc/bind/db.glsi.local
sudo named-checkzone 50.168.192.in-addr.arpa /etc/bind/db.192.168.50
sudo rndc reload
```

![Les huit noms et la résolution inverse, depuis le serveur](captures/projet-smarttech/m3-02-tests-serveur.jpg)

*Figure 15. Les huit noms et la résolution inverse, depuis le serveur*

![Les mêmes noms depuis Kali, avec le résolveur du système](captures/projet-smarttech/m3-03-tests-kali.jpg)

*Figure 16. Les mêmes noms depuis Kali, avec le résolveur du système*

![Les mêmes noms depuis Windows](captures/projet-smarttech/m3-04-tests-windows.jpg)

*Figure 17. Les mêmes noms depuis Windows*

### À quoi sert la résolution inverse ?

Elle donne le nom à partir de l’adresse, avec un enregistrement PTR. Elle sert surtout au diagnostic et aux journaux : lire `pc-direction` est plus parlant que `192.168.50.30`. Sept noms pointent vers .10, mais nous avons mis un seul PTR, celui du nom principal.

**Un nom DNS ne crée pas un partage** : `projets.glsi.local` donne seulement une adresse. Le partage `Projets` sera créé par Samba.

---

## Mission 4 — Accès à distance

*Administrer les machines à distance, par leur nom et avec une authentification.*

### Résultats des tests

| Accès | Depuis | Nom utilisé | Port | Résultat |
|---|---|---|---|---|
| SSH | Kali | srv-glsi.glsi.local | 22 | **Réussi** |
| SSH | Windows | srv-glsi.glsi.local | 22 | **Réussi** |
| RDP | Kali | pc-direction.glsi.local | 3389 | **Réussi** |
| noVNC | Firefox sur Kali | srv-glsi.glsi.local | 6080 | **Réussi** |
| TigerVNC | Kali, tunnel SSH vers srv-glsi | localhost, au bout du tunnel | 5902 | **Réussi** |

### SSH

```bash
sudo adduser admin_glsi
sudo usermod -aG sudo admin_glsi
ssh admin_glsi@srv-glsi.glsi.local
```

Le compte `admin_glsi` est réservé à l’administration. Il est nominatif, donc on sait dans les journaux qui s’est connecté.

![Le compte admin_glsi appartient au groupe sudo](captures/projet-smarttech/m4-00b-compte-admin.jpg)

*Figure 18. Le compte admin_glsi appartient au groupe sudo*

![Connexion SSH depuis Kali et droits du compte](captures/projet-smarttech/m4-01-ssh-kali.jpg)

*Figure 19. Connexion SSH depuis Kali et droits du compte*

![Connexion SSH depuis Windows avec le même nom](captures/projet-smarttech/m4-02-ssh-windows.jpg)

*Figure 20. Connexion SSH depuis Windows avec le même nom*

![La connexion depuis Kali, dans le journal du serveur](captures/projet-smarttech/m4-03-journal-ssh.jpg)

*Figure 21. La connexion depuis Kali, dans le journal du serveur*

### RDP

```bash
xfreerdp /v:pc-direction.glsi.local /u:tprdp
```

![Utilisateurs autorisés et règles du pare-feu Windows](captures/projet-smarttech/m4-04-rdp-droits.jpg)

*Figure 22. Utilisateurs autorisés et règles du pare-feu Windows*

![Bureau Windows ouvert depuis Kali, avec le nom pc-direction.glsi.local](captures/projet-smarttech/m4-05-rdp-session.jpg)

*Figure 23. Bureau Windows ouvert depuis Kali, avec le nom pc-direction.glsi.local*

Le journal de Windows confirme la session : le compte `tprdp` vient bien de l’adresse `192.168.50.100`, celle de Kali.

![Journal des sessions Bureau à distance](captures/projet-smarttech/m4-05b-rdp-journal.jpg)

*Figure 24. Journal des sessions Bureau à distance*

### TigerVNC et noVNC

```bash
# noVNC : http://srv-glsi.glsi.local:6080/vnc.html
# TigerVNC, à travers un tunnel SSH :
ssh -L 5902:localhost:5902 falilou@srv-glsi.glsi.local
vncviewer localhost:5902
```

Le port 6080 de noVNC a été relevé avec `ss`. TigerVNC, lui, n’écoute que sur le serveur lui-même.

![noVNC limité au réseau du laboratoire, TigerVNC en local seulement](captures/projet-smarttech/m4-07-novnc-corrige.jpg)

*Figure 25. noVNC limité au réseau du laboratoire, TigerVNC en local seulement*

![Bureau du serveur dans le navigateur, par son nom](captures/projet-smarttech/m4-08-novnc.jpg)

*Figure 26. Bureau du serveur dans le navigateur, par son nom*

![Le même bureau avec un client VNC, à travers un tunnel SSH](captures/projet-smarttech/m4-09-tigervnc-tunnel.jpg)

*Figure 27. Le même bureau avec un client VNC, à travers un tunnel SSH*

### Observations de sécurité

- **VNC** protège mal ce qui circule. Le tunnel SSH chiffre tout et évite d’ouvrir le port 5902.
- **noVNC** est en `http` : le trafic n’est pas chiffré. C’est acceptable dans un réseau isolé, pas en production.
- **RDP** utilise un certificat signé par le poste lui-même, d’où l’avertissement du client. Ses règles de pare-feu valent pour tous les profils réseau, ce qui est trop large.
- **SSH** accepte encore les mots de passe et écoute sur toutes les interfaces.

---

## Mission 5 — Utilisateurs, groupes et partages

*Donner à chaque service ce dont il a besoin, et rien de plus.*

### Comptes, groupes et droits

| Groupe | Utilisateurs | Écriture | Lecture seule |
|---|---|---|---|
| Direction | dir01, dir02 | Direction, Commun | Projets, Administratif |
| Developpeurs | dev01, dev02 | Projets, Commun | Aucun |
| Comptabilite | compta01, compta02 | Comptabilite, Commun | Aucun |
| Administration | admin01, admin02 | Administratif, Commun | Aucun |
| Support | support01, support02 | Commun | Aucun |
| Collaborateurs | Tous | Commun | Aucun |

![Les six groupes et leurs membres](captures/projet-smarttech/m5-01-groupes.jpg)

*Figure 28. Les six groupes et leurs membres*

![Comptes connus de Samba. falilou et mame viennent des TP précédents](captures/projet-smarttech/m5-04b-pdbedit.jpg)

*Figure 29. Comptes connus de Samba. falilou et mame viennent des TP précédents*

### Dossiers et permissions Linux

```bash
sudo mkdir -p /srv/partages/{Direction,Projets,Comptabilite,Administratif,Commun}
cd /srv/partages
sudo chown root:Developpeurs Projets        # même principe pour les autres dossiers
sudo chmod 2770 Direction Projets Comptabilite Administratif Commun
sudo setfacl -m g:Direction:rx,d:g:Direction:rx Projets Administratif
```

| Dossier de /srv/partages | Propriétaire | Groupe | Mode | ACL |
|---|---|---|---|---|
| Direction | root | Direction | 2770 | Aucune |
| Projets | root | Developpeurs | 2770 | Direction : lecture |
| Comptabilite | root | Comptabilite | 2770 | Aucune |
| Administratif | root | Administration | 2770 | Direction : lecture |
| Commun | root | Collaborateurs | 2770 | Aucune |

Le `770` donne tous les droits au propriétaire et au groupe, et rien aux autres. Le `2` placé devant fait que chaque nouveau fichier garde le groupe du dossier. Un dossier n’a qu’un seul groupe : pour donner aussi la lecture à Direction, nous avons ajouté une ACL.

![Création des dossiers, droits et ACL](captures/projet-smarttech/m5-02-dossiers-et-acl.jpg)

*Figure 30. Création des dossiers, droits et ACL*

### Configuration Samba commentée

Fichier complet : [`smb.conf`](config/projet-smarttech/smb.conf). Extrait commenté :

```ini
[Projets]
   path = /srv/partages/Projets             ; dossier partagé
   browseable = yes                         ; visible dans la liste des partages
   read only = yes                          ; lecture seule par défaut
   valid users = @Developpeurs @Direction   ; seuls ces groupes peuvent entrer
   write list = @Developpeurs               ; seuls eux peuvent écrire
```

| Réglage global | Rôle |
|---|---|
| `map to guest = Never` | Aucun accès anonyme |
| `server min protocol = SMB2_10` | Refuse SMB1, ancien et dangereux |
| `create mask = 0660` | Les nouveaux fichiers ne sont pas lisibles par les autres |
| `directory mask = 2770` | Même règle pour les nouveaux dossiers, avec l’héritage du groupe |

![testparm valide la configuration des cinq partages](captures/projet-smarttech/m5-03-testparm.jpg)

*Figure 31. testparm valide la configuration des cinq partages*

![Le port 445 n’est plus ouvert qu’au réseau du laboratoire](captures/projet-smarttech/m5-05-parefeu.jpg)

*Figure 32. Le port 445 n’est plus ouvert qu’au réseau du laboratoire*

### Permissions Linux ou restrictions Samba ?

Ce sont deux portes, l’une derrière l’autre. Samba regarde d’abord si le compte a le droit d’entrer dans le partage, avec `valid users` et `write list`. Linux vérifie ensuite les droits du compte sur le dossier et les fichiers. Il faut passer les deux : **c’est la règle la plus stricte qui gagne**. Les permissions Linux protègent aussi les fichiers contre quelqu’un connecté en SSH, ce que Samba ne peut pas faire.

### Accès depuis Windows

```powershell
Test-NetConnection fichiers.glsi.local -Port 445
net use P: \\projets.glsi.local\Projets /user:SRV-GLSI\dev01 *
net view \\srv-glsi.glsi.local
```

![Résolution, port 445 et lecteur P: connecté avec dev01](captures/projet-smarttech/m5-07-windows-projets.jpg)

*Figure 33. Résolution, port 445 et lecteur P: connecté avec dev01*

![Liste des partages, puis refus de Comptabilite pour dev01](captures/projet-smarttech/m5-08-windows-refus.jpg)

*Figure 34. Liste des partages, puis refus de Comptabilite pour dev01*

![Partage Comptabilite ouvert dans l’Explorateur, encore vide à ce moment](captures/projet-smarttech/m5-09-explorateur.jpg)

*Figure 35. Partage Comptabilite ouvert dans l’Explorateur, encore vide à ce moment*

### Accès depuis Linux

```bash
sudo mkdir -p /mnt/projets
sudo mount -t cifs //projets.glsi.local/Projets /mnt/projets -o username=dev01,vers=3.0,uid=1000,gid=1000
findmnt -t cifs
```

![Montage CIFS, création d’un fichier et lecture de celui écrit par Windows](captures/projet-smarttech/m5-10-montage-cifs.jpg)

*Figure 36. Montage CIFS, création d’un fichier et lecture de celui écrit par Windows*

![Dans l’autre sens, Windows lit le fichier écrit par Linux](captures/projet-smarttech/m5-11-fichiers-croises.jpg)

*Figure 37. Dans l’autre sens, Windows lit le fichier écrit par Linux*

### Montage persistant

```text
//projets.glsi.local/Projets /mnt/projets cifs credentials=/root/.smbcredentials,vers=3.0,uid=1000,gid=1000,_netdev,nofail 0 0
```

| Option | Rôle |
|---|---|
| `credentials` | Garde le mot de passe dans un fichier à part, lisible par root seul (droits 600). `/etc/fstab`, lui, est lisible par tous |
| `vers=3.0` | Impose une version récente du protocole SMB |
| `_netdev` | Indique que le montage a besoin du réseau : le système attend avant d’essayer |
| `nofail` | Laisse la machine démarrer même si le serveur est absent |
| `uid`, `gid` | Affiche les fichiers au nom de l’utilisateur local |

![Fichier d’identifiants protégé et ligne ajoutée dans fstab](captures/projet-smarttech/m5-12-montage-persistant.jpg)

*Figure 38. Fichier d’identifiants protégé et ligne ajoutée dans fstab*

![Après un redémarrage de Kali, le partage est monté tout seul](captures/projet-smarttech/m5-13-apres-redemarrage.jpg)

*Figure 39. Après un redémarrage de Kali, le partage est monté tout seul*

---

## Mission 6 — Matrice des accès

*Vérifier que la politique écrite est bien celle qui s’applique.*

Pour chaque compte et chaque partage, un script essaie de lister le contenu, puis de créer un fichier. Cela fait 50 tests, tous lancés depuis Kali vers `fichiers.glsi.local`.

| Compte | Direction | Projets | Comptabilite | Administratif | Commun |
|---|---|---|---|---|---|
| dir01 | **Autorisé** | **Lecture** | **Refusé** | **Lecture** | **Autorisé** |
| dev01 | **Refusé** | **Autorisé** | **Refusé** | **Refusé** | **Autorisé** |
| compta01 | **Refusé** | **Refusé** | **Autorisé** | **Refusé** | **Autorisé** |
| admin01 | **Refusé** | **Refusé** | **Refusé** | **Autorisé** | **Autorisé** |
| support01 | **Refusé** | **Refusé** | **Refusé** | **Refusé** | **Autorisé** |

![Résultat du script : L pour lister, E pour écrire](captures/projet-smarttech/m6-01-matrice.jpg)

*Figure 40. Résultat du script : L pour lister, E pour écrire*

### Justification de la politique

- **Direction** suit les projets et les dossiers administratifs, donc elle les lit. Elle ne les modifie pas : ce n’est pas son travail, et cela évite les erreurs.
- **Comptabilite** reste fermée à tous les autres, même à la direction, comme le demande l’énoncé.
- **admin01** travaille au service Administration. Ce n’est pas un administrateur du serveur, et il n’a aucun droit de plus sur les autres partages.
- **Support** dépanne les machines, il n’a pas besoin de lire les documents. Il n’a donc accès qu’à Commun.

> **À retenir :** S’authentifier ne suffit pas. dev01 donne un bon mot de passe, Samba le reconnaît, mais il n’est pas autorisé dans Comptabilite.

---

## Mission 7 — Un nouveau développeur arrive

*Suivre `dev02`, un nouveau développeur, de la connexion de son poste jusqu’aux fichiers.*

### 1. Le poste reçoit sa configuration et trouve les noms

![Bail DHCP, DNS interne et résolution des deux noms](captures/projet-smarttech/m7-01-dhcp-dns.jpg)

*Figure 41. Bail DHCP, DNS interne et résolution des deux noms*

### 2. Il se connecte au serveur en SSH

Un développeur a un accès SSH, mais pas de droits d’administration : `sudo` est refusé.

![Session SSH de dev02, sans droit sudo](captures/projet-smarttech/m7-02-ssh-dev02.jpg)

*Figure 42. Session SSH de dev02, sans droit sudo*

### 3. Il utilise Projets sous Windows, puis sous Linux

![dev02 crée un fichier depuis Windows](captures/projet-smarttech/m7-03-windows-dev02.jpg)

*Figure 43. dev02 crée un fichier depuis Windows*

![Il le retrouve sous Linux et en crée un autre](captures/projet-smarttech/m7-04-linux-dev02.jpg)

*Figure 44. Il le retrouve sous Linux et en crée un autre*

![Windows lit le fichier créé sous Linux](captures/projet-smarttech/m7-05-fichier-croise.jpg)

*Figure 45. Windows lit le fichier créé sous Linux*

### 4. Comptabilite lui reste fermée

![Accès refusé à dev02](captures/projet-smarttech/m7-06-refus-compta.jpg)

*Figure 46. Accès refusé à dev02*

### La chaîne complète

| Étape | Service | Ce qui se passe |
|---|---|---|
| 1 | Kea | Le poste demande une configuration, Kea lui prête une adresse et lui indique le DNS |
| 2 | BIND9 | Le poste demande `projets.glsi.local`, BIND9 répond 192.168.50.10 |
| 3 | TCP | Le poste ouvre une connexion vers cette adresse : port 22 pour SSH, 445 pour Samba |
| 4 | SSH ou Samba | Le service vérifie le nom et le mot de passe : c’est l’authentification |
| 5 | Samba | Il regarde si le compte a le droit d’entrer dans le partage et d’y écrire |
| 6 | Linux | Il applique les permissions et les ACL du dossier |

Si une étape échoue, les suivantes ne peuvent pas marcher. C’est aussi l’ordre dans lequel nous cherchons une panne.

---

## Mission 8 — Fiches d’incidents

*Cinq incidents ont été rencontrés ou observés pendant le projet, trois ont été provoqués pour s’entraîner au diagnostic.*

### Fiche 1. Le client ne reçoit pas d’adresse DHCP

*Panne provoquée*

| | |
|---|---|
| **Symptôme** | Sur Kali, l’activation de la carte échoue après 90 secondes : `Timeout expired`. |
| **Vérifications** | `systemctl is-active kea-dhcp4-server` répond `inactive`, et rien n’écoute sur le port 67. |
| **Cause** | Le service Kea est arrêté. |
| **Correction** | `sudo systemctl start kea-dhcp4-server` |
| **Validation** | Kali retrouve l’adresse 192.168.50.100. |

![Le client attend une réponse qui n’arrive pas](captures/projet-smarttech/m8-01-dhcp-panne.jpg)

*Figure 47. Le client attend une réponse qui n’arrive pas*

![Service arrêté, puis relancé](captures/projet-smarttech/m8-02-dhcp-correction.jpg)

*Figure 48. Service arrêté, puis relancé*

![Le client reçoit de nouveau une adresse](captures/projet-smarttech/m8-03-dhcp-valide.jpg)

*Figure 49. Le client reçoit de nouveau une adresse*

### Fiche 2. Le nom ne se résout pas, mais l’adresse IP répond

*Panne provoquée*

| | |
|---|---|
| **Symptôme** | `ping 192.168.50.10` réussit, mais `srv-glsi.glsi.local` est introuvable. |
| **Vérifications** | Le réseau fonctionne, puisque l’adresse répond. Le problème vient donc du DNS : le service `named` est arrêté. |
| **Cause** | BIND9 ne tourne plus. |
| **Correction** | `sudo systemctl start named` |
| **Validation** | Le nom donne de nouveau 192.168.50.10. |

![L’adresse répond, pas le nom](captures/projet-smarttech/m8-04-dns-panne.jpg)

*Figure 50. L’adresse répond, pas le nom*

![Après le redémarrage de BIND9](captures/projet-smarttech/m8-05-dns-valide.jpg)

*Figure 51. Après le redémarrage de BIND9*

### Fiche 3. La connexion SSH échoue

*Incident réel*

| | |
|---|---|
| **Symptôme** | Depuis Kali : `Bad key types '+ssh-dss'`, puis arrêt immédiat. |
| **Vérifications** | Le message cite `/home/kali/.ssh/config`. Le client s’arrête avant de contacter le serveur : ni le DNS, ni le port, ni le service ne sont en cause. |
| **Cause** | Ce fichier de 2023 réactivait les clés DSA, un format trop faible que les versions récentes d’OpenSSH ont supprimé. |
| **Correction** | Ancien fichier mis de côté, sans réactiver DSA. |
| **Validation** | Connexion réussie avec `admin_glsi@srv-glsi.glsi.local`, voir la mission 4. |

![Le client SSH refuse sa propre configuration](captures/projet-smarttech/m4-01a-ssh-incident.jpg)

*Figure 52. Le client SSH refuse sa propre configuration*

### Fiche 4. Le Bureau à distance échoue

*Incident réel*

| | |
|---|---|
| **Symptôme** | Kali affiche `STATUS_LOGON_FAILURE`. |
| **Vérifications** | Le poste a répondu par son nom et a envoyé son certificat : DNS, réseau, pare-feu et service sont bons. Le compte `tprdp` est bien dans le groupe autorisé. |
| **Cause** | Le mot de passe saisi pour `tprdp` n’était pas le bon. |
| **Correction** | Connexion avec le bon mot de passe, sans multiplier les essais pour ne pas bloquer le compte. |
| **Validation** | Session ouverte, confirmée par le journal de Windows, voir la mission 4. |

![Le poste répond, mais refuse l’identification](captures/projet-smarttech/m4-05a-rdp-incident.jpg)

*Figure 53. Le poste répond, mais refuse l’identification*

### Fiche 5. noVNC est inaccessible

*Incident réel*

| | |
|---|---|
| **Symptôme** | `nc` vers `srv-glsi.glsi.local`, port 6080 : `Connection refused`. |
| **Vérifications** | Au diagnostic initial, noVNC ne tournait pas. Plus tard il tournait, mais `ss` montrait une écoute sur `192.168.50.20`. TigerVNC était actif sur 5902. |
| **Cause** | Le nom du serveur correspond à .10, alors que noVNC écoutait seulement sur .20. |
| **Correction** | Adresse d’écoute changée en `192.168.50.10` dans la crontab, puis service relancé. |
| **Validation** | La page s’ouvre par le nom, et noVNC est revenu seul après un redémarrage du serveur. |

![Connexion refusée : le service écoute sur la mauvaise adresse](captures/projet-smarttech/m4-06-novnc-panne.jpg)

*Figure 54. Connexion refusée : le service écoute sur la mauvaise adresse*

### Fiche 6. Le partage est visible, mais l’accès est refusé

*Comportement voulu, analysé comme un incident*

| | |
|---|---|
| **Symptôme** | dev01 voit Comptabilite dans la liste, mais obtient l’erreur 5 sous Windows et `NT_STATUS_ACCESS_DENIED` sous Linux. |
| **Vérifications** | Le mot de passe est bon, puisque Projets s’ouvre. `getent group` montre que dev01 n’est pas dans Comptabilite, seul groupe de `valid users`. |
| **Cause** | La politique d’accès s’applique correctement. |
| **Correction** | Aucune : ouvrir l’accès serait une faute. Si le besoin était réel, on ajouterait la personne au groupe après accord. |
| **Validation** | compta01 entre dans le partage, dev01 reste refusé, voir la matrice. |

![dev01 écrit dans Projets, mais Comptabilite le refuse](captures/projet-smarttech/m5-06-premier-test.jpg)

*Figure 55. dev01 écrit dans Projets, mais Comptabilite le refuse*

### Fiche 7. Le montage CIFS retourne Permission denied

*Panne provoquée*

| | |
|---|---|
| **Symptôme** | `mount error(13): Permission denied` |
| **Vérifications** | Le message ne dit pas si c’est le mot de passe ou le droit qui manque. `dmesg` le précise : `STATUS_LOGON_FAILURE`. |
| **Cause** | Mauvais mot de passe Samba. Un problème de droits aurait donné `ACCESS_DENIED`. |
| **Correction** | Nouvelle saisie avec le bon mot de passe. |
| **Validation** | `findmnt` affiche le partage monté. |

![Le journal du noyau donne la vraie raison](captures/projet-smarttech/m8-06-cifs-panne.jpg)

*Figure 56. Le journal du noyau donne la vraie raison*

![Montage réussi avec le bon mot de passe](captures/projet-smarttech/m8-07-cifs-valide.jpg)

*Figure 57. Montage réussi avec le bon mot de passe*

### Fiche 8. Un montage persistant échoue au démarrage

*Incident réel*

| | |
|---|---|
| **Symptôme** | Sur le serveur, `mnt-partage_win.mount` est en échec à chaque démarrage. |
| **Vérifications** | `/etc/fstab` vise l’adresse 192.168.1.39. Le journal indique que le système ne peut pas s’y connecter. |
| **Cause** | Le PC Windows avait changé d’adresse depuis le TP précédent, et le montage utilisait une adresse IP au lieu d’un nom. |
| **Correction** | Ce montage ne sert plus : ligne désactivée après sauvegarde de `fstab`. Grâce à `nofail`, il n’avait jamais bloqué le démarrage. |
| **Validation** | L’unité a disparu de la liste des échecs. Le montage du projet, qui utilise un nom DNS, résiste au redémarrage. |

![Le montage en échec et l’adresse périmée](captures/projet-smarttech/m8-08-fstab-panne.jpg)

*Figure 58. Le montage en échec et l’adresse périmée*

![Après correction](captures/projet-smarttech/m8-09-fstab-corrige.jpg)

*Figure 59. Après correction*

---

## Conclusion

À la fin du projet, un poste qui se branche reçoit sa configuration, trouve les services par leur nom et n’ouvre que les dossiers auxquels il a droit. Les huit missions ont été réalisées, et chaque accès final a été montré avec un nom DNS.

Nous retenons surtout que ces services dépendent les uns des autres. Un partage qui ne s’ouvre pas peut venir du DHCP, du DNS, du pare-feu, du mot de passe ou des droits. Avancer dans l’ordre, une couche à la fois, évite de chercher au hasard. Nos incidents réels nous ont plus appris que les pannes provoquées, car nous ne connaissions pas la réponse d’avance.

### Limites constatées

- Un seul serveur porte tous les services : s’il tombe, tout s’arrête.
- La passerelle 192.168.50.254 est distribuée, mais elle ne donne pas accès à Internet. Le réseau est volontairement isolé.
- Le service Commercial, cité dans le contexte, n’a pas encore de groupe ni de partage à lui.
- Le script de la matrice teste la liste et la création. La lecture du contenu a été montrée sur Projets, dans les missions 5 et 7.

### Recommandations de sécurité

| Priorité | Constat | Recommandation |
|---|---|---|
| Haute | 192 mises à jour en attente, dont 161 de sécurité | Prendre un instantané, puis mettre le serveur à jour |
| Haute | SSH accepte les mots de passe, depuis partout | Imposer les clés SSH et des mots de passe longs, limiter les adresses autorisées |
| Moyenne | noVNC en `http` | Ajouter un certificat, ou passer par un tunnel SSH |
| Moyenne | RDP ouvert sur tous les profils réseau | Limiter la règle à 192.168.50.0/24 |
| Moyenne | Ports 80 et 443 ouverts sans besoin pour le projet | Supprimer ces règles si aucun site n’est hébergé |
| Moyenne | Une seule sauvegarde, sur le serveur lui-même | La copier ailleurs, avec des droits réservés à root |
| Basse | Anciens comptes et services des TP | Supprimer ceux qui ne servent plus |
