#!/bin/bash
# matrice.sh : teste la lecture et l'écriture de 5 comptes sur 5 partages Samba.
# Usage : bash matrice.sh   (les mots de passe sont demandés, jamais affichés)
partages="Direction Projets Comptabilite Administratif Commun"
ident=$(mktemp); trap 'rm -f "$ident"' EXIT
echo "test matrice" > /tmp/matrice.txt
teste() {
  sortie=$(smbclient "//fichiers.glsi.local/$1" -A "$ident" -c "$2" 2>&1)
  case "$sortie" in
    *LOGON_FAILURE*) echo "MDP?" ;;
    *NT_STATUS*)     echo "non" ;;
    *)               echo "oui" ;;
  esac
}
tableau=$(printf '%-11s' Compte; printf '%-15s' $partages)
for u in dir01 dev01 compta01 admin01 support01; do
  read -rsp "Mot de passe Samba de $u : " mdp; echo
  printf 'username=%s\npassword=%s\n' "$u" "$mdp" > "$ident"
  ligne=$(printf '%-11s' $u)
  for p in $partages; do
    l=$(teste $p "ls"); e=$(teste $p "put /tmp/matrice.txt test-$u.txt")
    ligne+=$(printf '%-15s' "L:$l E:$e")
  done
  tableau+=$'\n'"$ligne"
done
echo; echo "L = lecture, E = ecriture"; echo "$tableau"
