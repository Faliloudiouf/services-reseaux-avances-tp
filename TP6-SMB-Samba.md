# TP 6 — Partage de fichiers SMB : Windows et Samba

| | |
|---|---|
| **Étudiant** | Falilou DIOUF |
| **Classe** | L3 GLSI A |
| **Module** | Services Réseaux Avancés |
| **Enseignant** | Dr Keba GUEYE |
| **Établissement** | École Supérieure Polytechnique de Dakar (ESP), Département Génie Informatique |
| **Année** | 2026-2027 |

**Objectif :** partager des fichiers entre Windows et Linux avec le protocole **SMB**, dans les deux sens, en contrôlant qui peut lire et écrire.

**Énoncé (donné à l'oral) :**

1. **Partie 1** : Windows est le serveur SMB, Linux est le client.
2. **Partie 2** : l'inverse, Linux est le serveur (avec **Samba**) et Windows est le client.

## Environnement

| Machine | Partie 1 | Partie 2 | Système | Adresse |
|---------|----------|----------|---------|---------|
| Dell Precision 3571 (`FALILOU-LAPTOP`) | **Serveur** : partage `Projets` | Client : lecteur `Z:` | Windows 11 Professionnel | `192.168.1.39` |
| VM1 « Pentester » (`SRV-LINUX` pour Samba) | Client : `smbclient`, `mount.cifs` | **Serveur** : partage `partage` | Ubuntu 24.04 LTS, Samba 4.19.5 | `192.168.1.23` |

VM1 est en mode pont : elle est sur le même réseau Wi-Fi que le Dell. Ces adresses sont données par le DHCP de la box.

```
                    Wi-Fi de la maison 192.168.1.0/24
        ┌──────────────────────────────────────────────────┐
   Dell (Windows 11)                              VM1 (Ubuntu 24.04)
   192.168.1.39                                   192.168.1.23

   Partie 1 : \\192.168.1.39\Projets  ◄── TCP 445 ──  /mnt/partage_win
   Partie 2 : lecteur Z:              ── TCP 445 ──►  /srv/samba/partage
```

> **Rappel :** SMB (*Server Message Block*) sert à utiliser les fichiers d'une autre machine comme s'ils étaient locaux. Il fonctionne sur le port **TCP 445**.
>
> | Version | À retenir |
> |---------|-----------|
> | SMB1 (CIFS) | Ancienne et dangereuse : c'est la version visée par EternalBlue et WannaCry. À désactiver |
> | SMB2 | Plus rapide et plus sûre |
> | SMB3 (3.1.1) | Version actuelle, avec chiffrement possible. **C'est celle de ce TP** |

La configuration de Samba et la ligne de `fstab` sont versionnées dans [`config/tp6-smb-samba/`](config/tp6-smb-samba/). Aucun mot de passe n'y figure.

---

## Partie 1 — Windows serveur, Linux client

### 1. Le réseau et le pare-feu

Au départ, le Wi-Fi est en profil **Public** : Windows se méfie du réseau. Nous sommes sur un réseau de confiance, nous le passons donc en **Privé** :

```powershell
Get-NetConnectionProfile | Select-Object InterfaceAlias, NetworkCategory
Set-NetConnectionProfile -InterfaceAlias "Wi-Fi" -NetworkCategory Private
```

![Passage du Wi-Fi de Public à Privé](captures/tp6-smb-samba/02-profil-reseau-prive.png)

Puis nous activons les règles du groupe « Partage de fichiers et d'imprimantes ». Le code `@FirewallAPI.dll,-28502` désigne ce groupe quelle que soit la langue de Windows.

```powershell
$grp = "@FirewallAPI.dll,-28502"
Get-NetFirewallRule -Group $grp | Where-Object { $_.Profile -match "Private" } | Enable-NetFirewallRule
```

Depuis VM1, le port 445 répond :

```bash
nc -zv -w 3 192.168.1.39 445
```

![Le port 445 est ouvert](captures/tp6-smb-samba/04-port-445-ouvert.png)

**Fermer le port sur les réseaux publics.** En fin de TP, nous avons remis le Wi-Fi en Public pour vérifier que le port se refermait : il répondait encore. Deux groupes de règles l'ouvraient aussi en profil Public :

- celui que nous venions d'activer, dont les règles couvrent « Private, Public » ;
- le groupe « Partage de fichiers et d'imprimantes (**restrictif**) », que nous n'avions pas activé nous-mêmes et qui contient aussi une règle SMB en entrée.

Nous avons limité les deux au profil Privé :

```powershell
Get-NetFirewallRule -Group $grp | Where-Object { $_.Profile -match "Private" } | Set-NetFirewallRule -Profile Private
Get-NetFirewallRule -DisplayName "*(restrictif)*" | Set-NetFirewallRule -Profile Private
```

![Règles actives, limitées au profil Privé](captures/tp6-smb-samba/03-parefeu-regles-actives.png)

Le même test, Wi-Fi en Public, échoue maintenant comme prévu. En Privé, il réussit toujours.

![Le port 445 est bloqué en profil Public](captures/tp6-smb-samba/01-port-445-bloque.png)

### 2. Le service et les versions de SMB

`LanmanServer` est le service qui fait de Windows un serveur de fichiers. Il est démarré, il écoute sur le port 445, SMB1 est refusé et SMB2/SMB3 sont acceptés (un seul réglage pour les deux).

```powershell
Get-Service LanmanServer
Get-NetTCPConnection -LocalPort 445 -State Listen
Get-SmbServerConfiguration | Select-Object EnableSMB1Protocol, EnableSMB2Protocol
```

![Service, port et versions de SMB](captures/tp6-smb-samba/05-service-et-versions-smb.png)

Avant de commencer, nous avions aussi retiré le composant SMB1 de Windows avec `Disable-WindowsOptionalFeature -Online -FeatureName SMB1Protocol`.

### 3. Création du partage

```powershell
New-Item -Path "C:\Partages\Projets" -ItemType Directory
New-SmbShare -Name "Projets" -Path "C:\Partages\Projets" -Description "Partage TP L3 GLSI" -FullAccess "$env:COMPUTERNAME\$env:USERNAME" -FolderEnumerationMode AccessBased
```

| Option | Rôle |
|--------|------|
| `-Name` | Nom vu par les clients : `\\192.168.1.39\Projets` |
| `-FullAccess` | Seul notre compte a le contrôle total au départ |
| `-FolderEnumerationMode AccessBased` | Un utilisateur ne voit pas les fichiers et dossiers qu'il n'a pas le droit de lire |

![Le partage Projets est créé](captures/tp6-smb-samba/06-partage-projets-cree.png)

### 4. Le groupe et les comptes

Nous donnerons les droits à un **groupe** et non à chaque personne : pour un nouvel étudiant, il suffira de l'ajouter au groupe. `Read-Host -AsSecureString` évite d'écrire le mot de passe dans la commande.

```powershell
New-LocalGroup -Name "GRP_Etudiants" -Description "Etudiants L3 GLSI - acces au partage Projets"
$password = Read-Host "Mot de passe" -AsSecureString
New-LocalUser -Name "falilou" -Password $password -FullName "Falilou - L3 GLSI" -Description "Compte TP SMB"
New-LocalUser -Name "mame" -Password $password -FullName "Mame - L3 GLSI" -Description "Compte TP SMB"
Add-LocalGroupMember -Group "GRP_Etudiants" -Member "falilou","mame"
Get-LocalGroupMember -Group "GRP_Etudiants"
```

![Le groupe et ses deux membres](captures/tp6-smb-samba/07-groupe-et-comptes.png)

Les deux messages rouges viennent de l'ordre des commandes : nous avions ajouté `falilou` au groupe avant de créer son compte. À la seconde tentative, `mame` était déjà membre. La liste finale contient bien les deux comptes.

### 5. Avant les droits : authentifié mais pas autorisé

Sur VM1, nous installons le client SMB :

```bash
sudo apt install -y smbclient cifs-utils
```

![Version de smbclient](captures/tp6-smb-samba/08-installation-client-smb.png)

`falilou` a un compte valide, mais son groupe n'a encore aucun droit sur le partage. La connexion s'ouvre, l'invite `smb: \>` apparaît :

![La connexion s'ouvre sans droits](captures/tp6-smb-samba/09a-connexion-sans-droits.png)

Pourtant, dès que l'on demande la liste des fichiers, Windows refuse :

![Lecture refusée sans droits](captures/tp6-smb-samba/09-acces-refuse-sans-droits.png)

> **À retenir :** l'**authentification** répond à « qui es-tu ? », l'**autorisation** à « as-tu le droit ? ». Se connecter à un partage ne prouve pas qu'on y a accès : il faut tester une lecture et une écriture.

### 6. Les deux niveaux de droits

**Droits de partage**, vérifiés pour les accès par le réseau :

```powershell
Grant-SmbShareAccess -Name "Projets" -AccountName "$env:COMPUTERNAME\GRP_Etudiants" -AccessRight Change -Force
```

![Droits de partage](captures/tp6-smb-samba/10-droits-partage.png)

**Droits NTFS**, posés sur le dossier lui-même :

```powershell
icacls "C:\Partages\Projets" /grant "$env:COMPUTERNAME\GRP_Etudiants:(OI)(CI)M"
```

`M` signifie modifier ; `(OI)(CI)` fait hériter le droit aux fichiers et aux sous-dossiers.

![Droits NTFS](captures/tp6-smb-samba/11-droits-ntfs.png)

Les lignes marquées `(I)` sont héritées de `C:\`. On y voit que les « Utilisateurs authentifiés » avaient déjà le droit de modifier. Dans notre cas, c'est donc surtout le droit de partage qui bloquait `falilou`.

L'écriture depuis Linux fonctionne maintenant, et le fichier est visible sur Windows :

![Dépôt d'un fichier depuis Linux](captures/tp6-smb-samba/12-ecriture-depuis-linux.png)

![Le fichier vu sur Windows](captures/tp6-smb-samba/13-fichier-vu-sur-windows.png)

### 7. Monter le partage dans Linux

`smbclient` s'utilise comme un client FTP. Avec un **montage**, le partage devient un dossier normal, utilisable par tous les programmes.

Les identifiants sont placés dans un fichier lisible par root seulement, pour ne pas apparaître dans l'historique ni dans `fstab` :

```bash
sudo install -m 600 -o root -g root /dev/null /root/.smbcred-win
sudo nano /root/.smbcred-win      # username=, password=, domain=
```

![Le fichier d'identifiants est en 600](captures/tp6-smb-samba/14-fichier-identifiants-600.png)

```bash
sudo mkdir -p /mnt/partage_win
sudo mount -t cifs //192.168.1.39/Projets /mnt/partage_win -o credentials=/root/.smbcred-win,vers=3.1.1,uid=$(id -u),gid=$(id -g),file_mode=0664,dir_mode=0775
```

| Option | Rôle |
|--------|------|
| `credentials=` | Fichier contenant le compte et le mot de passe |
| `vers=3.1.1` | Impose la version la plus récente de SMB |
| `uid`, `gid` | Les fichiers s'affichent au nom de notre utilisateur, pas de root |

![Le partage est monté en SMB 3.1.1](captures/tp6-smb-samba/15-montage-cifs.png)

Une simple commande `echo` écrit alors directement sur le disque de Windows :

![Écriture dans le montage](captures/tp6-smb-samba/16-ecriture-via-montage.png)

Côté Windows, `Get-SmbSession` confirme le client, le compte et la version :

![Session SMB 3.1.1 vue du serveur](captures/tp6-smb-samba/17-session-smb-3-1-1.png)

### 8. Montage automatique au démarrage

Un montage fait à la main disparaît au redémarrage. Nous ajoutons une ligne à `/etc/fstab` :

```
//192.168.1.39/Projets /mnt/partage_win cifs credentials=/root/.smbcred-win,vers=3.1.1,uid=1000,gid=1000,file_mode=0664,dir_mode=0775,_netdev,nofail 0 0
```

`_netdev` attend le réseau avant de monter, et `nofail` laisse Ubuntu démarrer même si le Dell est éteint.

![Montage par fstab](captures/tp6-smb-samba/18-fstab-montage.png)

Après `sudo reboot`, le partage est monté sans aucune commande :

![Partage monté une minute après le démarrage](captures/tp6-smb-samba/19-montage-apres-redemarrage.png)

### 9. Le plus restrictif gagne

Pour vérifier la règle, nous interdisons à `mame` de créer des fichiers (`WD`) et des dossiers (`AD`) dans **NTFS**, sans toucher au partage, où son groupe garde `Change` :

```powershell
icacls "C:\Partages\Projets" /deny "$env:COMPUTERNAME\mame:(OI)(CI)(WD,AD)"
```

`mame` peut encore lire la liste, mais plus écrire :

![NTFS refuse l'écriture](captures/tp6-smb-samba/20-ntfs-plus-restrictif.png)

Une fois l'interdiction retirée avec `icacls "C:\Partages\Projets" /remove:d "$env:COMPUTERNAME\mame"`, l'écriture passe :

![mame peut de nouveau écrire](captures/tp6-smb-samba/21-mame-peut-ecrire.png)

> **À retenir :** un accès réseau passe deux portes, le partage puis NTFS. Il faut que **les deux** disent oui.

---

## Partie 2 — Linux serveur (Samba), Windows client

**Samba** permet à Linux de parler SMB. Les notions de la partie 1 ont toutes un équivalent :

| Windows | Linux avec Samba |
|---------|------------------|
| `New-SmbShare` | Section `[partage]` de `/etc/samba/smb.conf` |
| `New-LocalUser` | Compte Linux + `smbpasswd -a` |
| `GRP_Etudiants` | Groupe `glsi` |
| Droit de partage `Change` | `valid users` et `read only = no` |
| Droits NTFS | `chown` et `chmod` |

### 1. Installation

```bash
sudo apt install -y samba
sudo systemctl disable --now nmbd
```

`smbd` est le serveur de fichiers. `nmbd` gère l'ancien service de noms NetBIOS (ports 137 et 138), inutile ici : nous le désactivons.

![Installation de Samba](captures/tp6-smb-samba/22-installation-samba.png)

### 2. Le groupe et les comptes

Les comptes Linux `falilou` et `mame` existaient déjà. Il reste à créer le groupe et les mots de passe Samba :

```bash
sudo groupadd glsi
sudo usermod -aG glsi falilou
sudo usermod -aG glsi mame
sudo smbpasswd -a falilou
sudo smbpasswd -a mame
sudo pdbedit -L
```

![Groupe glsi et comptes Samba](captures/tp6-smb-samba/23-groupe-et-comptes-samba.png)

> **Pourquoi un second mot de passe ?** Linux garde une empreinte du mot de passe dans `/etc/shadow`, dans un format que SMB ne sait pas utiliser. Samba a donc sa propre base. Le compte Linux reste obligatoire, car c'est lui qui possède les fichiers.

### 3. Le dossier et le setgid

```bash
sudo mkdir -p /srv/samba/partage
sudo chown root:glsi /srv/samba/partage
sudo chmod 2770 /srv/samba/partage
```

Le groupe `glsi` a tous les droits, les autres n'en ont aucun. Le `2` est le **setgid**, visible par le `s` de `drwxrws---` : tout nouveau fichier appartient au groupe du dossier, et non au groupe personnel de son créateur.

![Dossier en 2770](captures/tp6-smb-samba/24-dossier-setgid.png)

### 4. La configuration

```ini
[global]
   workgroup = WORKGROUP
   netbios name = SRV-LINUX
   server string = Serveur Samba L3 GLSI
   server role = standalone server
   security = user
   map to guest = Never
   server min protocol = SMB2_10
   smb ports = 445
   log file = /var/log/samba/log.%m
   max log size = 1000
   load printers = no
   printcap name = /dev/null
   disable spoolss = yes

[partage]
   comment = Partage Linux pour postes Windows
   path = /srv/samba/partage
   browseable = yes
   read only = no
   valid users = @glsi
   force group = glsi
   create mask = 0660
   directory mask = 2770
```

| Directive | Rôle |
|-----------|------|
| `map to guest = Never` | Un compte inconnu n'est jamais transformé en invité |
| `server min protocol = SMB2_10` | SMB1 est refusé |
| `smb ports = 445` | Pas d'écoute sur l'ancien port 139 |
| `valid users = @glsi` | Seuls les membres du groupe entrent |
| `force group = glsi` | Les fichiers créés par le partage appartiennent au groupe |
| `create mask`, `directory mask` | Droits maximums des nouveaux fichiers et dossiers |

`testparm` vérifie la syntaxe **avant** de redémarrer le service. Il n'affiche pas les réglages égaux à la valeur par défaut.

![testparm valide la configuration](captures/tp6-smb-samba/25-testparm.png)

### 5. Démarrage et pare-feu

```bash
sudo systemctl enable smbd
sudo systemctl restart smbd
sudo ufw allow from 192.168.1.0/24 to any port 445 proto tcp
```

Comme sur Windows, le port n'est ouvert qu'au réseau local.

![smbd actif et règle ufw](captures/tp6-smb-samba/26-smbd-et-parefeu.png)

Un premier test en local vérifie Samba sans faire intervenir le réseau ni Windows :

![Test local du partage](captures/tp6-smb-samba/27-test-local-samba.png)

### 6. Connexion depuis Windows

```powershell
Test-NetConnection 192.168.1.23 -Port 445
```

![Le port 445 de VM1 répond](captures/tp6-smb-samba/28-port-445-samba.png)

Dans un PowerShell **normal** (non administrateur), nous connectons le partage à la lettre `Z:`. L'étoile demande le mot de passe sans l'afficher.

```powershell
net use Z: \\192.168.1.23\partage * /user:SRV-LINUX\falilou
"Fichier cree depuis Windows" | Set-Content Z:\depuis-windows.txt
```

![Lecteur Z: et écriture](captures/tp6-smb-samba/29-lecteur-z-et-ecriture.png)

![Le partage dans l'Explorateur](captures/tp6-smb-samba/30-explorateur-windows.png)

### 7. Vérification côté serveur

![Propriétaire du fichier et session SMB3_11](captures/tp6-smb-samba/31-fichier-et-smbstatus.png)

- Le fichier appartient à `falilou` et au groupe **`glsi`**, en `-rw-rw----` : c'est l'effet de `force group`, du setgid et de `create mask`.
- `smbstatus` montre la connexion du Dell en **SMB3_11**, donc SMB 3.1.1.
- La colonne `Encryption` est vide : les échanges **ne sont pas chiffrés**. Sur un réseau moins sûr, il faudrait ajouter `smb encrypt = required`.

### 8. Travail en équipe et refus des intrus

`mame` lit le fichier de `falilou`, puis dépose le sien :

![Partage entre membres du groupe](captures/tp6-smb-samba/32-partage-entre-membres.png)

Deux accès doivent en revanche échouer : sans compte, puis avec SMB1.

![Refus de l'accès anonyme et de SMB1](captures/tp6-smb-samba/33-refus-anonyme-et-smb1.png)

Le message `Anonymous login successful` peut surprendre : Samba accepte d'ouvrir une session vide, mais refuse ensuite l'accès au partage (`NT_STATUS_ACCESS_DENIED`) à cause de `valid users`. Avec SMB1, client et serveur ne trouvent aucune version commune.

---

## Problèmes rencontrés et solutions

| Problème | Cause | Solution |
|----------|-------|----------|
| Port 445 encore ouvert avec le Wi-Fi en Public | Deux groupes de règles couvrent « Private, Public », dont le groupe « restrictif » que nous n'avions pas activé | Recherche de toutes les règles ouvrant 445, puis `Set-NetFirewallRule -Profile Private` sur les deux groupes |
| L'invite `smb: \>` s'ouvre alors que le compte n'a aucun droit | La connexion ne prouve pas l'accès, et `pwd` est traité par le client seul | Tester avec `ls` et `put` |
| `mount error(13): Permission denied` | Le vrai mot de passe n'avait pas été mis dans `/root/.smbcred-win` | Correction du fichier, puis nouveau montage |
| `WARNING: The 'netbios name' is too long` | Samba reprend le nom de la machine, 19 caractères au lieu de 15 au maximum | `netbios name = SRV-LINUX` |
| `Z:` connecté mais invisible dans l'Explorateur, puis erreur 85 | Commande passée en PowerShell administrateur, dont la session est séparée | `net use Z: /delete`, puis reconnexion en PowerShell normal |

![Erreur 13 au montage](captures/tp6-smb-samba/15a-erreur-13.png)

![Avertissement sur le nom NetBIOS](captures/tp6-smb-samba/25a-netbios-trop-long.png)

![Erreur 85 en PowerShell administrateur](captures/tp6-smb-samba/29a-erreur-85.png)

## Récapitulatif des mécanismes de sécurité

| Menace | Protection mise en place |
|--------|--------------------------|
| Failles de SMB1 (EternalBlue, WannaCry) | SMB1 retiré de Windows et refusé par Samba |
| Accès depuis un réseau inconnu | Pare-feu Windows limité au profil Privé ; ufw limité à `192.168.1.0/24` |
| Accès sans compte | `map to guest = Never` et `valid users = @glsi` |
| Droits trop larges | Droits donnés au groupe, à deux niveaux (partage et fichiers) |
| Mot de passe visible | Fichier d'identifiants en `600`, saisie masquée |
| Services inutiles | `nmbd` désactivé, port 139 fermé sur VM1 |

## Conclusion

Ce TP nous a permis de partager des fichiers dans les deux sens entre Windows et Linux. Le protocole est le même des deux côtés, SMB 3.1.1 sur le port 445 : seule la façon de le configurer change, avec des commandes PowerShell sur Windows et un fichier `smb.conf` sur Linux.

La notion la plus importante est la différence entre **s'authentifier** et **être autorisé**. Nous l'avons observée avec un compte valide qui se connecte mais ne peut rien lire, puis avec `mame`, bloqué par NTFS alors que le partage l'autorisait. Samba suit la même logique : il faut passer `valid users`, puis les droits Linux du dossier.

Enfin, vérifier le résultat d'une commande compte autant que la taper : c'est en testant le port 445 avec le Wi-Fi en Public que nous avons vu qu'il restait ouvert sur les réseaux publics.
