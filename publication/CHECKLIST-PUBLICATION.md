# Checklist de publication

## Conformité IPTV

| Point | Statut | Preuve |
|---|---|---|
| Aucune chaîne, playlist, film ni série fournis | ✅ | Aucune URL de contenu dans lib/ (seuls exemples : exemple.com, serveur.com dans les textes d'aide) ; aucune source préinstallée |
| Avertissement sur les droits | ✅ | Case obligatoire « Je certifie avoir le droit d'accéder à cette source » à l'ajout (M3U et Xtream) + Réglages > À propos (v0.15.0) |
| Politique accessible depuis l'appli | ❌ | Lien affiché en texte, non cliquable, vers PRIVACY.md → C5 + site C6 |
| Playlist de démonstration autorisée | 🔍 | Prête (TESTS.md §3), à héberger sur le site |
| Contrôle parental et profil Enfant | ✅ | Tests profiles_test / parental : profil Enfant masque toujours les contenus adultes (TV, films, séries) ; sortie du profil Enfant protégée par code. Limite : le filtrage repose sur des mots-clés (« adult », « xxx », « +18 »…) présents dans les noms et catégories fournis par la source |
| Captures sans contenu protégé | 🔍 | Les captures existantes (interface/) montrent des noms de chaînes réelles : à refaire avec la playlist de démonstration (C7) |

## Questionnaires de classification

- **Public cible (Play)** : 18 ans et plus. L'appli n'est pas conçue pour les enfants et donne accès à des contenus non filtrés choisis par l'utilisateur ; viser les moins de 13 ans imposerait la politique Familles.
- **IARC (Play et Microsoft)** : catégorie « Toutes les autres applications » / utilitaire. Violence, sexe, langage, drogues, jeux d'argent : Non (aucun contenu fourni). « Les utilisateurs peuvent-ils interagir ou échanger ? » : Non. « Accès à du contenu non filtré d'Internet ? » : **Oui** (lecteur de sources choisies). Achats : Non. Localisation : Non.
- Résultat attendu : classification « 12 ans/Adolescent » ou supérieure selon les pays, cohérente avec un lecteur multimédia.

## Étapes

- [ ] Validation des corrections C1 à C9
- [ ] Secrets de signature GitHub ajoutés, décision Play App Signing
- [ ] Site GitHub Pages activé (Settings > Pages > Branche main, dossier /docs)
- [ ] Adresse e-mail de contact publique choisie
- [ ] AAB produit et testé (test interne)
- [ ] Fiche Play : textes, icône 512, image 1024 × 500, captures téléphone, tablette, TV, bannière TV 1280 × 720
- [ ] Sécurité des données, classification, public cible, annonces (Non), accès (instructions TESTS.md)
- [ ] Test fermé 12 testeurs / 14 jours, puis demande de production
- [ ] Partner Center : identité transmise, MSIX produit et testé, soumission
