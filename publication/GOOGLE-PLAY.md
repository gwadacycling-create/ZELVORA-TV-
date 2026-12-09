# Google Play, Android TV, Google TV

## 1. Exigences techniques

| Point | Statut | Preuve |
|---|---|---|
| Niveau API cible 36 (exigé pour les nouvelles applis depuis le 31/08/2026) | ✅ | Flutter 3.47.9 : `targetSdkVersion = 36`, `compileSdkVersion = 36` (FlutterExtension.kt) ; build.gradle.kts : `targetSdk = flutter.targetSdkVersion` |
| minSdk | ✅ | 24 (Android 7.0) |
| Format AAB | ⛔ | Étape CI ajoutée (v0.15.0) mais exécutée seulement si les secrets de clé existent. Aucun AAB produit à ce jour |
| Signature | ⛔ | APK 0.14.0 : bloc de signature contenant « Android Debug » (clé de test) |
| 64 bits | ✅ | APK arm64 : `lib/arm64-v8a/` (libapp, libflutter, libmpv, libdartjni, libmediakitandroidhelper). L'AAB inclut armeabi-v7a, arm64-v8a, x86_64 (cibles par défaut de `flutter build appbundle`) |
| 32 bits | ✅ | APK arm32 publiée (anciennes box TV) |
| Pages mémoire 16 Ko | ✅ | Toutes les .so : segments LOAD alignés ≥ 16 Ko (libflutter et libapp 64 Ko, libmpv 16 Ko) et décalage ZIP aligné sur 16 Ko (vérifié par script sur l'APK 0.14.0 arm64 et arm32) |
| Gradle / AGP récents | ✅ | Gradle 9.3.1, AGP 9.1.0, Kotlin 2.4.0 |
| Mise à jour hors Play interdite | ✅ | Pas de mise à jour automatique sur Android (`updatesSupportedProvider` = Windows uniquement et `!kIsStoreBuild`) ; aucune permission REQUEST_INSTALL_PACKAGES |

## 2. Permissions (manifeste fusionné de l'APK 0.14.0)

| Permission | Statut | Commentaire |
|---|---|---|
| INTERNET | ✅ | Indispensable |
| WAKE_LOCK | ✅ | Utilisée par wakelock_plus (écran allumé pendant la lecture) |
| ACCESS_NETWORK_STATE | ❌ | Déclarée par nous, aucun code ne l'utilise → correction C2 |
| android.permission.DUMP | ✅ | N'est pas demandée : c'est la protection du récepteur androidx.profileinstaller |
| `usesCleartextTraffic="true"` | 🔍 | Nécessaire : la majorité des serveurs IPTV/Xtream sont en HTTP. À justifier dans la fiche (lecteur de sources choisies par l'utilisateur) |
| allowBackup (défaut = true) | ❌ | Correction C1 |

## 3. Android TV / Google TV

| Point | Statut | Preuve |
|---|---|---|
| Lanceur TV | ✅ | `LEANBACK_LAUNCHER` dans l'intent-filter |
| Bannière | ✅ | `android:banner` 320 × 180 (drawable-xhdpi) |
| Écran tactile non requis | ✅ | `android.hardware.touchscreen required=false`, `leanback required=false` |
| Validation (OK) de la télécommande | ✅ | Raccourcis `select` et `gameButtonA` → ActivateIntent (app.dart) ; touches média dans le lecteur |
| Navigation intégrale à la télécommande | 🔍 | Groupes de focus (FocusTraversalGroup) en place, test de flèches dans live_tv_test. Non testé sur un vrai téléviseur : à faire (TESTS.md) |
| Retour depuis l'accueil = quitter | 🔍 | PopScope : retour vers Accueil, puis sortie depuis Accueil. À confirmer sur appareil |
| Stabilité du lecteur | 🔍 | Reconnexion automatique, détection des coupures et format de secours testés (reconnect_test, fiabilite_test). Test d'endurance 2 h sur appareil à faire |
| Bannière fiche Play TV 1280 × 720 + captures TV 1920 × 1080 | ⛔ | À créer (C7) |

## 4. Play App Signing et compatibilité GitHub ↔ Google Play — décision

Google signe l'appli distribuée sur Play avec sa « clé d'application ». Si l'APK de GitHub est signée avec une autre clé, un utilisateur ne peut pas passer de l'une à l'autre sans désinstaller (et perdre ses réglages).

- **Option A (recommandée)** : lors de l'inscription à Play App Signing, choisir « Utiliser ma propre clé » et importer la clé `zelvora-upload.jks` (outil PEPK fourni par la console). Play et GitHub sont alors signés pareil : mises à jour compatibles dans les deux sens.
- Option B : laisser Google générer la clé. Plus simple, mais l'APK GitHub reste incompatible avec la version Play.
- Dans les deux cas, le `versionCode` (+28 aujourd'hui) doit toujours augmenter : il suit le numéro après le « + » dans pubspec.yaml ✅.

## 5. Fiche et questionnaires

- Catégorie : Lecteurs et éditeurs vidéo. Public cible : 18 ans et plus (détails : SECURITE-DONNEES.md et CHECKLIST).
- Risque de rejet connu : Google refuse souvent les lecteurs IPTV qui évoquent des chaînes ou des marques. Ne citer aucune chaîne, aucun logo de chaîne, aucune captures de contenu protégé.
- Compte personnel récent : 12 testeurs pendant 14 jours avant la production.
