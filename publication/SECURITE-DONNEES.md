# Sécurité et Sécurité des données (Google Play)

## 1. Contrôles de sécurité

| Point | Statut | Preuve |
|---|---|---|
| Identifiants IPTV / Xtream chiffrés | ✅ | Stockés uniquement via `flutter_secure_storage` 11 (Android : clés dans Android Keystore ; Windows : chiffrement DPAPI ; source_repository.dart `SystemSecureStore`). Les chaînes téléchargées restent en mémoire, jamais écrites sur le disque |
| Favoris, historique, reprise, ordre des chaînes, profils | ✅ | Même coffre-fort chiffré, une clé par profil (library_state.dart, order_state.dart, profile_state.dart) |
| Sauvegarde exportée | ✅ | AES-GCM + PBKDF2 avec le mot de passe de l'utilisateur (data/backup.dart, test fiabilite_test) |
| Sauvegarde automatique Android | ❌ | allowBackup non désactivé → C1 |
| Mots de passe dans les journaux | ✅ | `scrubSecrets` (app_log.dart) : tout lien est réduit à `schéma://hôte/…` (donc les chemins Xtream `/live/utilisateur/motdepasse/` disparaissent) et `password=`, `username=`, `token=` sont masqués. Journal du lecteur : `maskUrls`. Aucun `print` hors mode debug |
| HTTPS / HTTP | 🔍 | HTTPS utilisé quand la source le fournit. HTTP accepté car imposé par la plupart des fournisseurs : les identifiants Xtream circulent alors en clair sur le réseau (limite du protocole Xtream, à mentionner dans la FAQ) |
| Services externes | ✅ | Seul service contacté par l'appli elle-même : `api.github.com` (vérification de version, Windows hors Store uniquement). Tous les autres accès vont vers les sources saisies par l'utilisateur. Aucune publicité, aucune statistique, aucun SDK tiers de suivi (recherche des URL dans lib/) |
| Dépendances | ✅ | 12 dépendances directes, toutes open source et connues (riverpod, go_router, media_kit, http, file_picker, flutter_secure_storage, path_provider, country_flags, cryptography, cupertino_icons, msix en dev). Aucune collecte de données |
| Clés privées / mots de passe dans le dépôt et l'historique | ✅ | Recherche sur les 58 commits de toutes les branches : aucun fichier .jks/.keystore/.p12/.pfx/.pem/.env, aucune clé privée ni mot de passe (seulement des valeurs factices dans test/). La clé générée le 9/12 est restée hors du dépôt (dossier du projet) |
| .gitignore protège les clés | ❌ | Aucune règle pour *.jks / *.keystore → C4 |
| User-Agent | 🔍 | L'appli s'annonce « VLC/3.0.21 » auprès des serveurs (compatibilité). Voir C9 |

## 2. Déclarations « Sécurité des données » (proposition)

Selon Google, une donnée est « collectée » si elle quitte l'appareil **vers le développeur ou un tiers** via l'appli. ZELVORA n'a aucun serveur et ne reçoit rien.

- **L'application collecte-t-elle ou partage-t-elle des données utilisateur ?** → **Non**.
  Justification : les identifiants IPTV ne sont envoyés qu'au fournisseur que l'utilisateur a lui-même choisi, à sa demande, pour accéder à son service ; tout le reste reste sur l'appareil.
- Statut 🔍 : interprétation prudente possible si Google la refuse → déclarer « Identifiants utilisateur (Autres) : collectés, non partagés, traitement éphémère, obligatoire pour le fonctionnement, chiffrés en transit : non garanti (HTTP) ».
- Chiffrement en transit : ne PAS cocher « Oui » de façon globale, car les sources HTTP ne sont pas chiffrées.
- Suppression des données : pas de compte. Les données se suppriment en désinstallant l'appli ou en effaçant ses données (Paramètres Android > Applications > ZELVORA TV > Stockage > Effacer les données). À publier sur le site (C6).
