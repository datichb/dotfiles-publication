# ADR 0018 — Un serveur de modèles local, compte LiteLLM à une adresse locale

- Statut : accepté
- Date : 2026-12-21
- Liée à : #167, ADR 0007 (comptes IA par casquette)

## Contexte

Un modèle local (LM Studio, Ollama) marche déjà comme compte `litellm` à l'adresse `http://127.0.0.1:<port>` : son API est compatible OpenAI, comme LiteLLM. Les frictions : une clé factice à saisir et à garder au trousseau ; une limite de contexte toujours portée à 200 000 tokens au moins, si bien qu'opencode compacte trop tard un modèle chargé à 32 768 ; l'étiquette « LiteLLM » ; des options (`cache`, `small_model`) sans objet ; un serveur arrêté qui donne une erreur obscure au lancement.

## Décision

1. **Pas de nouveau type de compte.** Un compte `litellm` dont l'adresse est locale (`localhost`, `127.0.0.1`, `[::1]`, déjà les seules acceptées en `http://`) est un **serveur local**. Tout ce qui sait faire un compte LiteLLM (casquettes, passerelle, `DOTFILES_GATEWAY`, `ia`, revue) le fait sans changement.
2. **Sans clé** : à l'ajout, la clé est facultative pour une adresse locale ; vide, rien n'est écrit au trousseau et `dotfiles-api-key` rend un jeton factice (`local`), qu'aucun serveur local ne vérifie. Une clé saisie reste utilisée.
3. **Contexte réel** : un champ `context` (tokens) sur le compte LiteLLM, local ou non, fixe la limite déclarée à opencode telle quelle, sans plancher (sortie : un quart du contexte, 32 000 au plus). Sans `context`, rien ne change (`input_limit` de l'outil, plancher de 200 000).
4. **Étiquette** « Local » dans opencode ; `cache` et `small_model` y sont ignorés, avec un avertissement.
5. **Serveur arrêté** : au lancement d'opencode ou de claude sur un compte local, une sonde d'une seconde (`/v1/models`) ; s'il ne répond pas, un message dit comment le lancer (`lms server start`, `ollama serve`). dotfiles ne le démarre pas lui-même : c'est une appli que l'utilisateur garde en main.

## Conséquences

- Un seul compte IA par session reste la règle (une passerelle pro et un modèle local dans la même session d'opencode : non) ; deux terminaux, ou `DOTFILES_GATEWAY`, comme avant.
- Le nom de compte dit ce qu'il est (`lmstudio`, `ollama`) ; l'adresse décide du comportement.
- Écarté : un type `local` à part, qui aurait dû être appris par chaque commande qui connaît `litellm` et `bedrock`.
