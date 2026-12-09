# Tests

## 1. Tests automatiques (preuve : `flutter test`, 9/12/2026)

87 tests réussis, `flutter analyze` sans aucun problème. Couverture fonctionnelle : M3U, Xtream, TV en direct, rangement des chaînes, guide TV et replay, films/séries et reprise, favoris/historique, recherche, profils et profil Enfant, contrôle parental, reconnexion du lecteur, erreurs claires, journal masqué, sauvegarde chiffrée, durée d'abonnement, performances (150 000 chaînes), mise à jour Windows.

## 2. Tests manuels restant à faire (🔍)

| Test | Appareil | Résultat attendu |
|---|---|---|
| Navigation complète à la télécommande (tous les menus, Organiser, lecteur, Réglages, ajout de source avec clavier TV) | Android TV / Google TV | Tout est atteignable, le focus est toujours visible |
| Retour depuis l'Accueil | Android TV | L'appli se ferme |
| Lecture 2 h sans interruption | Android TV + Windows | Pas de gel, reconnexion si coupure |
| Changement de chaîne x 50 | Android TV + Windows | Pas de gel de l'interface |
| Installation, mise à jour et désinstallation du MSIX | Windows 11 neuf (sans Visual C++) | Démarre, se désinstalle proprement |
| Installation AAB via test interne Play | Téléphone + TV | Démarre, aucune demande de mise à jour GitHub |
| Profil Enfant | Tous | Contenus adultes masqués, code demandé pour en sortir |

## 3. Playlist de démonstration (contenus autorisés)

À héberger sur le site officiel (`/demo.m3u`). Contenus libres de droits ou fournis publiquement pour les tests :

- Big Buck Bunny — Blender Foundation, licence Creative Commons BY (flux de test Mux)
- Sintel — Blender Foundation, licence Creative Commons BY (flux de test Bitmovin)
- Flux « bipbop » — flux d'exemple publié par Apple pour tester les lecteurs HLS

🔍 Accessibilité des 3 adresses à vérifier depuis un réseau normal (bloquées depuis mon environnement de travail).

## Instructions pour les équipes de certification (Google et Microsoft)

> ZELVORA TV is a media player. It does not include or sell any channels, movies or series: users add their own sources. To test: open Settings (Réglages) > "Playlist M3U / M3U8", paste https://gwadacycling-create.github.io/ZELVORA-TV-/demo.m3u, tick the rights checkbox, then tap "Ajouter". Open "TV en direct" and select a channel. The demo playlist only contains Creative Commons and public test streams. No login is required. On Android TV, the whole app can be used with the D-pad.
