# Marantz Remote

**Une télécommande Windows légère pour piloter le volume et la sourdine d'un amplificateur AV compatible sur le réseau local.**

> You don't understand French? No problem. It's never too late to learn a noble language. 😄

Marantz Remote est une petite application Windows qui permet de contrôler le volume principal et la sourdine d'un amplificateur AV depuis le PC. Elle peut rester dans la zone de notification, démarrer avec Windows et rediriger les touches multimédias du clavier vers l'amplificateur.

> **État de compatibilité :** la version 1.0.0 a été validée sur un **Marantz NR1710**. D'autres modèles Marantz et Denon peuvent parler un protocole de commande similaire, mais ils ne sont pas considérés comme compatibles tant qu'ils n'ont pas été testés.

## Fonctionnalités

- Affichage du volume réel et de l'état de sourdine.
- Réglage du volume avec les boutons, le curseur et des incréments de 0,5 dB sur le NR1710 testé.
- Activation et désactivation de la sourdine.
- Raccourcis globaux : `Ctrl` + `Alt` + `↑`, `Ctrl` + `Alt` + `↓` et `Ctrl` + `Alt` + `M`.
- Redirection facultative des touches physiques Volume +, Volume − et Sourdine du clavier vers l'amplificateur. Chaque touche est configurable indépendamment.
- Icône dans la zone de notification Windows. La croix et le bouton Réduire masquent la fenêtre; le menu de l'icône permet de quitter l'application.
- Démarrage facultatif avec Windows, directement réduit dans la zone de notification.
- Reconnexion automatique après une interruption réseau.
- Préférences conservées dans le profil Windows de l'utilisateur.
- Interface en français.

## Prérequis

- Windows 10 ou Windows 11.
- Windows PowerShell 5.1 et Windows Forms.
- Un amplificateur AV connecté au même réseau local que le PC.
- Le contrôle réseau de l'amplificateur activé et un port de commande compatible.

L'application n'a besoin d'aucun compte et d'aucun service en ligne pour son utilisation courante.

## Installation et premier lancement

1. Téléchargez l'archive du projet et extrayez **tous** les fichiers dans un même dossier.
2. Lancez `Lancer_MarantzRemote.cmd` pour le premier essai. La fenêtre de console reste visible afin de faciliter le diagnostic en cas d'erreur.
3. Dans l'application, saisissez l'adresse IP locale de l'amplificateur et le port de commande (23 par défaut).
4. Cliquez sur **CONNECTER**. Le volume et l'état de sourdine doivent ensuite être actualisés.
5. Une fois le fonctionnement confirmé, `Lancer_MarantzRemote.vbs` permet un lancement sans fenêtre de console.

Ne déplacez pas séparément les fichiers du dossier : le script PowerShell utilise notamment le fichier auxiliaire `MarantzRemoteHotKeys.cs` et l'icône `MarantzRemote.ico`.

## Trouver l'adresse IP de l'amplificateur

L'adresse à saisir est l'adresse **locale** de l'amplificateur sur votre réseau domestique. Elle est généralement affichée dans les informations réseau de l'appareil. On peut aussi la retrouver dans l'interface du routeur, dans la liste des appareils connectés ou des clients DHCP.

Sur le Marantz NR1710, le manuel indique de consulter **Réseau → Informations**. Le nom exact des menus varie selon le modèle.

### Conseil : réserver l'adresse dans le routeur

Je recommande de créer une **réservation DHCP** dans le routeur (parfois appelée *bail DHCP statique*, *adresse réservée* ou *IP reservation*). Associez l'amplificateur à une adresse locale réservée afin qu'il reçoive toujours la même adresse.

C'est généralement préférable à la configuration manuelle d'une adresse statique directement sur l'amplificateur : le routeur continue de gérer les paramètres réseau et évite plus facilement les conflits d'adresses. Les intitulés et les étapes dépendent du routeur.

Ne publiez pas votre adresse IP locale, l'adresse MAC de l'amplificateur ou des captures d'écran contenant ces informations dans un ticket public.

### Réglage réseau du Marantz NR1710

Pour que le récepteur reste joignable lorsqu'il est en veille, le manuel du NR1710 recommande de régler **Réseau → Commande réseau** sur **Toujours actif**. Ce réglage augmente la consommation électrique en veille. Si vous n'avez besoin de contrôler l'amplificateur que lorsqu'il est déjà allumé, adaptez ce paramètre à votre usage.

## Créer le fichier EXE

Un script de compilation est fourni :

1. Sur le PC Windows, extrayez le projet dans un dossier permanent.
2. Lancez `Construire_EXE.cmd`.
3. Si nécessaire, le script installe le module **PS2EXE** depuis PowerShell Gallery pour le compte Windows courant. Une connexion Internet est alors nécessaire et PowerShell peut demander de confirmer la provenance du dépôt.
4. Le fichier `MarantzRemote.exe` est généré dans le dossier du projet.
5. Lancez l'EXE et activez, dans l'application, l'option **Démarrer avec Windows** si vous souhaitez un démarrage automatique réduit dans la zone de notification.

PS2EXE sert uniquement à produire l'exécutable. Le programme s'appuie sur l'environnement PowerShell/Windows présent sur le PC. Le module PS2EXE est un outil tiers, soumis à sa propre licence : [dépôt PS2EXE](https://github.com/MScholtes/PS2EXE).

## Touches multimédias du clavier

Dans le panneau **Touches multimédias du clavier**, cochez individuellement les commandes que vous souhaitez rediriger :

- **Volume +** : commande Volume + de l'amplificateur.
- **Volume −** : commande Volume − de l'amplificateur.
- **Sourdine** : active ou désactive la sourdine de l'amplificateur.

Lorsqu'une touche est cochée, elle est interceptée globalement et ne modifie plus le volume principal de Windows. Décochez-la pour lui rendre immédiatement son comportement habituel dans Windows.

Les touches multimédias dépendent du clavier, de son micrologiciel, de ses pilotes et de sa configuration logicielle. Leur compatibilité doit être vérifiée sur chaque configuration.

**Cas particulier : molette Corsair.** Sur un Corsair K70 RGB CORE testé, la molette multifonction était configurée dans iCUE pour régler la luminosité RGB plutôt que le volume. Dans ce cas, l'application ne reçoit aucun événement multimédia de volume. Ouvrez iCUE et affectez la molette au **contrôle du volume**. Le K70 RGB PRO a également été testé avec l'application. Le nom exact du réglage peut varier selon le clavier et la version d'iCUE.

## Compatibilité

| Appareil / famille | État | Notes |
|---|---|---|
| Marantz NR1710 | **Testé** | Connexion réseau, lecture du volume, réglage du volume et sourdine validés sur matériel réel. |
| Autres amplificateurs Marantz | À tester | Compatibilité possible si les commandes réseau utilisées par l'application sont prises en charge. |
| Amplificateurs Denon | À tester | Certains modèles Denon documentent un protocole Ethernet similaire; cela ne garantit pas la compatibilité avec chaque modèle ou génération. |

Le port TCP 23 et les commandes ASCII utilisées ici sont documentés dans certains manuels de protocole Denon. La présence d'un protocole similaire ne constitue pas une certification ou une garantie de compatibilité pour tous les modèles.

Pour signaler une compatibilité, indiquez le modèle exact, la région/version du micrologiciel si connue, le port utilisé et les fonctions testées. Ne partagez pas d'adresse IP publique, d'adresse MAC, de numéro de série ou d'autres données privées.

## Sécurité et confidentialité

- L'application se connecte uniquement à l'adresse et au port saisis dans sa fenêtre.
- Le code actuel n'intègre ni télémétrie, ni compte, ni collecte de données, ni mise à jour automatique.
- L'adresse IP locale, le port et les préférences sont enregistrés dans `%APPDATA%\MarantzRemote\settings.json` sur le profil Windows courant. Ce fichier n'est pas chiffré et ne doit pas être ajouté au dépôt.
- Le protocole réseau utilisé est du texte ASCII sur TCP et n'est pas chiffré. Utilisez-le uniquement sur un réseau local de confiance.
- **Ne redirigez jamais le port 23 de votre amplificateur vers Internet** et ne rendez pas ce port accessible depuis l'extérieur de votre réseau.
- Le script de compilation peut télécharger PS2EXE depuis PowerShell Gallery. Cette activité concerne la création de l'EXE, pas le contrôle courant de l'amplificateur.

## Dépannage

- **Connexion impossible :** vérifiez l'adresse IP, le port, le câblage ou le Wi-Fi, le même réseau local et les paramètres de contrôle réseau de l'amplificateur.
- **L'application ne démarre pas :** lancez `Lancer_MarantzRemote.cmd` afin de conserver le message d'erreur visible.
- **Une touche multimédia ne commande pas l'amplificateur :** décochez-la pour rétablir le volume Windows, puis signalez le modèle du clavier et le comportement observé.
- **Les raccourcis `Ctrl` + `Alt` ne répondent pas :** une autre application peut déjà utiliser la même combinaison.
- **La création de l'EXE échoue :** copiez le message d'erreur affiché par `Construire_EXE.cmd` et joignez les versions de Windows PowerShell et de PS2EXE utilisées.

## Références techniques

- [Manuel officiel Marantz NR1710 — contrôle Web et adresse IP](https://manuals.marantz.com/NR1710/EU/FR/RQIFSYzprtydut.php)
- [Manuel officiel Marantz NR1710 — commande réseau](https://manuals.marantz.com/NR1710/NA/FR/HJWMSYmehwmguq.php)
- [Protocole officiel Denon AVR-X1000/E300 — Ethernet, TCP 23 et commandes de volume/sourdine](https://assets.denon.com/DocumentMaster/DE/AVRX1000_E300_PROTOCOL%281000%29_V01.pdf)

## Crédits

Projet initialement conçu et validé sur un Marantz NR1710. Le développement a été réalisé avec l'aide de **ChatGPT (OpenAI)** (car, vous l'aurez deviné, je ne suis pas programmeur xD) pour l'architecture, la programmation assistée, le débogage et la documentation. Les essais matériels, les retours d'utilisation et les décisions de publication sont assurés par le mainteneur du projet.

## Licence et marques

Le code de ce projet est distribué sous licence GNU GPLv3. Voir le fichier `LICENSE`.

Marantz et Denon sont des marques appartenant à leurs propriétaires respectifs. Ce projet est indépendant et n'est ni affilié, ni approuvé, ni soutenu par ces fabricants.
