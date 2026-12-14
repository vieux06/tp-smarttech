#!/usr/bin/env python3
"""Provisionnement SMARTTECH.

Lit spec/matrice-droits.yaml puis cree ou met a jour : groupes, utilisateurs
Linux, comptes Samba, dossiers de partage et dossiers personnels.
Relancable sans erreur ni doublon (idempotent).

Les mots de passe ne sont JAMAIS dans le depot : ils sont lus (ou generes
s'ils manquent) dans /etc/smarttech/secrets.txt (root, mode 600).
"""
import grp
import os
import pwd
import secrets
import string
import subprocess
import sys

import yaml

RACINE = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SPEC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(RACINE, "spec", "matrice-droits.yaml")
FICHIER_SECRETS = "/etc/smarttech/secrets.txt"
RACINE_HOMES = "/srv/samba/homes"


def run(cmd, entree=None):
    subprocess.run(cmd, check=True, text=True, input=entree, stdout=subprocess.DEVNULL)


def groupe_existe(nom):
    try:
        grp.getgrnam(nom)
        return True
    except KeyError:
        return False


def utilisateur_existe(nom):
    try:
        pwd.getpwnam(nom)
        return True
    except KeyError:
        return False


def charger_secrets():
    mdps = {}
    if os.path.exists(FICHIER_SECRETS):
        with open(FICHIER_SECRETS) as f:
            for ligne in f:
                ligne = ligne.strip()
                if ":" in ligne:
                    u, p = ligne.split(":", 1)
                    mdps[u] = p
    return mdps


def mot_de_passe(user, mdps):
    if user not in mdps:
        alphabet = string.ascii_letters + string.digits
        mdps[user] = "".join(secrets.choice(alphabet) for _ in range(14))
        os.makedirs(os.path.dirname(FICHIER_SECRETS), mode=0o700, exist_ok=True)
        with open(FICHIER_SECRETS, "a") as f:
            f.write(f"{user}:{mdps[user]}\n")
        os.chmod(FICHIER_SECRETS, 0o600)
        print(f"   mot de passe genere pour {user} (dans {FICHIER_SECRETS})")
    return mdps[user]


def valider(spec):
    groupes = set(spec.get("groupes") or [])
    erreurs = []
    for u, cfg in (spec.get("utilisateurs") or {}).items():
        for g in cfg.get("groupes") or []:
            if g not in groupes:
                erreurs.append(f"utilisateur {u} : groupe inconnu '{g}'")
    for p, cfg in (spec.get("partages") or {}).items():
        if cfg.get("perso"):
            continue
        for g in (cfg.get("ecriture") or []) + (cfg.get("lecture") or []):
            if g not in groupes:
                erreurs.append(f"partage {p} : groupe inconnu '{g}'")
    if erreurs:
        sys.exit("Matrice invalide :\n  " + "\n  ".join(erreurs))


def creer_groupes(spec):
    print("== Groupes")
    for g in spec["groupes"]:
        if groupe_existe(g):
            print(f"   [ok]    {g}")
        else:
            run(["groupadd", g])
            print(f"   [cree]  {g}")


def creer_utilisateurs(spec, mdps):
    print("== Utilisateurs")
    os.makedirs(RACINE_HOMES, exist_ok=True)
    for user, cfg in spec["utilisateurs"].items():
        groupes = cfg.get("groupes") or []
        home = os.path.join(RACINE_HOMES, user)
        if utilisateur_existe(user):
            etat = "[ok]   "
        else:
            run(["useradd", "-d", home, "-M", "-s", "/usr/sbin/nologin", user])
            etat = "[cree] "
        if groupes:
            run(["usermod", "-aG", ",".join(groupes), user])
        os.makedirs(home, exist_ok=True)
        run(["chown", f"{user}:{user}", home])
        run(["chmod", "700", home])
        # smbpasswd -a sur un compte existant = changement de mot de passe
        mdp = mot_de_passe(user, mdps)
        run(["smbpasswd", "-a", "-s", user], entree=f"{mdp}\n{mdp}\n")
        print(f"   {etat} {user} (groupes : {', '.join(groupes)}) + compte Samba")


def creer_partages(spec):
    print("== Partages")
    for nom, cfg in spec["partages"].items():
        if cfg.get("perso"):
            print(f"   [ok]    {nom} : dossiers personnels sous {RACINE_HOMES}")
            continue
        chemin = cfg["chemin"]
        os.makedirs(chemin, exist_ok=True)
        run(["chown", "root:root", chemin])
        run(["chmod", "0770", chemin])
        # ACL : repartir de zero puis appliquer exactement la matrice
        run(["setfacl", "-b", chemin])
        droits = {}
        for g in cfg.get("lecture") or []:
            droits[g] = "r-x"
        for g in cfg.get("ecriture") or []:
            droits[g] = "rwx"
        if droits:
            acces = [f"g:{g}:{p}" for g, p in droits.items()]
            defaut = ["d:" + e for e in acces]
            run(["setfacl", "-m", ",".join(acces + defaut), chemin])
        resume = ", ".join(f"{g}={p}" for g, p in droits.items()) or "aucun groupe"
        print(f"   [ok]    {nom} : {chemin} ({resume})")


def main():
    if os.geteuid() != 0:
        sys.exit("Lancer avec sudo.")
    with open(SPEC) as f:
        spec = yaml.safe_load(f)
    valider(spec)
    mdps = charger_secrets()
    os.makedirs("/srv/samba", exist_ok=True)
    creer_groupes(spec)
    creer_utilisateurs(spec, mdps)
    creer_partages(spec)
    print("Termine.")


if __name__ == "__main__":
    main()
