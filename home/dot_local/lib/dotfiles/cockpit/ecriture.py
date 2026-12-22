"""Écrire un fait ou une skill (ADR 0005, § 7) : commit direct sur la branche principale.

Chaque correction porte le SHA lu (`base`, celui du fichier) : 409 si le fichier a changé
depuis. Avant tout commit : contrôles (secrets, consignes cachées, Unicode) et lint ; seules
les erreurs nouvelles bloquent. La valeur trouvée n'est jamais rendue. Un envoi refusé est
rejoué une fois sur le dépôt à jour (Store.transaction), `base` comprise.

Chaque fonction s'appelle avec la bibliothèque de contenu (mod) et le store, sous son verrou.
"""
import os
import re
import time
from pathlib import Path

from .propositions import (FILE_MODES, NAME_RE, TEXT_MAX, _decode, _findings, _first_line,
                           _lint_errors, _new_errors, _refuse_checks)
from .store import Refused

FACT_RE = re.compile(r"^memoire/([A-Za-z0-9_-]+)/([^/]+)\.md$")


def _text(value):
    """Un texte saisi : UTF-8, pas trop long, fins de ligne Unix."""
    try:
        value.encode("utf-8")
    except UnicodeError:
        raise Refused("bad_request", "Texte illisible", 400)
    if len(value) > TEXT_MAX:
        raise Refused("too_large", "Texte trop long", 413)
    return value.replace("\r\n", "\n").strip()


def blob_of(store, path):
    """(mode, sha) d'un fichier suivi dans HEAD, ou None."""
    folder = path.rsplit("/", 1)[0] + "/" if "/" in path else path  # un fichier à la racine se désigne lui-même
    return next(((mode, sha) for mode, sha, p in store.tree_entries("HEAD", folder) if p == path), None)


def _current(store, path, base):
    """Le texte d'un fichier tel qu'il a été lu ; refusé s'il a changé ou disparu."""
    entry = blob_of(store, path)
    if entry is None or entry[1] != base:
        raise Refused("changed", "Le fichier a changé depuis la lecture : relis-le avant d'enregistrer")
    text = _decode(store.blob("HEAD", path)) if entry[0] in FILE_MODES else None
    if text is None:
        raise Refused("checks", "Contrôle refusé : rien n'a été modifié", details=["fichier illisible (binaire, lien ou trop gros)"])
    return text


def _inside(store, path):
    """Le dossier visé est bien celui du clone (pas un lien qui sort du dépôt)."""
    folder = os.path.dirname(path)
    root = os.path.realpath(store.path)
    if os.path.realpath(os.path.join(store.path, folder)) != (os.path.join(root, folder) if folder else root):
        raise Refused("checks", "Contrôle refusé : rien n'a été modifié", details=["dossier détourné"])


def _casquette(mod, repo, name):
    if name != "commun" and name not in mod.casq_names(repo):
        raise Refused("bad_casquette", "Casquette inconnue", 400)
    return name


def _split(text):
    """(lignes de l'en-tête, corps) ; ([], texte) sans en-tête fermé."""
    lines = text.split("\n")
    if lines and lines[0].strip() == "---":
        for i in range(1, len(lines)):
            if lines[i].strip() == "---":
                return lines[1:i], "\n".join(lines[i + 1:]).strip()
    return [], text.strip()


def _set(head, key, value):
    """Remplace (ou ajoute, ou retire si value est None) la ligne « clé: valeur » de l'en-tête."""
    rx = re.compile(r"^%s\s*:" % re.escape(key))
    at = next((i for i, line in enumerate(head) if rx.match(line)), None)
    if value is None:
        return head if at is None else head[:at] + head[at + 1:]
    line = "%s: %s" % (key, value)
    return head + [line] if at is None else head[:at] + [line] + head[at + 1:]


def _fact_text(mod, old, fields, target):
    """Le fichier d'un fait à partir de la saisie ; l'en-tête existant est gardé."""
    body = _text(fields["texte"])
    if not body:
        raise Refused("empty", "Texte vide : archive le fait plutôt", 400)
    resume = _text(fields["resume"])
    if "\n" in resume:
        raise Refused("bad_request", "Le résumé tient sur une ligne", 400)
    if fields["bloc"] not in mod.BLOCS:
        raise Refused("bad_request", "Bloc inconnu", 400)
    # D'abord la saisie seule : les numéros de ligne sont ceux que l'on voit à l'écran
    _refuse_checks(["texte, %s" % x for x in _findings(mod, target, body)]
                   + ["résumé, %s" % x for x in _findings(mod, target, resume)])
    head, _ = _split(old)
    meta, _ = mod.parse_front(old)
    head = _set(head, "casquette", None)  # la casquette est le dossier
    if not meta.get("source"):
        head = _set(head, "source", "manuel")
    resume = resume or meta.get("resume") or _first_line(body)
    if resume != meta.get("resume"):
        head = _set(head, "resume", resume)
    pinned = "true" if fields["epingle"] else "false"
    if pinned != meta.get("epingle", "").lower():
        head = _set(head, "epingle", pinned)
    if fields["bloc"] != meta.get("bloc"):
        head = _set(head, "bloc", fields["bloc"])
    text = "---\n%s\n---\n%s\n" % ("\n".join(head), body)
    _refuse_checks(["%s %s" % (target, x) for x in _findings(mod, target, text)])
    return text


def _checked(mod, repo, apply):
    """Applique l'écriture, puis refuse toute erreur de lint qu'elle introduit."""
    before = _lint_errors(mod, repo)
    apply()
    new = _new_errors(before, _lint_errors(mod, repo))
    over = [x for x in new if "budget dépassé" in x]
    if over:
        raise Refused("budget", "Budget dépassé : rien n'a été enregistré", details=over)
    _refuse_checks(new)


def create_fact(mod, store, casquette, nom, fields):
    if not NAME_RE.match(nom):
        raise Refused("bad_name", "Nom invalide : minuscules, chiffres et tirets, sans accents", 400)
    repo = Path(store.path)
    target = "memoire/%s/%s.md" % (casquette, nom)

    def prepare():
        _casquette(mod, repo, casquette)
        _inside(store, target)
        if os.path.lexists(os.path.join(store.path, target)):
            raise Refused("exists", "Un fait porte déjà ce nom : choisis-en un autre")
        text = _fact_text(mod, "", fields, target)
        _checked(mod, repo, lambda: store.write_file(target, text))

    return store.transaction("Cockpit : fait %s/%s créé" % (casquette, nom), prepare)


def update_fact(mod, store, path, base, casquette, fields):
    """Corrige un fait ; une autre casquette le déplace dans son dossier."""
    m = FACT_RE.match(path)
    if not m:
        raise Refused("not_found", "Fait inconnu", 404)
    repo = Path(store.path)
    target = "memoire/%s/%s.md" % (casquette, m.group(2))

    def prepare():
        old = _current(store, path, base)
        if casquette != m.group(1):  # un dossier non déclaré reste corrigeable sur place
            _casquette(mod, repo, casquette)
        _inside(store, path)
        _inside(store, target)
        if target != path and os.path.lexists(os.path.join(store.path, target)):
            raise Refused("exists", "Un fait porte déjà ce nom dans cette casquette")
        text = _fact_text(mod, old, fields, target)
        if target == path and text == old:
            raise Refused("unchanged", "Rien à enregistrer : le fait est identique")

        def apply():
            store.write_file(target, text)
            if target != path:
                store.remove_file(path)
        _checked(mod, repo, apply)

    return store.transaction("Cockpit : fait %s/%s corrigé" % (casquette, m.group(2)), prepare)


def archive_fact(mod, store, path, base):
    """Déplace le fait dans archives/ (jamais supprimé)."""
    m = FACT_RE.match(path)
    if not m:
        raise Refused("not_found", "Fait inconnu", 404)
    repo = Path(store.path)

    def prepare():
        old = _current(store, path, base)
        target = "archives/" + path
        if os.path.lexists(os.path.join(store.path, target)):
            target = "%s-%s.md" % (target[:-3], time.strftime("%Y-%m-%d-%H%M%S"))
        _inside(store, path)
        _inside(store, target)
        head, body = _split(old)
        meta, _ = mod.parse_front(old)
        if meta.get("statut") == "actif":  # le dossier dit l'état
            old = "---\n%s\n---\n%s\n" % ("\n".join(_set(head, "statut", None)), body)
        _refuse_checks(["%s %s" % (path, x) for x in _findings(mod, target, old)])

        def apply():
            store.write_file(target, old)
            store.remove_file(path)
        _checked(mod, repo, apply)

    return store.transaction("Cockpit : fait %s/%s archivé" % (m.group(1), m.group(2)), prepare)


def update_skill(mod, store, name, base, texte, portee=""):
    """Corrige le SKILL.md d'une skill existante, en-tête compris."""
    repo = Path(store.path)
    path = _skill_dir(mod, repo, name, portee) + "/SKILL.md"

    def prepare():
        old = _current(store, path, base)
        _inside(store, path)
        text = _text(texte)
        if not text:
            raise Refused("empty", "Texte vide", 400)
        text += "\n"
        _refuse_checks(["texte, %s" % x for x in _findings(mod, path, text)])
        if text == old:
            raise Refused("unchanged", "Rien à enregistrer : la skill est identique")
        _checked(mod, repo, lambda: store.write_file(path, text))

    return store.transaction("Cockpit : skill %s corrigée" % name, prepare)


# ── Fraîcheur des skills : épingler, archiver, restaurer (tranche #93) ───────
ARCHIVES = "archives/skills"
SUFFIX_RE = re.compile(r"-\d{4}-\d{2}-\d{2}(-\d{6})?$")  # homonyme déjà archivé


def _pinned_text(text, pinned):
    """SKILL.md avec ou sans épingle : `metadata.epingle` (format Agent Skills), le reste intact."""
    lines = text.split("\n")
    end = next((i for i in range(1, len(lines)) if lines[i].strip() == "---"), None) if lines[0].strip() == "---" else None
    if end is None:
        return "---\nmetadata:\n  epingle: true\n---\n" + text if pinned else text
    head = [x for x in lines[1:end] if not re.match(r"^\s*epingle\s*:", x)]
    at = next((i for i, x in enumerate(head) if re.match(r"^metadata\s*:", x)), None)
    block = at is not None and re.match(r"^metadata\s*:\s*(#.*)?$", head[at].rstrip()) is not None
    child = head[at + 1] if block and at + 1 < len(head) else ""
    indent = child[:len(child) - len(child.lstrip())]
    if pinned:
        if block:
            head.insert(at + 1, (indent or "  ") + "epingle: true")
        elif at is None:
            head += ["metadata:", "  epingle: true"]
        else:  # metadata écrit sur une ligne : ne pas créer une seconde clé
            head.append("epingle: true")
    elif block and not indent:
        del head[at]  # « metadata: » resté vide
    return "\n".join([lines[0]] + head + lines[end:])


def _skill_ref(mod, repo, name, portee=""):
    """La skill de ce nom, dans sa portée (commun, casquette ou projet:<nom>). Sans portée, le nom doit être unique."""
    found = [e for e in mod.skill_entries(repo) + mod.project_skill_entries(repo) if e["name"] == name and (not portee or e["portee"] == portee)]
    if not found:
        raise Refused("not_found", "Skill inconnue", 404)
    if len(found) > 1:
        raise Refused("ambiguous", "Plusieurs skills portent ce nom : indique la portée", details=sorted(e["portee"] for e in found))
    return found[0]


def _skill_dir(mod, repo, name, portee=""):
    """Le dossier (relatif au dépôt) de la skill de ce nom, dans sa portée."""
    return _skill_ref(mod, repo, name, portee)["dir"]


def _archived(mod, repo, ident):
    """L'entrée d'archive d'un identifiant « portée/dossier » (ou « dossier » à l'ancien rangement)."""
    return next((e for e in mod.archived_skill_entries(repo) if e["id"] == ident), None)


def restored_name(mod, repo, ident):
    """Le nom sous lequel une skill archivée revient : sans la date ajoutée à l'archivage."""
    dossier = ident.rsplit("/", 1)[-1]
    meta, _ = mod.parse_front((repo / ARCHIVES / ident / "SKILL.md").read_text(errors="replace"))
    name = meta.get("name", "")
    if NAME_RE.match(name) and (dossier == name or SUFFIX_RE.sub("", dossier) == name):
        return name
    return dossier


def pin_skill(mod, store, name, base, pinned, portee=""):
    repo = Path(store.path)
    path = _skill_dir(mod, repo, name, portee) + "/SKILL.md"

    def prepare():
        old = _current(store, path, base)
        _inside(store, path)
        meta, _ = mod.parse_front(old)
        text = _pinned_text(old, pinned)
        if (meta.get("epingle", "").lower() == "true") == pinned or text == old:
            raise Refused("unchanged", "Rien à changer : la skill est déjà %s" % ("épinglée" if pinned else "désépinglée"))
        _refuse_checks(["%s %s" % (path, x) for x in _findings(mod, path, text)])
        _checked(mod, repo, lambda: store.write_file(path, text))

    return store.transaction("Cockpit : skill %s %s" % (name, "épinglée" if pinned else "désépinglée"), prepare)


def archive_skill(mod, store, name, base, portee=""):
    """Déplace le dossier de la skill dans archives/skills/ (jamais supprimé)."""
    repo = Path(store.path)
    ref = _skill_ref(mod, repo, name, portee)
    source, portee = ref["dir"], ref["portee"]

    def prepare():
        old = _current(store, source + "/SKILL.md", base)
        if mod.parse_front(old)[0].get("epingle", "").lower() == "true":
            raise Refused("pinned", "Skill épinglée : désépingle-la avant de l'archiver")
        target = "%s/%s/%s" % (ARCHIVES, mod.archive_scope(portee), name)
        if os.path.lexists(os.path.join(store.path, target)):
            target += time.strftime("-%Y-%m-%d")
        if os.path.lexists(os.path.join(store.path, target)):
            target += time.strftime("-%H%M%S")
        _inside(store, source + "/SKILL.md")
        _inside(store, target)
        before = _lint_errors(mod, repo)
        store.move_dir(source, target)
        # Un défaut déjà présent dans la skill la suit dans archives/ : il ne bloque pas.
        # Un lien vers elle depuis le reste du dépôt, si.
        _refuse_checks([x for x in _new_errors(before, _lint_errors(mod, repo)) if not x.startswith(target + "/")])

    return store.transaction("Cockpit : skill %s archivée" % name, prepare)


def restore_skill(mod, store, dossier, base):
    """Remet une skill archivée dans skills/<portée>/, où les agents la chargent : tout est recontrôlé."""
    repo = Path(store.path)
    arch = _archived(mod, repo, dossier)
    if arch is None:
        raise Refused("not_found", "Skill archivée inconnue", 404)
    source = arch["dir"]

    def prepare():
        _current(store, source + "/SKILL.md", base)
        name = restored_name(mod, repo, dossier)
        target = "%s/%s" % (arch.get("cible") or "skills/%s" % arch["portee"], name)
        if os.path.lexists(os.path.join(store.path, target)):
            raise Refused("exists", "Une skill « %s » existe déjà : rien n'a été restauré" % name)
        _inside(store, source + "/SKILL.md")
        _inside(store, target)
        problems = []
        for mode, path in store.tree_files("HEAD", source + "/"):
            dest = target + path[len(source):]
            text = _decode(store.blob("HEAD", path)) if mode in FILE_MODES else None
            if text is None:
                problems.append("%s : fichier illisible (binaire, lien ou trop gros)" % mod._clean(dest))
            else:
                problems += ["%s %s" % (mod._clean(dest), x) for x in _findings(mod, dest, text)]
        _refuse_checks(problems)
        _checked(mod, repo, lambda: store.move_dir(source, target))

    return store.transaction("Cockpit : skill %s restaurée" % SUFFIX_RE.sub("", arch["dossier"]), prepare)


# ── Gérer les skills par portée : créer, déplacer, supprimer (#128) ──────────
def _scope(mod, repo, value):
    """(portée, dossier parent) d'une portée donnée ; refusée si inconnue. Un projet doit être connu du vault."""
    got = mod.scope_parent(repo, value) if isinstance(value, str) else None
    if got is None:
        raise Refused("bad_scope", "Portée inconnue : commun, une casquette déclarée ou projet:<nom>", 400)
    if value.startswith("projet:") and value.split(":", 1)[1] not in mod.project_names(repo):
        raise Refused("bad_scope", "Projet inconnu du dépôt de contexte : crée d'abord sa fiche", 400)
    return got


def create_skill(mod, store, name, description, portee):
    """Une skill neuve, dans la portée choisie : le modèle de la CLI, contrôlé comme toute écriture."""
    repo = Path(store.path)
    if not mod.SKILL_NAME_RE.match(name):
        raise Refused("bad_name", "Nom invalide : minuscules, chiffres et tirets", 400)
    description = " ".join(description.split())
    if not description:
        raise Refused("empty", "La description est obligatoire : elle décide quand l'agent charge la skill", 400)

    def prepare():
        scope, parent = _scope(mod, repo, portee)
        target = "%s/%s" % (parent, name)
        if os.path.lexists(os.path.join(store.path, target)):
            raise Refused("exists", "Une skill « %s » existe déjà dans cette portée" % name)
        _inside(store, target + "/SKILL.md")
        text = mod.new_skill_text(name, description, scope)
        _refuse_checks(["texte, %s" % x for x in _findings(mod, target + "/SKILL.md", text)])
        _checked(mod, repo, lambda: store.write_file(target + "/SKILL.md", text))

    return store.transaction("Cockpit : skill %s ajoutée (%s)" % (name, portee), prepare)


def move_skill(mod, store, name, base, vers, portee=""):
    """Change une skill de portée : le dossier est déplacé tel quel (git mv), rien n'est supprimé."""
    repo = Path(store.path)
    ref = _skill_ref(mod, repo, name, portee)

    def prepare():
        _current(store, ref["dir"] + "/SKILL.md", base)
        scope, parent = _scope(mod, repo, vers)
        if scope == ref["portee"]:
            raise Refused("unchanged", "La skill est déjà dans la portée %s" % scope)
        target = "%s/%s" % (parent, name)
        if os.path.lexists(os.path.join(store.path, target)):
            raise Refused("exists", "Une skill « %s » existe déjà dans la portée %s : rien n'a été déplacé" % (name, scope))
        _inside(store, ref["dir"] + "/SKILL.md")
        _inside(store, target + "/SKILL.md")
        _checked(mod, repo, lambda: store.move_dir(ref["dir"], target))

    return store.transaction("Cockpit : skill %s déplacée de %s vers %s" % (name, ref["portee"], vers), prepare)


# ── Skills adoptées d'un projet : mettre la copie à jour, ou la détacher (ADR 0009 § 6) ──
def _drift(mod, repo, ref):
    return mod.skill_drift(repo, ref["dir"], mod.projects_map())


def sync_skill(mod, store, name, base, portee="", relu=False):
    """Recopie l'original du projet dans la copie (jamais l'inverse). Seulement quand le projet a changé et pas la copie :
    en conflit, la CLI montre la différence et laisse choisir (skills sync --ecraser)."""
    repo = Path(store.path)
    ref = _skill_ref(mod, repo, name, portee)

    def prepare():
        _current(store, ref["dir"] + "/SKILL.md", base)
        dr = _drift(mod, repo, ref)
        if dr is None:
            raise Refused("not_adopted", "Cette skill ne vient pas d'un projet : rien à mettre à jour")
        if dr["etat"] == "identique":
            raise Refused("unchanged", "La copie est déjà identique à l'original")
        if dr["etat"] != "projet_modifie":
            raise Refused("drift", "Mise à jour refusée : %s. Dans ce cas la CLI montre la différence et te laisse choisir (dotfiles brain skills sync %s)" % (mod.DRIFT_LABELS[dr["etat"]], name))
        orig = mod.original_dir(dr["racine"], dr["chemin"])
        if orig is None:
            raise Refused("drift", "Original introuvable sur ce Mac")
        code, problems = mod.adopt_inspect(orig)
        if problems:
            raise Refused("checks", "Contrôle refusé : rien n'a été modifié", details=[mod._clean(x) for x in problems])
        cur = {rel: f.read_bytes() for rel, f in mod._skill_files(repo / ref["dir"])}
        moved = [c for c in code if (orig / c).read_bytes() != cur.get(c)]
        if moved and not relu:
            raise Refused("review", "Le code de la skill a changé dans le projet : relis-le, puis confirme (« code relu »)", details=[mod._clean(x) for x in moved[:10]])
        files = mod.synced_files(repo, ref["dir"], orig)
        _inside(store, ref["dir"] + "/SKILL.md")

        def apply():
            store.remove_dir(ref["dir"])
            for rel, data in files.items():
                target = ref["dir"] + "/" + rel
                store.write_file(target, data.decode("utf-8"))
                mode = (orig / rel).stat().st_mode & 0o777
                os.chmod(os.path.join(store.path, target), mode)
                store._git("add", "--", ":(literal)" + target, check=True)
        _checked(mod, repo, apply)

    return store.transaction("Cockpit : skill %s mise à jour depuis le projet" % name, prepare)


def detach_skill(mod, store, name, base, portee=""):
    """La copie devient la source : plus de suivi par empreinte ni d'origine projet ; l'ancienne source est gardée en note."""
    repo = Path(store.path)
    path = _skill_dir(mod, repo, name, portee) + "/SKILL.md"

    def prepare():
        old = _current(store, path, base)
        meta, _ = mod.parse_front(old)
        if not meta.get("source") and meta.get("origine") != "projet":
            raise Refused("not_adopted", "Cette skill ne vient pas d'un projet : rien à détacher")
        _inside(store, path)
        _checked(mod, repo, lambda: store.write_file(path, mod.detached_text(old)))

    return store.transaction("Cockpit : skill %s détachée de son projet" % name, prepare)


def delete_skill(mod, store, name, base, confirme, portee="", archivee=False):
    """Supprime une skill (ou une skill archivée, désignée par « portée/dossier ») après confirmation par son nom.
    L'historique git la garde ; l'archivage reste la voie par défaut."""
    repo = Path(store.path)
    if archivee:
        arch = _archived(mod, repo, name)
        if arch is None:
            raise Refused("not_found", "Skill archivée inconnue", 404)
        source, label = arch["dir"], arch["id"]
    else:
        ref = _skill_ref(mod, repo, name, portee)
        source, label = ref["dir"], name
    if confirme != label:
        raise Refused("confirm", "La confirmation ne correspond pas au nom : rien n'a été supprimé", 400)

    def prepare():
        old = _current(store, source + "/SKILL.md", base)
        if not archivee and mod.parse_front(old)[0].get("epingle", "").lower() == "true":
            raise Refused("pinned", "Skill épinglée : désépingle-la avant de la supprimer")
        _inside(store, source + "/SKILL.md")
        _checked(mod, repo, lambda: store.remove_dir(source))

    return store.transaction("Cockpit : skill %s supprimée" % label, prepare)
