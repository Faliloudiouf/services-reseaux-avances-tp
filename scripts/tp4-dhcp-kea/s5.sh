#!/bin/bash
# TP4 - Etape 5 (sur la VM Ubuntu) : bascule des baux vers MySQL + API REST (lease4-get-all)
set -u
read -rsp "Mot de passe MySQL de l utilisateur kea : " MDP; echo
pause() { echo; read -p ">>> $1  [Entree pour continuer] " _; echo; }
titre() { echo; echo "===== $1 ====="; }
sudo -v || exit 1

titre "5.1 Base kea deja initialisee en cours (kea-admin db-init)"
echo "\$ kea-admin db-version mysql -u kea -p ***** -n kea"
sudo kea-admin db-version mysql -u kea -p "$MDP" -n kea 2>&1 | tail -1
echo "\$ nombre de tables dans la base kea"
mysql -u kea -p"$MDP" -h 127.0.0.1 kea -N -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='kea';"
pause "Capture 15-base-mysql-prete.png"

titre "5.2 Kea demarre APRES MariaDB (corrige la panne au demarrage)"
sudo mkdir -p /etc/systemd/system/kea-dhcp4-server.service.d
printf '[Unit]\nAfter=mariadb.service\nWants=mariadb.service\n' | sudo tee /etc/systemd/system/kea-dhcp4-server.service.d/apres-mariadb.conf >/dev/null
sudo systemctl daemon-reload
cat /etc/systemd/system/kea-dhcp4-server.service.d/apres-mariadb.conf

titre "5.3 Nouvelle config : baux dans MySQL + socket de controle + hook lease_cmds"
sudo cp -n /etc/kea/kea-dhcp4.conf /etc/kea/kea-dhcp4.conf.memfile
sudo tee /etc/kea/kea-dhcp4.conf >/dev/null <<EOF
{
  "Dhcp4": {
    "interfaces-config": { "interfaces": [ "enp0s8" ] },

    "lease-database": {
      "type": "mysql",
      "name": "kea",
      "user": "kea",
      "password": "$MDP",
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

    "valid-lifetime": 3600,
    "renew-timer": 900,
    "rebind-timer": 1800,
    "authoritative": true,

    "subnet4": [
      {
        "id": 1,
        "subnet": "192.168.50.0/24",
        "pools": [ { "pool": "192.168.50.100 - 192.168.50.200" } ],
        "option-data": [
          { "name": "routers", "data": "192.168.50.254" },
          { "name": "domain-name-servers", "data": "1.1.1.1, 8.8.8.8" },
          { "name": "domain-name", "data": "glsi.local" }
        ],
        "reservations": [
          { "hw-address": "08:00:27:4a:f3:6e", "ip-address": "192.168.50.50", "hostname": "kali" }
        ]
      }
    ]
  }
}
EOF
sudo chown root:_kea /etc/kea/kea-dhcp4.conf && sudo chmod 640 /etc/kea/kea-dhcp4.conf
sudo grep -A 8 -E '"lease-database"|"control-socket"|"hooks-libraries"' /etc/kea/kea-dhcp4.conf | sed "s/$MDP/*****/"
pause "Capture 16-config-mysql.png"

titre "5.4 Test de syntaxe puis redemarrage"
sudo -u _kea kea-dhcp4 -t /etc/kea/kea-dhcp4.conf 2>&1 | grep -E 'ERROR|lease_cmds|listening' ; echo "code retour du test : ${PIPESTATUS[0]} (0 = OK)"
sudo systemctl restart kea-dhcp4-server
sleep 2
echo "kea-dhcp4-server : $(systemctl is-active kea-dhcp4-server)"
sudo journalctl -u kea-dhcp4-server -n 30 --no-pager | grep -E 'MYSQL|lease_cmds|HOOKS|COMMAND|DHCP4_STARTED|ERROR' | sed -E 's/^.*kea-dhcp4\[[0-9]+\]: [0-9-]+ //'
pause "Capture 17-demarrage-mysql.png"

titre "5.5 Generer des baux dans MySQL"
echo "Maintenant :"
echo "  - sur le Dell (invite de commandes) :  ipconfig /renew"
echo "  - sur Kali :                            sudo nmcli device connect eth0"
pause "Quand c'est fait"
mysql -u kea -p"$MDP" -h 127.0.0.1 kea -e "SELECT INET_NTOA(address) AS ip, HEX(hwaddr) AS mac, hostname, expire FROM lease4;"
pause "Capture 18-baux-dans-mysql.png"

titre "5.6 API REST : installation et config de kea-ctrl-agent"
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y kea-ctrl-agent >/dev/null 2>&1 && echo "kea-ctrl-agent installe"
[ -f /etc/kea/kea-ctrl-agent.conf ] && sudo cp -n /etc/kea/kea-ctrl-agent.conf /etc/kea/kea-ctrl-agent.conf.orig
echo -n "$MDP" | sudo tee /etc/kea/kea-api-password >/dev/null
sudo tee /etc/kea/kea-ctrl-agent.conf >/dev/null <<EOF
{
  "Control-agent": {
    "http-host": "127.0.0.1",
    "http-port": 8000,
    "authentication": {
      "type": "basic",
      "realm": "kea-control-agent",
      "clients": [ { "user": "kea-api", "password": "$MDP" } ]
    },
    "control-sockets": {
      "dhcp4": { "socket-type": "unix", "socket-name": "/run/kea/kea4-ctrl-socket" }
    }
  }
}
EOF
sudo chown root:_kea /etc/kea/kea-ctrl-agent.conf /etc/kea/kea-api-password
sudo chmod 640 /etc/kea/kea-ctrl-agent.conf /etc/kea/kea-api-password
sudo systemctl enable kea-ctrl-agent >/dev/null 2>&1
sudo systemctl restart kea-ctrl-agent
sleep 2
echo "kea-ctrl-agent : $(systemctl is-active kea-ctrl-agent)"
sudo ss -ltnp | grep ':8000 '
pause "Capture 19-ctrl-agent.png"

titre "5.7 Interroger les baux actifs via l'API REST (lease4-get-all)"
echo "\$ curl -u kea-api:***** -H 'Content-Type: application/json' -d '{\"command\": \"lease4-get-all\", \"service\": [\"dhcp4\"]}' http://127.0.0.1:8000/"
curl -s -u kea-api:"$MDP" -H 'Content-Type: application/json' \
  -d '{"command": "lease4-get-all", "service": ["dhcp4"]}' http://127.0.0.1:8000/ | python3 -m json.tool
echo; echo ">>> Capture 20-api-lease4-get-all.png  (fin du script)"
