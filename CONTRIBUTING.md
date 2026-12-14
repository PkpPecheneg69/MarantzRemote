# Contribuer

Les contributions sont les bienvenues, en particulier les retours de compatibilité avec d'autres modèles Marantz et Denon.

## Avant d'ouvrir un ticket

- Décrivez le modèle exact de l'amplificateur.
- Précisez les fonctions testées : connexion, lecture du volume, volume +/−, sourdine, touches multimédias.
- Indiquez la version de Windows et, si vous la connaissez, la version du micrologiciel de l'amplificateur.
- Copiez le message d'erreur exact lorsque c'est possible.

**Ne publiez pas** votre adresse IP publique, votre adresse MAC, votre numéro de série, votre fichier de préférences ou une capture affichant des renseignements sur votre réseau.

## Principes du projet

- Garder l'interface et la documentation en français.
- Ne pas ajouter de télémétrie, de compte utilisateur ou de service distant sans discussion préalable.
- Ne jamais demander à l'utilisateur d'exposer le port de commande de son amplificateur sur Internet.
- Conserver une compatibilité avec Windows PowerShell 5.1 tant que l'application repose sur WinForms et PS2EXE.
- Documenter clairement les modèles réellement testés. Une compatibilité supposée ne doit pas être présentée comme validée.

## Proposer une modification

1. Décrivez le problème ou l'amélioration souhaitée.
2. Expliquez comment la reproduire ou la tester.
3. Pour une modification du protocole, fournissez les commandes et réponses observées en retirant les données privées.
4. Testez le lancement par `Lancer_MarantzRemote.cmd` avant de proposer une version compilée.
