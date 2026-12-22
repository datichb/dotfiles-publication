"""Sécurité d'un serveur local (ADR 0005, § 4).

Sans protection, n'importe quelle page ouverte dans le navigateur pourrait parler au
cockpit (requête d'une autre origine, DNS rebinding). Trois contrôles, dans cet ordre :
l'en-tête Host, l'en-tête Origin, puis le jeton propre au lancement (API seulement).
Aucun CORS : aucun en-tête Access-Control-* n'est jamais envoyé.
"""
import hmac
import secrets

SAFE_METHODS = ("GET", "HEAD")

# Aucune ressource extérieure, aucun script ni style en ligne, pas d'incrustation.
# Seules les polices embarquées avec l'interface (même serveur) sont permises (ADR 0010).
CSP = ("default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; "
       "img-src 'self'; font-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'")

HEADERS = {
    "Content-Security-Policy": CSP,
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "Cache-Control": "no-store",
    "Cross-Origin-Resource-Policy": "same-origin",
    "X-Frame-Options": "DENY",
}


def new_token():
    """Un jeton neuf à chaque lancement : il n'est jamais écrit sur disque."""
    return secrets.token_urlsafe(32)


class Guard:
    def __init__(self, port, token):
        hosts = {"127.0.0.1:%d" % port, "localhost:%d" % port}
        if port == 80:
            hosts |= {"127.0.0.1", "localhost"}
        self.hosts = hosts
        self.origins = {"http://" + h for h in hosts}
        self._token = token.encode()

    def host_ok(self, host):
        """Refuse tout autre nom (DNS rebinding : evil.example résolu vers 127.0.0.1)."""
        return (host or "").strip().lower() in self.hosts

    def origin_ok(self, origin, method):
        """Une écriture doit porter l'Origin de ce serveur ; une lecture peut n'en avoir
        aucune (navigation, même origine). « null » et les autres origines sont refusées."""
        if origin is None:
            return method in SAFE_METHODS
        return origin.strip().lower() in self.origins

    def token_ok(self, authorization):
        """Authorization: Bearer <jeton>, comparé en temps constant. Jamais dans l'URL."""
        if not authorization:
            return False
        scheme, _, value = authorization.partition(" ")
        if scheme.lower() != "bearer" or not value.strip():
            return False
        return hmac.compare_digest(value.strip().encode(), self._token)
