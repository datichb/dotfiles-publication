"""Serveur HTTP du cockpit (ADR 0005, § 4 et 5) : 127.0.0.1 seulement, au premier plan.

Configuration par arguments ou variables d'environnement, jamais par un fichier à lui :
le serveur ne garde aucun état hors de son clone, il peut donc tourner tel quel comme
service plus tard. Variables : DOTFILES_COCKPIT_REMOTE, _PORT, _STATE, _UI,
_GIT_INCLUDE, _GIT_CRED_DIR, _NO_OPEN.
"""
import argparse
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from urllib.parse import parse_qs
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from . import api, security
from .store import Store, StoreError, StoreMismatch, scrub

DEFAULT_PORT = 8731
MAX_BODY = 512 * 1024  # un texte corrigé avant d'accepter
STATIC = {  # seules ces ressources sont servies : aucun chemin n'est lu dans l'URL
    "/": ("index.html", "text/html; charset=utf-8"),
    "/index.html": ("index.html", "text/html; charset=utf-8"),
    "/app.js": ("app.js", "text/javascript; charset=utf-8"),
    "/app.css": ("app.css", "text/css; charset=utf-8"),
    # Polices embarquées (ADR 0010, licence OFL) : une entrée par fichier, jamais de chemin lu dans l'URL
    "/fonts/fraunces-latin-wght-normal.woff2": ("fonts/fraunces-latin-wght-normal.woff2", "font/woff2"),
    "/fonts/plus-jakarta-sans-latin-wght-normal.woff2": ("fonts/plus-jakarta-sans-latin-wght-normal.woff2", "font/woff2"),
    "/fonts/jetbrains-mono-latin-400-normal.woff2": ("fonts/jetbrains-mono-latin-400-normal.woff2", "font/woff2"),
    "/fonts/jetbrains-mono-latin-500-normal.woff2": ("fonts/jetbrains-mono-latin-500-normal.woff2", "font/woff2"),
}
METHODS = ("GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS")


class QuietHTTPServer(ThreadingHTTPServer):
    """Un navigateur qui coupe une connexion (onglet fermé ou rechargé) n'est pas une erreur du cockpit."""

    def handle_error(self, request, client_address):
        if isinstance(sys.exc_info()[1], (ConnectionResetError, BrokenPipeError, ConnectionAbortedError)):
            return
        super().handle_error(request, client_address)


def make_handler(guard, app, ui_dir):
    class Handler(BaseHTTPRequestHandler):
        server_version = "dotfiles-cockpit"
        sys_version = ""

        def log_message(self, fmt, *args):  # ni URL ni en-têtes dans la console
            pass

        def _send(self, code, body, ctype, extra=None):
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            for k, v in security.HEADERS.items():
                self.send_header(k, v)
            for k, v in (extra or {}).items():
                self.send_header(k, v)
            self.send_header("Connection", "close")
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)

        def _json(self, code, data, extra=None):
            self._send(code, json.dumps(data, ensure_ascii=False).encode(), "application/json; charset=utf-8", extra)

        def _error(self, code, key, message, extra=None):
            self._json(code, {"error": key, "message": message}, extra)

        def _handle(self):
            method = self.command
            path, _, qs = self.path.split("#", 1)[0].partition("?")
            # 1. Host puis Origin, sur toute requête
            if not guard.host_ok(self.headers.get("Host")):
                return self._error(403, "host", "Hôte refusé")
            if not guard.origin_ok(self.headers.get("Origin"), method):
                return self._error(403, "origin", "Origine refusée")
            if method not in ("GET", "HEAD", "POST"):
                return self._error(405, "method", "Méthode refusée", {"Allow": "GET, HEAD, POST"})
            # 2. L'API exige en plus le jeton (en-tête Authorization, jamais dans l'URL)
            if path.startswith("/api/"):
                if self.headers.get("Sec-Fetch-Site") == "cross-site":
                    return self._error(403, "origin", "Origine refusée")
                if not guard.token_ok(self.headers.get("Authorization")):
                    return self._error(401, "token", "Jeton absent ou périmé : relance dotfiles cockpit")
                route = api.ROUTES.get((method if method != "HEAD" else "GET", path))
                if route is None:
                    known = [m for (m, p) in api.ROUTES if p == path]
                    if known:
                        return self._error(405, "method", "Méthode refusée", {"Allow": ", ".join(known)})
                    return self._error(404, "not_found", "Route inconnue")
                try:
                    length = int(self.headers.get("Content-Length") or 0)
                except ValueError:
                    length = -1
                if not 0 <= length <= MAX_BODY:
                    return self._error(413, "too_large", "Corps trop gros")
                body = self.rfile.read(length) if length else b""
                try:
                    query = {k: v[0][:200] for k, v in parse_qs(qs[:2000], keep_blank_values=True).items()}
                    code, data = route(app, api.Request(body, query))
                except Exception as e:  # noqa: BLE001 — jamais de trace ni de chemin vers le navigateur
                    return self._error(500, "internal", "Erreur interne (%s)" % type(e).__name__)
                return self._json(code, data)
            # 3. Interface compilée : lecture seule, rien de confidentiel (le jeton est dans le fragment)
            if method == "POST":
                return self._error(405, "method", "Méthode refusée", {"Allow": "GET, HEAD"})
            entry = STATIC.get(path)
            f = Path(ui_dir) / entry[0] if entry else None
            if f is None or not f.is_file():
                if entry:
                    return self._send(404, "Interface non compilée : dotfiles module add cockpit\n".encode(),
                                      "text/plain; charset=utf-8")
                return self._error(404, "not_found", "Introuvable")
            return self._send(200, f.read_bytes(), entry[1])

        def _traced(self):
            # DOTFILES_COCKPIT_TRACE=<fichier> : durée de chaque requête (chemin sans paramètres), pour les tests lents
            t0 = time.monotonic()
            try:
                self._handle()
            finally:
                trace = os.environ.get("DOTFILES_COCKPIT_TRACE")
                if trace:
                    with open(trace, "a", encoding="utf-8") as f:
                        f.write("%s\t%s\t%.0f\n" % (self.command, self.path.split("?", 1)[0], (time.monotonic() - t0) * 1000))

        do_GET = do_HEAD = do_POST = do_PUT = do_PATCH = do_DELETE = do_OPTIONS = _traced

    return Handler


# Écrans que « dotfiles cockpit <écran> » ouvre directement (routes #/… de l'interface)
SCREENS = ("accueil", "relire", "memoire", "skills", "connecteurs", "casquettes")


def parse(argv, env):
    p = argparse.ArgumentParser(prog="dotfiles cockpit", add_help=True,
                                description="Sert le cockpit sur 127.0.0.1, au premier plan (Ctrl-C pour arrêter).")
    p.add_argument("--port", type=int, default=int(env.get("DOTFILES_COCKPIT_PORT") or DEFAULT_PORT),
                   help="port d'écoute (0 = au hasard ; défaut %d)" % DEFAULT_PORT)
    p.add_argument("--no-open", action="store_true", default=bool(env.get("DOTFILES_COCKPIT_NO_OPEN")),
                   help="n'ouvre pas le navigateur, affiche seulement l'adresse")
    p.add_argument("ecran", nargs="?", default="", choices=["", *SCREENS],
                   help="écran à ouvrir directement (%s)" % ", ".join(SCREENS))
    a = p.parse_args(argv)
    if not 0 <= a.port <= 65535:
        p.error("port invalide : %d" % a.port)
    return a


def git_config(env):
    """Identité (et signature) puis identifiants du compte du dépôt de contexte : le clone du
    cockpit est hors de son dossier, où git ne les trouverait pas."""
    cfg = []
    if env.get("DOTFILES_COCKPIT_GIT_INCLUDE"):
        cfg.append(("include.path", env["DOTFILES_COCKPIT_GIT_INCLUDE"]))
    if env.get("DOTFILES_COCKPIT_GIT_CRED_DIR") and env.get("DOTFILES_COCKPIT_CRED_HELPER"):
        cfg += [("credential.helper", ""),
                ("credential.helper", "!cd '%s' && exec '%s'" % (env["DOTFILES_COCKPIT_GIT_CRED_DIR"],
                                                                   env["DOTFILES_COCKPIT_CRED_HELPER"]))]
    return cfg


def open_browser(url):
    for cmd in ("open", "xdg-open"):
        if shutil.which(cmd):
            try:
                subprocess.Popen([cmd, url], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                return True
            except OSError:
                pass
    return False


def main(argv=None, env=None):
    env = os.environ if env is None else env
    args = parse(sys.argv[1:] if argv is None else argv, env)
    state = Path(env.get("DOTFILES_COCKPIT_STATE") or Path.home() / ".local/state/dotfiles/cockpit")
    ui_dir = env.get("DOTFILES_COCKPIT_UI") or str(Path.home() / ".local/share/dotfiles/cockpit/ui")
    store = Store(state / "context", env.get("DOTFILES_COCKPIT_REMOTE", ""), git_config(env))

    # Le clone propre : créé au premier lancement, rafraîchi à chaque ouverture
    try:
        if store.cloned():
            store.ensure()
            store.refresh()
        else:
            store.ensure()
            store.refresh_ok, store.last_refresh = True, api.now()
    except StoreError as e:
        if not store.cloned() or isinstance(e, StoreMismatch):
            print("Cockpit : %s" % scrub(str(e)), file=sys.stderr)
            return 1
        store.refresh_ok, store.error, store.last_refresh = False, str(e), api.now()
    if store.refresh_ok is False:
        print("Cockpit : dépôt injoignable, lecture seule sur le clone local (%s)" % scrub(store.error or ""), file=sys.stderr)

    token = security.new_token()
    try:
        httpd = QuietHTTPServer(("127.0.0.1", args.port), lambda *a, **k: None)
    except OSError:
        print("Cockpit : le port %d est occupé → --port N (ou 0 pour un port libre)" % args.port, file=sys.stderr)
        return 1
    port = httpd.server_address[1]
    guard = security.Guard(port, token)
    httpd.RequestHandlerClass = make_handler(guard, api.App(store), ui_dir)
    httpd.daemon_threads = True

    # Le jeton et l'écran restent dans le fragment : jamais envoyés au serveur, retirés de la barre d'adresse
    url = "http://127.0.0.1:%d/#token=%s" % (port, token) + ("&ecran=%s" % args.ecran if args.ecran else "")
    print("Cockpit prêt : %s" % url, flush=True)
    print("Ctrl-C pour arrêter.", flush=True)
    if not args.no_open and not open_browser(url):
        print("Navigateur introuvable : ouvre l'adresse ci-dessus.", flush=True)

    def stop(*_):
        raise KeyboardInterrupt
    signal.signal(signal.SIGTERM, stop)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        httpd.server_close()
    print("Cockpit arrêté.", flush=True)
    return 0
