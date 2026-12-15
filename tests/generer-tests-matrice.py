#!/usr/bin/env python3
"""Lit la matrice YAML et affiche les tests attendus, une ligne par test :
TYPE utilisateur cible lecture(0/1) ecriture(0/1)"""
import sys
import yaml

spec = yaml.safe_load(open(sys.argv[1]))
users = spec["utilisateurs"]
for u, cfg in users.items():
    groupes = set(cfg.get("groupes") or [])
    for nom, p in spec["partages"].items():
        if p.get("perso"):
            continue
        ecr = set(p.get("ecriture") or [])
        lec = set(p.get("lecture") or [])
        w = bool(groupes & ecr)
        r = w or bool(groupes & lec)
        print("PARTAGE", u, nom, int(r), int(w))
        if p.get("chiffrement") and w:
            print("CHIFFRE", u, nom, 1, 1)
    # dossiers personnels : le sien oui, celui des autres non
    print("HOME", u, u, 1, 1)
    for autre in users:
        if autre != u:
            print("HOME", u, autre, 0, 0)
