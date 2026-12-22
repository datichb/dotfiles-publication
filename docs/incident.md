# En cas de fuite

[← README](../README.md)

Un jeton a peut-être fuité : collé dans un ticket, poussé dans un dépôt, vu dans une capture, ou un agent a fait quelque chose d'inattendu. Pas besoin de se souvenir de tout :

```
dotfiles incident              # tous tes jetons, ceux des agents compris
dotfiles incident github-pro   # un seul compte (ou plusieurs)
```

## Ce que fait la commande

1. **Verrouille tous les trousseaux** de dotfiles. Plus aucun agent ne lit un jeton sans ton mot de passe.
2. **Liste les jetons concernés** : où le révoquer, et qui l'a lu ces 7 derniers jours (journal d'accès : `secret journal --semaine` pour le détail).
3. **Révoque et remplace, un par un, avec ton accord.** Le trousseau du compte s'ouvre avec ton mot de passe, à ce moment-là seulement.
   - **GitLab** : rotation par l'API (`token renew`). L'ancien jeton est révoqué au moment où le nouveau est créé. Sans le droit `api` ni `self_rotate`, c'est un renouvellement guidé.
   - **GitHub** : renouvellement guidé. La page de création s'ouvre avec les mêmes droits ; tu colles le nouveau jeton, il est testé, puis tu révoques l'ancien sur la page des jetons.
   - **Passerelle LiteLLM, Bedrock** : le lien pour le révoquer, puis tu colles le nouveau (saisie masquée).
   - **Jeton des agents** (`<compte>--agent`) : comme celui de son compte, sur le même hébergeur.
4. **Reverrouille tout** et dit ce qui reste à remplacer.

## Ensuite

- Regarde l'activité chez l'hébergeur : GitHub, [journal de sécurité](https://github.com/settings/security-log) ; GitLab, « Journal d'authentification » de ton profil.
- Si le jeton a été poussé dans un dépôt, le retirer de l'historique ne suffit pas : il est révoqué, c'est ce qui compte.
- Préviens l'administrateur s'il s'agit d'un compte de l'entreprise.
