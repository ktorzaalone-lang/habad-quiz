# 770 Habad Quiz

Application de quiz sur Habad : les Rabbeim, la 'hassidout, les coutumes (minhaguim) et l'histoire du mouvement.
1 501 questions réparties en 4 niveaux (Facile  Moyen  Difficile  Expert) et 8 thèmes  plus 210 questions dans le mode Fêtes (Tichri  'Hanouka  Pessa'h  Chavouot  Pourim).

**Site :** https://ktorzaalone-lang.github.io/habad-quiz/

## Fonctionnalités

- **Mode solo** : sélection du niveau, puis du thème et du nombre de questions, avec suivi de la progression par niveau et par thème.
- **Jeu en ligne** : le joueur est placé automatiquement dans une partie avec d'autres joueurs connectés (10 questions, 20 s chacune). La partie démarre seule dès qu'il y a 2 joueurs, et les manches s'enchaînent.
- **Mode multijoueur** : un organisateur crée un salon privé et communique un code à 5 caractères ; les participants le saisissent pour rejoindre la partie.
- **Modes personnalisés** : créés depuis l'espace admin (thèmes, fêtes, niveaux, nombre de questions, chrono), ils apparaissent sur l'accueil.
- **Révision** : les questions manquées peuvent être rejouées depuis l'accueil.
- **Musique de fond** : des nigounim tirés au hasard accompagnent l'application (pour en ajouter un : déposer le .mp3 dans assets/audio/ et ajouter son chemin dans la liste NIGOUNIM de index.html) (bouton en haut à droite pour la couper). Les lettres du titre changent de police au rythme de la musique.
- **Hors connexion** : l'application s'installe sur iPhone et Android (« Ajouter à l'écran d'accueil ») et fonctionne sans internet en mode solo.

## Structure

```
.
├── index.html              # Application (HTML, CSS et JavaScript)
├── admin.html              # Espace admin (modifier les questions et les modes, publier)
├── manifest.webmanifest    # Installation sur mobile
├── sw.js                   # Service worker (cache hors connexion)
├── data/
│   ├── questions.json      # Base de questions
│   ├── fetes.json          # Questions du mode Fêtes
│   └── modes.json          # Modes de jeu créés dans l'espace admin
├── assets/
│   ├── icons/              # Logo et icônes de l'application
│   ├── img/                # Photo de l'entrée du 770 (accueil)
│   └── audio/              # Musique de fond
├── .nojekyll               # Publication directe par GitHub Pages
└── README.md
```

## Format des questions

`data/questions.json` est un tableau. Chaque question est un tableau de 7 éléments :

```
[question, [réponse A, B, C, D], index de la bonne réponse (0-3), source, niveau ("1"-"4"), thème, sous-thème]
```

Les réponses sont mélangées automatiquement à l'affichage.

## Publication

Le site est publié par GitHub Pages depuis la branche `main`, à la racine du dépôt. Toute modification poussée sur `main` est en ligne en une à deux minutes.

## Ajouter des photos aux questions

1. Déposer la photo dans `assets/photos/` (format .jpg, environ 1200 px de large).
2. Ajouter une ligne dans `data/photos.json` :
   ```json
   {"file": "rabbi-farbrenguen.jpg", "keys": ["Rabbi", "farbrenguen"], "caption": "Le Rabbi lors d'un farbrenguen"}
   ```
   La photo s'affiche au-dessus de chaque question dont le texte ou la réponse contient un des mots-clés.
   Si plusieurs photos correspondent, le site alterne entre elles selon la question.

## Espace admin

Page `admin.html` (lien « Espace admin » en bas de l'accueil). Connexion avec un jeton GitHub
à grain fin limité au dépôt `habad-quiz`, permission *Contents : Read and write*. Le jeton reste
sur l'appareil. On y modifie, ajoute ou supprime des questions (avec un contrôle qualité :
réponses de longueur trop différente, réponses absurdes, doublons), on crée des modes de jeu,
puis « Publier sur le site » enregistre directement dans le dépôt.

## Back-end (Supabase) : comptes, classement, contenu, statistiques

Facultatif : tant que `js/config.js` est vide, le quiz fonctionne sans back-end.
Une fois configuré :

- **Connexion avec Google ou Apple** ; la progression (points, rang, série, questions vues) suit le joueur sur tous ses appareils.
- **Classement** de la semaine et de tous les temps (seuls le pseudo et les points sont publics).
- **Jeu en ligne et multijoueur via le serveur temps réel** de Supabase (plus fiable que le pair-à-pair).
- **Espace admin branché sur la base** : connexion Google avec un compte admin, publication instantanée des questions, fêtes et modes, onglet Statistiques (joueurs, parties, questions les plus ratées).

Fichiers : `supabase/schema.sql` (tables, sécurité, fonctions), `js/config.js` (URL et clé publique du projet), `js/backend.js` (accès à la base).

Installation :
1. Créer un projet gratuit sur supabase.com.
2. SQL Editor → coller `supabase/schema.sql` → Run.
3. Authentication → Sign In / Providers : activer Google (identifiants OAuth créés dans Google Cloud) et Apple (compte Apple Developer requis).
4. Authentication → URL Configuration : Site URL = adresse du site GitHub Pages ; ajouter aussi `…/admin.html` dans Redirect URLs.
5. Project Settings → API : copier l'URL et la clé « anon public » dans `js/config.js`.
6. Se connecter une fois au quiz, puis exécuter la ligne « update … is_admin = true » en bas de `schema.sql` avec son adresse e-mail.
