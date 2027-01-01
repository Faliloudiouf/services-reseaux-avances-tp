# Services Réseaux Avancés — Travaux pratiques

**École Supérieure Polytechnique de Dakar — Département Génie Informatique**  
**Étudiant :** Falilou DIOUF  
**Classe :** L3 GLSI A  
**Enseignant :** Dr Keba GUEYE  
**Année :** 2026-2027

## Comptes rendus

| TP | Sujet | Compte rendu |
|----|-------|--------------|
| 1 | Mise en place du protocole SSH (connexion, clés, tunnel) | [TP1-SSH.md](TP1-SSH.md) |
| 2 | Prise de contrôle à distance avec VNC et noVNC | [TP2-VNC-noVNC.md](TP2-VNC-noVNC.md) |
| 3 | Configuration et utilisation de RDP | [TP3-RDP.md](TP3-RDP.md) |
| 4 | Serveur DHCP Kea : réservation, cycle DORA, MySQL et API REST | [TP4-DHCP-Kea.md](TP4-DHCP-Kea.md) |
| 5 | Serveur DNS BIND9 : cache, zones, secondaire, TSIG et sécurisation | [TP5-DNS-BIND9.md](TP5-DNS-BIND9.md) |
| 6 | Partage de fichiers SMB : Windows serveur, puis Samba sous Linux | [TP6-SMB-Samba.md](TP6-SMB-Samba.md) |

## Projet de mi-parcours

| Projet | Sujet | Compte rendu |
|--------|-------|--------------|
| SMARTTECH INFORMATIQUE | Intégration de Kea, BIND9, SSH, RDP, VNC/noVNC et Samba dans une entreprise, avec Mahuna Olympe ATCHATIN | [PROJET-SMARTTECH.md](PROJET-SMARTTECH.md) ([PDF](rapport/Rapport_SMARTTECH_DIOUF_ATCHATIN.pdf)) |

## Environnement de travail

Les deux machines virtuelles tournent sous VirtualBox sur un ordinateur Dell. VM1 a deux cartes réseau : une en **mode pont** sur le Wi-Fi de la maison (192.168.1.0/24, adresses distribuées par la box), et une sur le **réseau privé hôte** de VirtualBox (192.168.50.0/24), partagé avec VM2. Un MacBook sert de poste client à partir du TP 2.

| Machine | Rôle | Système | Adresse IP |
|---------|------|---------|------------|
| Dell Precision 3571 (hôte) | Hyperviseur, client SSH (TP 1), serveur RDP (TP 3), client1 (TP 5), serveur puis client SMB (TP 6) | Windows 11 Professionnel | `192.168.1.6` (TP 1), `192.168.1.22` (TP 2), `192.168.1.35` (TP 3) ; `192.168.50.30` réservée (TP 5) ; `192.168.1.39` (TP 6) |
| MacBook Pro | Client SSH, VNC et navigateur (TP 2), client RDP (TP 3) | macOS | `192.168.1.27` |
| VM1 « Pentester » | Serveur SSH, Apache, MariaDB, VNC, noVNC ; client RDP Remmina (TP 3) ; serveur DHCP Kea (TP 4) ; DNS primaire ns1 (TP 5) ; client SMB puis serveur Samba (TP 6) | Ubuntu 24.04 LTS | Wi-Fi : `192.168.1.7` (TP 1), puis `192.168.1.23` (TP 2) ; privé hôte : `192.168.50.254`, plus `.5`, `.10`, `.20` (TP 5) |
| VM2 « Ethical-Hacker-Kali » | Client Linux (clés SSH, tunnel MariaDB) ; VM partagée par VRDE (TP 3) ; client DHCP (TP 4) ; DNS secondaire ns2 (TP 5) | Kali Linux | `192.168.50.11` ; `192.168.50.50` réservée (TP 4) ; `192.168.50.11` réservée (TP 5) |

Les adresses Wi-Fi changent d'un jour à l'autre, car elles sont attribuées par le DHCP de la box.

Virtualisation : Oracle VirtualBox 7 avec l'Extension Pack.

```
        Wi-Fi de la maison 192.168.1.0/24
   ┌──────────────┬───────────────────┬──────────────────┐
   │              │                   │                  │
MacBook       Dell (Windows)    VM1 « Pentester »        │
(client)      (hôte des VM)     (pont sur le Wi-Fi)      │
                                      │
                    Réseau privé hôte 192.168.50.0/24
                                      │
                                 VM2 « Kali »
```

### Note sur le réseau Wi-Fi

Au début du TP 2, le Mac n'arrivait pas à joindre le Dell ni la VM. Le diagnostic, mené couche par couche, a écarté une à une les hypothèses : pare-feu du Mac (désactivé), pare-feu de Windows (il ne bloque pas ARP), VirtualBox (le problème persistait VM éteinte), changement d'adresse, borne ou canal différents, filtrage MAC de la box. Les requêtes **ARP** échouaient dans les deux sens entre le Mac et le Dell, alors que chacun joignait la box et les autres appareils. Conclusion : le réseau Wi-Fi principal de la box **isole ses clients** entre eux, un réglage non modifiable avec le compte utilisateur de la box. En connectant le Mac et le Dell à un autre réseau Wi-Fi de la box (SSID secondaire en 5 GHz), les machines ont pu communiquer.

## Organisation du dépôt

```
.
├── README.md
├── TP1-SSH.md
├── TP2-VNC-noVNC.md
├── TP3-RDP.md
├── TP4-DHCP-Kea.md
├── TP5-DNS-BIND9.md
├── TP6-SMB-Samba.md
├── PROJET-SMARTTECH.md
├── rapport/                (version PDF du projet)
├── config/
│   ├── tp5-dns-bind9/     (named.conf, zones, sshd_config)
│   ├── tp6-smb-samba/     (smb.conf, extrait de fstab)
│   └── projet-smarttech/  (Kea, zones BIND9, smb.conf, extraits)
├── scripts/
│   ├── tp4-dhcp-kea/
│   └── projet-smarttech/  (matrice.sh)
└── captures/
    ├── tp1-ssh/
    ├── tp2-vnc-novnc/
    ├── tp3-rdp/
    ├── tp4-dhcp-kea/
    ├── tp5-dns-bind9/
    ├── tp6-smb-samba/
    └── projet-smarttech/
```
