# TP de synthèse : infrastructure automatisée SMARTTECH (domaine glsi.lan)

Kea (DHCP), BIND (DNS), SSH par clé, RDP/noVNC, Samba, partage Windows,
provisionnement idempotent et tests automatisés.

## Plan d'adressage (réseau hôte uniquement 192.168.56.0/24)

| Machine | Nom DNS | Adresse | Rôle |
|---|---|---|---|
| PC-WIN (Windows 11) | pc-win.glsi.lan | 192.168.56.1 (statique) | client, partage Direction |
| srv (Ubuntu) | srv.glsi.lan, fichiers.glsi.lan, bureau.glsi.lan | 192.168.56.10 (statique) | Kea, BIND, SSH, Samba, xrdp, noVNC |
| cli-linux | cli-linux.glsi.lan | 192.168.56.50 (réservation DHCP) | client de test |

Pool DHCP : 192.168.56.100 à 192.168.56.200. La carte en pont de srv (Internet)
n'est jamais utilisée par Kea, BIND ni Samba.

## Arborescence

- `config/kea`, `config/dns`, `config/samba`, `config/ssh` : fichiers de configuration versionnés
- `config/desktop` : xstartup, services VNC et noVNC
- `config/fstab-cli-linux.txt` : montage permanent du partage Direction
- `spec/matrice-droits.yaml` : qui accède à quoi (source de vérité)
- `scripts/linux/provisionner.py` : crée ou met à jour groupes, utilisateurs, comptes Samba, dossiers
- `scripts/windows` : `configurer-partage.ps1` et `restaurer-pc.ps1`
- `tests/lancer-tests.sh` : tests automatisés, lancés depuis cli-linux

## Matrice des droits

| | projets | direction | homes |
|---|---|---|---|
| bouki | lecture/écriture | aucun | son dossier |
| toto | lecture/écriture | aucun | son dossier |
| dg | lecture/écriture | lecture/écriture (chiffré) | son dossier |

## Utilisation

Déployer une config versionnée (exemple Kea) :
`sudo cp config/kea/kea-dhcp4.conf /etc/kea/ && sudo systemctl restart kea-dhcp4-server`

Provisionner les comptes et dossiers (relançable) : `sudo ./scripts/linux/provisionner.py`

Lancer les tests depuis cli-linux : `./tests/lancer-tests.sh`

Partage Windows (PowerShell administrateur) : `.\configurer-partage.ps1`
Remise en état de PC-WIN en fin de TP : `.\restaurer-pc.ps1`

## Sécurité

- SMB3 minimum, signature obligatoire, chiffrement exigé sur `direction`, aucun accès invité
- Samba, Kea et BIND limités au réseau hôte uniquement ; pare-feu firewalld limité à 192.168.56.0/24
- SSH par clé uniquement, connexion root refusée
- Aucun mot de passe dans le dépôt : les comptes Samba lisent
  `/etc/smarttech/secrets.txt` (hors dépôt, droits 600) ; Windows demande le mot de passe à l'exécution ;
  cli-linux utilise `/root/.smb-pc-win` (droits 600)

Rapport du TP : [docs/Rapport_TP_Synthese_SMARTTECH.pdf](docs/Rapport_TP_Synthese_SMARTTECH_Vieux.pdf)
