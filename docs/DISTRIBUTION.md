# Distribuer Tandécran avec Xcode Cloud et TestFlight

Guide pas à pas (Xcode 27, App Store Connect, novembre 2026).

Identifiants du projet :

| Élément | Valeur |
| --- | --- |
| Équipe | AC6APE892J |
| Bundle ID de l'app | `com.tleveque.TempsDecrans` |
| Bundle ID de l'extension (Live Activity, iOS) | `com.tleveque.TempsDecrans.TempsDecransWidgets` |
| Conteneur iCloud | `iCloud.com.tleveque.TempsDecrans` |
| Schéma Xcode (partagé, dans le dépôt) | `TempsDecrans` |
| Dépôt | `github.com/tleveque23/tendecran`, branche `main` |

Déjà prêt dans le projet : schéma partagé (exigé par Xcode Cloud), manifeste de confidentialité
`PrivacyInfo.xcprivacy`, `ITSAppUsesNonExemptEncryption = NO` (pas de questions d'exportation à chaque build),
catégorie d'app (exigée pour le Mac), icône, extension iOS exclue du build Mac.

---

## 1. Compte développeur dans Xcode

1. Vérifiez que l'adhésion à l'Apple Developer Program est active (developer.apple.com › Account).
2. Xcode › **Settings… › Accounts › +** › Apple Account : connectez-vous.
3. Ouvrez `TempsDecrans.xcodeproj`. Cible **TempsDecrans** › onglet **Signing & Capabilities** :
   - cochez **Automatically manage signing**, Team = votre équipe ;
   - dans **iCloud**, vérifiez que **CloudKit** et le conteneur `iCloud.com.tleveque.TempsDecrans` sont cochés
     (si le conteneur est rouge, cliquez sur le bouton d'actualisation ↻) ;
   - **Push Notifications** et **Background Modes › Remote notifications** doivent être présents.
4. Même chose pour la cible **TempsDecransWidgetsExtension** (Team seulement).
5. Lancez l'app une fois sur votre iPhone (câble ou Wi-Fi) : Xcode enregistre les identifiants et le conteneur.

## 2. Schéma CloudKit en production (indispensable)

Les builds TestFlight utilisent l'environnement **Production** de CloudKit. Les types d'enregistrements
n'y sont pas créés automatiquement : sans cette étape, la synchronisation échoue dans TestFlight.

1. Lancez l'app depuis Xcode (Debug) sur un iPhone, un iPad ou le simulateur connecté à iCloud.
2. **Créer une famille**, ajoutez un enfant. Attendez « iCloud activé / Synchronisé » dans Réglages.
3. Réglages › iCloud › **Préparer le schéma CloudKit (développeur)** (bouton visible en Debug seulement).
   Il crée puis efface un enregistrement de chaque type, tous champs remplis.
4. Ouvrez [CloudKit Console](https://icloud.developer.apple.com) › **CloudKit Database** ›
   conteneur `iCloud.com.tleveque.TempsDecrans` › environnement **Development** › **Record Types**.
   Vous devez voir : `Family`, `Parent`, `Child`, `DayOverride`, `TimeAdjustment`, `ScreenSession`, `OverrunEvent`.
5. **Indexes** › type `OverrunEvent` › ajoutez un index **QUERYABLE** sur `recordName`
   (utile pour l'abonnement aux alertes de dépassement).
6. Menu de gauche › **Deploy Schema Changes** › vérifiez la liste › **Deploy**.

> Les données de test (famille créée en Debug) restent en Development. En TestFlight, recréez la famille.
> Après déploiement, on peut ajouter des types ou des champs, mais jamais en supprimer ni en renommer.

## 3. Fiche de l'app dans App Store Connect

1. [appstoreconnect.apple.com](https://appstoreconnect.apple.com) › **Apps** › **+** › **Nouvelle app**.
2. Plateformes : **iOS** et **macOS**.
3. Nom : **Tandécran** (doit être unique sur l'App Store ; s'il est pris, utilisez par ex.
   « Tandécran – temps d'écran ». Le nom sous l'icône reste « Tandécran »).
4. Langue principale : **Français (Canada)** (ou France).
5. Identifiant de lot : `com.tleveque.TempsDecrans`. SKU : `TANDECRAN001`. Accès : complet.
6. **Créer**.

(Xcode Cloud peut aussi créer la fiche tout seul à l'étape 5, mais la créer ici évite les surprises de nom.)

## 4. Groupe de testeurs internes

Testeurs internes = membres de votre équipe App Store Connect (jusqu'à 100), sans validation d'Apple.

1. Si besoin, **Utilisateurs et accès › +** : invitez l'autre parent (rôle *Développeur* ou *Marketing* suffit).
2. App **Tandécran** › onglet **TestFlight** › **Tests internes › +** : groupe « Parents ».
3. Ajoutez les testeurs, cochez **Distribution automatique** (chaque nouveau build leur est envoyé).

## 5. Connecter Xcode Cloud et créer le workflow

1. Poussez la dernière version sur `main` (`git push`).
2. Dans Xcode : navigateur de rapports (**⌘9**) › onglet **Cloud** › **Get Started**
   (ou menu **Integrate › Create Workflow…**).
3. Produit : **TempsDecrans** › **Next**. Xcode propose un premier workflow : cliquez **Edit Workflow**.
4. **General** : nom « TestFlight » ; cochez **Restrict Editing** (exigé pour un build destiné à l'App Store).
5. **Environment** : Xcode **Latest Release**, macOS **Latest Release** ; cochez **Clean**
   (obligatoire pour les testeurs externes).
6. **Start Conditions** : **Branch Changes** › branche `main`
   (ou **Tag Changes** › `release/` si vous préférez déclencher à la main avec un tag).
7. **Actions** :
   - **Archive – iOS**, schéma `TempsDecrans`, Deployment Preparation : **TestFlight and App Store** ;
   - **+ › Archive – macOS**, même schéma, **TestFlight and App Store** ;
   - (facultatif) **+ › Test – iOS**, destination un iPhone simulé, pour lancer les tests unitaires.
8. **Post-Actions** › **+ › TestFlight Internal Testing** › Archive iOS › groupe « Parents ».
   Ajoutez-en un second pour l'archive macOS.
9. **Save** › **Next**. Xcode demande l'accès au dépôt : **Grant Access**. Le navigateur ouvre GitHub :
   installez l'app **Xcode Cloud** sur le compte `tleveque23`, en limitant l'accès au dépôt `tendecran`.
   Revenez dans Xcode.
10. Confirmez la fiche App Store Connect (« Confirm Existing App ») puis **Start Build**.

Le build apparaît dans Xcode (onglet Cloud) et dans App Store Connect › Tandécran › **Xcode Cloud**.
Xcode Cloud numérote les builds tout seul. Pour une nouvelle version, changez **Version** (1.0 → 1.1)
dans la cible TempsDecrans › General, puis poussez.

L'adhésion inclut 25 heures de calcul Xcode Cloud par mois (App Store Connect › Xcode Cloud › Utilisation).

## 6. Testeurs externes (ado, famille, amis)

Pas besoin de compte App Store Connect : un courriel ou un lien public suffit (jusqu'à 10 000 testeurs).
Le premier build passe par la **Beta App Review** d'Apple (en général moins de 48 h).

1. TestFlight › **Informations de test** : description de l'app, courriel de retour, coordonnées,
   **URL de politique de confidentialité** (une page simple suffit, par ex. une page GitHub Pages).
2. **Informations pour la vérification de l'app bêta** : coordonnées + note pour le vérificateur, par ex. :
   « Aucun compte requis. Touchez “Créer une famille”, choisissez un mot de passe parent, ajoutez un enfant,
   puis démarrez le minuteur. La synchronisation entre appareils utilise iCloud. »
3. **Tests externes › +** : groupe « Famille ». Ajoutez des testeurs par courriel, ou activez le **Lien public**.
4. Ajoutez le build au groupe › **Soumettre pour vérification**.
5. Pour automatiser : dans le workflow, ajoutez la post-action **TestFlight External Testing** avec ce groupe.

## 7. Installation chez les testeurs

- iPhone / iPad : installer **TestFlight** (App Store), ouvrir l'invitation ou le lien public, **Installer**.
- Mac : installer **TestFlight** depuis le Mac App Store, même invitation.
- Le build TestFlight utilise CloudKit **Production** : créez la famille sur l'appareil du parent,
  puis Réglages › **Inviter un appareil** et ouvrez le lien sur l'appareil de l'ado.

## Dépannage

| Symptôme | Cause et solution |
| --- | --- |
| Xcode : « No Accounts » / « No profiles » | Étape 1 (compte dans Xcode, signature automatique). |
| Xcode Cloud ne trouve pas de schéma | Le schéma partagé `TempsDecrans.xcodeproj/xcshareddata/xcschemes` doit être poussé. |
| Synchro OK en Debug mais pas en TestFlight | Schéma CloudKit pas déployé : étape 2. |
| Build Mac refusé pour l'extension | L'extension est filtrée sur iOS ; vérifier qu'aucune modif n'a retiré `"platforms": ["ios"]`. |
| Courriel « Missing privacy manifest » | `PrivacyInfo.xcprivacy` est dans la cible ; ajouter les raisons si de nouvelles API le demandent. |
| Notifications de dépassement absentes chez le parent | Autoriser les notifications ; l'abonnement est créé à la création de la famille (appareil du parent admin). |
