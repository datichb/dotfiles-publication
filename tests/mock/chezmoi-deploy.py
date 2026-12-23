#!/usr/bin/env python3
"""Déploiement du faux chezmoi : home/ copié dans $HOME, préfixes dot_, executable_ et private_ traduits.

Même résultat que la boucle bash d'origine, en un seul processus (elle en lançait plusieurs par fichier :
environ 1,5 s par apply, plusieurs centaines d'apply par suite). Appel : chezmoi-deploy.py SOURCE HOME
"""
import os
import shutil
import subprocess
import sys

src, home = sys.argv[1:3]
version = None

for root, dirs, files in os.walk(src):
    rel_root = os.path.relpath(root, src)
    # Comme les exclusions d'origine : .chezmoiscripts/ et tout ce qui commence par .chezmoi à la racine
    dirs[:] = sorted(d for d in dirs if not (rel_root == "." and d.startswith(".chezmoi")))
    for name in sorted(files):
        if rel_root == "." and name.startswith(".chezmoi"):
            continue
        rel = name if rel_root == "." else os.path.join(rel_root, name)
        parts, exe = [], False
        for part in rel.split(os.sep):
            if part.startswith("executable_"):
                part, exe = part[len("executable_"):], True
            if part.startswith("private_"):
                part = part[len("private_"):]
            if part.startswith("dot_"):
                part = "." + part[len("dot_"):]
            parts.append(part)
        out = os.path.join(home, *parts)
        os.makedirs(os.path.dirname(out), exist_ok=True)
        if out.endswith(os.sep + os.path.join("dotfiles", "version.tmpl")):   # seul modèle du dépôt
            if version is None:   # comme version.tmpl : le commit, ou VERSION d'une copie de Homebrew
                if os.path.exists(os.path.join(src, ".git")) or os.path.exists(os.path.join(src, "..", ".git")):
                    version = subprocess.run(["git", "-C", src, "rev-parse", "--short", "HEAD"],
                                             capture_output=True, text=True).stdout
                else:
                    for v in (os.path.join(src, "VERSION"), os.path.join(src, "..", "VERSION")):
                        if os.path.isfile(v):
                            version = open(v).read().strip(); break
                    else:
                        version = ""
            with open(out[:-len(".tmpl")], "w") as fh:
                fh.write(version)
            continue
        existed = os.path.lexists(out)
        shutil.copyfile(os.path.join(src, rel), out)    # comme cp : écrit à travers un lien, garde les droits d'un fichier existant
        if not existed:
            shutil.copymode(os.path.join(src, rel), out)
        if exe:
            os.chmod(out, (os.stat(out).st_mode & 0o777) | 0o111)
