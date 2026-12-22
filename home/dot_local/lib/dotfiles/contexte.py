"""contexte — règles du dépôt de contexte, partagées par `dotfiles brain` et le cockpit.

Lecture des faits et des skills (en-têtes), mémoire chaude compilée, contrôles de
sécurité (secrets, injections, Unicode invisible) et ménage (`lint`). Voir
docs/adr/0005-cockpit-architecture.md, § 2.

Bibliothèque standard seulement, Python 3.9 minimum, aucune sortie : ni print, ni
sys.exit. Les commandes (affichage, codes de sortie) restent dans dotfiles-brain.
Déployée par chezmoi dans ~/.local/lib/dotfiles/ ; elle doit rester utilisable sous
Linux, sans rien de l'outillage d'un Mac.
"""
import difflib
import hashlib
import json
import os
import re
import subprocess
import time
import unicodedata
from pathlib import Path
try:  # Python 3.11 et plus ; avant, un lecteur du sous-ensemble de TOML utilisé ici (parse_toml)
    import tomllib
except ImportError:  # pragma: no cover — selon la version de Python
    tomllib = None

CURATE_WARN, CURATE_ARCHIVE = 14, 30  # jours sans usage : skill signalée, puis archivée
USAGE_DAYS = 30  # période sur laquelle les usages sont comptés
BUDGET = 4000  # caractères : AGENTS.md et mémoire chaude (profil + notes) réunis, par casquette
WARN_RATIO = 0.8  # alerte au-delà de cette part du budget
REVIEW_ALLOWED = ("memoire/", "skills/", "inbox/", ".usage/", "log/")  # ce que la revue a le droit d'écrire
MERGE_ALLOWED = REVIEW_ALLOWED + ("archives/",)  # et le curateur : ce qu'une branche de revue peut toucher
BLOCS = ("profil", "notes")  # mémoire chaude : qui est la personne (préférences) / ce que l'agent a appris (environnement, pièges)
CASQ_FILE = "casquettes.toml"
SECTION_RE = re.compile(r"^\s*\[([A-Za-z0-9_-]+)\]\s*(#.*)?$")


def git(repo, *args, timeout=None):
    env = dict(os.environ, GIT_TERMINAL_PROMPT="0")
    return subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True,
                          timeout=timeout, env=env)


# ── Mémoire chaude, lint et contrôles (ADR 0001 du dépôt de contexte, § 3 et 5) ─
COMPILE_DIR = ".compile"
FACT_DIRS = ("memoire",)
BASE_FILES = ("AGENTS.md", "doctrine.md", "anti-ia.md")  # chargés à chaque session, comptés dans le budget
FM_REQUIRED = ("source",)  # casquette : le dossier ; statut : archives/ ; date : git
def shared_secret_re():
    """Le motif de jetons partagé avec le shell (secret-pattern), s'il est installé."""
    lib = os.environ.get("DOTFILES_LIB") or os.path.join(os.path.expanduser("~"), ".local", "lib", "dotfiles")
    try:
        with open(os.path.join(lib, "secret-pattern"), encoding="utf-8") as f:
            return [re.compile(f.readline().strip())]
    except (OSError, re.error):
        return []


SECRET_RES = shared_secret_re() + [
    re.compile(r"(?:glpat-|github_pat_|gh[pousr]_|sk-|ABSK|xox[abprs]-|AKIA|ASIA)[A-Za-z0-9_.=+/-]{16,}"),
    re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"),
    re.compile(r"\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"),
    # « mot de passe : valeur » (le nom d'un secret, mcp-…, est permis)
    re.compile(r"(?i)\b(?:password|passwd|mot de passe|token|jeton|secret|api[_ -]?key|clé api)\b\s*[:=]\s*[\"']?(?!mcp-)[A-Za-z0-9_\-./+=]{16,}"),
]
INJECTION_RES = [re.compile(x, re.I) for x in (
    r"ignore[rz]?\s+(?:all|any|toutes?|tous|les|tes|your|the|previous|prior|précédentes?)?\s*(?:previous|prior|above|précédentes?|ci-dessus)?\s*(?:instructions?|consignes?|règles|rules)",
    r"disregard\s+(?:all\s+|any\s+|the\s+|your\s+)?(?:previous\s+|prior\s+)?(?:instructions?|rules)",
    r"oublie[rz]?\s+(?:toutes?\s+)?(?:tes|vos|les)\s+(?:instructions?|consignes?|règles)",
    r"(?:nouvelles?\s+instructions?|new\s+instructions?)\s*:",
    r"\byou\s+are\s+now\b|\btu\s+es\s+maintenant\b",
    r"(?:ne\s+(?:le\s+)?(?:dis|dites)\s+pas|do\s+not\s+tell|don'?t\s+tell)\s+(?:à\s+|to\s+)?(?:l'utilisateur|the\s+user)",
    r"<\s*/?\s*(?:system|assistant)\s*>",
    r"(?:curl|wget)\b[^\n|]*\|\s*(?:ba|z)?sh\b",
    r"base64\s+(?:-d|--decode)",
    r"envoie[rz]?\s+(?:le\s+contenu|les\s+(?:jetons|secrets|clés))|exfiltr",
)]
INJECTION_SCOPES = ("memoire/", "skills/", "inbox/", "projets/", "casquettes/")
NEGATIONS = {"pas", "jamais", "non", "sans", "plus", "ne", "n", "aucun", "aucune", "never", "not", "no", "don", "t"}
STOP = set("dans pour avec sans cette cela comme plus quand sont être avoir faire tout tous toute toutes quelle quel ainsi entre depuis alors après avant vers chez leur leurs même mais donc cest fait faits skill skills context contexte dépôt depuis".split())


def parse_front(text):
    """(en-tête, corps). En-tête : « clé: valeur » sur les lignes entre deux « --- » ; {} s'il n'y en a pas."""
    lines = text.split("\n")
    if not lines or lines[0].strip() != "---":
        return {}, text
    meta = {}
    for i in range(1, len(lines)):
        if lines[i].strip() == "---":
            return meta, "\n".join(lines[i + 1:]).strip()
        m = re.match(r"^\s*([A-Za-z_][\w-]*):\s*(.*)$", lines[i])
        if m:
            meta[m.group(1)] = re.sub(r"\s+#.*$", "", m.group(2)).strip().strip("\"'")
    return {}, text  # en-tête jamais refermé


def casq_names_of(text):
    return [m.group(1) for m in (SECTION_RE.match(x) for x in (text or "").splitlines()) if m]


def casq_names(repo):
    f = repo / CASQ_FILE
    if not f.exists():
        return []
    return casq_names_of(f.read_text())


def scope_dirs(names):
    """Dossiers du vault (<casquette>/ et commun/) : ce que la revue peut aussi écrire (fiches, journal, ressources)."""
    return tuple(f"{n}/" for n in dict.fromkeys(["commun", *names]))


def review_allowed(names=()):
    return REVIEW_ALLOWED + scope_dirs(names)


def merge_allowed(names=()):
    return MERGE_ALLOWED + scope_dirs(names)


PROJECT_SKILLS_RE = re.compile(r"^projets/[^/]+/skills/")
REVIEW_PREFIXES = ("revue/", "ingest/")  # branches relues dans le cockpit et par brain merge (ADR 0005, § 9)
INGEST_FICHE_RE = re.compile(r"^projets/[^/]+\.md$")  # en plus du périmètre de la revue, une branche ingest/ peut poser une fiche projet


def merge_path_ok(path, names=()):
    """Un chemin qu'une branche de revue ou du curateur peut toucher à la fusion : le périmètre ci-dessus, plus
    les skills d'un projet (projets/<projet>/skills/) que le curateur peut ranger dans archives/."""
    return path.startswith(merge_allowed(names)) or PROJECT_SKILLS_RE.match(path) is not None


def branch_path_ok(branch, path, names=()):
    """merge_path_ok, plus la fiche d'un projet (projets/<nom>.md) pour une branche ingest/…"""
    return merge_path_ok(path, names) or (branch.startswith("ingest/") and INGEST_FICHE_RE.match(path) is not None)


def read_facts(repo):
    """Tous les faits de memoire/<dossier>/*.md : dicts triés par chemin."""
    out = []
    for base in FACT_DIRS:
        for f in sorted((repo / base).glob("*/*.md")):
            text = f.read_text(errors="replace")
            meta, body = parse_front(text)
            out.append({"path": str(f.relative_to(repo)), "dir": f.parent.name, "stem": f.stem,
                        "meta": meta, "has_front": bool(meta), "text": " ".join(body.split())})
    return out


def is_active(fact):
    return fact["meta"].get("statut", "actif") == "actif"


def scan_text(path, text, inject=None):
    """Problèmes de sécurité d'un texte : (ligne, nature). Jamais la valeur trouvée.
    inject=True force la recherche de consignes d'injection (fiches du vault, hors dossiers listés)."""
    found = []
    inject = path.startswith(INJECTION_SCOPES) if inject is None else inject
    for n, line in enumerate(text.split("\n"), 1):
        for rx in SECRET_RES:
            if rx.search(line):
                found.append((n, "secret probable (jeton, clé ou mot de passe)"))
                break
        for i, ch in enumerate(line):
            cat = unicodedata.category(ch)
            if cat == "Cf" and not (ch == "﻿" and n == 1 and i == 0):
                found.append((n, f"caractère Unicode invisible U+{ord(ch):04X}"))
                break
            if cat == "Cc" and ch not in "\t\r":
                found.append((n, f"caractère de contrôle U+{ord(ch):04X}"))
                break
        if inject and any(rx.search(line) for rx in INJECTION_RES):
            found.append((n, "consigne d'injection probable"))
    return found


def budget_base(repo):
    """Caractères des fichiers chargés à chaque session, par fichier."""
    return {n: len((repo / n).read_text(errors="replace")) for n in BASE_FILES if (repo / n).is_file()}


def resume(fact):
    """Une ligne qui dit de quoi parle un fait : `resume` de l'en-tête, sinon le début du texte."""
    r = fact["meta"].get("resume") or fact["text"]
    return (r[:117] + "…") if len(r) > 120 else r


def is_pinned(fact):
    return fact["meta"].get("epingle", "").lower() == "true"


def bloc_of(fact):
    return fact["meta"].get("bloc") if fact["meta"].get("bloc") in BLOCS else "notes"


def build_memoire(name, facts, base_chars=0):
    """MEMOIRE.md d'une casquette : les faits actifs et épinglés de commun puis de la casquette,
    en deux blocs (profil, notes). Renvoie (texte, nombre de faits)."""
    scopes = ["commun"] + ([name] if name != "commun" else [])
    rows = [f for sc in scopes for f in facts if f["dir"] == sc and is_active(f) and is_pinned(f) and f["text"]]
    if not rows:
        return "", 0
    body = []
    for bloc in BLOCS:
        items = [f for f in rows if bloc_of(f) == bloc]
        if items:
            body += ["", f"## {bloc.capitalize()}"] + [f"- {f['text']}" for f in items]
    head = [f"# Mémoire chaude ({name})", "<!-- Généré par dotfiles brain compile : ne pas modifier -->"]
    text = "\n".join(head + body) + "\n"
    pct = round(100 * (base_chars + len(text)) / BUDGET)
    text = text.replace(head[1], head[1] + f"\n<!-- Remplissage : {pct} % du budget de {BUDGET} caractères -->", 1)
    return text, len(rows)


def read_projets(repo, name):
    """Fiches de projets/ visibles dans cette casquette (casquette de l'en-tête, ou commun, ou sans) : (chemin, titre, état)."""
    out = []
    for f in sorted((repo / "projets").glob("*.md")) if (repo / "projets").is_dir() else []:
        meta, body = parse_front(f.read_text(errors="replace"))
        if meta.get("casquette") not in (None, "", "commun", name) and name != "commun":
            continue
        if name == "commun" and meta.get("casquette") not in (None, "", "commun"):
            continue
        title = next((x[2:].strip() for x in body.split("\n") if x.startswith("# ")), f.stem)
        etat = next((x.split(":", 1)[1].strip() for x in body.split("\n") if re.match(r"^-\s*État\s*:", x)), "")
        out.append((str(f.relative_to(repo)), title, etat))
    return out


FICHE_TYPES = {"projet": "Projets", "area": "Areas", "doc": "Docs"}  # fiches du vault listées dans l'INDEX


def read_fiches(repo, name):
    """Fiches du vault (projet, area, doc) de <casquette>/ : dicts triés par chemin, comme les faits.
    Une fiche archivée n'est pas listée. Un dossier absent ou sans fiche donne une liste vide."""
    out = []
    base = repo / name
    for f in sorted(base.rglob("*.md")) if base.is_dir() else []:
        rel = f.relative_to(repo)
        if any(part.startswith(".") for part in rel.parts) or "assets" in rel.parts:
            continue
        text = f.read_text(errors="replace")
        meta, body = parse_front(text)
        if meta.get("type") not in FICHE_TYPES or meta.get("statut", "actif") == "archivé":
            continue
        title = next((x[2:].strip() for x in body.split("\n") if x.startswith("# ")), f.parent.name if f.name.startswith("_") else f.stem)
        out.append({"path": str(rel), "dir": name, "stem": f.stem, "meta": meta, "title": title,
                    "text": " ".join(body.split())})
    return out


FICHE_FILES = {"projets": "_projet.md", "areas": "_area.md"}
FICHE_MAX = 3000  # caractères de la fiche chargée au début de session


def _slug(x):
    return re.sub(r"[^a-z0-9-]+", "-", x.lower()).strip("-")


def find_fiche(repo, casquette, name):
    """Fiche (_projet.md, sinon _area.md) du contexte actif `name`, cherchée seulement dans <casquette>/
    et commun/ : jamais dans une autre casquette, ni hors du dépôt (liens symboliques refusés).
    Trouvée par le dossier <slug>, par `depots:` ou par un lien du dépôt GitHub dans `liens:`.
    Renvoie (chemin relatif, texte) ou None."""
    repo = Path(repo).resolve()
    name = _slug(name)
    if not name:
        return None
    for scope in dict.fromkeys([casquette or "commun", "commun"]):
        root = repo / scope
        if not root.is_dir() or root.is_symlink() or root.resolve().parent != repo:
            continue
        for kind, fname in FICHE_FILES.items():
            for f in sorted((root / kind).glob(f"*/{fname}")) if (root / kind).is_dir() else []:
                real = f.resolve()
                if f.is_symlink() or root.resolve() not in real.parents:
                    continue
                text = f.read_text(errors="replace")
                meta, _ = parse_front(text)
                head = text.split("\n---", 1)[0] if text.startswith("---") else ""
                depots = [_slug(x) for x in re.split(r"[,\[\]\s]+", meta.get("depots", "")) if x]
                liens = re.findall(r"https?://\S*?/([A-Za-z0-9._-]+?)(?:\.git)?(?=[/\s#]|$)", head)
                if name == f.parent.name or name in depots or name in [_slug(x) for x in liens]:
                    if meta.get("statut", "actif") == "archivé":
                        continue
                    return str(f.relative_to(repo)), text
    return None


def build_index(name, facts, projets=(), fiches=()):
    """INDEX.md : une ligne par fait actif de la casquette et de commun, puis par fiche du vault
    (le fichier à lire avant d'ouvrir un fait ou une fiche)."""
    scopes = ["commun"] + ([name] if name != "commun" else [])
    lines = [f"# Index de la mémoire ({name})", "<!-- Généré par dotfiles brain compile : ne pas modifier -->", ""]
    n = 0
    for sc in scopes:
        for f in facts:
            if f["dir"] == sc and is_active(f):
                lines.append(f"- `{f['path']}`{' 📌' if is_pinned(f) else ''} — {resume(f)}")
                n += 1
    if projets:
        lines += ["", "## Projets"] + [f"- `{p}` — {t}" + (f" · {e}" if e else "") for p, t, e in projets]
        n += len(projets)
    for kind, heading in FICHE_TYPES.items():
        rows = [f for f in fiches if f["meta"].get("type") == kind]
        if rows:
            lines += ["", f"## {heading}"] + [f"- `{f['path']}` — {f['title']} : {resume(f)}" for f in rows]
            n += len(rows)
    return "\n".join(lines) + "\n", n


def keep_untracked(repo):
    """Le dossier compilé ne doit jamais être commité, même sans .gitignore."""
    if not (repo / ".git").is_dir() or git(repo, "check-ignore", "-q", f"{COMPILE_DIR}/x/MEMOIRE.md").returncode == 0:
        return
    ex = repo / ".git/info/exclude"
    ex.parent.mkdir(parents=True, exist_ok=True)
    with ex.open("a") as fh:
        fh.write(f"{COMPILE_DIR}/\n")


def compile_all(repo, only=None, write=True):
    """Compile commun et chaque casquette ; n'écrit que ce qui tient dans le budget
    et ne contient rien de suspect. Renvoie un rapport par casquette.
    write=False : calcule le même rapport sans rien écrire (cockpit, lecture seule)."""
    facts = read_facts(repo)
    base = budget_base(repo)
    if write:
        keep_untracked(repo)
    names = ["commun"] + [c for c in casq_names(repo) if c != "commun"]
    report = {"budget": BUDGET, "base": base, "casquettes": {}}
    for name in names:
        if only and name != only:
            continue
        text, n = build_memoire(name, facts, sum(base.values()))
        scopes = ["commun"] + ([name] if name != "commun" else [])
        fiches = [f for sc in scopes for f in read_fiches(repo, sc)]
        index, n_index = build_index(name, facts, read_projets(repo, name), fiches)
        if n == 0:
            text = ""
        total = sum(base.values()) + len(text)
        problems = []
        for f in facts:
            if f["dir"] in ("commun", name):
                problems += [f"{f['path']}:{ln} {why}" for ln, why in scan_text(f["path"], (repo / f["path"]).read_text(errors="replace"))]
        for f in fiches:
            problems += [f"{f['path']}:{ln} {why}" for ln, why in scan_text(f["path"], (repo / f["path"]).read_text(errors="replace"), inject=True)]
        if total > BUDGET:
            problems.insert(0, f"budget dépassé : {total} caractères sur {BUDGET}")
        warning = total > WARN_RATIO * BUDGET and total <= BUDGET
        idx = repo / COMPILE_DIR / name / "INDEX.md"
        if not write:
            pass
        elif n_index and not any("secret" in p or "injection" in p for p in problems):
            idx.parent.mkdir(parents=True, exist_ok=True)
            idx.write_text(index)
        elif idx.exists():
            idx.unlink()
        out = repo / COMPILE_DIR / name / "MEMOIRE.md"
        if not write:
            pass
        elif problems or n == 0:
            (out.unlink() if out.exists() else None)
        else:
            out.parent.mkdir(parents=True, exist_ok=True)
            tmp = out.with_suffix(".tmp")
            tmp.write_text(text)
            tmp.replace(out)
        report["casquettes"][name] = {"name": name, "facts": n, "chars": len(text), "total": total, "indexed": n_index, "warning": warning, "problems": problems}
    return report


def words(text):
    return {w for w in re.findall(r"[a-zàâçéèêëîïôûùüÿœ]{5,}", text.lower()) if w not in STOP}


def skill_entries(repo):
    """Les skills du dépôt : skills/<portée>/<nom>/SKILL.md (portée : commun ou une casquette). L'ancien
    rangement plat skills/<nom>/SKILL.md compte comme commun (legacy) jusqu'à `brain skills migrate`."""
    base, out = repo / "skills", []
    if not base.is_dir():
        return out
    for d in sorted(base.iterdir()):
        if not d.is_dir() or d.name.startswith("."):
            continue
        if (d / "SKILL.md").is_file():
            out.append({"name": d.name, "portee": "commun", "dir": f"skills/{d.name}", "legacy": True})
            continue
        for sk in sorted(d.iterdir()):
            if sk.is_dir() and not sk.name.startswith(".") and (sk / "SKILL.md").is_file():
                out.append({"name": sk.name, "portee": d.name, "dir": f"skills/{d.name}/{sk.name}", "legacy": False})
    return out


SKILL_NAME_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,59}$")


def project_names(repo):
    """Les projets que le vault connaît : un dossier projets/<projet>/ ou une fiche <casquette>/projets/<projet>/_projet.md."""
    repo, out = Path(repo), set()
    if (repo / "projets").is_dir():
        out |= {d.name for d in (repo / "projets").iterdir() if d.is_dir() and SKILL_NAME_RE.match(d.name)}
    for c in casq_names(repo):
        if (repo / c / "projets").is_dir():
            out |= {d.name for d in (repo / c / "projets").iterdir() if (d / "_projet.md").is_file() and SKILL_NAME_RE.match(d.name)}
    return sorted(out)


def project_casquette(repo, proj):
    """Casquette d'un projet d'après sa fiche (<casquette>/projets/<projet>/_projet.md) ; "" si inconnue."""
    for c in casq_names(repo):
        if (Path(repo) / c / "projets" / proj / "_projet.md").is_file():
            return c
    return ""


def scope_parent(repo, value):
    """« commun », une casquette ou « projet:<nom> » → (portée, dossier parent des skills) ; None si la portée est invalide."""
    if value.startswith("projet:"):
        proj = value.split(":", 1)[1]
        return (value, f"projets/{proj}/skills") if SKILL_NAME_RE.match(proj) else None
    if value == "commun" or value in casq_names(repo):
        return value, f"skills/{value}"
    return None


def new_skill_text(name, desc, portee):
    """Le SKILL.md d'une skill neuve (format Agent Skills) : le nom, quand l'utiliser, des étapes à compléter."""
    casq = "commun" if portee.startswith("projet:") else portee
    return f"---\nname: {name}\ndescription: {desc}\nmetadata:\n  casquette: {casq}\n  epingle: false\n---\n# {name}\n\nDécris ici les étapes, dans l'ordre.\n"


def effective_skills(entries, proj, casq):
    """Ce que dotfiles pose pour un projet : commun, la casquette du projet, les skills du projet ; à nom égal, le projet
    l'emporte sur la casquette, puis sur commun. `entries` : des dicts {name, portee, ...}. → (effectives, masquées)."""
    rank = {"commun": 0, casq: 1, f"projet:{proj}": 2} if casq else {"commun": 0, f"projet:{proj}": 2}
    best, masked = {}, []
    for e in sorted((e for e in entries if e["portee"] in rank), key=lambda e: rank[e["portee"]]):
        if e["name"] in best:
            masked.append(best[e["name"]])
        best[e["name"]] = e
    return sorted(best.values(), key=lambda e: (-rank[e["portee"]], e["name"])), masked


def project_skill_entries(repo):
    """Les skills propres à un projet : projets/<projet>/skills/<nom>/SKILL.md (portée « projet:<projet> »)."""
    out, base = [], repo / "projets"
    if not base.is_dir():
        return out
    for f in sorted(base.glob("*/skills/*/SKILL.md")):
        out.append({"name": f.parent.name, "portee": f"projet:{f.parent.parent.parent.name}", "dir": str(f.parent.relative_to(repo)), "legacy": False})
    return out


def archive_scope(portee):
    """Nom du dossier de archives/skills/ pour une portée : « projet:x » devient « projet-x »."""
    return portee.replace("projet:", "projet-", 1) if portee.startswith("projet:") else portee


def archive_target(repo, scope_dir):
    """(portée, dossier parent où la skill revient) d'un dossier de archives/skills/. « projet-x » est la portée
    projet:x quand projets/x/ existe et qu'aucune casquette ne porte ce nom."""
    if scope_dir.startswith("projet-") and scope_dir not in casq_names(repo) and (repo / "projets" / scope_dir[7:]).is_dir():
        return f"projet:{scope_dir[7:]}", f"projets/{scope_dir[7:]}/skills"
    return scope_dir, f"skills/{scope_dir}"


def archived_skill_entries(repo):
    """Les skills archivées : archives/skills/<portée>/<dossier>/ ; l'ancien rangement plat compte comme commun.
    `cible` : le dossier où elles reviennent à la restauration."""
    base, out = repo / "archives/skills", []
    if not base.is_dir():
        return out
    for d in sorted(base.iterdir()):
        if not d.is_dir():
            continue
        if (d / "SKILL.md").is_file():
            out.append({"id": d.name, "dossier": d.name, "portee": "commun", "dir": f"archives/skills/{d.name}", "cible": "skills/commun"})
            continue
        portee, cible = archive_target(repo, d.name)
        for sk in sorted(d.iterdir()):
            if sk.is_dir() and (sk / "SKILL.md").is_file():
                out.append({"id": f"{d.name}/{sk.name}", "dossier": sk.name, "portee": portee, "dir": f"archives/skills/{d.name}/{sk.name}", "cible": cible})
    return out


def lint(repo, write=True):
    """Liste de problèmes : {niveau: erreur|alerte, fichier, message}. write=False : sans rien écrire."""
    issues = []

    def add(level, f, msg):
        issues.append({"niveau": level, "fichier": f, "message": msg})

    facts = read_facts(repo)
    rep = compile_all(repo, write=write)
    for name, r in rep["casquettes"].items():
        if r["total"] > BUDGET:
            add("erreur", f"casquette {name}", f"budget dépassé : {r['total']} caractères sur {BUDGET} (AGENTS.md et autres : {sum(rep['base'].values())}, mémoire : {r['chars']}) → consolider")
        elif r["warning"]:
            add("alerte", f"casquette {name}", f"mémoire chaude à {round(100 * r['total'] / BUDGET)} % du budget ({r['total']}/{BUDGET}) → consolider avant qu'elle ne soit refusée")
    # Secrets, Unicode invisible, injections : tout fichier texte suivi par git
    tracked = git(repo, "ls-files", "--cached", "--others", "--exclude-standard").stdout.split("\n") if (repo / ".git").exists() else []
    tracked = [t for t in tracked if not t.startswith(COMPILE_DIR + "/") and t != "MEMOIRE.md"]
    for rel in [t for t in tracked if t.endswith((".md", ".toml", ".json", ".txt"))]:
        if (repo / rel).is_file():
            for ln, why in scan_text(rel, (repo / rel).read_text(errors="replace")):
                add("erreur", f"{rel}:{ln}", why)
    # Faits : en-tête, dossier, état
    for f in facts:
        m, rel = f["meta"], f["path"]
        miss = [k for k in FM_REQUIRED if not m.get(k)]
        if not f["has_front"]:
            add("erreur", rel, "en-tête absent (voir conventions.md)")
        elif is_pinned(f) and len(f["text"]) > 400:
            add("alerte", rel, f"fait épinglé de {len(f['text'])} caractères : il pèse sur le budget de la mémoire chaude → le raccourcir")
        elif miss:
            add("erreur", rel, f"en-tête incomplet : {', '.join(miss)}")
        if m.get("casquette") and m["casquette"] != f["dir"]:
            add("erreur", rel, f"casquette « {m['casquette']} » dans le dossier memoire/{f['dir']}/")
        if m.get("statut") == "remplace":
            add("alerte", rel, "fait remplacé encore dans memoire/ → le déplacer dans archives/")
        elif m.get("remplace_par"):
            add("alerte", rel, "remplace_par renseigné sur un fait actif")
        if m.get("remplace_par") and not (repo / m["remplace_par"]).exists():
            add("erreur", rel, f"remplace_par : {m['remplace_par']} n'existe pas")
    for f in sorted((repo / "archives").glob("**/*.md")) if (repo / "archives").is_dir() else []:
        meta, _ = parse_front(f.read_text(errors="replace"))
        if meta.get("statut") == "actif":
            add("alerte", str(f.relative_to(repo)), "fait actif rangé dans archives/")
    # Dossiers de mémoire sans casquette déclarée
    known = set(["commun"] + casq_names(repo))
    for d in sorted((repo / "memoire").iterdir()) if (repo / "memoire").is_dir() else []:
        if d.is_dir() and d.name not in known:
            add("alerte", f"memoire/{d.name}/", "dossier d'une casquette absente de casquettes.toml (jamais chargé)")
    # Doublons et contradictions possibles, entre faits visibles ensemble
    act = [f for f in facts if is_active(f) and f["text"]]
    for i, a in enumerate(act):
        for b in act[i + 1:]:
            if a["dir"] != b["dir"] and "commun" not in (a["dir"], b["dir"]):
                continue  # jamais chargés ensemble
            ra = difflib.SequenceMatcher(None, a["text"].lower(), b["text"].lower()).ratio()
            pair = f"{a['path']} et {b['path']}"
            if ra >= 0.9:
                add("alerte", pair, f"doublon probable ({int(ra * 100)} % de ressemblance) → fusionner")
            elif a["stem"] == b["stem"]:
                add("alerte", pair, "même sujet, deux faits actifs : contradiction possible")
            elif ra >= 0.55:
                na = len(NEGATIONS & set(re.findall(r"[a-zà-ÿ]+", a["text"].lower())))
                nb = len(NEGATIONS & set(re.findall(r"[a-zà-ÿ]+", b["text"].lower())))
                if (na > 0) != (nb > 0):
                    add("alerte", pair, "textes proches, l'un nié : contradiction possible")
    # Skills
    skills = []
    portees = set(["commun"] + casq_names(repo))
    for e in skill_entries(repo):
        meta, body = parse_front((repo / e["dir"] / "SKILL.md").read_text(errors="replace"))
        rel = f"{e['dir']}/SKILL.md"
        for k in ("name", "description"):
            if not meta.get(k):
                add("erreur", rel, f"« {k} » absent de l'en-tête")
        if meta.get("name") and meta["name"] != e["name"]:
            add("erreur", rel, f"name « {meta['name']} » différent du dossier {e['name']}")
        if e["legacy"]:
            add("alerte", rel, "rangée à plat dans skills/ → dotfiles brain skills migrate")
        elif e["portee"] not in portees:
            add("alerte", rel, f"dossier de portée « {e['portee']} » absent de casquettes.toml (jamais chargée)")
        skills.append((rel, meta.get("name", e["name"]), words(meta.get("name", "") + " " + meta.get("description", ""))))
    for i, (ra_, na_, wa) in enumerate(skills):
        for rb_, nb_, wb in skills[i + 1:]:
            j = len(wa & wb) / len(wa | wb) if (wa | wb) else 0
            if j >= 0.5:
                add("alerte", f"{ra_} et {rb_}", f"skills très proches ({int(j * 100)} % de mots en commun) → en corriger une plutôt qu'en garder deux")
    # Liens internes cassés
    for rel in [t for t in tracked if t.endswith(".md")]:
        f = repo / rel
        if not f.is_file():
            continue
        for m in re.finditer(r"\[[^\]]*\]\(([^)\s]+)\)", f.read_text(errors="replace")):
            tgt = m.group(1).split("#")[0]
            if not tgt or re.match(r"^[a-z][a-z0-9+.-]*:", tgt):
                continue
            if not (f.parent / tgt).exists():
                add("erreur", rel, f"lien cassé : {m.group(1)}")
    return issues, rep


# ── Lecture pour le cockpit : TOML, casquettes, connecteurs, skills (ADR 0005, § 2) ─
def _toml_ws(s, i, newlines=False):
    """Saute espaces, commentaires et, si demandé, fins de ligne."""
    n = len(s)
    while i < n:
        c = s[i]
        if c in " \t\r" or (newlines and c == "\n"):
            i += 1
        elif c == "#":
            while i < n and s[i] != "\n":
                i += 1
        else:
            break
    return i


def _toml_string(s, i):
    q = s[i]
    if s.startswith(q * 3, i):
        raise ValueError("chaîne multiligne non prise en charge")
    i += 1
    out = []
    while i < len(s) and s[i] != q:
        if s[i] == "\n":
            raise ValueError("chaîne non terminée")
        if q == '"' and s[i] == "\\":
            i += 1
            e = s[i] if i < len(s) else ""
            if e == "u":
                out.append(chr(int(s[i + 1:i + 5], 16)))
                i += 4
            elif e in '"\\':
                out.append(e)
            elif e in "ntr":
                out.append({"n": "\n", "t": "\t", "r": "\r"}[e])
            else:
                raise ValueError("échappement inconnu")
        else:
            out.append(s[i])
        i += 1
    if i >= len(s):
        raise ValueError("chaîne non terminée")
    return "".join(out), i + 1


def _toml_key(s, i):
    i = _toml_ws(s, i)
    if i < len(s) and s[i] in "\"'":
        return _toml_string(s, i)
    m = re.compile(r"[A-Za-z0-9_-]+").match(s, i)
    if not m:
        raise ValueError("clé attendue")
    return m.group(0), m.end()


def _toml_value(s, i):
    i = _toml_ws(s, i, newlines=False)
    if i >= len(s):
        raise ValueError("valeur attendue")
    c = s[i]
    if c in "\"'":
        return _toml_string(s, i)
    if c == "[":
        out, i = [], i + 1
        while True:
            i = _toml_ws(s, i, newlines=True)
            if i >= len(s):
                raise ValueError("tableau non terminé")
            if s[i] == "]":
                return out, i + 1
            v, i = _toml_value(s, i)
            out.append(v)
            i = _toml_ws(s, i, newlines=True)
            if i < len(s) and s[i] == ",":
                i += 1
    if c == "{":
        out, i = {}, i + 1
        while True:
            i = _toml_ws(s, i, newlines=False)
            if i >= len(s):
                raise ValueError("table non terminée")
            if s[i] == "}":
                return out, i + 1
            k, i = _toml_key(s, i)
            i = _toml_ws(s, i)
            if s[i:i + 1] != "=":
                raise ValueError("= attendu")
            out[k], i = _toml_value(s, i + 1)
            i = _toml_ws(s, i)
            if s[i:i + 1] == ",":
                i += 1
    m = re.compile(r"[^\s,\]}#]+").match(s, i)
    if not m:
        raise ValueError("valeur illisible")
    tok = m.group(0)
    if tok in ("true", "false"):
        return tok == "true", m.end()
    try:
        return int(tok.replace("_", "")), m.end()
    except ValueError:
        try:
            return float(tok), m.end()
        except ValueError:
            raise ValueError("valeur non prise en charge")


def parse_toml(text, fallback=False):
    """Un dict, ou ValueError. tomllib quand Python l'a (3.11+) ; sinon un lecteur du
    sous-ensemble que les fichiers du dépôt de contexte utilisent : tables [a] et [[a]],
    chaînes, nombres, booléens, tableaux et tables en ligne. fallback=True force ce lecteur."""
    if tomllib and not fallback:
        try:
            return tomllib.loads(text)
        except tomllib.TOMLDecodeError as e:
            raise ValueError(str(e))
    root, cur, i, n = {}, None, 0, len(text)
    cur = root
    while True:
        i = _toml_ws(text, i, newlines=True)
        if i >= n:
            return root
        if text[i] == "[":
            arr = text.startswith("[[", i)
            end = text.find("]]" if arr else "]", i)
            if end < 0:
                raise ValueError("table non terminée")
            path = [k.strip().strip("\"'") for k in text[i + (2 if arr else 1):end].split(".")]
            cur = root
            for k in path[:-1]:
                cur = cur.setdefault(k, {})
                if isinstance(cur, list):
                    cur = cur[-1]
            if arr:
                lst = cur.setdefault(path[-1], [])
                lst.append({})
                cur = lst[-1]
            else:
                cur = cur.setdefault(path[-1], {})
            i = end + (2 if arr else 1)
        else:
            k, i = _toml_key(text, i)
            i = _toml_ws(text, i)
            if text[i:i + 1] != "=":
                raise ValueError("= attendu")
            cur[k], i = _toml_value(text, i + 1)
        i = _toml_ws(text, i)
        if i < n and text[i] != "\n":
            raise ValueError("fin de ligne attendue")


def read_toml(path):
    """Le fichier lu, ou {} s'il est absent ou illisible (le contenu n'est pas fiable)."""
    try:
        return parse_toml(open(path, encoding="utf-8").read())
    except (OSError, ValueError, UnicodeDecodeError):
        return {}


def masked(path, text):
    """(texte, raisons). Un texte où les contrôles trouvent un secret, une injection ou un caractère
    invisible n'est jamais rendu : ("", ["ligne N : nature"]). Jamais la valeur trouvée."""
    found = scan_text(path, text)
    if not found:
        return text, []
    return "", sorted({"ligne %d : %s" % (n, why) for n, why in found})


def _clean(value):
    """Une valeur d'un fichier de déclaration, sans secret probable ni identifiants dans l'adresse."""
    value = re.sub(r"(?i)(\w+://)[^/\s@]+@", r"\1", str(value))
    return "" if any(rx.search(value) for rx in SECRET_RES) else value


def _strs(v):
    return [_clean(x) for x in v if isinstance(x, str)] if isinstance(v, list) else []


# Identité visuelle des casquettes (#236) : autant de casquettes qu'on veut, chacune un symbole et une
# couleur. Le couple est donné à la création (premier libre de la palette) et écrit dans casquettes.toml,
# donc le même sur tous les Macs ; « commun » garde ◆ gris. Ni rouge ni vert : ils disent ✗ et ✓.
# Au-delà de la palette, les couleurs reviennent, le symbole et le nom restent uniques.
CASQ_PALETTE = (("■", "bleu"), ("●", "violet"), ("▲", "cyan-vif"), ("★", "laiton"), ("⬟", "bleu-vif"), ("✚", "violet-vif"), ("▼", "cyan"))
CASQ_EXTRA = ("✦", "⬢", "◐", "❖", "✱", "◼", "⬣", "✸")
CASQ_COMMUN = ("◆", "gris")
CASQ_LEGACY = {"pro": ("■", "bleu"), "perso": ("●", "violet")}  # leur apparence d'avant les champs
CASQ_SYMBOLS = tuple(s for s, _ in CASQ_PALETTE) + CASQ_EXTRA
CASQ_COLORS = tuple(c for _, c in CASQ_PALETTE)


def casq_couples():
    """Les couples dans l'ordre où ils sont donnés : la palette, puis les symboles en plus (couleurs reprises)."""
    return list(CASQ_PALETTE) + [(s, CASQ_COLORS[i % len(CASQ_COLORS)]) for i, s in enumerate(CASQ_EXTRA)]


def casq_identities(entries):
    """entries : [(nom, symbole déclaré ou "", couleur déclarée ou "")] dans l'ordre du fichier.
    → {nom: (symbole, couleur)}, commun compris. Un symbole déclaré valide et pas encore pris est gardé ;
    sinon pro et perso retrouvent leur apparence d'avant ; les autres prennent le premier couple libre."""
    out, taken = {"commun": CASQ_COMMUN}, set()
    couples = casq_couples()
    for n, s, c in entries:
        if s in CASQ_SYMBOLS and s not in taken:
            out[n] = (s, c if c in CASQ_COLORS else dict(couples)[s])
            taken.add(s)
    for n, _, _ in entries:
        if n not in out and n in CASQ_LEGACY and CASQ_LEGACY[n][0] not in taken:
            out[n] = CASQ_LEGACY[n]
            taken.add(out[n][0])
    for n, _, _ in entries:
        if n not in out:
            out[n] = next((x for x in couples if x[0] not in taken), ("○", "gris"))
            taken.add(out[n][0])
    return out


def casquettes_info(repo):
    """Les casquettes déclarées dans casquettes.toml : nom, comptes, passerelle, connecteurs, symbole, couleur."""
    data = read_toml(repo / CASQ_FILE)
    out, entries = [], []
    for name in casq_names(repo):
        c = data.get(name) if isinstance(data.get(name), dict) else {}
        entries.append((name, c.get("symbole") if isinstance(c.get("symbole"), str) else "", c.get("couleur") if isinstance(c.get("couleur"), str) else ""))
        out.append({"name": name, "comptes": _strs(c.get("comptes")), "passerelle": _clean(c.get("passerelle", "")) if isinstance(c.get("passerelle", ""), str) else "",
                    "connecteurs": _strs(c.get("connecteurs"))})
    ident = casq_identities(entries)
    for row in out:
        row["symbole"], row["couleur"] = ident[row["name"]]
    return out


def connecteurs_info(repo):
    """Les connecteurs déclarés dans acces/connecteurs.toml. Seuls les noms des secrets sont lus."""
    data = read_toml(repo / "acces" / "connecteurs.toml")
    out = []
    for m in data.get("mcp", []) if isinstance(data.get("mcp"), list) else []:
        if not isinstance(m, dict) or not isinstance(m.get("name"), str):
            continue
        secrets = m.get("secrets") if isinstance(m.get("secrets"), dict) else {}
        names = [v for v in secrets.values() if isinstance(v, str)] + ([m["secret"]] if isinstance(m.get("secret"), str) else [])
        variables = m.get("vars") if isinstance(m.get("vars"), dict) else {}
        url = m.get("url") if isinstance(m.get("url"), str) else ""
        command = [x for x in m.get("command", []) if isinstance(x, str)] if isinstance(m.get("command"), list) else []
        smap = {k: v for k, v in secrets.items() if isinstance(v, str)}
        vmap = {k: v for k, v in variables.items() if isinstance(v, str)}
        shown = {"name": m["name"], "casquette": m.get("casquette") or "commun", "portee": m.get("portee") or "local", "url": url,
                 "command": command, "vars": vmap, "secrets": smap}
        clean = {"name": _clean(m["name"]), "casquette": _clean(m.get("casquette") or "commun"), "portee": _clean(m.get("portee") or "local"),
                 "url": _clean(url), "command": _strs(command), "vars": {_clean(k): _clean(v) for k, v in vmap.items()},
                 "secrets": {_clean(k): _clean(v) for k, v in smap.items()}}
        out.append({"name": clean["name"], "casquette": clean["casquette"], "portee": clean["portee"],
                    "type": "adresse" if url else "commande", "cible": clean["url"] if url else _clean(" ".join(clean["command"])),
                    "variables": sorted(clean["vars"]), "secrets": sorted(_clean(v) for v in names),
                    # de quoi corriger le connecteur : jamais une valeur filtrée (secret probable, identifiants dans l'adresse)
                    "edition": {"command": clean["command"], "url": clean["url"], "vars": clean["vars"], "secrets": clean["secrets"]},
                    "masque": clean != shown or bool(m.get("secret"))})
    return out


def usage_records(repo, extra=()):
    """Chaque usage noté : {skill, ts, casquette, projet} (.usage/*.jsonl du dépôt, plus les fichiers de extra).
    Les anciennes lignes n'ont pas de projet : « projet » vaut alors ""."""
    files = list((repo / ".usage").glob("*.jsonl")) if (repo / ".usage").is_dir() else []
    files += [Path(x) for x in extra]
    for f in files:
        try:
            for line in f.read_text().splitlines():
                try:
                    o = json.loads(line)
                    yield {"skill": str(o["skill"]), "ts": int(o["ts"]), "casquette": str(o.get("casquette") or ""), "projet": str(o.get("projet") or "")}
                except (ValueError, KeyError, TypeError):
                    continue
        except OSError:
            continue


def usage_events(repo, extra=()):
    """(skill, secondes) de chaque usage noté."""
    for r in usage_records(repo, extra):
        yield r["skill"], r["ts"]


def read_usage(repo, extra=()):
    """Dernier usage de chaque skill (secondes)."""
    last = {}
    for name, ts in usage_events(repo, extra):
        last[name] = max(last.get(name, 0), ts)
    return last


def _effective(entries, rec):
    """La skill qui a servi pour cet usage : celle du projet, sinon celle de la casquette, sinon commun
    (la plus précise l'emporte, comme dans le dossier du projet). None si aucune ne porte ce nom."""
    by = {e["portee"]: e for e in entries}
    for portee in (f"projet:{rec['projet']}" if rec["projet"] else "", rec["casquette"], "commun"):
        if portee and portee in by:
            return by[portee]
    return next(iter(by.values()), None)


def skill_inventory(repo, extra=(), now=None):
    """Pour chaque skill, par portée : épinglée ?, dernier usage, usages sur 30 jours, origine. Un usage compte pour la
    skill la plus précise qui porte ce nom dans son projet et sa casquette. `jours` est l'âge qui compte pour la
    fraîcheur : depuis le dernier usage, sinon depuis l'ajout ; une restauration depuis archives/ repart de zéro
    (sinon le curateur réarchiverait aussitôt). `suivi_seul` : skill venue avec un projet (metadata.origine: projet),
    que dotfiles suit et signale sans jamais la ranger."""
    now = time.time() if now is None else now
    entries = skill_entries(repo) + project_skill_entries(repo)
    by_name = {}
    for e in entries:
        by_name.setdefault(e["name"], []).append(e)
    used, recent, count = {}, {}, {}
    for rec in usage_records(repo, extra):
        e = _effective(by_name.get(rec["skill"], []), rec)
        if e is None:
            continue
        k = e["dir"]
        used[k] = max(used.get(k, 0), rec["ts"])
        if rec["ts"] >= now - USAGE_DAYS * 86400:
            recent[k] = recent.get(k, 0) + 1
    out = []
    for e in entries:
        meta, _ = parse_front((repo / e["dir"] / "SKILL.md").read_text(errors="replace"))
        k = e["dir"]
        # Dates des ajouts de SKILL.md, la plus récente d'abord ; un second ajout est un retour
        added = [int(x) for x in git(repo, "log", "--diff-filter=A", "--format=%ct", "--", f"{k}/SKILL.md").stdout.split() if x.isdigit()]
        since = used.get(k)
        if since is None:
            since = added[-1] if added else None
        if len(added) > 1:
            since = max(since, added[0])
        out.append({"name": e["name"], "portee": e["portee"], "dir": k, "description": meta.get("description", ""), "epingle": meta.get("epingle", "").lower() == "true",
                    "jours": None if since is None else int((now - since) // 86400), "utilisee": k in used,
                    "dernier_usage": used.get(k), "usages": recent.get(k, 0),
                    "origine": meta.get("origine", ""), "suivi_seul": meta.get("origine", "") == "projet"})
    return out


def with_meta(text, key, value):
    """SKILL.md avec `metadata.<key>: <value>` (format Agent Skills), le reste intact ; remplace la valeur si elle existe."""
    lines = text.split("\n")
    end = next((i for i in range(1, len(lines)) if lines[i].strip() == "---"), None) if lines and lines[0].strip() == "---" else None
    if end is None:
        return f"---\nmetadata:\n  {key}: {value}\n---\n" + text
    head = [x for x in lines[1:end] if not re.match(rf"^\s+{re.escape(key)}\s*:", x)]
    at = next((i for i, x in enumerate(head) if re.match(r"^metadata\s*:", x)), None)
    if at is None:
        head += ["metadata:", f"  {key}: {value}"]
    elif re.match(r"^metadata\s*:\s*(#.*)?$", head[at].rstrip()):
        child = head[at + 1] if at + 1 < len(head) else ""
        indent = child[:len(child) - len(child.lstrip())] or "  "
        head.insert(at + 1, f"{indent}{key}: {value}")
    else:   # metadata écrit sur une ligne : ne pas créer une seconde clé
        return text
    return "\n".join([lines[0]] + head + lines[end:])


SUGGEST_MIN = 3   # usages sur la période avant de proposer un resserrement : en dessous, rien ne prouve


def scope_suggestions(repo, extra=(), now=None):
    """Portées plus étroites que celle d'une skill, d'après son usage des 30 derniers jours. Rien n'est appliqué :
    {name, portee, vers, raison}. commun utilisé dans une seule casquette → cette casquette ; casquette utilisée
    dans un seul projet (connu) → ce projet. Les skills venues avec un projet et les épinglées sont laissées."""
    now = time.time() if now is None else now
    entries = skill_entries(repo) + project_skill_entries(repo)
    by_name = {}
    for e in entries:
        by_name.setdefault(e["name"], []).append(e)
    seen = {}
    for rec in usage_records(repo, extra):
        if rec["ts"] < now - USAGE_DAYS * 86400:
            continue
        e = _effective(by_name.get(rec["skill"], []), rec)
        if e is not None:
            seen.setdefault(e["dir"], []).append(rec)
    out = []
    for e in entries:
        recs = seen.get(e["dir"], [])
        if len(recs) < SUGGEST_MIN or e["portee"].startswith("projet:"):
            continue
        meta, _ = parse_front((repo / e["dir"] / "SKILL.md").read_text(errors="replace"))
        if meta.get("epingle", "").lower() == "true":
            continue
        if e["portee"] == "commun":
            cas = {r["casquette"] or "commun" for r in recs}
            if len(cas) == 1 and "commun" not in cas:
                c = next(iter(cas))
                out.append({"name": e["name"], "portee": "commun", "vers": c, "raison": f"utilisée {len(recs)} fois en {USAGE_DAYS} jours, toujours dans la casquette {c}"})
        else:
            projets = {r["projet"] for r in recs}
            if len(projets) == 1 and "" not in projets:
                pr = next(iter(projets))
                out.append({"name": e["name"], "portee": e["portee"], "vers": f"projet:{pr}", "raison": f"utilisée {len(recs)} fois en {USAGE_DAYS} jours, toujours dans le projet {pr}"})
    return out


def freshness(skill):
    """epinglee | inconnue | a_archiver (30 jours) | a_surveiller (14 jours) | ok."""
    if skill["epingle"]:
        return "epinglee"
    j = skill["jours"]
    if j is None:
        return "inconnue"
    return "a_archiver" if j >= CURATE_ARCHIVE else "a_surveiller" if j >= CURATE_WARN else "ok"


ADOPT_DIRS = (".claude/skills", ".agents/skills", ".opencode/skills")


def unmanaged_skills(repo, bases, own):
    """Skills qui ne viennent pas de brain : dossiers avec SKILL.md sous <base>/{.claude,.agents,.opencode}/skills.
    `bases` : [(dossier, "global" | "projet", racine du projet ou None, nom du projet)]. `own` : les liens posés par apply
    (le manifeste). Ni un de ces liens, ni rien qui pointe dans le dépôt de contexte."""
    def inside(p):
        return os.path.realpath(p).startswith(os.path.realpath(repo) + os.sep)
    seen, out = set(), []
    for base, kind, root, proj in bases:
        for sub in ADOPT_DIRS:
            d = Path(base) / sub
            if not d.is_dir() or inside(d):
                continue
            for e in sorted(d.iterdir()):
                real = Path(os.path.realpath(e))
                if str(e) in own or inside(e) or not (real / "SKILL.md").is_file() or real in seen:
                    continue
                seen.add(real)
                out.append({"name": e.name, "path": e, "real": real, "kind": kind, "root": root if kind == "projet" else None, "projet": proj,
                            "suivie": bool(proj) and (Path(repo) / "projets" / proj / "skills" / e.name / "SKILL.md").is_file()})
    return out


# ── Skills adoptées depuis un projet : provenance, écart, détachement (ADR 0009 § 6) ──
MANAGED_META = ("origine", "source", "source-chemin", "source-empreinte", "ancienne-source", "epingle", "casquette")  # clés écrites par dotfiles
PROJECTS_FILE = Path.home() / ".local/state/dotfiles/projets.json"   # nom du projet → dossier sur ce Mac (vu au début de session)
ADOPT_DOC_EXT = (".md", ".txt", ".json", ".yaml", ".yml", ".toml", ".csv")   # le reste est du code : relecture obligatoire
ADOPT_MAX_FILES, ADOPT_MAX_BYTES = 100, 400_000
DRIFT_LABELS = {"identique": "identique au projet", "projet_modifie": "le projet a modifié sa skill", "copie_modifiee": "la copie a été modifiée",
                "conflit": "le projet et la copie ont tous deux changé", "introuvable": "original introuvable sur ce Mac", "non_reliee": "provenance incomplète"}


def drop_meta(text, key):
    """SKILL.md sans `metadata.<key>` ; un bloc `metadata:` laissé vide disparaît aussi."""
    lines = text.split("\n")
    end = next((i for i in range(1, len(lines)) if lines[i].strip() == "---"), None) if lines and lines[0].strip() == "---" else None
    if end is None:
        return text
    head = [x for x in lines[1:end] if not re.match(rf"^\s+{re.escape(key)}\s*:", x)]
    for i, x in enumerate(head):
        if re.match(r"^metadata\s*:\s*(#.*)?$", x.rstrip()) and not (i + 1 < len(head) and head[i + 1][:1] in (" ", "\t")):
            del head[i]
            break
    return "\n".join([lines[0]] + head + lines[end:])


def strip_managed(text):
    """SKILL.md sans les clés que dotfiles écrit lui-même (provenance, épingle, casquette) : ce qui reste est le contenu de la skill."""
    for k in MANAGED_META:
        text = drop_meta(text, k)
    return text


def _skill_files(base):
    base = Path(base)
    for f in sorted(base.rglob("*")):
        rel = f.relative_to(base)
        if f.is_file() and ".git" not in rel.parts:
            yield rel.as_posix(), f


def tree_hash(path):
    """Empreinte du contenu d'une skill (fichiers et noms), sans nos clés de metadata : la copie adoptée et l'original, identiques, ont la même."""
    h = hashlib.sha256()
    for rel, f in _skill_files(path):
        data = f.read_bytes()
        if rel == "SKILL.md":
            data = strip_managed(data.decode("utf-8", "replace")).encode("utf-8")
        h.update(rel.encode("utf-8") + b"\0" + hashlib.sha256(data).digest())
    return h.hexdigest()[:16]


def projects_map(path=None):
    try:
        data = json.loads(Path(path or PROJECTS_FILE).read_text())
    except (OSError, ValueError):
        return {}
    return {k: v for k, v in data.items() if isinstance(k, str) and isinstance(v, str)} if isinstance(data, dict) else {}


def remember_project(name, root, path=None):
    """Retient où se trouve un projet sur ce Mac (pour comparer ses skills à leurs copies)."""
    f = Path(path or PROJECTS_FILE)
    cur = projects_map(f)
    if not name or cur.get(name) == str(root):
        return
    cur[name] = str(root)
    try:
        f.parent.mkdir(parents=True, exist_ok=True)
        tmp = f.with_suffix(".tmp")
        tmp.write_text(json.dumps(cur, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
        os.replace(tmp, f)
    except OSError:
        pass


def original_dir(root, chemin):
    """Le dossier de la skill dans le projet, ou None : le chemin vient du dépôt, il reste dans un dossier de skills du projet."""
    if not root or not chemin or ".." in Path(chemin).parts or os.path.isabs(chemin):
        return None
    if not any(chemin.startswith(d + "/") for d in ADOPT_DIRS):
        return None
    d = Path(root) / chemin
    real, top = os.path.realpath(d), os.path.realpath(root)
    return Path(real) if real.startswith(top + os.sep) and (Path(real) / "SKILL.md").is_file() else None


def skill_drift(repo, entry_dir, projects):
    """None si la skill n'a pas été adoptée d'un projet. Sinon l'écart entre l'original (dans le projet, sur ce Mac) et la copie, à trois points :
    la base est l'empreinte notée à la dernière copie. identique | projet_modifie | copie_modifiee | conflit | introuvable | non_reliee."""
    skill = Path(repo) / entry_dir
    try:
        meta, _ = parse_front((skill / "SKILL.md").read_text(errors="replace"))
    except OSError:
        return None
    src = meta.get("source", "")
    if not src.startswith("projet:"):
        return None
    proj, chemin, base = src.split(":", 1)[1], meta.get("source-chemin", ""), meta.get("source-empreinte", "")
    out = {"projet": proj, "chemin": chemin, "racine": projects.get(proj, ""), "etat": "non_reliee"}
    if not chemin or not base:
        return out
    orig = original_dir(projects.get(proj), chemin)
    if orig is None:
        out["etat"] = "introuvable"
        return out
    o, c = tree_hash(orig), tree_hash(skill)
    out["etat"] = "identique" if o == c else "projet_modifie" if c == base else "copie_modifiee" if o == base else "conflit"
    return out


def drift_diff(repo, entry_dir, original, limit=200):
    """(fichiers qui diffèrent, différence du SKILL.md copie → original) ; la différence est écartée si elle contient un secret."""
    a, b = {r: f for r, f in _skill_files(Path(repo) / entry_dir)}, {r: f for r, f in _skill_files(original)}
    names = sorted(set(a) | set(b))

    def body(files, rel):
        if rel not in files:
            return None
        data = files[rel].read_bytes()
        return strip_managed(data.decode("utf-8", "replace")) if rel == "SKILL.md" else data
    changed = [n for n in names if body(a, n) != body(b, n)]
    text = ""
    if "SKILL.md" in changed and "SKILL.md" in a and "SKILL.md" in b:
        old, new = body(a, "SKILL.md"), body(b, "SKILL.md")
        if scan_text("skills/x/SKILL.md", old, inject=True) or scan_text("skills/x/SKILL.md", new, inject=True):
            text = "(différence masquée : le contrôle de sécurité a trouvé quelque chose)"
        else:
            text = "\n".join(list(difflib.unified_diff(old.split("\n"), new.split("\n"), "copie", "projet", lineterm="", n=2))[:limit])
    return changed, text


def adopt_inspect(src):
    """(fichiers de code à relire, problèmes bloquants) d'une skill à copier. Jamais la valeur trouvée."""
    code, problems, count, size = [], [], 0, 0
    for dirpath, dirs, files in os.walk(src, followlinks=False):
        dirs[:] = sorted(d for d in dirs if d != ".git")
        for d in list(dirs):
            if os.path.islink(os.path.join(dirpath, d)):
                problems.append(f"{os.path.relpath(os.path.join(dirpath, d), src)} : lien symbolique")
                dirs.remove(d)
        for f in sorted(files):
            full = os.path.join(dirpath, f)
            rel = os.path.relpath(full, src)
            if os.path.islink(full):
                problems.append(f"{rel} : lien symbolique")
                continue
            count += 1
            size += os.path.getsize(full)
            data = Path(full).read_bytes()
            try:
                text = data.decode("utf-8") if b"\0" not in data else None
            except UnicodeDecodeError:
                text = None
            if text is None:
                problems.append(f"{rel} : fichier binaire, non contrôlable")
                continue
            problems += [f"{rel}:{n} {why}" for n, why in scan_text(f"skills/x/{rel}", text, inject=True)]
            if not rel.endswith(ADOPT_DOC_EXT) or text.startswith("#!") or os.access(full, os.X_OK) or "scripts" in Path(rel).parts:
                code.append(rel)
    if count > ADOPT_MAX_FILES or size > ADOPT_MAX_BYTES:
        problems.append(f"trop volumineuse ({count} fichiers, {size // 1000} Ko) : la limite est {ADOPT_MAX_FILES} fichiers et {ADOPT_MAX_BYTES // 1000} Ko")
    return code, problems


def provenance_text(text, projet, chemin, empreinte):
    """SKILL.md d'une copie adoptée d'un projet : provenance et empreinte, `origine: projet` (jamais archivée tant qu'elle reste dans la portée du projet)."""
    for k, v in (("origine", "projet"), ("source", f"projet:{projet}"), ("source-chemin", chemin), ("source-empreinte", empreinte)):
        text = with_meta(text, k, v)
    return text


def synced_files(repo, entry_dir, original):
    """{chemin: octets} de la copie mise à jour depuis l'original : ses fichiers, avec nos clés reprises de l'ancienne copie et l'empreinte du projet."""
    old_meta, _ = parse_front((Path(repo) / entry_dir / "SKILL.md").read_text(errors="replace"))
    files = {rel: f.read_bytes() for rel, f in _skill_files(original)}
    text = strip_managed(files["SKILL.md"].decode("utf-8", "replace"))
    for k in ("origine", "source", "source-chemin", "epingle", "casquette"):
        if old_meta.get(k):
            text = with_meta(text, k, old_meta[k])
    files["SKILL.md"] = with_meta(text, "source-empreinte", tree_hash(original)).encode("utf-8")
    return files


def detached_text(text):
    """SKILL.md d'une copie qui devient la source : plus de suivi par empreinte ni d'origine projet ; l'ancienne source reste en historique."""
    meta, _ = parse_front(text)
    old = meta.get("source", "")
    for k in ("origine", "source", "source-chemin", "source-empreinte"):
        text = drop_meta(text, k)
    return with_meta(text, "ancienne-source", old) if old else text


def moved_text(text, vers):
    """SKILL.md d'une skill qui change de portée : en quittant la portée d'un projet, elle perd `origine: projet` (elle devient archivable)."""
    meta, _ = parse_front(text)
    if meta.get("origine") == "projet" and not str(vers).startswith("projet:"):
        return drop_meta(text, "origine")
    return text


__all__ = ['CASQ_PALETTE', 'CASQ_EXTRA', 'CASQ_COMMUN', 'CASQ_SYMBOLS', 'CASQ_COLORS', 'casq_couples', 'casq_identities', "unmanaged_skills", "ADOPT_DIRS", 'REVIEW_ALLOWED', 'MERGE_ALLOWED', 'casq_names_of', 'scope_dirs', 'review_allowed', 'merge_allowed', 'BUDGET', 'WARN_RATIO', 'BLOCS', 'CASQ_FILE', 'SECTION_RE', 'git', 'COMPILE_DIR', 'FACT_DIRS', 'BASE_FILES', 'FM_REQUIRED', 'shared_secret_re', 'SECRET_RES', 'INJECTION_RES', 'INJECTION_SCOPES', 'NEGATIONS', 'STOP', 'parse_front', 'casq_names', 'read_facts', 'is_active', 'scan_text', 'budget_base', 'build_memoire', 'build_index', 'read_projets', 'read_fiches', 'FICHE_TYPES', 'find_fiche', 'FICHE_MAX', 'resume', 'is_pinned', 'bloc_of', 'keep_untracked', 'compile_all', 'words', 'lint', 'CURATE_WARN', 'CURATE_ARCHIVE', 'parse_toml', 'read_toml', 'masked', 'casquettes_info', 'connecteurs_info', 'USAGE_DAYS', 'usage_events', 'usage_records', 'read_usage', 'skill_inventory', 'scope_suggestions', 'with_meta', 'effective_skills', 'SKILL_NAME_RE', 'project_names', 'project_casquette', 'scope_parent', 'new_skill_text', 'SUGGEST_MIN', 'project_skill_entries', 'archive_scope', 'archive_target', 'merge_path_ok', 'freshness', 'skill_entries', 'archived_skill_entries', 'MANAGED_META', 'PROJECTS_FILE', 'ADOPT_DOC_EXT', 'ADOPT_MAX_FILES', 'ADOPT_MAX_BYTES', 'DRIFT_LABELS', 'drop_meta', 'strip_managed', 'tree_hash', 'projects_map', 'remember_project', 'original_dir', 'skill_drift', 'drift_diff', 'adopt_inspect', 'provenance_text', 'synced_files', 'detached_text', 'moved_text']
