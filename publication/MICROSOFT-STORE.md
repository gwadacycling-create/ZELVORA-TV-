# Microsoft Store

| Point | Statut | Preuve |
|---|---|---|
| Paquet MSIX | ⛔ | Job CI `msstore` ajouté (v0.15.0, outil `msix` 3.18.0, `store: true`, capacité `internetClient`, langues fr-fr/en-us). Il ne s'exécute qu'une fois l'identité Partner Center renseignée : aucun MSIX produit à ce jour |
| Identifiants Partner Center | ⛔ | À fournir : Package/Identity/Name, Package/Identity/Publisher (CN=…), Package/Properties/PublisherDisplayName → ajoutés dans `msix_config` (pubspec.yaml) |
| Signature | ✅ | Pour une soumission Store, Microsoft signe le MSIX : aucun certificat à acheter |
| Mise à jour | ✅ | Version Store compilée avec `STORE=msstore` : la mise à jour par GitHub est désactivée (`kIsStoreBuild`), c'est le Store qui met à jour (politique 10.2.5). La version GitHub (.exe) garde sa mise à jour automatique |
| Dépendances Windows | ⛔ | Le runtime Visual C++ (msvcp140.dll, vcruntime140.dll, vcruntime140_1.dll) n'est copié ni dans l'installeur ni dans le MSIX (installer/zelvora_tv.iss copie seulement `Release\*`, aucune règle InstallRequiredSystemLibraries). Sur un Windows neuf, l'appli peut refuser de démarrer → C3. Les DLL mpv (media_kit_libs_windows_video) sont bien dans `Release\` |
| Installation / désinstallation .exe | ✅ | Inno Setup : installation testée par vous sur Windows 11 ; désinstallateur standard (UninstallDisplayIcon) |
| Installation / désinstallation MSIX | 🔍 | À tester dès le premier MSIX (Add-AppxPackage / menu Démarrer > Désinstaller). Un MSIX ne laisse rien après désinstallation, mais les identifiants (Gestionnaire d'identifiants / DPAPI) sont à vérifier |
| Version minimale de Windows | 🔍 | Windows 10 1809 (MinVersion 10.0.17763 dans l'installeur) ; le MSIX déclare la valeur par défaut de l'outil, à confirmer |
| Plein écran, clavier, souris | 🔍 | Fonctionne dans la version .exe ; à revérifier dans le MSIX (bac à sable « full trust ») |

## Procédure de certification

1. Compte développeur individuel gratuit, réservation du nom « ZELVORA TV ».
2. Me transmettre les 3 lignes d'identité → je relance la compilation → `ZELVORA-TV-MicrosoftStore-x.y.z.msix` dans la page des versions.
3. Soumission : Tarification gratuite, marchés (France + pays souhaités), catégorie Photo et vidéo, politique de confidentialité (URL du site), questionnaire IARC (voir CHECKLIST-PUBLICATION.md), textes et captures (DESCRIPTIONS-STORES.md).
4. « Notes pour la certification » : texte de TESTS.md §3.
5. Délai habituel : 1 à 3 jours ouvrés.
