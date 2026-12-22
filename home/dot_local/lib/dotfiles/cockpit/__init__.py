"""cockpit — serveur local de gestion du contenu partagé (ADR 0005).

Trois couches : le navigateur (interface TypeScript), ce serveur (bibliothèque
standard seulement, Python 3.9 minimum), puis git (store) et la bibliothèque de
contenu (contexte.py). Lancé par `dotfiles cockpit`.
"""
VERSION = "1"  # version de l'API : /api/v1
