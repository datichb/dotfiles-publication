"""Écrire les casquettes et les connecteurs (#132, ADR 0005 § 6 et 7) : casquettes.toml et acces/connecteurs.toml.

Édition ligne à ligne : les commentaires et l'ordre écrits à la main sont gardés. Le texte produit est
relu par l'analyseur TOML de la bibliothèque de contenu et doit dire exactement ce qui a été demandé,
sinon rien n'est enregistré. Mêmes garde-fous que les autres écritures : SHA lu (409 si le fichier a
changé), contrôles (secrets, consignes cachées, Unicode), lint, un commit direct.

Écriture dans le dépôt de contexte seulement : aucun accès à l'état ni au trousseau d'un Mac. Un secret
n'est jamais une valeur ici, seulement son nom (mcp-<casquette>-<connecteur>…).
"""
import os
import re
from pathlib import Path

from .ecriture import _checked, _current, _inside, blob_of
from .propositions import _findings, _refuse_checks
from .store import Refused

CASQ_FILE = "casquettes.toml"
CONN_FILE = "acces/connecteurs.toml"
CASQ_RE = re.compile(r"^[a-z][a-z0-9-]{0,30}$")
CONN_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,29}$")
ACCOUNT_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,40}$")
ENV_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]{0,63}$")
SECRET_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,80}$")
URL_RE = re.compile(r"^https?://[^\s\"\\@]+$")
PORTEES = ("local", "distant", "compte")
VALUE_MAX = 300
ITEMS_MAX = 40

CASQ_HEADER = """# Casquettes : rôles continus (ADR 0004 de dotfiles). Aucun secret ici.
# Géré par le cockpit et par `dotfiles casquette …` ; modifiable à la main.
"""
CONN_HEADER = """# Connecteurs partagés entre tes Mac (ADR 0004 de dotfiles). Aucun secret ici : seulement leur nom.
# Géré par le cockpit ; modifiable à la main.
"""
TABLE_RE = re.compile(r"^\s*\[")
MCP_RE = re.compile(r"^\s*\[\[\s*mcp\s*\]\]\s*(#.*)?$")
MCP_SUB_RE = re.compile(r"^\s*\[\[?\s*mcp\s*\.")


def bad(message, details=None):
    return Refused("bad_request", message, 400, details)


# ── TOML : écrire une valeur, trouver une clé ────────────────────────────────
def _quote(value):
    if not isinstance(value, str) or any(ord(c) < 32 or c == "\x7f" for c in value):
        raise bad("Valeur illisible : texte sur une ligne, sans caractère de contrôle")
    if len(value) > VALUE_MAX:
        raise bad("Valeur trop longue (%d caractères au plus)" % VALUE_MAX)
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def _list(values):
    return "[" + ", ".join(_quote(v) for v in values) + "]"


def _inline(pairs):
    return "{ " + ", ".join("%s = %s" % (k, _quote(v)) for k, v in pairs) + " }" if pairs else "{}"


def _strip(line):
    """La ligne sans son commentaire (un # hors d'une chaîne)."""
    quote = None
    skip = False
    for i, c in enumerate(line):
        if skip:
            skip = False
        elif quote:
            if c == "\\" and quote == '"':
                skip = True
            elif c == quote:
                quote = None
        elif c in "\"'":
            quote = c
        elif c == "#":
            return line[:i]
    return line


class Doc:
    """Les lignes d'un fichier TOML ; les spans sont (début, fin exclue)."""

    def __init__(self, text):
        self.lines = text.split("\n")
        if self.lines and self.lines[-1] == "":
            self.lines.pop()

    def text(self):
        return "\n".join(self.lines) + "\n" if self.lines else ""

    def key_span(self, span, key):
        start, end = span
        rx = re.compile(r"^\s*" + re.escape(key) + r"\s*=")
        for i in range(start + 1, end):
            if rx.match(self.lines[i]):
                j = i + 1
                body = _strip(self.lines[i]).split("=", 1)[1].strip()
                if body.startswith("[") and "]" not in body:
                    while j < end and "]" not in _strip(self.lines[j]):
                        j += 1
                    j = min(j + 1, end)
                return i, j
        return None

    def put(self, find, key, value, order):
        """Pose « clé = valeur » dans la section que find() désigne (value déjà écrite en TOML ; None la retire).
        Une clé présente est remplacée sur place, son commentaire de fin gardé ; une clé neuve suit les clés qui la précèdent."""
        span = find()
        ks = self.key_span(span, key)
        if ks:
            i, j = ks
            new = None if value is None else "%s = %s" % (key, value)
            if new is not None and j - i == 1:
                tail = self.lines[i][len(_strip(self.lines[i])):].strip()
                if tail:
                    new += "   " + tail
            self.lines[i:j] = [] if new is None else [new]
            return
        if value is None:
            return
        at = span[0]
        for k in order[:order.index(key)]:
            s = self.key_span(span, k)
            if s:
                at = max(at, s[1] - 1)
        self.lines.insert(at + 1, "%s = %s" % (key, value))

    def trim(self):
        while self.lines and not self.lines[-1].strip():
            self.lines.pop()


# ── Casquettes ───────────────────────────────────────────────────────────────
CASQ_ORDER = ("comptes", "passerelle", "connecteurs", "symbole", "couleur")


class Casquettes(Doc):
    def __init__(self, mod, text):
        super().__init__(text)
        self.mod = mod

    def span(self, name):
        hs = []
        for i, line in enumerate(self.lines):
            m = self.mod.SECTION_RE.match(line)
            if m:
                hs.append((m.group(1), i))
            elif TABLE_RE.match(line):
                hs.append((None, i))
        for k, (n, i) in enumerate(hs):
            if n == name:
                return i, hs[k + 1][1] if k + 1 < len(hs) else len(self.lines)
        return None

    def set(self, name, key, value):
        self.put(lambda: self.span(name), key, None if value is None else _list(value) if isinstance(value, list) else _quote(value), CASQ_ORDER)

    def add(self, name):
        # Symbole et couleur donnés comme par dotfiles casquette add : le premier couple libre (#236)
        cur = self.mod.casq_names_of(self.text())
        data = _parse(self.mod, self.text(), CASQ_FILE)
        entries = [(n, (data.get(n) or {}).get("symbole", "") if isinstance(data.get(n), dict) else "",
                    (data.get(n) or {}).get("couleur", "") if isinstance(data.get(n), dict) else "") for n in cur]
        s, c = self.mod.casq_identities(entries + [(name, "", "")])[name]
        self.trim()
        self.lines += ["", "[%s]" % name, "comptes = []", "connecteurs = []", 'symbole = "%s"' % s, 'couleur = "%s"' % c]

    def remove(self, name):
        start, end = self.span(name)
        if end < len(self.lines):  # les commentaires juste avant la section suivante lui appartiennent
            while end - 1 > start and (self.lines[end - 1].strip().startswith("#") or not self.lines[end - 1].strip()):
                end -= 1
        del self.lines[start:end]
        while 0 < start < len(self.lines) and not self.lines[start - 1].strip() and not self.lines[start].strip():
            del self.lines[start]
        self.trim()


def _declared(mod, text):
    """{nom: {comptes, passerelle, connecteurs}} d'un casquettes.toml, lu par l'analyseur de la bibliothèque."""
    data = _parse(mod, text, CASQ_FILE)
    out = {}
    for name in mod.casq_names_of(text):
        c = data.get(name) if isinstance(data.get(name), dict) else {}
        out[name] = {"comptes": [x for x in c.get("comptes", []) if isinstance(x, str)] if isinstance(c.get("comptes"), list) else [],
                     "passerelle": c["passerelle"] if isinstance(c.get("passerelle"), str) else "",
                     "connecteurs": [x for x in c.get("connecteurs", []) if isinstance(x, str)] if isinstance(c.get("connecteurs"), list) else []}
    return out


def _parse(mod, text, label):
    try:
        data = mod.parse_toml(text)
    except (ValueError, RecursionError):
        raise Refused("checks", "Contrôle refusé : rien n'a été modifié", details=["%s : fichier TOML illisible (corrige-le à la main dans le dépôt)" % label])
    return data if isinstance(data, dict) else {}


def _read(store, path, base):
    """(texte, existe) du fichier tel qu'il a été lu ; un fichier absent se lit avec base vide."""
    if blob_of(store, path) is None:
        if base:
            raise Refused("changed", "Le fichier a changé depuis la lecture : relis-le avant d'enregistrer")
        return "", False
    return _current(store, path, base), True


def _names(value, rx, what, limit=ITEMS_MAX):
    if not isinstance(value, list) or len(value) > limit or not all(isinstance(x, str) for x in value):
        raise bad("%s : une liste de noms est attendue" % what)
    if len(set(value)) != len(value):
        raise bad("%s : un nom est en double" % what)
    for x in value:
        if not rx.match(x):
            raise bad("%s : nom invalide « %s » (minuscules, chiffres et tirets)" % (what, x[:40]))
    return value


def _connector_names(mod, store):
    """Les connecteurs déclarés dans acces/connecteurs.toml, tel que HEAD les a."""
    if blob_of(store, CONN_FILE) is None:
        return []
    text = store.blob("HEAD", CONN_FILE)
    try:
        data = mod.parse_toml(text.decode("utf-8")) if text else {}
    except (ValueError, RecursionError, UnicodeDecodeError):
        return []
    mcp = data.get("mcp") if isinstance(data.get("mcp"), list) else []
    return [m["name"] for m in mcp if isinstance(m, dict) and isinstance(m.get("name"), str)]


def _verify(mod, path, text):
    _refuse_checks(["%s %s" % (path, x) for x in _findings(mod, path, text)])


def _same(got, name, comptes, passerelle, connecteurs):
    return got.get(name) == {"comptes": comptes, "passerelle": passerelle, "connecteurs": connecteurs}


def create_casquette(mod, store, nom, base):
    if nom == "commun":
        raise bad("« commun » est réservé : c'est ce qui n'appartient à aucune casquette")
    if not CASQ_RE.match(nom or ""):
        raise bad("Nom invalide : minuscules, chiffres et tirets, ex. pro, perso")
    repo = Path(store.path)

    def prepare():
        old, exists = _read(store, CASQ_FILE, base)
        _inside(store, CASQ_FILE)
        if nom in mod.casq_names_of(old):
            raise Refused("exists", "Une casquette porte déjà ce nom")
        doc = Casquettes(mod, old if exists else CASQ_HEADER)
        doc.add(nom)
        text = doc.text()
        if not _same(_declared(mod, text), nom, [], "", []):
            raise Refused("checks", "Contrôle refusé : rien n'a été modifié", details=["casquettes.toml : l'écriture ne dit pas ce qui était demandé"])
        _verify(mod, CASQ_FILE, text)
        _checked(mod, repo, lambda: store.write_file(CASQ_FILE, text))

    return store.transaction("Cockpit : casquette %s ajoutée" % nom, prepare)


def _identities(mod, text):
    """{nom: (symbole, couleur)} tels que la bibliothèque les donne (déclarés, sinon par ordre)."""
    data = _parse(mod, text, CASQ_FILE)
    g = lambda n, k: data[n].get(k) if isinstance(data.get(n), dict) and isinstance(data[n].get(k), str) else ""
    return mod.casq_identities([(n, g(n, "symbole"), g(n, "couleur")) for n in mod.casq_names_of(text)])


def update_casquette(mod, store, nom, base, comptes, passerelle, connecteurs, symbole=None, couleur=None):
    comptes = _names(comptes, ACCOUNT_RE, "Comptes")
    connecteurs = _names(connecteurs, CONN_RE, "Connecteurs")
    if not isinstance(passerelle, str) or (passerelle and not ACCOUNT_RE.match(passerelle)):
        raise bad("Passerelle : nom de compte invalide")
    repo = Path(store.path)

    def prepare():
        old, exists = _read(store, CASQ_FILE, base)
        if not exists or nom not in mod.casq_names_of(old):
            raise Refused("not_found", "Casquette inconnue", 404)
        _inside(store, CASQ_FILE)
        cur = _declared(mod, old)
        mine = cur[nom]
        problems = []
        for a in comptes:
            owner = next((n for n, c in cur.items() if n != nom and a in c["comptes"]), None)
            if owner:
                problems.append("Le compte « %s » est déjà à la casquette %s (un compte n'en a qu'une)" % (a, owner))
        if passerelle and passerelle not in comptes and passerelle != mine["passerelle"]:
            problems.append("La passerelle « %s » doit être un des comptes de la casquette" % passerelle)
        known = _connector_names(mod, store)
        for c in connecteurs:
            if c not in known and c not in mine["connecteurs"]:
                problems.append("Le connecteur « %s » n'est pas déclaré dans acces/connecteurs.toml" % c)
        ident = _identities(mod, old)
        want = (symbole or ident[nom][0], couleur or ident[nom][1])
        if want[0] not in mod.CASQ_SYMBOLS:
            problems.append("Symbole inconnu : %s" % want[0])
        elif any(s == want[0] for n, (s, _) in ident.items() if n != nom):
            problems.append("Le symbole %s est déjà celui d'une autre casquette" % want[0])
        if want[1] not in mod.CASQ_COLORS:
            problems.append("Couleur inconnue : %s" % want[1])
        if problems:
            raise Refused("invalid", "Casquette refusée : rien n'a été modifié", 409, problems)
        if (comptes, passerelle, connecteurs) == (mine["comptes"], mine["passerelle"], mine["connecteurs"]) and want == ident[nom]:
            raise Refused("unchanged", "Rien à enregistrer : la casquette est identique")
        doc = Casquettes(mod, old)
        if comptes != mine["comptes"]:
            doc.set(nom, "comptes", comptes)
        if passerelle != mine["passerelle"]:
            doc.set(nom, "passerelle", passerelle or None)
        if connecteurs != mine["connecteurs"]:
            doc.set(nom, "connecteurs", connecteurs)
        if want != ident[nom]:  # le couple écrit en entier : il ne dépend plus de l'ordre du fichier
            doc.set(nom, "symbole", want[0])
            doc.set(nom, "couleur", want[1])
        text = doc.text()
        got = _declared(mod, text)
        if not _same(got, nom, comptes, passerelle, connecteurs) or any(got.get(n) != c for n, c in cur.items() if n != nom) \
                or _identities(mod, text).get(nom) != want:
            raise Refused("checks", "Contrôle refusé : rien n'a été modifié", details=["casquettes.toml : l'écriture ne dit pas ce qui était demandé"])
        _verify(mod, CASQ_FILE, text)
        _checked(mod, repo, lambda: store.write_file(CASQ_FILE, text))

    return store.transaction("Cockpit : casquette %s modifiée" % nom, prepare)


def casquette_blockers(mod, repo, nom):
    """Pourquoi une casquette ne se retire pas : ce qu'elle porte encore. Vide = elle est vide."""
    why = []
    try:
        c = _declared(mod, (repo / CASQ_FILE).read_text(errors="replace")).get(nom) if (repo / CASQ_FILE).exists() else None
    except Refused:
        c = None
    if c:
        if c["comptes"]:
            why.append("comptes : %s" % ", ".join(c["comptes"]))
        if c["connecteurs"]:
            why.append("connecteurs listés : %s" % ", ".join(c["connecteurs"]))
    attached = [m["name"] for m in mod.connecteurs_info(repo) if m["casquette"] == nom]
    if attached:
        why.append("connecteurs rattachés : %s" % ", ".join(attached))
    for folder, label in (("memoire/%s" % nom, "faits"), ("archives/memoire/%s" % nom, "faits archivés"),
                          ("skills/%s" % nom, "skills"), ("archives/skills/%s" % nom, "skills archivées"), (nom, "fiches du vault")):
        full = repo / folder
        if full.is_dir() and any(f.is_file() and f.name != ".gitkeep" for f in full.rglob("*")):
            why.append("%s : %s/" % (label, folder))
    return why


def remove_casquette(mod, store, nom, base, confirme):
    """Retire une casquette vide, jamais ses données : rien ne se supprime ici que sa déclaration."""
    if confirme != nom:
        raise Refused("confirm", "La confirmation ne correspond pas au nom : rien n'a été retiré", 400)

    def prepare():
        old, exists = _read(store, CASQ_FILE, base)
        if not exists or nom not in mod.casq_names_of(old):
            raise Refused("not_found", "Casquette inconnue", 404)
        _inside(store, CASQ_FILE)
        why = casquette_blockers(mod, Path(store.path), nom)
        if why:
            raise Refused("not_empty", "Casquette pas vide : déplace ou archive d'abord ce qu'elle porte", 409, why)
        cur = _declared(mod, old)
        doc = Casquettes(mod, old)
        doc.remove(nom)
        text = doc.text()
        got = _declared(mod, text)
        if nom in got or got != {n: c for n, c in cur.items() if n != nom}:
            raise Refused("checks", "Contrôle refusé : rien n'a été modifié", details=["casquettes.toml : l'écriture ne dit pas ce qui était demandé"])
        _verify(mod, CASQ_FILE, text)
        _checked(mod, Path(store.path), lambda: store.write_file(CASQ_FILE, text))

    return store.transaction("Cockpit : casquette %s retirée" % nom, prepare)


# ── Connecteurs ──────────────────────────────────────────────────────────────
CONN_ORDER = ("name", "casquette", "portee", "command", "url", "vars", "secrets")


class Connecteurs(Doc):
    def blocks(self):
        """[(début, fin exclue)] de chaque [[mcp]] ; toute autre table ferme le bloc."""
        out, open_at = [], None
        for i, line in enumerate(self.lines):
            if MCP_RE.match(line) or TABLE_RE.match(line):
                if open_at is not None:
                    out.append((open_at, i))
                open_at = i if MCP_RE.match(line) else None
        if open_at is not None:
            out.append((open_at, len(self.lines)))
        return out

    def name_of(self, span):
        ks = self.key_span(span, "name")
        m = re.search(r'"([^"\\]*)"', _strip(self.lines[ks[0]])) if ks else None
        return m.group(1) if m else None

    def span(self, name):
        return next((b for b in self.blocks() if self.name_of(b) == name), None)

    def has_subtables(self):
        return any(MCP_SUB_RE.match(x) for x in self.lines)

    def set(self, name, key, value):
        self.put(lambda: self.span(name), key, value, CONN_ORDER)

    def add(self, name):
        self.trim()
        self.lines += ["", "[[mcp]]", "name = %s" % _quote(name)]

    def remove(self, name):
        start, end = self.span(name)
        if end < len(self.lines):  # les commentaires juste avant le bloc suivant lui appartiennent
            while end - 1 > start and (self.lines[end - 1].strip().startswith("#") or not self.lines[end - 1].strip()):
                end -= 1
        while start > 0 and self.lines[start - 1].strip().startswith("#"):  # ceux qui le précèdent, collés, aussi
            start -= 1
        del self.lines[start:end]
        while 0 < start < len(self.lines) and not self.lines[start - 1].strip() and not self.lines[start].strip():
            del self.lines[start]
        self.trim()


def _strings(value, what, limit=ITEMS_MAX):
    if not isinstance(value, list) or len(value) > limit or not all(isinstance(x, str) and x.strip() and "\n" not in x for x in value):
        raise bad("%s : une liste de textes non vides est attendue" % what)
    return value


def _pairs(value, what, rx):
    if not isinstance(value, dict) or len(value) > ITEMS_MAX or not all(isinstance(v, str) for v in value.values()):
        raise bad("%s : des paires nom → valeur sont attendues" % what)
    for k, v in value.items():
        if not ENV_RE.match(k):
            raise bad("%s : nom de variable invalide « %s »" % (what, k[:40]))
        if not rx.match(v):
            raise bad("%s : valeur invalide pour %s" % (what, k))
    return sorted(value.items())


def read_connecteur(mod, entry):
    """Ce qu'un [[mcp]] dit, sous la forme que les écritures comparent."""
    secrets = entry.get("secrets") if isinstance(entry.get("secrets"), dict) else {}
    variables = entry.get("vars") if isinstance(entry.get("vars"), dict) else {}
    return {"casquette": entry.get("casquette") or "commun",
            "portee": entry.get("portee") or ("distant" if entry.get("url") else "local"),
            "command": [x for x in entry.get("command", []) if isinstance(x, str)] if isinstance(entry.get("command"), list) else [],
            "url": entry["url"] if isinstance(entry.get("url"), str) else "",
            "vars": {k: v for k, v in variables.items() if isinstance(v, str)},
            "secrets": {k: v for k, v in secrets.items() if isinstance(v, str)}}


def _connector_fields(nom, casquette, portee, command, url, variables, secrets, declared):
    """Les champs saisis, vérifiés comme `dotfiles` les vérifie à la génération (common.sh, mcp_shared_problems)."""
    if casquette != "commun" and casquette not in declared:
        raise bad("Casquette inconnue : %s" % str(casquette)[:40])
    if portee not in PORTEES:
        raise bad("Portée inconnue : local, distant ou compte")
    out = {"casquette": casquette, "portee": portee, "command": [], "url": "", "vars": {}, "secrets": {}}
    if portee == "local":
        out["command"] = _strings(command, "Commande")
        if not out["command"]:
            raise bad("Portée local : la commande est obligatoire")
    elif portee == "distant":
        if not isinstance(url, str) or not URL_RE.match(url) or len(url) > VALUE_MAX:
            raise bad("Portée distant : une adresse http(s) sans identifiants est obligatoire")
        out["url"] = url
    if portee != "compte":
        out["vars"] = dict(_pairs(variables, "Variables", re.compile(r"^[^\n\r]{0,%d}$" % VALUE_MAX)))
        prefix = "mcp-%s-%s" % (casquette, nom)
        pairs = _pairs(secrets, "Secrets", SECRET_RE)
        wrong = [v for _, v in pairs if not v.startswith(prefix)]
        if wrong:
            raise bad("Un secret se nomme %s… sur tous les Mac" % prefix, ["« %s » ne commence pas par %s" % (v[:60], prefix) for v in wrong])
        out["secrets"] = dict(pairs)
    return out


def save_connecteur(mod, store, nom, base, fields, creer):
    """Crée ou corrige un connecteur ; les champs sont ceux du [[mcp]] : casquette, portee, command, url, vars, secrets."""
    if not isinstance(nom, str) or not CONN_RE.match(nom):
        raise bad("Nom invalide : minuscules, chiffres et tirets")
    repo = Path(store.path)

    def prepare():
        old, exists = _read(store, CONN_FILE, base)
        _inside(store, CONN_FILE)
        casq_text = (repo / CASQ_FILE).read_text(errors="replace") if (repo / CASQ_FILE).exists() else ""
        want = _connector_fields(nom, fields.get("casquette", "commun"), fields.get("portee", ""), fields.get("command", []),
                                 fields.get("url", ""), fields.get("vars", {}), fields.get("secrets", {}), mod.casq_names_of(casq_text))
        doc = Connecteurs(old if exists else CONN_HEADER)
        if doc.has_subtables():
            raise Refused("manual", "Ce fichier utilise des sous-tables [mcp.…] : modifie-le à la main", 409)
        data = _parse(mod, doc.text(), CONN_FILE)
        mcp = [m for m in data.get("mcp", []) if isinstance(m, dict)] if isinstance(data.get("mcp"), list) else []
        here = next((m for m in mcp if m.get("name") == nom), None)
        if creer and here is not None:
            raise Refused("exists", "Un connecteur porte déjà ce nom")
        if not creer and here is None:
            raise Refused("not_found", "Connecteur inconnu", 404)
        if here is not None and read_connecteur(mod, here) == want:
            raise Refused("unchanged", "Rien à enregistrer : le connecteur est identique")
        if here is None:
            doc.add(nom)
        old_value = read_connecteur(mod, here) if here is not None else None
        for key in ("casquette", "portee"):
            if old_value is None or old_value[key] != want[key]:
                doc.set(nom, key, _quote(want[key]) if want[key] != "commun" or old_value is not None else None)
        if old_value is None or old_value["command"] != want["command"]:
            doc.set(nom, "command", _list(want["command"]) if want["command"] else None)
        if old_value is None or old_value["url"] != want["url"]:
            doc.set(nom, "url", _quote(want["url"]) if want["url"] else None)
        if old_value is None or old_value["vars"] != want["vars"]:
            doc.set(nom, "vars", _inline(sorted(want["vars"].items())) if want["vars"] else None)
        if old_value is None or old_value["secrets"] != want["secrets"]:
            doc.set(nom, "secrets", _inline(sorted(want["secrets"].items())) if want["secrets"] else None)
        text = doc.text()
        got = _parse(mod, text, CONN_FILE)
        after = [m for m in got.get("mcp", []) if isinstance(m, dict) and m.get("name") == nom] if isinstance(got.get("mcp"), list) else []
        if len(after) != 1 or read_connecteur(mod, after[0]) != want:
            raise Refused("checks", "Contrôle refusé : rien n'a été modifié", details=["connecteurs.toml : l'écriture ne dit pas ce qui était demandé"])
        _verify(mod, CONN_FILE, text)
        _checked(mod, repo, lambda: store.write_file(CONN_FILE, text))

    return store.transaction("Cockpit : connecteur %s %s" % (nom, "ajouté" if creer else "modifié"), prepare)


def remove_connecteur(mod, store, nom, base, base_casquettes, confirme):
    """Retire la déclaration du connecteur, et son nom de la liste des casquettes qui le citent (un seul commit).
    Le secret, lui, reste dans le trousseau de chaque Mac : le cockpit n'y touche pas."""
    if confirme != nom:
        raise Refused("confirm", "La confirmation ne correspond pas au nom : rien n'a été retiré", 400)
    repo = Path(store.path)

    def prepare():
        old, exists = _read(store, CONN_FILE, base)
        casq_old, casq_exists = _read(store, CASQ_FILE, base_casquettes)
        _inside(store, CONN_FILE)
        _inside(store, CASQ_FILE)
        doc = Connecteurs(old)
        if doc.has_subtables():
            raise Refused("manual", "Ce fichier utilise des sous-tables [mcp.…] : modifie-le à la main", 409)
        declared = exists and doc.span(nom) is not None
        cited = [n for n, c in (_declared(mod, casq_old) if casq_exists else {}).items() if nom in c["connecteurs"]]
        if not declared and not cited:
            raise Refused("not_found", "Connecteur inconnu", 404)
        writes = {}
        if declared:
            doc.remove(nom)
            text = doc.text()
            got = _parse(mod, text, CONN_FILE)
            names = [m.get("name") for m in got.get("mcp", []) if isinstance(m, dict)] if isinstance(got.get("mcp"), list) else []
            if nom in names:
                raise Refused("checks", "Contrôle refusé : rien n'a été modifié", details=["connecteurs.toml : l'écriture ne dit pas ce qui était demandé"])
            writes[CONN_FILE] = text
        if cited:
            cdoc = Casquettes(mod, casq_old)
            before = _declared(mod, casq_old)
            for n in cited:
                cdoc.set(n, "connecteurs", [c for c in before[n]["connecteurs"] if c != nom])
            text = cdoc.text()
            after = _declared(mod, text)
            expect = {n: dict(c, connecteurs=[x for x in c["connecteurs"] if x != nom]) for n, c in before.items()}
            if after != expect:
                raise Refused("checks", "Contrôle refusé : rien n'a été modifié", details=["casquettes.toml : l'écriture ne dit pas ce qui était demandé"])
            writes[CASQ_FILE] = text
        for path, text in writes.items():
            _verify(mod, path, text)

        def apply():
            for path, text in writes.items():
                store.write_file(path, text)
        _checked(mod, repo, apply)

    return store.transaction("Cockpit : connecteur %s retiré" % nom, prepare)
