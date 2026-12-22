# ADR 0010 — Polices de l'interface du cockpit

- Statut : accepté
- Date : 2026-12-15
- Complète : [ADR 0005](0005-cockpit-architecture.md) § 4 (sécurité d'un serveur local, politique CSP) et § 6 (interface)
- Liée à : [Charte graphique](../charte-graphique.md), issue #159

## Contexte

- La charte graphique du cockpit (identité « F2 », validée le 15/12/2026) repose sur trois familles : **Fraunces** (titres serif), **Plus Jakarta Sans** (texte) et **JetBrains Mono** (technique).
- La politique CSP du serveur (`home/dot_local/lib/dotfiles/cockpit/security.py`) est `default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`. Elle ne contient **pas de `font-src`** : `default-src 'none'` s'applique, donc aucune police web ne se charge, pas même une police servie par le cockpit.
- Aujourd'hui `app.css` nomme IBM Plex « si elle est installée » : le rendu dépend des polices du Mac et varie d'une machine à l'autre.
- Le cockpit doit rester utilisable hors ligne et ne contacter aucun service extérieur (ADR 0005 § 4).
- Les trois polices sont sous licence SIL Open Font License 1.1 : elles peuvent être embarquées et redistribuées avec leur texte de licence.

## Décision

**Embarquer les polices dans le dépôt et les servir depuis le cockpit, en n'ouvrant que `font-src 'self'`.**

1. **Fichiers** : `cockpit/ui/static/fonts/`, au format `woff2`, polices variables quand elles existent, sous-ensemble latin (avec les accents du français et les signes utilisés par l'interface). Fraunces en romain et en italique, Plus Jakarta Sans, JetBrains Mono. Le texte de la licence OFL de chaque police est à côté des fichiers.
2. **CSP** : ajouter `font-src 'self'`, et rien d'autre. `default-src 'none'` reste en place pour tout le reste : aucune image, aucun script, aucune connexion extérieure de plus.
3. **Service** : chaque fichier de police est une entrée explicite de la table `STATIC` de `server.py` (type `font/woff2`). Aucun chemin n'est lu dans l'URL, comme pour le reste.
4. **CSS** : des règles `@font-face` dans `app.css`, avec `font-display: swap`. Les piles de la charte gardent leurs polices de repli du système : si un fichier manque, l'interface reste lisible.
5. **Taille** : mesurer le poids total des fichiers dans la pull request d'application de la charte et le garder modeste (sous-ensemble latin, une seule variante par famille quand elle suffit).

## Conséquences

- Le rendu est le même sur tous les Mac et correspond aux maquettes. Poids mesuré : 112 Ko pour les quatre fichiers (Fraunces variable 36 Ko, Plus Jakarta Sans variable 27 Ko, JetBrains Mono 400 et 500 : 21 et 22 Ko).
- La surface d'attaque ne grandit presque pas : `font-src 'self'` n'autorise que des fichiers du même serveur, déjà protégé par les contrôles `Host`, `Origin` et le jeton. Rien n'est chargé depuis l'extérieur et `Cross-Origin-Resource-Policy: same-origin` reste en place.
- Le dépôt grossit de quelques fichiers binaires. Ils changent rarement.
- Il faut tenir à jour les textes de licence, et ne pas ajouter de police sans eux.
- L'installation du module (`cockpit_build`) copie les `.woff2` ; les textes de licence restent dans le dépôt.
- Sans cette décision, la charte reste applicable avec les polices du système (Iowan Old Style, system-ui, ui-monospace) : le rendu est proche mais pas identique.

## Alternatives écartées

- **Polices du système seulement** : rien à changer côté sécurité, mais le rendu n'est pas garanti et s'écarte des maquettes. Gardée comme repli.
- **Google Fonts ou un autre service** : demande d'ouvrir `style-src` et `font-src` vers un hôte extérieur, envoie des requêtes à un tiers à chaque ouverture et ne marche pas hors ligne. Contraire à l'ADR 0005 § 4.
- **Polices en `data:` dans le CSS** : exige `font-src data:` (plus large que `'self'`), alourdit `app.css` et ne simplifie pas la mise à jour.
- **Relâcher `default-src`** : élargit la politique pour tout, alors que seules les polices sont en cause.

## Mise en œuvre

Fait dans la tranche d'application de la charte (#159) :

- [x] Ajouter les fichiers `woff2` et les licences dans `cockpit/ui/static/fonts/`.
- [x] `security.py` : `font-src 'self'` dans `CSP` ; `server.py` : les entrées de `STATIC`.
- [x] `app.css` : `@font-face` et variables `--serif`, `--sans`, `--mono` de la charte.
- [x] Tests (partie `cockpit` de `tests/run.sh`) : l'en-tête CSP contient `font-src 'self'` et aucune autre ouverture ; les polices sont servies avec le bon type ; un chemin de police inconnu renvoie 404.
- [x] Vérifier que l'installation du module copie `fonts/`.
- [x] Mettre à jour [docs/charte-graphique.md](../charte-graphique.md) (retirer le point ouvert) et la section Sécurité de [docs/cockpit.md](../cockpit.md).
