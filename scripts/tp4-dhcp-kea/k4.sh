#!/bin/bash
# TP4 - Etape 4 (sur Kali) : reservation repetee + test avec une autre MAC
VRAIE=08:00:27:4a:f3:6e
FAUSSE=08:00:27:11:22:33
pause() { echo; read -p ">>> $1  [Entree pour continuer] " _; echo; }
sudo -v || exit 1

echo "===== A. Trois demandes de suite avec la vraie MAC ====="
sudo nmcli device disconnect eth0 >/dev/null 2>&1
sudo ip addr flush dev eth0
for i in 1 2 3; do
  sudo rm -f /tmp/t$i.leases
  echo "--- Demande $i ---"
  sudo dhclient -v -1 -lf /tmp/t$i.leases eth0 2>&1 | grep -E 'DHCPACK|bound'
  sudo dhclient -r -lf /tmp/t$i.leases eth0 2>/dev/null
  sleep 2
done
pause "Capture 11-reservation-repetee.png"

echo "===== B. Demande avec une autre MAC ($FAUSSE) ====="
sudo ip link set eth0 down; sudo ip link set eth0 address $FAUSSE; sudo ip link set eth0 up
sudo rm -f /tmp/mac.leases
sudo dhclient -v -1 -lf /tmp/mac.leases eth0 2>&1 | grep -E 'DHCPOFFER|DHCPACK|bound|No DHCPOFFERS'
ip -br link show eth0; ip -br a show eth0
pause "Capture 12-autre-mac-plage.png"

echo "===== Retour a la vraie MAC ($VRAIE) ====="
sudo dhclient -r -lf /tmp/mac.leases eth0 2>/dev/null
sudo ip link set eth0 down; sudo ip link set eth0 address $VRAIE; sudo ip link set eth0 up
sudo nmcli device connect eth0 >/dev/null
sleep 4
ip -br link show eth0; ip -br a show eth0
echo; echo ">>> Capture 13-retour-mac-reservee.png  (fin du script)"
