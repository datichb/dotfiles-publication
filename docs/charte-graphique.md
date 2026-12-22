# Charte graphique du cockpit

[← README](../README.md)

Référence pour toute personne qui écrit ou change l'interface du cockpit (`cockpit/ui/`). Elle dit **quoi respecter** et donne les valeurs exactes. Les écrans à suivre sont ceux de la direction « F2, Cascade éditoriale », décrits ci-dessous. Direction validée le 15/12/2026.

**Dans cette page**

- [Principes](#principes)
- [Contraintes techniques](#contraintes-techniques)
- [Thèmes clair, sombre, auto](#thèmes-clair-sombre-auto)
- [Couleurs](#couleurs)
- [Typographie](#typographie)
- [Forme, matière, mouvement](#forme-matière-mouvement)
- [Composants](#composants)
- [Accessibilité](#accessibilité)
- [Écrans et navigation](#écrans-et-navigation)
- [À ne pas faire](#à-ne-pas-faire)
- [Revue d'une pull request d'interface](#revue-dune-pull-request-dinterface)
- [Terminal : la même grammaire](#terminal--la-même-grammaire)
- [Points ouverts](#points-ouverts)

## Principes

1. **Calme et lisible** : une page de relecture, pas un tableau de bord chargé. Un titre serif large, du blanc, peu de couleurs.
2. **La couleur ne porte jamais seule le sens** : toujours un symbole ou un mot en plus (casquettes, états, diff).
3. **Une seule couleur d'accent** (le vert-teal), plus le laiton réservé aux chiffres et aux numéros.
4. **Doux, pas décoratif** : verre dépoli, ombres larges et diffuses, coins très arrondis. Pas de bordure grise de 1 px, pas d'ombre dure.
5. **Les trois thèmes se valent** : tout composant doit être vérifié en clair et en sombre.

## Contraintes techniques

Elles viennent de l'[ADR 0005](adr/0005-cockpit-architecture.md) et de la politique CSP du serveur (`home/dot_local/lib/dotfiles/cockpit/security.py`) :

- `default-src 'none'`, `style-src 'self'`, `img-src 'self'`, `font-src 'self'` ([ADR 0010](adr/0010-polices-du-cockpit.md)) : seules les polices embarquées avec l'interface se chargent ; aucun `style="…"` ni `<style>` en ligne ; aucune image ou ressource extérieure. Tout le style est dans `app.css`, les icônes sont des SVG insérés par le script.
- Pas de framework : TypeScript compilé par esbuild. Le contenu du dépôt n'est jamais inséré comme HTML (`textContent` seulement).
- Un état visuel se pilote par une **classe** ou un **attribut** posé par le script, jamais par un style en ligne.

Polices : voir [Typographie](#typographie).

## Thèmes clair, sombre, auto

Trois choix : **Clair**, **Sombre**, **Auto** (suit le thème du système). Un seul bouton d'icône dans la barre du haut les fait tourner : clair → sombre → auto. L'icône montre le mode actuel (soleil, lune, demi-cercle).

Mécanisme : l'attribut `data-theme` sur `<html>`.

| `data-theme` | Rendu |
|---|---|
| absent (auto) | `prefers-color-scheme` du système |
| `clair` | clair, quel que soit le système |
| `sombre` | sombre, quel que soit le système |

```css
:root { color-scheme: light dark; /* jetons clairs, voir plus bas */ }
@media (prefers-color-scheme: dark) {
  :root:not([data-theme="clair"]) { /* jetons sombres */ }
}
:root[data-theme="sombre"] { /* mêmes jetons sombres */ }
```

Les jetons sombres sont écrits deux fois (media query et attribut) : garder les deux blocs identiques. Le choix est mémorisé dans `localStorage` (clé `cockpit.theme`) ; sans valeur, c'est Auto.

## Couleurs

Toujours par variable CSS, jamais en valeur brute dans un composant. Les contrastes sont calculés (texte contre son fond) : **tous au moins 4,5 : 1**, voir la colonne « contraste ».

### Fond, texte, accent

| Jeton | Clair | Sombre | Usage |
|---|---|---|---|
| `--bg` | halos sur `#F4EFE4` | halos sur `#0B1112` | fond de page (voir plus bas) |
| `--ink` | `#1A1D1B` | `#F1EDE3` | texte principal (14,8 : 1 / 16,3 : 1) |
| `--mute` | `#4B4F49` | `#BCC3BC` | texte secondaire (8,0 / 9,6) |
| `--paper` | `rgba(255,252,246,.78)` | `rgba(255,255,255,.045)` | cœur des cartes |
| `--sub` | `rgba(255,252,246,.66)` | `rgba(255,255,255,.045)` | sous-cartes, tuiles |
| `--shell` | `rgba(255,252,246,.4)` | `rgba(255,255,255,.03)` | coque autour d'une carte |
| `--diffbox` | `rgba(255,255,255,.92)` | `rgba(4,8,8,.55)` | boîte de diff |
| `--ring` | `rgba(26,29,27,.09)` | `rgba(255,255,255,.08)` | liseré de carte |
| `--hair` | `rgba(26,29,27,.16)` | `rgba(255,255,255,.16)` | filets, pointillés |
| `--acc` | `#1F6B5E` | `#5FD6BE` | boutons, élément actif, sélection |
| `--acc-ink` | `#FFFFFF` | `#04201A` | texte sur `--acc` (6,3 / 9,7) |
| `--acc-text` | `#1F6B5E` | `#8FE6D1` | texte et liens accentués (6,0 / 11,8) |
| `--num` | `#8A6420` | `#D9B877` | chiffres et numéros en laiton (5,1 / 9,1) |
| `--danger` | `#9B1C1C` | `#FF9E9E` | action destructrice, erreur (7,8 / 8,7) |
| `--danger-ink` | `#FFFFFF` | `#2A0707` | texte d'une confirmation destructrice, sur `--danger` |
| `--nav` | `rgba(255,252,246,.78)` | `rgba(255,255,255,.07)` | pilule de navigation, barre d'actions |
| `--btn2` | `rgba(26,29,27,.07)` | `rgba(255,255,255,.09)` | bouton secondaire |
| `--seg-bg` | `rgba(26,29,27,.06)` | `rgba(255,255,255,.06)` | fond d'un sélecteur segmenté |
| `--seg-on` | `#FFFCF6` | `rgba(255,255,255,.16)` | choix actif du sélecteur |
| `--hl` | `rgba(255,255,255,.9)` | `rgba(255,255,255,.1)` | reflet du haut d'une carte |
| `--drop` | `rgba(60,50,20,.35)` | `rgba(0,0,0,.8)` | couleur des ombres larges |
| `--blur` | `blur(24px)` | `blur(24px)` | verre dépoli (`backdrop-filter`) |

Fond de page (`body { background: var(--bg); min-height: 100vh }`), trois halos et une couleur de base :

```css
/* clair */
--bg: radial-gradient(900px 520px at 12% 4%, rgba(95,214,190,.3), transparent 70%),
      radial-gradient(800px 560px at 92% 22%, rgba(217,184,119,.38), transparent 70%),
      radial-gradient(900px 500px at 50% 104%, rgba(120,170,190,.25), transparent 70%), #F4EFE4;
/* sombre : mêmes positions et tailles */
--bg: radial-gradient(900px 520px at 12% 4%, rgba(95,214,190,.2), transparent 70%),
      radial-gradient(800px 560px at 92% 22%, rgba(201,166,107,.16), transparent 70%),
      radial-gradient(900px 500px at 50% 104%, rgba(60,120,140,.18), transparent 70%), #0B1112;
```

### Sens : casquettes, états, diff

Chaque couleur de sens a un fond (`-bg`) et un texte (`-fg`) ; un point (`-dot`) accompagne les états.

| Jeton | Clair (fond / texte) | Sombre (fond / texte) | Sens |
|---|---|---|---|
| `--c-bleu-*` | `#E4EEF9` / `#1F5A9E` | `rgba(96,165,250,.16)` / `#A9CFFF` | casquette (palette, ■ par défaut) |
| `--c-violet-*` | `#F3E6F7` / `#7A2E8E` | `rgba(192,132,252,.16)` / `#DDB8FF` | casquette (palette, ●) |
| `--c-cyan-vif-*` | `#DDF3F7` / `#0E6A80` | `rgba(103,232,249,.14)` / `#A5F0FA` | casquette (palette, ▲) |
| `--c-laiton-*` | `#F6ECD9` / `#8A4208` | `rgba(217,184,119,.16)` / `#E7CC94` | casquette (palette, ★) |
| `--c-bleu-vif-*` | `#E3EAFB` / `#2B5FB5` | `rgba(129,161,255,.16)` / `#BCCBFF` | casquette (palette, ⬟) |
| `--c-violet-vif-*` | `#F5E3F3` / `#8E3AA3` | `rgba(232,121,249,.14)` / `#F1C2FA` | casquette (palette, ✚) |
| `--c-cyan-*` | `#E0F0EC` / `#1F6B5E` | `rgba(95,214,190,.16)` / `#A6F0DF` | casquette (palette, ▼) |
| `--c-gris-*`, `--com-*` | `#E6E8EC` / `#3A4250` | `rgba(255,255,255,.1)` / `#D5DBE8` | ◆ **commun** (réservé) |
| `--ok-*` | `#E3F4EA` / `#14532D`, point `#1E8E5A` | `rgba(79,216,180,.16)` / `#A6F5DF`, point `#4FD8B4` | réussi, actif, aucun problème |
| `--warn-*` | `#FBEFDF` / `#8A4208`, point `#B45309` | `rgba(251,191,36,.14)` / `#FBD98A`, point `#FBBF24` | à surveiller, alerte lint |
| `--add-*` | `#E3F4EA` / `#14532D` | `rgba(79,216,180,.13)` / `#A6F5DF` | ligne ajoutée d'un diff |
| `--del-*` | `#FBE6E3` / `#7F1D1D` | `rgba(248,113,113,.15)` / `#FFBDBD` | ligne retirée d'un diff |

Tous ces couples ont un contraste d'au moins 5,1 : 1 en clair et 7,8 : 1 en sombre.

**Casquettes : autant qu'on veut, symbole obligatoire.** Chaque casquette a un symbole et une couleur, pris dans la palette ci-dessus à sa création (le premier couple libre : ■ bleu, ● violet, ▲ cyan vif, ★ laiton, ⬟ bleu vif, ✚ violet vif, ▼ cyan, puis d'autres symboles sur les mêmes couleurs) et écrits dans `casquettes.toml` : la même apparence sur tous les écrans et tous les Macs. ◆ gris est réservé à `commun`. Deux casquettes n'ont jamais le même symbole ; ni rouge ni vert, qui disent ✗ et ✓. Le symbole précède toujours le nom, dans une puce arrondie ; il est décoratif (`aria-hidden`), le nom est lu. Dans le terminal, les couleurs de la palette sont des couleurs ANSI (bleu, magenta, cyan vif, jaune, bleu vif, magenta vif, cyan) : le thème du terminal, ou l'habillage de dotfiles, les dessine.

### Correspondance avec `app.css` actuel

À titre indicatif, pour migrer : `--fg` → `--ink`, `--muted` → `--mute`, `--card` → `--paper`, `--accent` → `--acc`, `--accent-fg` → `--acc-ink`, `--line` → `--ring` ou `--hair`, `--bad-*` → `--del-*` (fonds) et `--danger` (texte d'erreur). Les variables `--side-*` disparaissent : la barre latérale est remplacée par la pilule du haut.

## Typographie

Trois familles : un serif pour les titres et les grands chiffres, un sans pour le texte, une mono pour le technique (chemins, étiquettes, diff).

| Rôle | Police des maquettes | Pile à déclarer |
|---|---|---|
| Titres (`--serif`) | Fraunces | `"Fraunces", "Iowan Old Style", "Palatino Linotype", Georgia, serif` |
| Texte (`--sans`) | Plus Jakarta Sans | `"Plus Jakarta Sans", system-ui, -apple-system, "Segoe UI", sans-serif` |
| Technique (`--mono`) | JetBrains Mono | `"JetBrains Mono", ui-monospace, SFMono-Regular, Menlo, monospace` |

Les polices sont **embarquées** dans `cockpit/ui/static/fonts/` (format `woff2`, sous-ensemble latin, licence OFL, 112 Ko en tout) et servies par le cockpit ([ADR 0010](adr/0010-polices-du-cockpit.md)). Les piles gardent des polices du système en repli (Iowan Old Style est livrée avec macOS). Ne jamais ajouter de lien vers un service de polices ; pour une nouvelle police, déposer son fichier, son texte de licence et une entrée dans `STATIC` (`server.py`).

Repères de taille (valeurs relevées dans les maquettes) :

| Élément | Taille | Réglage |
|---|---|---|
| Titre de page (h1, serif) | 84 px, `clamp(48px, 7vw, 84px)` | graisse 400, interligne .98, `letter-spacing: -.035em` |
| Grand chiffre d'une tuile (serif, couleur `--num` ou `--ink`) | 72 px | graisse 400 |
| Titre de proposition (serif) | 19 px | graisse 400 |
| Texte d'introduction | 16 px | couleur `--mute`, largeur 580 px au plus |
| Texte courant | 14 px, interligne 1,45 | `--sans` |
| Texte secondaire, sélecteurs, boutons | 13 px | |
| Puces, diff | 12 à 12,5 px | diff en `--mono`, interligne 1,75 |
| Étiquette (eyebrow, en-tête de tableau) | 11 px | `--mono`, majuscules, `letter-spacing: .12em` à `.14em`, couleur `--mute` ou `--acc-text` |

Règles : pas de texte de corps sous 12 px ; un seul h1 par écran ; les chemins de fichiers et noms de branches sont toujours en `--mono`.

## Forme, matière, mouvement

**Rayons**

| Élément | Rayon |
|---|---|
| Coque d'une carte (`.shell`, 6 px de marge intérieure) | 34 px |
| Cœur d'une carte (`.core`) | 28 px |
| Sous-carte, tuile | 22 px |
| Folio, ligne de la pile | 20 px |
| Boîte de diff | 16 px |
| Boutons, puces, navigation, sélecteurs | 999 px (pilule) |

**Cartes à double biseau** : une coque (`--shell`, liseré `inset 0 0 0 1px var(--ring)`) qui contient un cœur (`--paper`, `backdrop-filter: var(--blur)`, reflet `inset 0 1px 0 var(--hl)`, ombre `0 40px 70px -40px var(--drop)`).

**Ombres** : larges, décalées vers le bas, avec un rayon négatif (`0 30px 50px -20px var(--drop)`). Jamais d'ombre noire serrée.

**Espacement** : pas de 4 px ; carte à 16 à 28 px de marge ; colonne de contenu centrée, 1100 à 1264 px au plus.

**Mouvement** : une seule courbe, `cubic-bezier(.32,.72,0,1)`, de 500 à 700 ms. Survol : léger décalage (translation de 2 à 6 px). Appui sur un bouton : `scale(.97)`. Jamais `linear` ni `ease-in-out`.

```css
@media (prefers-reduced-motion: reduce) {
  *, *::before, *::after { transition: none !important; animation: none !important; }
}
```

## Composants

- **Barre de navigation (pilule flottante)** : logo (boussole), quatre entrées, bouton de thème. Elle ne contient rien d'autre. Entrée active : fond `--acc`, texte `--acc-ink`, graisse 700. Compteur à côté de « À relire ».
- **Ligne d'état sous la barre** : à gauche le voyant de synchro avec texte (« Sync à jour · main a3f9c1e »), à droite le filtre de casquette. Ce filtre vaut pour tous les écrans.
- **Sélecteur segmenté** (filtre de casquette) : fond `--seg-bg`, choix actif `--seg-on` ; `aria-pressed` sur chaque bouton.
- **Boutons pilule** (48 px) : *principal* (`--acc`, flèche dans un petit cercle à droite), *secondaire* (`--btn2`), *destructeur* (transparent, texte et liseré `--danger` ; un vrai bouton, jamais du texte seul), puis sa *confirmation* (fond `--danger`, texte `--danger-ink`). Un seul bouton principal par zone d'action. Ordre de l'action de relecture : Refuser, Éditer avant d'accepter, Accepter et fusionner.
- **Barre d'actions** de relecture : pilule `--nav` collée en bas (sticky), avec la phrase d'effet (« Accepter fusionne la branche dans main puis pousse. Refuser supprime la branche distante. »).
- **Pile de propositions** (À relire) : la proposition ouverte est au premier plan, les suivantes dépassent en dessous, décalées et réduites ; une pastille « Pile 1 sur 5 » indique la position. La plus ancienne d'abord.
- **Revue dans une carte** : titre en chemin `--mono`, résumé d'une phrase par fichier, diff, puce « Nouveau fait », « Fait corrigé » ou « Nouvelle skill ». Numérotation I, II, III en serif, couleur `--num`.
- **Diff** : lignes `--add-*` (préfixe +), `--del-*` (préfixe −, vrai signe moins), contexte `--mute`. Le préfixe est toujours écrit.
- **Contrôles** (secrets, consignes cachées, Unicode invisible, lint) : voyant + libellé + résultat (« aucun », « 1 alerte »). Une valeur suspecte n'est jamais affichée.
- **Jauge de budget** : anneau SVG, `--acc` sous 70 %, `--warn-dot` à partir de 70 %, `--danger` au-dessus de 100 % ; toujours le pourcentage et « 3 120 / 4 000 » à côté, et un `aria-label`.
- **Tableau** (Mémoire, Skills) : `<table>` réel, en-têtes en étiquette mono, filets `--hair`, ligne sélectionnée sur `--sub` avec filet `--acc` à gauche. Aucun tableau fait de `div`.
- **Tuile** (Accueil) : carte `--paper`, étiquette mono, grand chiffre serif (`--num`), une légende, une liste de trois entrées au plus séparées par un filet `--hair`, puis un lien-bouton vers l'écran complet. Grille de douze colonnes aux largeurs inégales (3, 4, 5, 7) ; une colonne sous 800 px.
- **Tiroir d'édition** (Mémoire) : carte à droite avec champs, alerte lint en `--warn-bg`, boutons Enregistrer (principal) et Archiver (secondaire).
- **Messages d'état** (États limites) : un bloc par cas, fond de sens (`--del-bg` pour le conflit et le refus, `--warn-bg` pour hors ligne et budget), un titre court, une phrase qui dit quoi faire, un bouton d'action.

## Accessibilité

- Contraste d'au moins 4,5 : 1 pour le texte, 3 : 1 pour les contours d'éléments de formulaire, dans les deux thèmes.
- Cibles tactiles d'au moins 44 px (lien de navigation 44, bouton pilule 48, choix d'un segmenté 44, filtres de casquette compris).
- Focus visible : `outline: 2px solid var(--acc-text); outline-offset: 3px` sur tout élément interactif. Ne jamais le retirer.
- Vrais éléments : `<button>` pour agir, `<a>` pour naviguer, `<label>` pour chaque champ, `<table>` pour des données. `aria-current="page"` sur l'entrée active de la navigation.
- La couleur ne suffit jamais : casquettes (■ ● ◆ + nom), états (voyant + texte), diff (+ et −).
- Une animation ne porte jamais d'information et respecte `prefers-reduced-motion`.
- **Un bouton désactivé dit pourquoi** : la raison s'affiche à côté (« Bloqué : 1 fichier refusé par les contrôles », « Lecture seule : … ») et lui est reliée par `aria-describedby` (`explained()` dans `dom.ts`). Son style est neutre dans les deux thèmes (contour fin, texte atténué), jamais la couleur primaire estompée.
- **Clavier** : tout se fait au clavier ; les raccourcis (`?`, ⌘K, `j` `k` `e` `a` `r` dans *À relire*) cliquent les vrais boutons, donc mêmes contrôles et mêmes confirmations. La palette et l'aide sont des `dialog` modaux (`aria-modal`), fermés par Échap, et le focus revient où il était.
- **Mesuré à chaque changement** : les parcours navigateur passent axe-core (WCAG 2.2 AA et bonnes pratiques) sur les six écrans, en clair et en sombre ; une violation fait échouer la suite. À la main, une fois par refonte : ordre du focus dans les tiroirs, retour du focus à la fermeture, VoiceOver sur un diff.
- Texte jamais seul dans une image ; icônes décoratives en `aria-hidden="true"`, icônes seules (bouton de thème) avec un `aria-label` qui nomme l'action et le mode actuel.

## Écrans et navigation

La barre propose quatre entrées, dans cet ordre : **Accueil**, **À relire**, **Mémoire**, **Skills**. Connecteurs et casquettes restent en lecture seule : leurs écrans s'ouvrent depuis des liens de l'Accueil, sans entrée dans la barre. Il n'y a pas d'écran « États limites » : chaque état s'affiche là où il se produit ([ADR 0005](adr/0005-cockpit-architecture.md) § 6), avec les blocs de message décrits plus haut.

| Écran | Contenu | Maquette |
|---|---|---|
| Accueil | Tuiles de largeurs inégales, hauteurs libres (pas de tuile à moitié vide) : à relire, budgets de mémoire, dépôt de contexte, skills à surveiller, connecteurs et casquettes, activité récente ; puis les alertes du contrôle | G1 |
| À relire | Revues et notes de l'inbox, diff, contrôles, actions | F2 |
| Mémoire | Trois jauges, tableau des faits avec colonne « Épinglé » (bloc, caractères) et ordre au choix (récents, anciens, casquette, épinglés seulement), tiroir d'édition | G2 |
| Skills | Synthèse, tableau avec fraîcheur (à surveiller à 14 jours, à archiver à 30), épingler, archiver | G3 |
| Connecteurs, Casquettes | Tableaux en lecture seule | *(même style, pas de maquette dédiée)* |

**En-tête** : l'Accueil garde l'en-tête complet (étiquette mono « cockpit · accueil », grand titre serif, phrase d'introduction). Les autres écrans ont un **titre compact** sur une ligne (serif 34 px) suivi de la phrase en sous-titre court : le contenu, et les décisions d'*À relire*, arrivent sans défilement. Sous 600 px de large, la barre d'actions d'*À relire* reprend sa place sous la page au lieu de flotter sur le contenu. Les textes des maquettes sont fictifs ; la structure, les libellés d'actions et les règles de sécurité sont ceux du cockpit réel.

## À ne pas faire

- Une couleur, une ombre ou un rayon en valeur brute : passer par les jetons.
- Un `style="…"`, un `<style>` en ligne, une police ou une image extérieure : la CSP les bloque.
- Une bordure grise de 1 px autour d'une carte (utiliser le liseré `--ring`), une ombre noire serrée.
- Trois cartes de même largeur côte à côte comme mise en page par défaut ; préférer des largeurs inégales.
- Des icônes épaisses ou en remplissage plein ; des tirets longs dans les textes de l'interface.
- Une barre de navigation collée sur toute la largeur de la fenêtre : la pilule flotte, avec de la marge.
- Un état montré par la couleur seule.
- Des animations `linear` ou `ease-in-out`, ou qui ignorent `prefers-reduced-motion`.

## Revue d'une pull request d'interface

À cocher avant de demander la relecture :

- [ ] Les couleurs, rayons et ombres viennent des jetons de cette page.
- [ ] Rendu vérifié en **clair**, en **sombre** et en **auto** (changer le thème du système).
- [ ] Vérifié à trois largeurs : environ 1280, 768 et 390 px. Aucun bouton ne passe à la ligne, aucun texte ne déborde, le titre tient.
- [ ] Contraste d'au moins 4,5 : 1 sur chaque nouveau couple texte et fond.
- [ ] Navigation au clavier : l'ordre est logique, le focus est visible.
- [ ] Aucune information portée par la couleur seule.
- [ ] Aucun HTML du dépôt de contexte inséré (`textContent` seulement), aucun style en ligne.
- [ ] Parcours ajouté ou mis à jour dans `tests/ui/parcours.mjs` si un comportement change ([Contribuer](contribuer.md)).

## Terminal : la même grammaire

Le CLI (`dotfiles`, `secret`), l'alerte du shell (🔑), la barre des menus et le cockpit écrivent de la même façon. Les fonctions sont dans `common.sh` (bash), `pl` dans `dotfiles-brain` (Python), `lib.ts` (cockpit) et le jq de la barre des menus.

| Règle | Exemple | Fonction |
|---|---|---|
| **Pluriels accordés**, 0 et 1 au singulier ; jamais « (s) » | « 1 fichier modifié », « 3 branches poussées », « 0 supprimé » | `pl N singulier pluriel` |
| **Une date d'expiration** : relative, avec le jour et le mois | « expire dans 6 jours (25/12) », « expiré depuis 2 jours (16/12) », « expire aujourd’hui (19/12) » | `when_date AAAA-MM-JJ` |
| **Symboles et texte** : ✓ fait, ⚠ à regarder, ✗ à traiter ; la couleur ne porte jamais seule le sens | « ⚠ gitleaks inactif dans 1 dépôt » | `ok`, `warn`, `die` |
| **Un conseil** finit par « → commande » ; la flèche est atténuée, la commande en gras | « Jeton absent → **secret set bedrock** » | `_hint` (dans `ok`, `warn`, `empty`) |
| **Une liste** : titre en gras et cyan avec son compte, en-tête atténué, lignes en retrait de deux espaces, colonnes calculées d'après le contenu (en caractères) | `dotfiles account list`, `secret list`, `dotfiles sign list` | `section`, `table` ; vide : `empty "Aucun … → commande"` |
| **Apostrophe typographique** (’) dans les messages ; droite (') dans ce qui se copie (commandes, chemins) et dans les codes. Dans un script, attention aux chaînes entre apostrophes droites | « aujourd’hui » | — |
| **Huit couleurs de base** seulement (le thème du terminal s'applique) ; `NO_COLOR` et `DOTFILES_COLOR=never` respectés | — | `set_colors` |

Les opérations longues (`brew bundle`, `app sync`) annoncent chaque étape (`step`) et, en cas d'échec, où lire le journal.

**L'invite** (starship) suit la même idée : des symboles lisibles avec n'importe quelle police (aucun glyphe de la zone privée Unicode, ce qui donne une case vide sans police Nerd), ✗ et le code pour une commande en échec. Les symboles Nerd restent une option (`DOTFILES_NERD_FONT=1`, voir [Personnaliser](personnaliser.md#linvite-starship)). La casquette ouvre l'invite (symbole et nom, dans sa couleur de la palette), calculée en zsh à chaque `cd` : aucun processus au prompt. L'habillage du Terminal (`dotfiles pref add terminal.habillage auto`) lui donne les 16 couleurs de la charte (rangée T de la maquette, `terminal-profil.py`) : la règle des huit couleurs de base reste vraie, seule la palette change, et seulement si on la demande. En sombre, le Terminal a son propre fond anthracite (`#22282A`, plus doux que le fond du cockpit) et des couleurs franches, chacune à au moins 5,1 : 1.

## Points ouverts

- **États limites** : les messages gardent la forme des maquettes A2, restylée avec les jetons ; pas de maquette F2 dédiée.
