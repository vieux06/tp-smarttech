#!/usr/bin/env bash
# Tests automatises SMARTTECH - a lancer depuis cli-linux.
# Les mots de passe sont lus a la volee depuis srv (jamais stockes ici).
RACINE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SPEC="$RACINE/spec/matrice-droits.yaml"
SRV="srv.glsi.lan"
SSH_USER="vieux"
PASS=0; FAIL=0

ok()  { echo "[PASS] $1"; PASS=$((PASS+1)); }
ko()  { echo "[FAIL] $1"; FAIL=$((FAIL+1)); }
check()     { local n="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$n"; else ko "$n"; fi; }
check_not() { local n="$1"; shift; if "$@" >/dev/null 2>&1; then ko "$n"; else ok "$n"; fi; }
section()   { echo; echo "== $1"; }

echo "Tests SMARTTECH - $(date '+%Y-%m-%d %H:%M:%S') - $(hostname)"

# --- Matrice : synchronisation depuis srv (pour l'ajout en direct) ---
mkdir -p "$RACINE/spec"
if scp -q -o BatchMode=yes -o ConnectTimeout=5 "$SSH_USER@$SRV:tp-smarttech/spec/matrice-droits.yaml" "$SPEC" 2>/dev/null; then
  echo "(matrice synchronisee depuis srv)"
else
  echo "(srv injoignable : matrice locale utilisee)"
fi

# --- Mots de passe, lus a la volee ---
declare -A PW
while IFS=: read -r u p; do [ -n "$u" ] && PW[$u]="$p"; done < <(
  ssh -o BatchMode=yes -o ConnectTimeout=5 "$SSH_USER@$SRV" 'sudo -n /usr/bin/cat /etc/smarttech/secrets.txt' 2>/dev/null)

# --- Fonctions ---
smb()    { local u="$1" s="$2" c="$3"; shift 3
           PASSWD="${PW[$u]}" smbclient "//$SRV/$s" -U "$u" -W GLSI -m SMB3 "$@" -c "$c" 2>&1; }
smb_ok() { local out; out=$(smb "$@"); local rc=$?; [ $rc -eq 0 ] && ! grep -q 'NT_STATUS' <<<"$out"; }
peut_lire()   { smb_ok "$1" "$2" "ls"; }
peut_ecrire() { smb_ok "$1" "$2" "put /etc/hostname .t-$1; rm .t-$1"; }
dns_vaut()    { [ "$(getent ahostsv4 "$1" | awk 'NR==1{print $1}')" = "$2" ]; }
ptr_vaut()    { getent hosts "$1" | awk '{print $2}' | grep -qx "$2"; }
est_cname()   { dig +short "@192.168.56.10" "$1" CNAME | grep -qx 'srv.glsi.lan.'; }
port_ouvert() { nc -z -w 3 "$SRV" "$1"; }
ssh_cle()     { ssh -o BatchMode=yes -o PasswordAuthentication=no -o ConnectTimeout=5 "$SSH_USER@$SRV" true; }
ssh_mdp()     { ssh -o BatchMode=yes -o PubkeyAuthentication=no -o PreferredAuthentications=password -o ConnectTimeout=5 "$SSH_USER@$SRV" true; }
invite_ok()   { local out; out=$(smbclient "//$SRV/$1" -N -m SMB3 -c ls 2>&1); local rc=$?; [ $rc -eq 0 ] && ! grep -q 'NT_STATUS' <<<"$out"; }
liste_invite_ok() { smbclient -L "//$SRV" -N -m SMB3 2>&1 | grep -q 'Sharename'; }
smb2_ok()     { local out; out=$(PASSWD="${PW[$1]}" smbclient "//$SRV/projets" -U "$1" -W GLSI -m SMB2 -c ls 2>&1); local rc=$?; [ $rc -eq 0 ] && ! grep -q 'NT_STATUS' <<<"$out"; }

# --- 1. DHCP ---
section "DHCP"
IF=$(ip -4 -o addr show | awk '/192\.168\.56\./{print $2; exit}')
check "adresse 192.168.56.50/24 recue sur ${IF:-?}" bash -c "ip -4 -o addr show | grep -q '192\.168\.56\.50/24'"
check "adresse obtenue par bail DHCP" bash -c "nmcli -g DHCP4.OPTION device show '$IF' | grep -q 'ip_address = 192.168.56.50'"
check "serveur DNS recu : 192.168.56.10" bash -c "resolvectl dns '$IF' | grep -q 192.168.56.10"
check "domaine recu : glsi.lan" bash -c "resolvectl domain '$IF' | grep -q glsi.lan"

# --- 2. DNS ---
section "DNS"
for e in "srv.glsi.lan 192.168.56.10" "pc-win.glsi.lan 192.168.56.1" "cli-linux.glsi.lan 192.168.56.50" \
         "fichiers.glsi.lan 192.168.56.10" "bureau.glsi.lan 192.168.56.10"; do
  set -- $e; check "resolution directe $1 -> $2" dns_vaut "$1" "$2"
done
for e in "192.168.56.10 srv.glsi.lan" "192.168.56.1 pc-win.glsi.lan" "192.168.56.50 cli-linux.glsi.lan"; do
  set -- $e; check "resolution inverse $1 -> $2" ptr_vaut "$1" "$2"
done
check "alias fichiers = CNAME de srv" est_cname fichiers.glsi.lan
check "alias bureau = CNAME de srv" est_cname bureau.glsi.lan

# --- 3. SSH ---
section "SSH"
check "connexion SSH par cle" ssh_cle
check_not "connexion SSH par mot de passe refusee" ssh_mdp

# --- 4. Ports ---
section "Ports"
for p in 22 53 445 3389 6080; do check "port $p ouvert sur $SRV" port_ouvert "$p"; done
for p in 139 5901 5905; do check_not "port $p ferme sur $SRV" port_ouvert "$p"; done

# --- 5. Matrice des droits (generee depuis le YAML) ---
section "Matrice des droits (depuis $(basename "$SPEC"))"
while read -r type u cible r w; do
  [ -z "$type" ] && continue
  case "$type" in
    PARTAGE)
      if [ "$r" = 1 ]; then check "$u lit $cible" peut_lire "$u" "$cible"
      else check_not "$u ne lit pas $cible" peut_lire "$u" "$cible"; fi
      if [ "$w" = 1 ]; then check "$u ecrit dans $cible" peut_ecrire "$u" "$cible"
      else check_not "$u n'ecrit pas dans $cible" peut_ecrire "$u" "$cible"; fi ;;
    HOME)
      if [ "$r" = 1 ]; then check "$u accede a son dossier personnel" peut_ecrire "$u" "$cible"
      else check_not "$u n'accede pas au dossier de $cible" peut_lire "$u" "$cible"; fi ;;
  esac
done < <(python3 "$RACINE/tests/generer-tests-matrice.py" "$SPEC")

# --- 6. Securite Samba ---
section "Securite Samba"
check_not "acces invite refuse sur projets" invite_ok projets
check_not "acces invite refuse sur direction" invite_ok direction
check_not "liste anonyme des partages refusee" liste_invite_ok
U1=$(python3 -c "import yaml;print(next(iter(yaml.safe_load(open('$SPEC'))['utilisateurs'])))")
check_not "SMB2 refuse (SMB3 minimum)" smb2_ok "$U1"

# --- 7. Chiffrement ---
section "Chiffrement"
chiffre_actif() {   # $1 utilisateur, $2 partage : session reellement chiffree, vue par srv
  ( echo ls; sleep 8 ) | PASSWD="${PW[$1]}" smbclient "//$SRV/$2" -U "$1" -W GLSI -m SMB3 >/dev/null 2>&1 &
  local pid=$!
  sleep 4
  local st; st=$(ssh -n -o BatchMode=yes -o ConnectTimeout=5 "$SSH_USER@$SRV" 'sudo -n /usr/bin/smbstatus -S' 2>/dev/null)
  wait "$pid" 2>/dev/null
  grep -E "^$2[[:space:]]" <<<"$st" | grep -q -E 'AES|GCM|CCM'
}
config_exige() {    # $1 partage : le smb.conf de srv exige le chiffrement
  ssh -n -o BatchMode=yes -o ConnectTimeout=5 "$SSH_USER@$SRV" "testparm -s 2>/dev/null" \
    | sed -n "/^\[$1\]/,/^\[/p" | grep -q 'smb encrypt = required'
}
while read -r type u cible r w; do
  [ "$type" = "CHIFFRE" ] || continue
  check "$u accede a $cible avec une session chiffree (AES, vue par srv)" chiffre_actif "$u" "$cible"
  check "$cible exige le chiffrement (smb encrypt = required)" config_exige "$cible"
done < <(python3 "$RACINE/tests/generer-tests-matrice.py" "$SPEC")

# --- 8. Partage Windows ---
section "Partage Windows"
check "Direction (pc-win.glsi.lan) monte en cifs" findmnt -t cifs /mnt/direction
check "Direction lisible depuis cli-linux" ls /mnt/direction

echo
echo "Resultat : $PASS reussis, $FAIL echoues"
[ "$FAIL" -eq 0 ]
