"""Store — la seule porte vers git (ADR 0005, § 1 et 3).

Le cockpit travaille dans son propre clone du dépôt de contexte, jamais dans celui de
brain : aucune écriture ne peut croiser une session ou une revue en cours. Il sait
cloner, rafraîchir (sans jamais rien écraser), lire les branches de revue, écrire
(commit et push, ou rien) et supprimer une branche distante.

Les méthodes de lecture et d'écriture des branches s'appellent sous `self.lock`.
"""
import os
import re
import subprocess
import threading
import time

CRED_RE = re.compile(r"(?i)(\w+://)[^/\s@]+@")


EMPTY_TREE = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"


class StoreError(Exception):
    pass


class Refused(StoreError):
    """Une écriture refusée, avec un code stable pour l'interface. Rien n'a été modifié."""

    def __init__(self, key, message, code=409, details=None):
        super().__init__(message)
        self.key, self.code, self.details = key, code, details or []


class StoreMismatch(StoreError):
    """Le clone existant n'est pas celui du dépôt configuré : fatal, jamais ignoré."""


def scrub(text):
    """Retire les identifiants d'une adresse (https://jeton@hôte) avant tout affichage."""
    return CRED_RE.sub(r"\1", text or "").strip()


def now():
    return time.strftime("%Y-%m-%dT%H:%M:%S%z")


class Store:
    def __init__(self, path, remote, git_config=(), timeout=120):
        self.path = str(path)
        self.remote = remote or ""
        # (clé, valeur) passés à chaque appel de git : identité et identifiants du compte
        # du dépôt (le clone n'est pas dans le dossier du compte, git n'y verrait rien)
        self.git_config = tuple(git_config)
        self.timeout = timeout
        self.lock = threading.Lock()
        self.last_refresh = None
        self.refresh_ok = None
        self.error = None

    # ── git ──────────────────────────────────────────────────────────────────
    def _args(self):
        out = []
        for k, v in self.git_config:
            out += ["-c", "%s=%s" % (k, v)]
        return out

    def _git(self, *args, cwd=True, check=False, raw=False):
        cmd = ["git", "-c", "core.quotepath=false"] + self._args() + (["-C", self.path] if cwd else []) + list(args)
        env = dict(os.environ, GIT_TERMINAL_PROMPT="0", LC_ALL="C")
        try:
            r = subprocess.run(cmd, capture_output=True, timeout=self.timeout, env=env,
                               **({} if raw else {"encoding": "utf-8", "errors": "replace"}))
        except (OSError, subprocess.TimeoutExpired) as e:
            raise StoreError("git inutilisable : %s" % type(e).__name__)
        if check and r.returncode != 0:
            raise StoreError(scrub((r.stderr or r.stdout).strip().splitlines()[-1] if (r.stderr or r.stdout).strip() else "git a échoué"))
        return r

    def cloned(self):
        return os.path.isdir(os.path.join(self.path, ".git"))

    # ── cycle de vie ─────────────────────────────────────────────────────────
    def ensure(self):
        """Clone si besoin. Un clone existant qui pointe ailleurs est refusé, jamais supprimé."""
        if self.cloned():
            url = self._git("remote", "get-url", "origin").stdout.strip()
            if self.remote and scrub(url) != scrub(self.remote):
                raise StoreMismatch("Le clone du cockpit pointe vers un autre dépôt (%s) : "
                                 "déplace-le ou supprime-le toi-même, puis relance." % scrub(url))
            return
        if not self.remote:
            raise StoreError("Adresse du dépôt de contexte inconnue → dotfiles module add brain")
        if os.path.exists(self.path) and os.listdir(self.path):
            raise StoreError("%s existe et n'est pas un clone : déplace-le, puis relance." % self.path)
        os.makedirs(os.path.dirname(self.path), exist_ok=True)
        self._git("clone", "--quiet", self.remote, self.path, cwd=False, check=True)

    def refresh(self):
        """fetch, puis avance en fast-forward seulement. Un clone modifié ou divergent est
        laissé tel quel (état limite « conflit de synchronisation », signalé par status)."""
        with self.lock:
            try:
                if not self.cloned():
                    self.ensure()
                else:
                    self._git("fetch", "--quiet", "--prune", "origin", check=True)
                    if self.info_unlocked()["dirty"] == 0:
                        self._git("merge", "--ff-only", "--quiet", "@{u}")
                self.refresh_ok, self.error = True, None
            except StoreError as e:
                self.refresh_ok, self.error = False, str(e)
            self.last_refresh = now()
            return self.refresh_ok

    def name(self):
        """Nom court du dépôt (compte/dépôt), sans identifiants."""
        parts = [p for p in re.split(r"[/:]", re.sub(r"^\w+://[^/]*", "", scrub(self.remote))) if p]
        return re.sub(r"\.git$", "", "/".join(parts[-2:]))

    # ── lecture ──────────────────────────────────────────────────────────────
    def info_unlocked(self):
        if not self.cloned():
            return {"cloned": False}
        branch = self._git("rev-parse", "--abbrev-ref", "HEAD").stdout.strip()
        head = self._git("rev-parse", "--short", "HEAD").stdout.strip()
        dirty = len([x for x in self._git("status", "--porcelain").stdout.splitlines() if x])
        ahead = behind = 0
        r = self._git("rev-list", "--left-right", "--count", "HEAD...@{u}")
        if r.returncode == 0 and len(r.stdout.split()) == 2:
            ahead, behind = (int(x) for x in r.stdout.split())
        return {"cloned": True, "branch": branch, "head": head, "dirty": dirty, "ahead": ahead, "behind": behind}

    def info(self):
        with self.lock:
            return self.info_unlocked()

    def host(self):
        m = re.match(r"^\w+://([^/@]*@)?([^/:]+)", self.remote)
        return m.group(2) if m else ("local" if self.remote else "")

    # ── branches de revue ────────────────────────────────────────────────────
    def fetch(self):
        """Met à jour les branches distantes ; hors ligne, toute écriture est refusée."""
        try:
            self._git("fetch", "--quiet", "--prune", "origin", check=True)
        except StoreError as e:
            self.refresh_ok, self.error = False, str(e)
            raise Refused("offline", "Dépôt injoignable : lecture seule, rien n'a été modifié", 502)
        self.refresh_ok, self.error = True, None

    def head_sha(self):
        """Le commit de la branche principale du clone (vide sans clone)."""
        return self._git("rev-parse", "HEAD").stdout.strip()

    def review_branches(self):
        """Branches revue/… et ingest/… du dépôt pas encore fusionnées : [{name, sha, date, sujets}]."""
        r = self._git("for-each-ref", "--no-merged", "HEAD", "--sort=refname",
                      "--format=%(refname:strip=3)%00%(objectname)%00%(committerdate:iso-strict)", "refs/remotes/origin/revue/", "refs/remotes/origin/ingest/")
        out = []
        for line in r.stdout.splitlines():
            name, sha, date = line.split("\0")
            sujets = self._git("log", "--no-merges", "--format=%s", "HEAD.." + sha).stdout.splitlines()
            out.append({"name": name, "sha": sha, "date": date, "sujets": sujets})
        return out

    def merge_base(self, sha):
        """Ancêtre commun ; l'arbre vide pour une branche sans histoire commune."""
        return self._git("merge-base", "HEAD", sha).stdout.strip() or EMPTY_TREE

    def changes(self, old, new):
        """Fichiers qui diffèrent entre deux commits : [{path, statut A|M|D, mode}] (renommage = D + A)."""
        parts = self._git("diff", "--raw", "-z", "--no-renames", "--no-abbrev", old, new, check=True).stdout.split("\0")
        out = []
        for meta, path in zip(parts[0::2], parts[1::2]):
            _, mode, _, _, statut = meta.lstrip(":").split(" ")
            out.append({"path": path, "statut": statut[0], "mode": mode})
        return out

    def blob(self, rev, path):
        """Contenu d'un fichier à un commit (rev vide : dans l'index), en octets ; None s'il n'y est pas."""
        r = self._git("cat-file", "blob", "%s:%s" % (rev, path), raw=True)
        return r.stdout if r.returncode == 0 else None

    def tree_entries(self, rev, folder):
        """Fichiers directement dans un dossier à un commit : [(mode, blob, chemin)]."""
        out = []
        for line in self._git("ls-tree", "-z", rev, "--", folder, check=True).stdout.split("\0"):
            if line:
                meta, path = line.split("\t", 1)
                mode, kind, blob = meta.split(" ")
                if kind == "blob":
                    out.append((mode, blob, path))
        return out

    def tree_files(self, rev, folder):
        """Tous les fichiers sous un dossier à un commit : [(mode, chemin)]."""
        out = []
        for line in self._git("ls-tree", "-r", "-z", rev, "--", folder, check=True).stdout.split("\0"):
            if line:
                meta, path = line.split("\t", 1)
                out.append((meta.split(" ")[0], path))
        return out

    def dates(self, folder):
        """Date (AAAA-MM-JJ) du dernier commit de chaque fichier d'un dossier."""
        r = self._git("log", "--format=%x01%cs", "--name-only", "--no-renames", "--", folder)
        out, day = {}, ""
        for line in r.stdout.splitlines():
            if line.startswith("\x01"):
                day = line[1:]
            elif line:
                out.setdefault(line, day)
        return out

    def log(self, limit=8):
        """Les derniers commits de HEAD : (sha court, date ISO, auteur, sujet). Rien si le dépôt est vide.
        Les sujets viennent du dépôt : à l'appelant de les nettoyer avant tout affichage."""
        r = self._git("log", "-n", str(int(limit)), "--no-color", "--format=%x01%h%x02%cI%x02%an%x02%s")
        out = []
        if r.returncode != 0:
            return out
        for line in r.stdout.split("\x01"):
            parts = line.strip("\n").split("\x02", 3)
            if len(parts) == 4 and parts[0]:
                out.append(tuple(parts))
        return out

    def tree(self):
        """L'arbre de l'index : ce qui serait commité."""
        return self._git("write-tree", check=True).stdout.strip()

    def diff(self, old, new, path):
        return self._git("diff", "--no-color", "--no-ext-diff", "--no-textconv", "--no-renames",
                         old, new, "--", ":(literal)" + path, check=True).stdout

    def conflicts(self, sha):
        """True si la fusion dans la branche courante serait en conflit ; None si ce git
        (avant 2.38) ne sait pas le dire sans toucher au clone."""
        r = self._git("merge-tree", "--write-tree", "HEAD", sha)
        return {0: False, 1: True}.get(r.returncode)

    # ── écriture ─────────────────────────────────────────────────────────────
    def sync_for_write(self):
        """Clone à jour et intact, sinon rien n'est écrit (« conflit de synchronisation »)."""
        self.fetch()
        info = self.info_unlocked()
        if info["dirty"] or info["ahead"] or (info["behind"] and self._git("merge", "--ff-only", "--quiet", "@{u}").returncode != 0):
            raise Refused("diverged", "Le clone du cockpit a divergé du dépôt : rien n'a été modifié")

    def transaction(self, message, prepare):
        """Une écriture entière : mise à jour, prepare() (modifie et indexe, contrôles compris),
        commit puis push. Push refusé : tout est annulé et rejoué une seule fois sur le dépôt à
        jour (ADR 0005, § 7) ; prepare() revérifie alors que ce qui a été lu n'a pas changé.
        En cas d'échec, le clone revient exactement au dépôt distant."""
        for attempt in (1, 2):
            self.sync_for_write()
            start = self._git("rev-parse", "HEAD", check=True).stdout.strip()
            try:
                prepare()
                r = self._git("commit", "--quiet", "-m", message)
                if r.returncode != 0:
                    raise Refused("commit", "Commit refusé par git (hook ou identité) : rien n'a été modifié")
                push = self._git("push", "--quiet", "origin", "HEAD")
                if push.returncode == 0:
                    return self._git("rev-parse", "--short", "HEAD").stdout.strip()
            except BaseException:
                self._undo(start)
                raise
            self._undo(start)
            if attempt == 2:
                lines = scrub(push.stderr).splitlines()
                raise Refused("push_rejected", "Le dépôt a refusé l'envoi : rien n'a été modifié", details=lines[-3:])

    def _undo(self, start):
        """Retour au commit de départ. Le clone était intact avant l'écriture (sync_for_write) :
        seul ce que l'écriture a posé disparaît."""
        self._git("merge", "--abort")
        self._git("reset", "--hard", "--quiet", start)
        self._git("clean", "-fdq")

    def merge(self, sha):
        """Prépare la fusion (--no-ff, sans commit)."""
        r = self._git("merge", "--no-ff", "--no-commit", "--quiet", sha)
        if r.returncode != 0:
            if self._git("ls-files", "--unmerged").stdout.strip():
                raise Refused("conflict", "Fusion en conflit avec la branche principale : à résoudre dans le dépôt")
            raise Refused("merge", "git n'a pas pu préparer la fusion : rien n'a été modifié",
                          details=scrub(r.stderr).splitlines()[-3:])

    def write_file(self, path, text):
        f = os.path.join(self.path, path)
        os.makedirs(os.path.dirname(f), exist_ok=True)
        with open(f, "w", encoding="utf-8", newline="") as fh:
            fh.write(text)
        self._git("add", "--", ":(literal)" + path, check=True)

    def remove_file(self, path):
        self._git("rm", "--quiet", "--", ":(literal)" + path, check=True)

    def remove_dir(self, path):
        """Retire un dossier suivi entier (git rm) : l'historique le garde."""
        self._git("rm", "-r", "--quiet", "--", ":(literal)" + path, check=True)

    def move_dir(self, src, dst):
        """Déplace un dossier suivi entier (git mv) : rien n'est supprimé."""
        os.makedirs(os.path.dirname(os.path.join(self.path, dst)), exist_ok=True)
        self._git("mv", "--", src, dst, check=True)

    def delete_branch(self, name, sha):
        """Supprime la branche distante, seulement si elle pointe toujours sur le commit lu."""
        r = self._git("push", "--quiet", "--force-with-lease=refs/heads/%s:%s" % (name, sha),
                      "origin", ":refs/heads/" + name)
        if r.returncode != 0:
            lines = scrub(r.stderr).splitlines()
            raise Refused("push_rejected", "Le dépôt a refusé la suppression : la branche est toujours là", details=lines[-3:])
        self._git("fetch", "--quiet", "--prune", "origin")
