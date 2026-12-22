"""Propositions de la revue (branches revue/… et ingest/…) et notes de inbox/ (ADR 0005, § 7).

Tout ce qui vient d'une branche ou d'une note est non fiable : il est lu dans les objets
git (jamais en suivant un fichier du disque), contrôlé avant d'être rendu, et contrôlé de
nouveau, avec lint, avant tout commit. Une valeur suspecte n'est jamais affichée.

Chaque fonction s'appelle avec la bibliothèque de contenu (mod) et le store, sous son verrou.
"""
import os
import re
import unicodedata
from collections import Counter
from pathlib import Path

from .store import Refused

TEXT_MAX = 100_000  # caractères : au-delà, le fichier se relit à la main
DIFF_MAX = 1500     # lignes de diff affichées ; au-delà, l'acceptation est refusée (pas tout relu)
NAME_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,59}$")
FILE_MODES = ("100644", "100755")
MASQUE = "(masqué)"


def _decode(data):
    """Texte UTF-8 d'un fichier, ou None s'il est binaire ou trop gros."""
    if data is None or b"\0" in data or len(data) > 4 * TEXT_MAX:
        return None
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError:
        return None
    return text if len(text) <= TEXT_MAX else None


def _findings(mod, path, text):
    return ["ligne %d : %s" % f for f in mod.scan_text(path, text)]


def _clean(mod, text):
    """Un texte court venu du dépôt (sujet, résumé, nom) : masqué entier s'il est suspect."""
    if not text:
        return ""
    return MASQUE if mod.scan_text("inbox/", text) else mod._clean(text) or MASQUE


def _first_line(body):
    for line in body.split("\n"):
        line = line.strip().lstrip("#-* ").strip()
        if line:
            return line[:117] + "…" if len(line) > 120 else line
    return ""


# ── Résumé d'un fichier, en une phrase ───────────────────────────────────────
def _subject(path):
    parts = path.split("/")
    stem = parts[-1].rsplit(".", 1)[0]
    if parts[0] == "memoire" and len(parts) == 3:
        return "le fait « %s » (casquette %s)" % (stem, parts[1])
    if parts[0] == "archives":
        return "l'archive « %s »" % "/".join(parts[1:])
    if parts[0] == "skills" and len(parts) >= 3:
        skip = 1 if parts[2] == "SKILL.md" or len(parts) == 3 else 2  # skills/<nom>/… (ancien) ou skills/<portée>/<nom>/…
        name, rest = parts[skip], parts[skip + 1:]
        return "la skill « %s »" % name if rest == ["SKILL.md"] else "le fichier %s de la skill « %s »" % ("/".join(rest), name)
    if parts[0] == "inbox":
        return "la note « %s » de l'inbox" % stem
    if parts[0] == "log":
        return "le journal %s" % stem
    if parts[0] == ".usage":
        return "le relevé d'usage des skills de %s" % stem
    return "le fichier %s" % path


def _summary(mod, path, statut, old, new, lines):
    verb = {"A": "Ajoute", "D": "Supprime"}.get(statut, "Modifie")
    head = "%s %s" % (verb, _clean(mod, _subject(path)))
    text = old if statut == "D" else new
    plus = [x[1:] for x in lines if x.startswith("+")]
    moins = sum(1 for x in lines if x.startswith("-"))
    detail = ""
    if text is not None:
        meta, body = mod.parse_front(text)
        if path.startswith(("memoire/", "archives/", "inbox/")):
            detail = meta.get("resume") or _first_line(body)
        elif path.endswith("/SKILL.md"):
            detail = meta.get("description", "")
        elif path.startswith("log/"):
            detail = _first_line("\n".join(plus))
        detail = _clean(mod, detail[:120]).rstrip(".")
    out = head + (" : " + detail if detail else "")
    if statut == "M":
        out += " (+%d −%d ligne%s)" % (len(plus), moins, "s" if len(plus) + moins > 1 else "")
    return out + "."


# ── Une branche de revue ─────────────────────────────────────────────────────
def _file(mod, store, base, sha, change, on_main, allowed=None, ingest=False):
    path, statut = change["path"], change["statut"]
    old = None if statut == "A" else _decode(store.blob(base, path))
    new = None if statut == "D" else _decode(store.blob(sha, path))
    blocage, controles = [], []
    suspect_name = bool(mod.scan_text("", path)) or "\n" in path
    if not (path.startswith(allowed or mod.MERGE_ALLOWED) or (ingest and mod.INGEST_FICHE_RE.match(path))):
        blocage.append("hors du périmètre de la revue : à relire à la main")
    if suspect_name:
        blocage.append("nom de fichier suspect")
    if statut != "D" and change["mode"] not in FILE_MODES:
        blocage.append("lien symbolique ou sous-module : refusé")
    elif statut != "D" and new is None:
        blocage.append("fichier binaire ou trop gros : à relire à la main")
    if new is not None:
        controles = _findings(mod, path, new)
        blocage += controles
    # Rien du nouveau contenu s'il est suspect ou illisible ; pas de diff non plus si
    # l'ancien l'est : ses lignes retirées montreraient la valeur
    illisible = bool(controles) or suspect_name or (new is None and statut != "D")
    masque = illisible or (old is None and statut != "A") or (old is not None and bool(mod.scan_text(path, old)))
    lines, tronque = [], False
    if not masque:
        raw = store.diff(base, sha, path).split("\n")
        start = next((i for i, x in enumerate(raw) if x.startswith("@@")), len(raw))
        lines = [x for x in raw[start:] if x]
        tronque = len(lines) > DIFF_MAX
        if tronque:
            blocage.append("diff trop long pour être relu ici : à relire à la main")
    resume = "%s %s : contenu non affiché." % ({"A": "Ajoute", "D": "Supprime"}.get(statut, "Modifie"), _clean(mod, _subject(path))) \
        if illisible or (masque and statut == "D") else _summary(mod, path, statut, None if masque else old, new, lines)
    modifie_main = path in on_main
    editable = statut != "D" and not illisible and not blocage and not modifie_main
    return {"path": _clean(mod, path), "statut": statut, "resume": resume, "controles": controles, "blocage": blocage,
            "masque": masque, "diff": lines[:DIFF_MAX], "tronque": tronque, "modifie_sur_main": modifie_main,
            "editable": editable, "texte": new if editable else ""}


# Analyse d'une branche gardée tant que ni elle ni main ne bougent : la liste et le détail la refont sinon à
# chaque lecture (plus d'une seconde par branche sur un Mac chargé), sous le verrou qui bloque toutes les
# autres lectures du cockpit. L'acceptation la refait toujours (fresh=True).
_ANALYSES = {}
_ANALYSES_MAX = 64


def _analyse(mod, store, br, fresh=False):
    key = (br["name"], br["sha"], store.head_sha())
    if not fresh and key in _ANALYSES:
        return _ANALYSES[key]
    a = _analyse_now(mod, store, br)
    if len(_ANALYSES) >= _ANALYSES_MAX:
        _ANALYSES.clear()
    _ANALYSES[key] = a
    return a


def _analyse_now(mod, store, br):
    base = store.merge_base(br["sha"])
    on_main = {c["path"] for c in store.changes(base, "HEAD")}
    # les casquettes viennent de main (base), jamais de la branche : elle ne peut pas élargir son propre périmètre
    allowed = mod.merge_allowed(mod.casq_names_of(_decode(store.blob(base, "casquettes.toml")) or ""))
    files = [_file(mod, store, base, br["sha"], c, on_main, allowed, br["name"].startswith("ingest/")) for c in store.changes(base, br["sha"])]
    conflit = store.conflicts(br["sha"])
    return {"name": _clean(mod, br["name"]), "sha": br["sha"], "date": br["date"],
            "sujets": [_clean(mod, s) for s in br["sujets"]], "conflit": conflit, "fichiers": files}


def _find(store, name, sha=None):
    br = next((b for b in store.review_branches() if b["name"] == name), None)
    if br is None:
        raise Refused("gone", "Cette proposition n'existe plus (fusionnée ou refusée ailleurs)", 404)
    if sha is not None and br["sha"] != sha:
        raise Refused("changed", "La branche a changé depuis la lecture : relis-la avant de décider")
    return br


def listing(mod, store):
    out = []
    for br in store.review_branches():
        a = _analyse(mod, store, br)
        out.append({"name": a["name"], "sha": a["sha"], "date": a["date"], "sujets": a["sujets"], "conflit": a["conflit"],
                    "fichiers": len(a["fichiers"]), "bloques": sum(1 for f in a["fichiers"] if f["blocage"]),
                    "casquettes": sorted(_casquettes(mod, a["fichiers"]))})
    return out


def _casquettes(mod, fichiers):
    """Casquettes touchées : le dossier de memoire/<casquette>/…, ou l'en-tête d'une fiche projets/<nom>.md."""
    out = set()
    for f in fichiers:
        parts = f["path"].split("/")
        if parts[0] == "memoire" and len(parts) == 3:
            out.add(parts[1])
        elif parts[0] == "projets" and len(parts) == 2 and f["texte"]:
            c = mod.parse_front(f["texte"])[0].get("casquette")
            if isinstance(c, str) and c:
                out.add(c)
    return out


def detail(mod, store, name):
    return _analyse(mod, store, _find(store, name))


# ── Contrôles avant commit ───────────────────────────────────────────────────
def _lint_errors(mod, repo):
    """Les erreurs de lint, sans les numéros qui bougent d'une version à l'autre."""
    return Counter((i["fichier"].split(":")[0], re.sub(r"\d+", "#", i["message"]), _clean(mod, i["fichier"]) + " : " + _clean(mod, i["message"]))
                   for i in mod.lint(repo, write=False)[0] if i["niveau"] == "erreur")


def _new_errors(before, after):
    seen = Counter()
    for (f, m, _), n in before.items():
        seen[(f, m)] += n
    out = []
    for (f, m, shown), n in after.items():
        if n > seen[(f, m)]:
            out.append(shown)
        seen[(f, m)] -= n
    return out


def _refuse_checks(problems):
    if problems:
        raise Refused("checks", "Contrôle refusé : rien n'a été modifié", details=problems[:20])


def accept(mod, store, name, sha, edits):
    """Fusionne la branche (avec les textes corrigés avant d'accepter), puis pousse."""
    for path, text in edits.items():
        try:
            text.encode("utf-8")
        except UnicodeError:
            raise Refused("bad_request", "Texte illisible", 400)
        if len(text) > TEXT_MAX:
            raise Refused("too_large", "Texte trop long", 413)
    repo = Path(store.path)

    def prepare():
        br = _find(store, name, sha)
        a = _analyse(mod, store, br, fresh=True)
        _refuse_checks(["%s : %s" % (f["path"], b) for f in a["fichiers"] for b in f["blocage"]])
        editable = {f["path"] for f in a["fichiers"] if f["editable"]}
        for path in edits:
            if path not in editable:
                raise Refused("not_editable", "Ce fichier ne peut plus être corrigé ici (il a changé sur la branche principale ?)")
        _refuse_checks(["%s %s" % (p, x) for p, t in edits.items() for x in _findings(mod, p, t)])
        before = _lint_errors(mod, repo)
        store.merge(br["sha"])
        for path, text in edits.items():
            store.write_file(path, text)
        # Le résultat de la fusion, tel qu'il sera commité
        merged = []
        for c in store.changes("HEAD", store.tree()):
            text = None if c["statut"] == "D" else _decode(store.blob("", c["path"]))
            if text is not None:
                merged += ["%s %s" % (_clean(mod, c["path"]), x) for x in _findings(mod, c["path"], text)]
        _refuse_checks(merged)
        _refuse_checks(_new_errors(before, _lint_errors(mod, repo)))

    return store.transaction("Fusion de %s" % name, prepare)


def reject(store, name, sha):
    store.fetch()
    _find(store, name, sha)
    store.delete_branch(name, sha)


# ── Notes de inbox/ ──────────────────────────────────────────────────────────
def _notes(store):
    """Les notes suivies par git (inbox/*.md, hors readme) : [(mode, blob, chemin)]."""
    return [e for e in store.tree_entries("HEAD", "inbox/") if e[2].endswith(".md") and e[2].lower() != "inbox/readme.md"]


def slug(stem):
    s = unicodedata.normalize("NFKD", stem).encode("ascii", "ignore").decode().lower()
    return re.sub(r"[^a-z0-9]+", "-", s).strip("-")[:60].strip("-") or "note"


def inbox(mod, store):
    out = []
    for mode, blob, path in _notes(store):
        text = _decode(store.blob("HEAD", path)) if mode in FILE_MODES else None
        why = ["fichier illisible (binaire, lien ou trop gros)"] if text is None else _findings(mod, path, text)
        if mod.scan_text("", path):
            why.append("nom de fichier suspect")
        stem = path[len("inbox/"):-3]
        casq = "" if why else mod.parse_front(text)[0].get("casquette")
        out.append({"path": path if not mod.scan_text("", path) else MASQUE, "sha": blob, "masque": why,
                    "nom": "" if why else slug(stem), "texte": "" if why else text,
                    "casquette": casq if isinstance(casq, str) else ""})
    return out


def _note(store, path, sha):
    note = next((e for e in _notes(store) if e[2] == path), None)
    if note is None or note[1] != sha:
        raise Refused("changed", "La note a changé depuis la lecture : relis-la avant de décider")
    return note


def as_fact(mod, text):
    """Le texte d'une note, mis au format d'un fait : en-tête gardé, complété de source et resume."""
    meta, body = mod.parse_front(text)
    head = []
    if meta:
        lines = text.split("\n")
        end = next(i for i in range(1, len(lines)) if lines[i].strip() == "---")
        head = [x for x in lines[1:end] if not re.match(r"^\s*casquette\s*:", x)]  # la casquette est le dossier
    body = body.strip()
    if not meta.get("source"):
        head = [x for x in head if not re.match(r"^\s*source\s*:", x)] + ["source: cockpit / inbox"]
    if not meta.get("resume"):
        head.append("resume: " + _first_line(body).replace("#", "").strip())
    return "---\n%s\n---\n%s\n" % ("\n".join(head), body), body


def classify(mod, store, path, sha, casquette, nom):
    """La note devient le fait memoire/<casquette>/<nom>.md, puis quitte inbox/."""
    if not NAME_RE.match(nom):
        raise Refused("bad_name", "Nom invalide : minuscules, chiffres et tirets, sans accents", 400)
    repo = Path(store.path)
    target = "memoire/%s/%s.md" % (casquette, nom)

    def prepare():
        mode, _, _ = _note(store, path, sha)
        if casquette != "commun" and casquette not in mod.casq_names(repo):
            raise Refused("bad_casquette", "Casquette inconnue", 400)
        text = _decode(store.blob("HEAD", path)) if mode in FILE_MODES else None
        if text is None:
            raise Refused("checks", "Contrôle refusé : rien n'a été modifié", details=["note illisible"])
        _refuse_checks(["%s %s" % (path, x) for x in _findings(mod, path, text)])
        fact, body = as_fact(mod, text)
        if not body:
            raise Refused("empty", "Note vide : supprime-la plutôt", 400)
        _refuse_checks(["%s %s" % (target, x) for x in _findings(mod, target, fact)])
        folder = os.path.realpath(os.path.dirname(os.path.join(store.path, target)))
        if folder != os.path.join(os.path.realpath(store.path), "memoire", casquette):
            raise Refused("checks", "Contrôle refusé : rien n'a été modifié", details=["dossier de la casquette détourné"])
        if os.path.lexists(os.path.join(store.path, target)):
            raise Refused("exists", "Un fait porte déjà ce nom : choisis-en un autre")
        before = _lint_errors(mod, repo)
        store.write_file(target, fact)
        store.remove_file(path)
        _refuse_checks(_new_errors(before, _lint_errors(mod, repo)))

    return store.transaction("Inbox : %s rangée dans %s" % (path[len("inbox/"):], casquette), prepare)


def delete_note(store, path, sha):
    def prepare():
        _note(store, path, sha)
        store.remove_file(path)

    return store.transaction("Inbox : %s supprimée" % path[len("inbox/"):], prepare)
