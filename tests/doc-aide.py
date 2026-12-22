# doc-aide.py COMMANDES.MD : la doc et l'aide de dotfiles et secret citent les mêmes commandes (#204).
# Une commande = ses mots fixes de tête (au plus trois), tirés des tableaux de commandes.md
# et des lignes de syntaxe de l'aide (comme la complétion, voir complete_usage).
import re, subprocess, sys

def keys(syntax):
    out = set()
    for entry in syntax.split(" · "):
        entry = re.sub(r" \| ", "|", entry.strip())
        words = []
        for w in entry.split():
            alts = w.split("|")
            if all(re.fullmatch(r"[a-z][a-z-]*", a) for a in alts):
                words.append(alts)
            else:
                break
        words = words[:3]
        if not words:
            continue
        combos = [[]]
        for alts in words:
            combos = [c + [a] for c in combos for a in alts]
        out |= {" ".join(c) for c in combos}
    return out

def aide(prog):
    txt = subprocess.run([prog, "help"], capture_output=True, text=True).stdout
    found = set()
    for line in txt.splitlines():
        if re.match(r"  [a-z]", line):
            s = line[2:].split("  ")[0]
            found |= {prog + " " + k for k in keys(s)}
    return found

doc = set()
for line in open(sys.argv[1], encoding="utf-8"):
    m = re.match(r"\| (`(?:dotfiles|secret) [^|]*?)\s*\|", line.replace("\\|", "/"))
    if not m:
        continue
    groups = re.findall(r"`([^`]*)`", m.group(1))
    prog, first = groups[0].split(" ", 1)
    for g in groups:
        if g.startswith("-"):
            continue                       # une option de la même commande
        if g.split(" ", 1)[0] in ("dotfiles", "secret"):
            prog, g = g.split(" ", 1)
        elif g.split()[0] != first.split()[0]:
            g = first.split()[0] + " " + g  # « skills clean » après « brain skills apply »
        doc |= {prog + " " + k for k in keys(g)}
help_ = aide("dotfiles") | aide("secret")
# Une commande de la doc plus précise que l'aide (« brain skills update » pour « brain skills ») compte
def couvert(k, autre):
    return any(k == a or k.startswith(a + " ") or a.startswith(k + " ") for a in autre)
manque_aide = sorted(k for k in doc if not couvert(k, help_))
manque_doc = sorted(k for k in help_ if not couvert(k, doc))
if manque_aide or manque_doc:
    if manque_aide: print("dans la doc, pas dans l'aide :", ", ".join(manque_aide))
    if manque_doc: print("dans l'aide, pas dans la doc :", ", ".join(manque_doc))
    sys.exit(1)

# Les promesses chiffrées de la doc suivent les constantes du code (une seule source)
import os
lib = os.path.join(os.path.dirname(sys.argv[1]), "..", "home", "dot_local", "lib", "dotfiles", "contexte.py")
code = open(lib, encoding="utf-8").read()
def const(name):
    return int(re.search(rf"^{name}\s*=\s*(\d+)", code, re.M).group(1))
warn, archive = map(int, re.search(r"^CURATE_WARN, CURATE_ARCHIVE = (\d+), (\d+)", code, re.M).groups())
fr = lambda n: f"{n:,}".replace(",", " ")
brain = open(os.path.join(os.path.dirname(sys.argv[1]), "brain.md"), encoding="utf-8").read()
promesses = {f"{fr(const('BUDGET'))} caractères": "BUDGET", f"{fr(const('FICHE_MAX'))} caractères": "FICHE_MAX",
             f"{warn} jours": "CURATE_WARN", f"{archive} jours": "CURATE_ARCHIVE"}
faux = [f"{texte} ({nom})" for texte, nom in promesses.items() if texte not in brain]
if faux:
    print("brain.md ne cite plus la valeur du code :", ", ".join(faux))
    sys.exit(1)
