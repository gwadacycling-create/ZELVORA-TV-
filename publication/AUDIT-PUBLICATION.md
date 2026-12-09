# ZELVORA TV — Audit avant publication

Date : 9 décembre 2026 · Version auditée : 0.15.0 (main, commit 5314590)

Légende : ✅ conforme (preuve fournie) · ❌ non conforme · 🔍 à vérifier (test sur appareil ou vérification humaine nécessaire) · ⛔ bloquant (empêche la publication)

## Synthèse

| Domaine | ✅ | ❌ | 🔍 | ⛔ |
|---|---|---|---|---|
| Android / Google Play (GOOGLE-PLAY.md) | 14 | 2 | 4 | 3 |
| Sécurité (SECURITE-DONNEES.md) | 7 | 2 | 2 | 0 |
| Conformité IPTV (CHECKLIST-PUBLICATION.md) | 3 | 1 | 2 | 0 |
| Microsoft Store (MICROSOFT-STORE.md) | 3 | 0 | 3 | 3 |
| Site et éléments marketing | 0 | 0 | 0 | 2 |

Points bloquants (détail dans chaque fichier) :
1. ⛔ Secrets de signature Android non configurés : le fichier AAB n'est pas encore produit (APK actuelles signées avec une clé de test, preuve : chaîne « Android Debug » dans le bloc de signature de l'APK 0.14.0).
2. ⛔ Stratégie Play App Signing à décider (compatibilité GitHub ↔ Google Play).
3. ⛔ Identité Partner Center absente : le paquet MSIX n'est pas encore produit (job `msstore` ignoré).
4. ⛔ Runtime Visual C++ non inclus dans la version Windows : risque d'échec au lancement sur un PC « neuf » (cas des tests Microsoft).
5. ⛔ Icône 512 × 512 officielle inexistante (web/icons/Icon-512.png = logo Flutter par défaut), image 1024 × 500 et bannière TV 1280 × 720 à créer.
6. ⛔ Site officiel (GitHub Pages) inexistant : `https://gwadacycling-create.github.io/ZELVORA-TV-/` non activé (API : `has_pages = false`).

Anomalie introduite par moi le 9/12 et à corriger : le guide `boutiques/guide-publication.md` proposait une liste iptv-org comme playlist de test. Les droits de ces chaînes ne sont pas garantis : à remplacer par la playlist de démonstration (voir TESTS.md).

## Corrections proposées (en attente de votre validation)

| # | Correction | Fichiers | Risque de régression |
|---|---|---|---|
| C1 | Désactiver la sauvegarde automatique Android (`allowBackup=false`) : les identifiants chiffrés ne doivent pas partir dans Google Drive (et une restauration sur un autre appareil les rendrait illisibles) | AndroidManifest.xml | Très faible |
| C2 | Retirer la permission inutilisée `ACCESS_NETWORK_STATE` | AndroidManifest.xml | Très faible |
| C3 | Inclure le runtime Visual C++ (3 DLL) dans l'installeur et le MSIX | CI Windows | Faible |
| C4 | Protéger le dépôt : ignorer `*.jks`, `*.keystore`, `key.properties`, `*.pfx` | .gitignore | Aucun |
| C5 | Lien cliquable vers le site (confidentialité, CGU, assistance) dans Réglages > À propos | settings_page.dart (+ dépendance url_launcher) | Faible |
| C6 | Site officiel GitHub Pages (dossier `docs/`) : accueil, fonctionnalités, téléchargements, confidentialité, CGU, assistance, FAQ, contact, suppression des données, playlist de démonstration | docs/ | Aucun sur l'appli |
| C7 | Éléments marketing : icône 512, image 1024 × 500, bannière TV 1280 × 720, captures mobile/tablette/TV/Windows avec la playlist de démonstration | publication/assets | Aucun |
| C8 | Remplacer la playlist de test iptv-org dans le guide | project files | Aucun |
| C9 | User-Agent : s'identifier « ZELVORA-TV » en plus de « VLC » (aujourd'hui l'appli se présente comme VLC) | source_repository.dart | Moyen : certains fournisseurs refusent les lecteurs inconnus. À décider |

Décisions nécessaires de votre part : stratégie de signature (GOOGLE-PLAY.md §4), adresse e-mail de contact publique pour le site et les boutiques, C9.
