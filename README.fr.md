<p align="center">
  <img src="Design/Vestora-icon.svg" width="128" alt="Icône de Vestora" />
</p>

<h1 align="center">Vestora</h1>

<p align="center">
  <a href="https://github.com/Aervorn/MacOS_Vestora/releases/latest"><img src="https://img.shields.io/github/v/release/Aervorn/MacOS_Vestora?label=version&color=8B5CF6" alt="Dernière version" /></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-1C1B33?logo=apple&logoColor=white" alt="macOS 26+" />
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%26%20Intel-universelle-60A5FA" alt="App universelle" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-2DD4BF" alt="Licence MIT" /></a>
</p>

<p align="center">
  <a href="README.md">🇬🇧 English</a> · 🇫🇷 Français
</p>

---

Vestora suit tes **RSU** (actions gratuites attribuées par ton employeur) sur macOS, et calcule ce qu'une vente te coûterait en impôts **en France**.

Tu saisis ou importes tes attributions, leurs vestings et tes ventes ; Vestora affiche ce que valent tes actions au cours du moment, celles que tu peux vendre, celles qui sont encore en conservation, et l'impôt dû pour une vente, réelle ou envisagée. Le tout reste sur ton Mac, dans une interface native, en mode clair ou sombre.

Vestora est en français, et suit une action cotée en dollars sur une place américaine.

> [!NOTE]
> **Fait avec l'aide de l'IA.** Vestora est un projet personnel, construit avec [Claude](https://claude.ai), l'assistant IA d'Anthropic : mes compétences seules n'auraient pas suffi à le coder entièrement moi-même. J'ai décidé de ce que l'app devait faire, fait les choix de conception et testé chaque version avec mes propres données ; Claude a écrit une grande partie du code. Autant le dire franchement.

> [!IMPORTANT]
> **Vestora n'est pas un conseil fiscal.** Les calculs suivent les règles du régime des actions gratuites qualifiées telles que je les comprends ; ils servent à estimer et à préparer, pas à remplacer un professionnel ni l'administration fiscale.

## 📸 Captures d'écran

<p align="center">
  <img src="docs/screenshots/dashboard.png" width="800" alt="Tableau de bord de Vestora" />
</p>

| Lots | Ventes |
|:---:|:---:|
| <img src="docs/screenshots/lots.png" width="400" alt="Lots" /> | <img src="docs/screenshots/sales.png" width="400" alt="Ventes" /> |
| **Simulateur** | **Fiscalité** |
| <img src="docs/screenshots/simulator.png" width="400" alt="Simulateur" /> | <img src="docs/screenshots/tax.png" width="400" alt="Fiscalité" /> |

<p align="center">
  <b>Revenus du foyer</b><br />
  <img src="docs/screenshots/income.png" width="400" alt="Revenus du foyer" />
</p>

*Captures prises en mode démonstration : un portefeuille fictif d'actions Apple, sans aucune donnée réelle.*

## ✨ Fonctionnalités

### 📊 Tableau de bord

Le tableau de bord, ouvert au lancement, présente la valeur des actions détenues, cessibles, en conservation et à venir au cours du moment, le gain d'acquisition et la plus-value latents, le cours de l'action, d'une journée à tout l'historique (19 ans au plus), avec les cours de tes vestings, les prochaines échéances (vestings, actions qui deviennent cessibles), la répartition par attribution et les dernières ventes. Le bandeau du haut indique le cours, le taux €/$ et les horaires de la Bourse de New York en heure de Paris (changements d'heure compris).

### 📦 Attributions et lots

- Une attribution regroupe ses vestings (lots) : date, quantité, cours au vesting et taux de change.
- **Calendrier de vesting** : génère les lots d'une attribution (premier vesting renforcé, puis trimestriel).
- **Saisir un vesting** : reporte le cours du relevé du broker et le taux BCE sur tous les lots d'une date, y compris ceux encore en conservation.
- **Import CSV** d'un classeur de suivi (une ligne par lot), et **import des cours de vesting** (`date;cours`). Une attribution déjà présente n'est pas importée deux fois.
- **Vérifier les cours et taux** : compare les valeurs saisies avec la clôture de l'action ([Twelve Data](https://twelvedata.com)) et le taux de référence BCE ([Frankfurter](https://frankfurter.dev)), avec des tolérances réglables, et indique quelle règle de cours ton broker semble appliquer (clôture, veille, ouverture, moyenne).
- Un lot n'est cessible qu'à partir de son vesting, et au plus tôt 2 ans après l'attribution.
- **Limites :** quantités et cours se saisissent en actions d'aujourd'hui (historique ajusté des splits, comme l'affichent la plupart des brokers). Un split ne s'enregistre que pour des valeurs saisies dans les unités d'avant ce split.

### 💸 Ventes

Chaque vente réelle indique son broker, son cours, son taux, ses frais (broker en $, change et virement en €) et les lots vendus, répartis automatiquement du plus ancien au plus récent ou choisis à la main. Le taux obtenu au rapatriement des dollars donne le gain ou la perte de change. Les ventes importées sans cours ni taux sont signalées, à compléter.

### 🧮 Simulateur

Combien rapporterait une vente, après frais et impôts ?

- Un nombre d'actions, ou un **montant net visé** : Vestora cherche alors le nombre d'actions.
- Au cours et au taux du moment, ou à ceux que tu saisis.
- En vendant d'abord les lots les plus anciens, ceux à plus forte ou plus faible valeur au vesting, ou les quantités choisies lot par lot ; une comparaison montre l'effet de chaque ordre.
- L'impôt affiché est le **supplément** dû pour l'année, en tenant compte des ventes déjà faites cette année-là et du foyer.

### 🏛️ Fiscalité

L'écran Fiscalité calcule l'impôt d'une année de ventes et l'avis d'imposition estimé :

- gain d'acquisition = valeur au vesting (cours × taux) ; une moins-value de cession s'impute sur le gain d'acquisition du lot ;
- **seuil annuel de 300 000 €** : abattement de 50 % en dessous, régime des salaires au-delà (prélèvements sociaux d'activité, contribution salariale de 10 %, abattement de 10 % partagé avec le salaire) ;
- plus-value au taux forfaitaire de 12,8 % + prélèvements sociaux ; moins-values reportables ;
- impôt sur le revenu calculé par différence, avec plafonnement du quotient familial, réductions et crédits d'impôt ;
- CEHR (avec lissage) et CDHR estimées, et le **système du quotient** (article 163-0 A) pour un revenu exceptionnel ;
- les cases à reporter sur la déclaration.

Les paramètres de chaque année (barème, taux, seuils) se modifient ; une année pas encore connue reprend ceux de la précédente, signalés comme provisoires.

- **Limites :** seul le régime des actions gratuites **qualifiées** à abattement (seuil de 300 000 €) est géré, pour un résident fiscal français. Ni les autres régimes (plans plus anciens, plans non qualifiés), ni l'impôt étranger, ni l'IFI.

### 🏠 Revenus du foyer

Une fiche par année avec les cases de la déclaration (salaires, revenus de capitaux, dons, garde d'enfants, emploi à domicile…), saisies à la main ou **importées du récapitulatif PDF** de la déclaration en ligne. Vestora en déduit le revenu imposable, les réductions et les crédits, et compare son calcul, ligne par ligne, avec l'avis d'imposition importé.

### 📰 Actualités

Les articles publics sur la société de ton action, en français et en anglais (Yahoo Finance et Google Actualités), sans doublons. Les sources connues pour être payantes sont masquées par défaut.

### 🙈 Mode masqué

Bouton œil de la barre d'outils, menu **Présentation › Masquer les montants**, ou ⇧⌘H : les montants personnels et les nombres d'actions sont remplacés par des points (`•••• €`). Le cours, le taux, les dates et les pourcentages restent visibles. Vestora démarre masquée et le redevient à chaque verrouillage de l'écran ou mise en veille ; la barre de menus n'affiche alors que le cours.

### 🎭 Mode démonstration

Réglages › Démonstration affiche un portefeuille fictif (deux attributions d'actions Apple, deux ventes et un foyer inventés) pour montrer l'app ou faire des captures d'écran. Il vit dans une base séparée, en mémoire : tes données ne sont ni affichées ni modifiées, et la démonstration se désactive à chaque lancement.

### 🔐 Verrouillage

Vestora peut demander Touch ID (ou le mot de passe de ta session) au lancement, puis après la mise en veille ou le verrouillage de l'écran.

### 💾 Sauvegarde chiffrée

Réglages › Sauvegarde : chaque jour (si les données ont changé), Vestora écrit une archive `.vestora` dans `iCloud Drive/Vestora` ou le dossier de ton choix, et garde les 30 plus récentes.

- Chiffrement **AES-256-GCM**, clé dérivée de ton mot de passe (PBKDF2-HMAC-SHA256, 600 000 itérations). Sans le mot de passe, une archive est illisible, y compris sur iCloud.
- La restauration affiche le contenu de l'archive avant de remplacer les données, et garde d'abord une copie de sécurité des données actuelles.
- **Limites :** note ton mot de passe dans un gestionnaire de mots de passe : sans lui, aucune archive ne peut être restaurée. La clé Twelve Data n'est pas sauvegardée.

### 🖥️ Barre de menus

Le cours de l'action, la valeur de tes actions ou les deux, dans la barre de menus ; un clic ouvre un panneau avec la valeur détenue et cessible.

## 🧩 Compatibilité

**macOS 26 (Tahoe) ou plus récent**, sur Mac Apple Silicon et Intel.

- Une action à la fois, cotée en **dollars** sur une place américaine (symbole Twelve Data, par exemple `AAPL`).
- Fiscalité : résident fiscal français, actions gratuites qualifiées.
- Fonctionne avec n'importe quel broker : les valeurs se saisissent telles que ses relevés les affichent.

## ⚙️ Premiers pas

1. **Réglages › Données de marché** : choisis l'action suivie (symbole et nom de la société) et colle une clé [Twelve Data](https://twelvedata.com/register) gratuite (800 crédits par jour ; Vestora en consomme environ 200). Sans clé, le taux est le dernier taux BCE et le cours n'est pas lu.
2. **Lots** : ajoute tes attributions (ou importe ton classeur), puis leur calendrier de vesting.
3. **Ventes** : enregistre tes ventes passées.
4. **Revenus du foyer** et **Fiscalité** : renseigne ton foyer pour que les impôts soient justes.
5. **Réglages › Sauvegarde** : choisis un mot de passe pour activer la sauvegarde quotidienne.

## 🔐 Autorisations

| Autorisation | Pourquoi | Quand |
|---|---|---|
| **Trousseau** | La clé Twelve Data et le mot de passe des sauvegardes y sont rangés. | À la première lecture ; après une mise à jour, macOS peut redemander : clique sur **Toujours autoriser**. |
| **Touch ID** | Verrouillage de l'app (facultatif). | Au lancement et au réveil, si le verrouillage est activé. |
| **iCloud Drive** | Écriture des sauvegardes dans `iCloud Drive/Vestora`. | À la première sauvegarde. |

## 🔒 Confidentialité

Vestora ne collecte rien et n'envoie rien sur toi : ni compte, ni statistiques, ni pistage. Tes attributions, ventes et revenus restent sur ton Mac (`~/Library/Application Support/Vestora/Vestora.store`) et, chiffrés, dans tes propres sauvegardes. Les seules requêtes réseau sont :

- le cours de l'action et le taux €/$ (Twelve Data, avec ta clé) ;
- le taux de référence BCE (Frankfurter) ;
- les actualités (flux publics Yahoo Finance et Google Actualités, recherchés avec le symbole et le nom de la société) ;
- les mises à jour (ce dépôt GitHub) ;
- le barème officiel de l'impôt, si tu demandes à le relire (service-public.gouv.fr).

Aucune de ces requêtes ne contient tes quantités, tes montants ou tes revenus.

## 📥 Installation

1. Télécharge `Vestora-x.y.z.dmg` depuis la [dernière version](https://github.com/Aervorn/MacOS_Vestora/releases/latest).
2. Ouvre-le et glisse **Vestora** sur le dossier **Applications**.
3. Lance Vestora depuis ton dossier Applications.

> [!WARNING]
> **Vestora n'est pas notarisée par Apple.** Elle est signée avec le certificat de l'auteur, pas avec un compte Apple Developer payant : macOS la bloque donc à la première ouverture. C'est normal ; il suffit de l'autoriser une fois :
>
> 1. Ouvre Vestora : macOS indique qu'il ne peut pas la vérifier. Clique sur **Terminé**.
> 2. Ouvre **Réglages Système › Confidentialité et sécurité** et descends jusqu'à la section **Sécurité**.
> 3. À côté du message concernant Vestora, clique sur **Ouvrir quand même**, puis confirme avec ton mot de passe.
>
> Si tu préfères le Terminal : `xattr -dr com.apple.quarantine /Applications/Vestora.app`
>
> Tu peux vérifier que le téléchargement est authentique en comparant son empreinte SHA-256 (`shasum -a 256 Vestora-x.y.z.dmg`) avec celle indiquée dans les notes de version.

## 🔄 Mettre à jour

Vestora se met à jour toute seule : elle cherche une nouvelle version une fois par jour et propose de l'installer, avec ses notes (ou **Vestora › Rechercher les mises à jour…**). Les mises à jour sont signées, et Vestora refuse tout fichier qui n'a pas été signé par l'auteur. La recherche automatique se désactive dans **Réglages › Mises à jour**. Tes données et tes réglages sont conservés.

## 📝 Historique des versions

### 0.1.1
- Première version publique.
- Action suivie au choix (symbole et nom de la société), et broker libre sur chaque vente.
- **Mode masqué** : les montants et les nombres d'actions sont remplacés par des points (bouton œil, menu Présentation ou ⇧⌘H). Actif au lancement et après chaque verrouillage.
- **Ventes** : nouvelle présentation, chiffres en tuiles et produit brut mis en avant.
- Cartes teintées selon leur rôle dans le Simulateur, les Revenus du foyer et la Fiscalité : bleu pour la saisie, violet pour les résultats, sarcelle pour les paramètres.
- **Mode démonstration** avec un portefeuille fictif, fenêtre **À propos**, horaires de la Bourse de New York en heure de Paris dans le tableau de bord.
- Nouvelle icône pensée pour macOS 26 : elle s'adapte aux styles d'icônes clair, sombre, transparent et teinté.

### 0.1.0
- Première version (non publiée) : attributions, vestings et ventes, imports, moteur fiscal, simulateur, tableau de bord, revenus du foyer, sauvegarde chiffrée, mises à jour Sparkle.

## 🛠️ Compiler depuis les sources

Prérequis : Xcode 26 ou plus récent, macOS 26 ou plus récent, et [XcodeGen](https://github.com/yonaskolb/XcodeGen) (le projet Xcode est généré à partir de `project.yml`).

```bash
brew install xcodegen
git clone https://github.com/Aervorn/MacOS_Vestora.git
cd MacOS_Vestora
xcodegen generate
open Vestora.xcodeproj
```

Choisis le schéma **Vestora** et **Mon Mac**, puis **Product › Run** (⌘R). Les tests se lancent avec **Product › Test** (⌘U). Le projet est réglé sur **Sign to Run Locally** : aucun compte développeur Apple n'est nécessaire. Après un `git pull` qui ajoute ou retire des fichiers, relance `xcodegen generate`.

```
Vestora/
├── VestoraApp.swift        point d'entrée, base SwiftData, fenêtres et menus
├── Core/                   calculs sans interface (testés) : fiscalité, simulateur, imports, sauvegarde, formats
├── Models/                 modèles SwiftData, instantané et restauration des sauvegardes
├── Services/               marché (Twelve Data, BCE), actualités, sauvegarde, trousseau, verrouillage, mises à jour
├── Views/                  interface SwiftUI
└── AppIcon.icon            icône (Icon Composer)
VestoraTests/               tests (Swift Testing)
Design/                     calques de l'icône, fond du DMG et les scripts qui les génèrent
scripts/make-dmg.sh         fabrique le DMG d'une version et l'appcast Sparkle
```

Pour fabriquer un DMG comme ceux publiés, `scripts/make-dmg.sh` génère le projet, archive l'app, vérifie sa signature et crée l'image disque. Il faut [create-dmg](https://github.com/create-dmg/create-dmg) (`brew install create-dmg`) et un certificat de signature, dont le nom se règle en haut du script. Il signe aussi le DMG pour Sparkle et réécrit `appcast.xml`, ce qui demande une clé EdDSA dans ton trousseau (`generate_keys`, livré avec Sparkle) dont la partie publique figure dans `project.yml`.

## 🤝 Contribuer et signaler un problème

Les signalements, les idées et les pull requests sont les bienvenus !

- **Un bug ?** [Ouvre une issue](https://github.com/Aervorn/MacOS_Vestora/issues/new) avec ta version de macOS, ce que tu as fait et ce qui s'est passé. Une capture en **mode masqué** aide beaucoup, sans dévoiler tes chiffres.
- **Un calcul fiscal qui te semble faux ?** Indique la règle concernée et, si possible, la référence (BOFiP, article du CGI) : c'est le plus utile.
- **Une pull request ?** Garde-la centrée sur un seul changement, et vérifie que les tests passent (⌘U).

## ⚠️ Avertissement

Vestora est fournie **« telle quelle », sans aucune garantie**. Ses calculs sont des estimations : ils ne constituent ni un conseil fiscal, ni un conseil financier, ni une recommandation d'acheter ou de vendre. Vérifie toujours tes déclarations avec les documents officiels, ou avec un professionnel. L'auteur ne peut être tenu responsable d'aucune perte de données, erreur de calcul ou autre dommage.

Vestora n'est affiliée à aucun broker, à aucun émetteur d'actions, ni à Twelve Data. Leurs noms ne servent qu'à décrire le fonctionnement de l'app.

## 📄 Licence

Vestora est distribuée sous [licence MIT](LICENSE).

Les mises à jour utilisent [Sparkle](https://sparkle-project.org), distribué sous licence MIT.
