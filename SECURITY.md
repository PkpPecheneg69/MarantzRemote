# Sécurité

## Signaler un problème

Pour un problème de sécurité, privilégiez un signalement privé au mainteneur plutôt qu'un ticket public contenant des détails exploitables. Si les avis de sécurité privés GitHub sont activés sur le dépôt, utilisez cette fonction.

Ne joignez jamais à un rapport public votre adresse IP publique, l'adresse MAC de l'amplificateur, votre numéro de série, une capture de votre réseau domestique ou le fichier `settings.json`.

## Modèle de sécurité

Marantz Remote ouvre une connexion TCP sortante vers l'adresse et le port configurés par l'utilisateur. Le protocole utilisé est en clair et ne fournit pas de chiffrement ni d'authentification dans l'application.

- N'exposez pas le port de contrôle de l'amplificateur sur Internet.
- N'ajoutez aucune règle de redirection de port pour TCP 23.
- Utilisez l'application sur un réseau local de confiance.
- Le fichier de paramètres est stocké localement dans `%APPDATA%\MarantzRemote\settings.json` et n'est pas chiffré.
