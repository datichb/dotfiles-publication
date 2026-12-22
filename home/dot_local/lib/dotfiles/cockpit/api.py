"""API JSON /api/v1 (ADR 0005, § 1). Chaque route renvoie (code HTTP, dict).

Les écritures portent le SHA lu (branche ou note) et reçoivent 409 s'il a changé depuis.
"""
import importlib.util
import json
import os
import time
from pathlib import Path

from . import VERSION, declarations, ecriture, propositions
from .store import Refused, StoreError, now, scrub

_contexte = None
_contexte_err = None


def contexte():
    """La bibliothèque de contenu partagée avec brain (contexte.py), chargée par son chemin
    sans toucher à sys.path. (module, "") ou (None, raison) : le serveur démarre quand même."""
    global _contexte, _contexte_err
    if _contexte or _contexte_err:
        return _contexte, _contexte_err
    dossiers = [os.environ.get("DOTFILES_LIB"), str(Path(__file__).resolve().parent.parent),
                str(Path.home() / ".local/lib/dotfiles")]
    for d in dossiers:
        f = Path(d) / "contexte.py" if d else None
        if f and f.is_file():
            try:
                spec = importlib.util.spec_from_file_location("contexte", f)
                mod = importlib.util.module_from_spec(spec)
                spec.loader.exec_module(mod)
                _contexte = mod
                return mod, ""
            except Exception as e:  # noqa: BLE001
                _contexte_err = "contexte.py illisible (%s)" % type(e).__name__
                return None, _contexte_err
    _contexte_err = "contexte.py introuvable"
    return None, _contexte_err


class Request:
    """Corps et paramètres d'une requête (chaque paramètre : une seule valeur, 200 caractères au plus)."""
    def __init__(self, body=b"", query=None):
        self.body = body
        self.query = query or {}


class App:
    """Ce que les routes partagent : le store, l'heure de lancement, le mode."""
    def __init__(self, store, mode="local"):
        self.store = store
        self.mode = mode
        self.started = now()
        self.t0 = time.time()
        self._memo = {}

    def read(self, name, fn):
        """Lecture du clone, sous le verrou du store (pas de lecture pendant une mise à jour).
        Les calculs coûteux sont gardés tant que le clone ne change pas (commit, modifications)."""
        s = self.store
        with s.lock:
            info = s.info_unlocked()
            if not info.get("cloned"):
                return None
            key = (info["head"], info["dirty"], _usage_stamp())  # l'usage de ce Mac change hors du clone
            hit = self._memo.get(name)
            if hit and hit[0] == key:
                return hit[1]
            value = fn(Path(s.path))
            self._memo[name] = (key, value)
            return value


def _usage_stamp():
    try:
        st = (Path.home() / ".local/state/dotfiles/usage.jsonl").stat()
        return st.st_mtime_ns, st.st_size
    except OSError:
        return None


NOT_CLONED = (503, {"error": "not_cloned", "message": "Dépôt pas cloné : relance dotfiles cockpit"})
NO_LIB = (503, {"error": "no_library", "message": "Bibliothèque de contenu absente → dotfiles update"})


def _lib():
    mod, err = contexte()
    return mod


def _content(app, name, fn):
    """(code, données) d'une lecture du contenu : 503 sans clone ni bibliothèque."""
    mod = _lib()
    if not mod:
        return NO_LIB
    out = app.read(name, lambda repo: fn(mod, repo))
    return NOT_CLONED if out is None else (200, out)


def _scope(casq):
    return ("commun", casq) if casq and casq != "commun" else None


def _fact_row(mod, repo, f):
    # Le fichier entier est contrôlé : un secret, une injection ou un caractère invisible, dans le
    # texte comme dans l'en-tête, et rien du fait n'est rendu (jamais la valeur trouvée)
    raw = (repo / f["path"]).read_text(errors="replace")
    _, why = mod.masked(f["path"], raw)
    meta = {} if why else f["meta"]
    return {"path": f["path"], "casquette": f["dir"], "id": f["stem"], "statut": meta.get("statut", "actif"),
            "source": meta.get("source", ""), "epingle": mod.is_pinned(f), "bloc": mod.bloc_of(f),
            "resume": "" if why else mod.resume(f), "caracteres": len(f["text"]), "entete": f["has_front"], "masque": why}


def memoire(app, req):
    casq = req.query.get("casquette", "")
    q = req.query.get("q", "").strip().lower()

    def build(mod, repo):
        rep = mod.compile_all(repo, write=False)
        dates = app.store.dates("memoire")
        rows = []
        for f in mod.read_facts(repo):
            row = _fact_row(mod, repo, f)
            hay = f["stem"].lower() if row["masque"] else " ".join([f["stem"], f["dir"], f["text"], " ".join(f["meta"].values())]).lower()
            rows.append((f["dir"], hay, dict(row, date=dates.get(f["path"], ""))))
        return {"budget": mod.BUDGET, "base": rep["base"], "jauges": list(rep["casquettes"].values()), "_rows": rows}

    code, out = _content(app, "memoire", build)
    if code != 200:
        return code, out
    scope = _scope(casq)
    rows = [row for d, hay, row in out["_rows"] if (not scope or d in scope) and (not q or q in hay)]
    gauges = [g for g in out["jauges"] if not casq or g["name"] == casq]
    return 200, {"budget": out["budget"], "base": out["base"], "jauges": gauges, "faits": rows}


def _issues(app):
    """Les problèmes de lint (sans rien écrire dans le clone), avec toute valeur suspecte écartée."""
    code, out = _content(app, "lint", lambda mod, repo: [
        {"niveau": i["niveau"], "fichier": mod._clean(i["fichier"]) or "?", "message": mod._clean(i["message"]) or "(contenu masqué)"}
        for i in mod.lint(repo, write=False)[0]])
    return code, out


def _concerns(issue, path):
    return path in [issue["fichier"].split(":")[0]] + issue["fichier"].split(" et ")


def fait(app, req):
    path = req.query.get("path", "")

    def build(mod, repo):
        out = {}
        for f in mod.read_facts(repo):
            raw = (repo / f["path"]).read_text(errors="replace")
            text, why = mod.masked(f["path"], raw)
            entry = ecriture.blob_of(app.store, f["path"])  # sous le même verrou que la lecture
            out[f["path"]] = {"casquette": f["dir"], "entete": {} if why else f["meta"], "base": entry[1] if entry else "",
                              "texte": mod.parse_front(text)[1] if text else "", "masque": why}
        return out

    code, facts = _content(app, "faits", build)
    if code != 200:
        return code, facts
    f = facts.get(path)  # le chemin n'est jamais ouvert : il doit être celui d'un fait listé
    if f is None:
        return 404, {"error": "not_found", "message": "Fait inconnu"}
    code, issues = _issues(app)
    return 200, dict(f, path=path, problemes=[i for i in issues if _concerns(i, path)] if code == 200 else [])


def alertes(app, req):
    code, issues = _issues(app)
    if code != 200:
        return code, issues
    return 200, {"erreurs": sum(1 for i in issues if i["niveau"] == "erreur"),
                 "alertes": sum(1 for i in issues if i["niveau"] == "alerte"), "problemes": issues}


def _skill_casquette(mod, portee):
    return mod._clean(portee) or "commun"


def _archived(app, mod, repo):
    """Les skills de archives/skills/ ; description vide si le contrôle y trouve un problème."""
    dates, out = app.store.dates(ecriture.ARCHIVES), []
    for arch in mod.archived_skill_entries(repo):
        dossier = arch["id"]
        path = "%s/SKILL.md" % arch["dir"]
        raw = (repo / path).read_text(errors="replace")
        _, why = mod.masked(path, raw)
        entry = ecriture.blob_of(app.store, path)
        out.append({"dossier": mod._clean(dossier), "name": mod._clean(ecriture.restored_name(mod, repo, dossier)),
                    "casquette": _skill_casquette(mod, arch["portee"]),
                    "description": "" if why else mod._clean(mod.parse_front(raw)[0].get("description", "")),
                    "date": dates.get(path, ""), "masque": why, "base": entry[1] if entry else ""})
    return out


def _skill_casq(mod, repo, portee):
    """La casquette d'une skill : sa portée, ou la casquette de son projet (commun si le projet n'a pas de fiche)."""
    if portee.startswith("projet:"):
        return mod.project_casquette(repo, portee.split(":", 1)[1]) or "commun"
    return _skill_casquette(mod, portee)


def skills(app, req):
    casq = req.query.get("casquette", "")
    proj = req.query.get("projet", "")

    def build(mod, repo):
        rows = []
        # l'usage de ce Mac compte tout de suite, versé ou non au dépôt par la revue (même calcul que dotfiles brain skills)
        for sk in mod.skill_inventory(repo, [Path.home() / ".local/state/dotfiles/usage.jsonl"]):
            etat = mod.freshness(sk)
            path = "%s/SKILL.md" % sk["dir"]
            entry = ecriture.blob_of(app.store, path)  # sous le même verrou que la lecture
            used = sk["dernier_usage"]
            rows.append({"dir": sk["dir"], "base": entry[1] if entry else "", "usages": sk["usages"], "portee": sk["portee"],
                         "projet": sk["portee"].split(":", 1)[1] if sk["portee"].startswith("projet:") else "",
                         "venue_du_projet": sk["suivi_seul"],
                         "jours_usage": None if used is None else max(0, int((time.time() - used) // 86400)),
                         "casquette": _skill_casq(mod, repo, sk["portee"]), "name": sk["name"], "description": mod._clean(sk["description"]), "epingle": sk["epingle"], "jours": sk["jours"],
                         "dernier_usage": time.strftime("%Y-%m-%d", time.gmtime(sk["dernier_usage"])) if sk["dernier_usage"] else None,
                         "etat": etat, "avant_archivage": None if sk["epingle"] or sk["jours"] is None or sk["suivi_seul"] else max(0, mod.CURATE_ARCHIVE - sk["jours"])})
        casqs = [c for c in mod.casq_names(repo) if c != "commun"]
        projets = mod.project_names(repo)
        return {"avertissement_apres": mod.CURATE_WARN, "archivage_apres": mod.CURATE_ARCHIVE, "periode_usage": mod.USAGE_DAYS,
                "skills": rows, "archives": _archived(app, mod, repo), "casquettes": casqs, "projets": projets,
                "portees": ["commun"] + casqs + ["projet:" + p for p in projets],
                "suggestions": [dict(x, name=mod._clean(x["name"])) for x in mod.scope_suggestions(repo)]}

    code, out = _content(app, "skills", build)
    if code != 200:
        return code, out
    # L'écart avec l'original d'un projet se lit hors du cache : l'original change hors du clone
    mod, repo, projects = _lib(), Path(app.store.path), None
    rows = []
    for r in out["skills"]:
        dr = None
        if mod and r.get("dir"):
            projects = mod.projects_map() if projects is None else projects
            dr = mod.skill_drift(repo, r["dir"], projects)
        rows.append(dict({k: v for k, v in r.items() if k != "dir"}, ecart=dr["etat"] if dr else "", source_projet=dr["projet"] if dr else "",
                         dir=r.get("dir", "")))
    out = dict(out, skills=rows)
    if proj:  # la vue d'un projet : ce que dotfiles y pose, le plus précis l'emporte
        mod = _lib()
        repo = Path(app.store.path)
        if proj not in out["projets"]:
            return 404, {"error": "not_found", "message": "Projet inconnu"}
        pcas = req.query.get("casquette") or mod.project_casquette(repo, proj)
        eff, masked = mod.effective_skills([dict(r, dir=r["portee"] + "/" + r["name"]) for r in out["skills"]], proj, pcas if pcas != "commun" else "")
        masques = {}
        for m in masked:
            masques.setdefault(m["name"], []).append(m["portee"])
        keep = {(e["name"], e["portee"]) for e in eff}
        return 200, dict(out, projet=proj, casquette_projet=pcas or "",
                         skills=[dict(r, masque=masques.get(r["name"], [])) for r in out["skills"] if (r["name"], r["portee"]) in keep], archives=[])
    scope = _scope(casq)
    if not scope:
        return code, out
    return code, dict(out, skills=[r for r in out["skills"] if r["casquette"] in scope],
                      archives=[r for r in out["archives"] if r["casquette"] in scope])


def ecart_skill(app, req):
    """L'écart d'une skill adoptée d'un projet avec son original : l'état et la différence du SKILL.md (jamais un secret)."""
    name, portee = req.query.get("name", ""), req.query.get("portee", "")

    def read(mod, s):
        repo = Path(s.path)
        ref = ecriture._skill_ref(mod, repo, name, portee)
        dr = mod.skill_drift(repo, ref["dir"], mod.projects_map())
        if dr is None:
            raise Refused("not_found", "Cette skill ne vient pas d'un projet", 404)
        out = {"etat": dr["etat"], "libelle": mod.DRIFT_LABELS[dr["etat"]], "projet": dr["projet"], "chemin": dr["chemin"], "fichiers": [], "diff": "",
               "base": _base(app, ref["dir"] + "/SKILL.md")}
        orig = mod.original_dir(dr["racine"], dr["chemin"]) if dr["racine"] else None
        if orig is not None:
            out["fichiers"], out["diff"] = mod.drift_diff(repo, ref["dir"], orig)
            out["fichiers"] = [mod._clean(x) for x in out["fichiers"]]
        return out
    return _locked(app, read)


def synchroniser_skill(app, req):
    got = _fields(req, "name", "base")
    if not got:
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": ecriture.sync_skill(mod, s, *got[1], portee=_opt(got[0], "portee"), relu=got[0].get("relu") is True)})


def detacher_skill(app, req):
    got = _fields(req, "name", "base")
    if not got:
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": ecriture.detach_skill(mod, s, *got[1], portee=_opt(got[0], "portee"))})


def non_gerees(app, req):
    """Les skills posées à la main dans ~/.claude, ~/.agents, ~/.opencode : en lecture seule, on les adopte par la CLI.
    Seuls le nom et le dossier (avec ~) sortent, jamais le contenu."""
    mod = _lib()
    home = Path.home()
    try:
        links = json.loads((home / ".local/state/dotfiles/skills-manifest.json").read_text()).get("links", {})
    except (OSError, ValueError, AttributeError):
        links = {}
    repo = Path(app.store.path)
    got = mod.unmanaged_skills(repo, [(home, "global", None, "")], set(links) if isinstance(links, dict) else set())
    return 200, {"skills": [{"name": mod._clean(c["name"]), "dossier": "~/" + str(c["path"].relative_to(home).parent)} for c in got]}


def skill(app, req):
    name = req.query.get("name", "")  # jamais ouvert : il doit être celui d'une skill listée
    portee = req.query.get("portee", "")

    def build(mod, repo):
        out = {}
        for e in mod.skill_entries(repo) + mod.project_skill_entries(repo):
            path = "%s/SKILL.md" % e["dir"]
            text, why = mod.masked(path, (repo / path).read_text(errors="replace"))
            entry = ecriture.blob_of(app.store, path)
            out[(e["name"], e["portee"])] = {"name": e["name"], "portee": e["portee"], "path": path, "texte": text, "masque": why, "base": entry[1] if entry else ""}
        return out

    code, found = _content(app, "skill", build)
    if code != 200:
        return code, found
    hits = [v for (n, p), v in found.items() if n == name and (not portee or p == portee)]
    if not hits:
        return 404, {"error": "not_found", "message": "Skill inconnue"}
    if len(hits) > 1:
        return 409, {"error": "ambiguous", "message": "Plusieurs skills portent ce nom : indique la portée", "details": sorted(h["portee"] for h in hits)}
    return 200, hits[0]


# ── Écrire un fait ou une skill (tranche #92) ────────────────────────────────
def _fact_fields(data):
    """La saisie d'un fait ; None si un champ manque ou n'a pas le bon type."""
    out = {k: data.get(k) for k in ("texte", "resume", "bloc", "epingle")}
    ok = all(isinstance(out[k], str) for k in ("texte", "resume", "bloc")) and isinstance(out["epingle"], bool)
    return out if ok else None


def creer_fait(app, req):
    got = _fields(req, "casquette", "nom")
    fields = _fact_fields(got[0]) if got else None
    if not fields:
        return BAD_REQUEST
    casq, nom = got[1]
    return _locked(app, lambda mod, s: {"commit": ecriture.create_fact(mod, s, casq, nom, fields),
                                        "path": "memoire/%s/%s.md" % (casq, nom)})


def corriger_fait(app, req):
    got = _fields(req, "path", "base", "casquette")
    fields = _fact_fields(got[0]) if got else None
    if not fields:
        return BAD_REQUEST
    path, base, casq = got[1]
    return _locked(app, lambda mod, s: {"commit": ecriture.update_fact(mod, s, path, base, casq, fields),
                                        "path": "memoire/%s/%s" % (casq, path.rsplit("/", 1)[-1])})


def archiver_fait(app, req):
    got = _fields(req, "path", "base")
    if not got:
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": ecriture.archive_fact(mod, s, *got[1])})


def corriger_skill(app, req):
    got = _fields(req, "name", "base", "texte")
    if not got:
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": ecriture.update_skill(mod, s, *got[1], portee=_opt(got[0], "portee"))})


# ── Fraîcheur des skills (tranche #93) ───────────────────────────────────────
def epingler_skill(app, req):
    got = _fields(req, "name", "base")
    pinned = got[0].get("epingle") if got else None
    if not isinstance(pinned, bool):
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": ecriture.pin_skill(mod, s, *got[1], pinned, portee=_opt(got[0], "portee"))})


def archiver_skill(app, req):
    got = _fields(req, "name", "base")
    if not got:
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": ecriture.archive_skill(mod, s, *got[1], portee=_opt(got[0], "portee"))})


def _opt(data, key):
    """Un champ texte facultatif d'un corps JSON ; "" s'il manque ou n'est pas un texte."""
    v = data.get(key, "")
    return v if isinstance(v, str) else ""


# ── Gérer les skills par portée (#128) ───────────────────────────────────────
def creer_skill(app, req):
    got = _fields(req, "name", "description", "portee")
    if not got:
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": ecriture.create_skill(mod, s, *got[1])})


def deplacer_skill(app, req):
    got = _fields(req, "name", "base", "vers")
    if not got:
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": ecriture.move_skill(mod, s, *got[1], portee=_opt(got[0], "portee"))})


def supprimer_skill(app, req):
    archivee = False
    try:
        archivee = json.loads(req.body.decode("utf-8")).get("archivee") is True
    except (ValueError, AttributeError, RecursionError):
        return BAD_REQUEST
    got = _fields(req, "dossier" if archivee else "name", "base", "confirme")
    if not got:
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": ecriture.delete_skill(mod, s, *got[1], portee=_opt(got[0], "portee"), archivee=archivee)})


def restaurer_skill(app, req):
    got = _fields(req, "dossier", "base")
    if not got:
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": ecriture.restore_skill(mod, s, *got[1])})


def _base(app, path):
    entry = ecriture.blob_of(app.store, path)  # sous le même verrou que la lecture
    return entry[1] if entry else ""


def casquettes(app, req):
    def build(mod, repo):
        facts = mod.read_facts(repo)
        decl = {c["name"]: c for c in mod.casquettes_info(repo)}
        out = []
        for name in ["commun"] + [n for n in decl if n != "commun"]:
            c = decl.get(name, {"name": name, "comptes": [], "passerelle": "", "connecteurs": [],
                                "symbole": mod.CASQ_COMMUN[0], "couleur": mod.CASQ_COMMUN[1]})
            row = dict(c, faits=sum(1 for f in facts if f["dir"] == name))
            if name != "commun":  # ce qui empêche de la retirer : la liste vide dit qu'elle l'est
                row["bloquants"] = declarations.casquette_blockers(mod, repo, name)
            out.append(row)
        return {"casquettes": out, "base": _base(app, declarations.CASQ_FILE), "declares": [m["name"] for m in mod.connecteurs_info(repo)],
                "palette": {"symboles": list(mod.CASQ_SYMBOLS), "couleurs": list(mod.CASQ_COLORS)}}
    return _content(app, "casquettes", build)


def connecteurs(app, req):
    casq = req.query.get("casquette", "")
    code, out = _content(app, "connecteurs", lambda mod, repo: {"connecteurs": mod.connecteurs_info(repo), "base": _base(app, declarations.CONN_FILE),
                                                                "base_casquettes": _base(app, declarations.CASQ_FILE)})
    if code != 200:
        return code, out
    scope = _scope(casq)
    return 200, dict(out, connecteurs=[c for c in out["connecteurs"] if not scope or c["casquette"] in scope])


def _json(req):
    try:
        data = json.loads(req.body.decode("utf-8"))
    except (ValueError, RecursionError, UnicodeDecodeError):
        return None
    return data if isinstance(data, dict) else None


def _str(data, key, required=True):
    v = data.get(key) if data else None
    return v if isinstance(v, str) and (v or not required) else None


def creer_casquette(app, req):
    d = _json(req)
    nom, base = _str(d, "nom"), _str(d, "base", False)
    if nom is None or base is None:
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": declarations.create_casquette(mod, s, nom, base), "path": declarations.CASQ_FILE})


def corriger_casquette(app, req):
    d = _json(req)
    nom, base, passerelle = _str(d, "nom"), _str(d, "base"), _str(d, "passerelle", False)
    if None in (nom, base, passerelle) or "comptes" not in d or "connecteurs" not in d:
        return BAD_REQUEST
    symbole, couleur = _str(d, "symbole", False), _str(d, "couleur", False)
    return _locked(app, lambda mod, s: {"commit": declarations.update_casquette(mod, s, nom, base, d["comptes"], passerelle, d["connecteurs"],
                                                                                 symbole or None, couleur or None),
                                        "path": declarations.CASQ_FILE})


def retirer_casquette(app, req):
    d = _json(req)
    nom, base, confirme = _str(d, "nom"), _str(d, "base"), _str(d, "confirme")
    if None in (nom, base, confirme):
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": declarations.remove_casquette(mod, s, nom, base, confirme), "path": declarations.CASQ_FILE})


def _connecteur(app, req, creer):
    d = _json(req)
    nom, base = _str(d, "name"), _str(d, "base", False)
    if nom is None or base is None:
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": declarations.save_connecteur(mod, s, nom, base, d, creer), "path": declarations.CONN_FILE})


def creer_connecteur(app, req):
    return _connecteur(app, req, True)


def corriger_connecteur(app, req):
    return _connecteur(app, req, False)


def retirer_connecteur(app, req):
    d = _json(req)
    nom, base, bc, confirme = _str(d, "name"), _str(d, "base", False), _str(d, "base_casquettes", False), _str(d, "confirme")
    if None in (nom, base, bc, confirme):
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": declarations.remove_connecteur(mod, s, nom, base, bc, confirme), "path": declarations.CONN_FILE})


# ── Propositions de la revue et inbox (tranche #91) ──────────────────────────
def _locked(app, fn):
    """(code, données) d'une opération sur les branches ou les notes, sous le verrou du store."""
    mod = _lib()
    if not mod:
        return NO_LIB
    s = app.store
    with s.lock:
        if not s.cloned():
            return NOT_CLONED
        try:
            return 200, fn(mod, s)
        except Refused as e:
            return e.code, {"error": e.key, "message": str(e), "details": e.details}
        except StoreError as e:
            return 502, {"error": "git", "message": scrub(str(e)), "details": []}


def _fields(req, *names):
    """Les champs texte d'un corps JSON ; None s'il en manque un ou s'il est mal formé."""
    try:
        data = json.loads(req.body.decode("utf-8"))
        values = [data[n] for n in names]
    except (ValueError, KeyError, TypeError, RecursionError):
        return None
    return (data, values) if all(isinstance(v, str) and v for v in values) else None


BAD_REQUEST = (400, {"error": "bad_request", "message": "Requête incomplète", "details": []})


def relire(app, req):
    return _locked(app, lambda mod, s: {"branches": propositions.listing(mod, s), "inbox": propositions.inbox(mod, s),
                                        "casquettes": ["commun"] + [c for c in mod.casq_names(Path(s.path)) if c != "commun"]})


def proposition(app, req):
    name = req.query.get("name", "")  # jamais passé à git : il doit être celui d'une branche listée
    return _locked(app, lambda mod, s: propositions.detail(mod, s, name))


def accepter(app, req):
    got = _fields(req, "name", "sha")
    edits = got[0].get("edits", {}) if got else None
    if not got or not isinstance(edits, dict) or not all(isinstance(v, str) for v in edits.values()):
        return BAD_REQUEST
    name, sha = got[1]
    return _locked(app, lambda mod, s: {"commit": propositions.accept(mod, s, name, sha, edits)})


def refuser(app, req):
    got = _fields(req, "name", "sha")
    if not got:
        return BAD_REQUEST
    name, sha = got[1]

    def run(mod, s):
        propositions.reject(s, name, sha)
        return {"commit": sha[:7]}
    return _locked(app, run)


def classer(app, req):
    got = _fields(req, "path", "sha", "casquette", "nom")
    if not got:
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": propositions.classify(mod, s, *got[1])})


def supprimer(app, req):
    got = _fields(req, "path", "sha")
    if not got:
        return BAD_REQUEST
    return _locked(app, lambda mod, s: {"commit": propositions.delete_note(s, *got[1])})


def activite(app, req):
    """Les derniers commits du clone (date, auteur, sujet), pour la tuile « Activité récente ».
    Sujets et noms viennent du dépôt : valeur suspecte écartée, caractères de contrôle retirés, longueur bornée."""
    try:
        n = max(1, min(int(req.query.get("n", "8")), 20))
    except ValueError:
        n = 8

    def propre(mod, text, cap):
        text = "".join(c for c in mod._clean(text) if c.isprintable())
        return text if len(text) <= cap else text[:cap - 1] + "…"

    def build(mod, repo):
        return [{"sha": sha, "date": date, "auteur": propre(mod, auteur, 60) or "?",
                 "sujet": propre(mod, sujet, 160) or "(sujet masqué)"}
                for sha, date, auteur, sujet in app.store.log(20)]

    code, out = _content(app, "activite", build)
    return (code, {"commits": out[:n]}) if code == 200 else (code, out)


def mac(app, req):
    """L'état du Mac, en lecture seule (#225, ADR 0005 § 4) : le résumé que « dotfiles status » écrit déjà.
    Aucune commande lancée, rien du trousseau ; seulement des compteurs, l'âge du calcul et le nom des jetons
    qui expirent. Un cockpit lancé comme service (hors du Mac) ne dit rien d'un Mac."""
    if app.mode != "local":
        return 200, {"disponible": False, "raison": "service"}
    base = os.environ.get("DOTFILES_STATE_DIR") or os.path.join(os.path.expanduser("~"), ".local", "state", "dotfiles")
    try:
        with open(os.path.join(base, "status.json"), encoding="utf-8") as f:
            st = json.load(f)
        if not isinstance(st, dict):
            raise ValueError
    except (OSError, ValueError):
        return 200, {"disponible": False, "raison": "absent"}

    def obj(x):
        return x if isinstance(x, dict) else {}

    def count(x):
        return len(x) if isinstance(x, list) else 0

    def num(x):
        return x if isinstance(x, int) and not isinstance(x, bool) else None

    pk, up, ex = obj(st.get("packages")), obj(st.get("updates")), obj(st.get("export"))
    jetons = [{"nom": "".join(c for c in str(t.get("name", "")) if c.isprintable())[:60], "etat": t.get("state"), "jours": num(t.get("days"))}
              for t in (st.get("tokens") if isinstance(st.get("tokens"), list) else [])
              if isinstance(t, dict) and t.get("state") in ("soon", "expired")][:6]
    niveau = st.get("level") if st.get("level") in ("ok", "warn", "alert") else None
    return 200, {"disponible": True, "niveau": niveau, "epoch": num(st.get("epoch")),
                 "absents": count(pk.get("missing")), "hors_catalogue": count(pk.get("undeclared")),
                 "reglages": count(obj(st.get("prefs")).get("drift")), "jetons": jetons,
                 "brew": count(up.get("brew")), "dotfiles": num(obj(up.get("dotfiles")).get("behind")) or 0,
                 "export_jours": num(ex.get("days")), "export_rappel": ex.get("remind") is True}


def status(app, req):
    s = app.store
    info = s.info()
    content, warn = None, []
    if info.get("cloned"):
        mod, err = contexte()
        if mod:
            try:
                repo = Path(s.path)
                with s.lock:
                    content = {"casquettes": mod.casq_names(repo), "facts": len(mod.read_facts(repo)),
                               "skills": len(mod.skill_entries(repo)),
                               "connecteurs": len(mod.connecteurs_info(repo)),
                               "relire": len(s.review_branches()) + len(propositions._notes(s))}
            except Exception as e:  # noqa: BLE001 — contenu non fiable : jamais de plantage
                warn.append("contenu illisible (%s)" % type(e).__name__)
        else:
            warn.append("Bibliothèque de contenu absente (%s) → dotfiles update" % err)
    return 200, {
        "api": "v1",
        "cockpit": {"mode": app.mode, "started": app.started},
        "repo": dict(info, host=s.host(), name=s.name()),
        "sync": {"last_refresh": s.last_refresh, "ok": s.refresh_ok, "error": s.error},
        "content": content,
        "warnings": warn,
    }


def refresh(app, req):
    ok = app.store.refresh()
    code, out = status(app, req)
    return (200 if ok else 502), out


ROUTES = {
    ("GET", "/api/v1/status"): status,
    ("GET", "/api/v1/mac"): mac,
    ("GET", "/api/v1/memoire"): memoire,
    ("GET", "/api/v1/memoire/fait"): fait,
    ("GET", "/api/v1/skills"): skills,
    ("GET", "/api/v1/skills/skill"): skill,
    ("GET", "/api/v1/skills/non-gerees"): non_gerees,
    ("GET", "/api/v1/skills/ecart"): ecart_skill,
    ("POST", "/api/v1/memoire/fait/creer"): creer_fait,
    ("POST", "/api/v1/memoire/fait/corriger"): corriger_fait,
    ("POST", "/api/v1/memoire/fait/archiver"): archiver_fait,
    ("POST", "/api/v1/skills/corriger"): corriger_skill,
    ("POST", "/api/v1/skills/epingler"): epingler_skill,
    ("POST", "/api/v1/skills/archiver"): archiver_skill,
    ("POST", "/api/v1/skills/restaurer"): restaurer_skill,
    ("POST", "/api/v1/skills/synchroniser"): synchroniser_skill,
    ("POST", "/api/v1/skills/detacher"): detacher_skill,
    ("POST", "/api/v1/skills/creer"): creer_skill,
    ("POST", "/api/v1/skills/deplacer"): deplacer_skill,
    ("POST", "/api/v1/skills/supprimer"): supprimer_skill,
    ("GET", "/api/v1/casquettes"): casquettes,
    ("GET", "/api/v1/connecteurs"): connecteurs,
    ("POST", "/api/v1/casquettes/creer"): creer_casquette,
    ("POST", "/api/v1/casquettes/corriger"): corriger_casquette,
    ("POST", "/api/v1/casquettes/retirer"): retirer_casquette,
    ("POST", "/api/v1/connecteurs/creer"): creer_connecteur,
    ("POST", "/api/v1/connecteurs/corriger"): corriger_connecteur,
    ("POST", "/api/v1/connecteurs/retirer"): retirer_connecteur,
    ("GET", "/api/v1/alertes"): alertes,
    ("GET", "/api/v1/activite"): activite,
    ("GET", "/api/v1/propositions"): relire,
    ("GET", "/api/v1/propositions/branche"): proposition,
    ("POST", "/api/v1/propositions/accepter"): accepter,
    ("POST", "/api/v1/propositions/refuser"): refuser,
    ("POST", "/api/v1/inbox/classer"): classer,
    ("POST", "/api/v1/inbox/supprimer"): supprimer,
    ("POST", "/api/v1/refresh"): refresh,
}
