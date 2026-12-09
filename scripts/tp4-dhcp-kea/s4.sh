#!/bin/bash
# TP4 - Etape 4 (sur la VM Ubuntu) : ce que le serveur Kea a distribue
sudo journalctl -u kea-dhcp4-server --since "15 min ago" --no-pager | grep -E 'LEASE_ALLOC|RELEASE' | sed -E 's/^.*kea-dhcp4\[[0-9]+\]: [0-9-]+ //'
echo; echo ">>> Capture 14-serveur-reservation.png"
