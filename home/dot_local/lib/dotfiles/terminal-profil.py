#!/usr/bin/env python3
"""Profils du Terminal aux couleurs de la charte (#236) : terminal-profil.py DOSSIER → « dotfiles clair.terminal »
et « dotfiles sombre.terminal ». Les 16 couleurs ANSI viennent de la charte (docs/charte-graphique.md, rangée T de
la maquette) : le CLI, l'invite, fzf et ls gardent leurs couleurs de base et prennent ces teintes. Les couleurs d'un
profil Terminal sont des NSColor archivés (NSKeyedArchiver), écrits ici avec plistlib, sans dépendance."""
import plistlib
import sys
from pathlib import Path

ANSI = ("Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White")
THEMES = {
    "clair": {"fond": "#F4EFE4", "texte": "#1A1D1B", "curseur": "#1F6B5E", "selection": "#DCE9E4",
              "ansi": ["#1A1D1B", "#9B1C1C", "#14532D", "#8A4208", "#1F5A9E", "#7A2E8E", "#1F6B5E", "#3A4250"],
              "vif": ["#4B4F49", "#B42318", "#176B44", "#8A6420", "#2B5FB5", "#8E3AA3", "#0E6A80", "#1A1D1B"]},
    # Fond anthracite, pas noir, et couleurs franches plutôt que pastel (retour de la séance 1 de #243) ;
    # chaque couleur d'écriture garde au moins 5,1 : 1 sur le fond
    "sombre": {"fond": "#22282A", "texte": "#F1EDE3", "curseur": "#45CFC3", "selection": "#2F4A46",
               "ansi": ["#343D3F", "#F26D6D", "#3CCB9A", "#EDB548", "#6EA8F7", "#C48BF5", "#45CFC3", "#D5DBE8"],
               "vif": ["#BCC3BC", "#FF8F8F", "#62E3B5", "#F7CB6A", "#93BEFF", "#D8A9FF", "#72E5DA", "#F1EDE3"]},
}


def color(hexa):
    """Un NSColor RGB archivé, comme le Terminal les range dans un profil."""
    r, g, b = (int(hexa[i:i + 2], 16) / 255 for i in (1, 3, 5))
    return plistlib.dumps({
        "$archiver": "NSKeyedArchiver", "$version": 100000, "$top": {"root": plistlib.UID(1)},
        "$objects": ["$null", {"NSColorSpace": 1, "NSRGB": f"{r:.6f} {g:.6f} {b:.6f}\0".encode(), "$class": plistlib.UID(2)},
                     {"$classname": "NSColor", "$classes": ["NSColor", "NSObject"]}]}, fmt=plistlib.FMT_BINARY)


def profile(name, t):
    p = {"name": name, "type": "Window Settings", "ProfileCurrentVersion": 2.07,
         "BackgroundColor": color(t["fond"]), "TextColor": color(t["texte"]), "TextBoldColor": color(t["texte"]),
         "CursorColor": color(t["curseur"]), "SelectionColor": color(t["selection"]), "UseBrightBold": False}
    for i, n in enumerate(ANSI):
        p[f"ANSI{n}Color"] = color(t["ansi"][i])
        p[f"ANSIBright{n}Color"] = color(t["vif"][i])
    return p


def main(out):
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    for theme, t in THEMES.items():
        name = f"dotfiles {theme}"
        (out / f"{name}.terminal").write_bytes(plistlib.dumps(profile(name, t), fmt=plistlib.FMT_XML))
        print(out / f"{name}.terminal")


if __name__ == "__main__":
    main(sys.argv[1])
