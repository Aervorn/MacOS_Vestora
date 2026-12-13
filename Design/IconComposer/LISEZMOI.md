# Calques pour Icon Composer

Calques de l'icône de Vestora pour Icon Composer (macOS 26), générés par `make_layers.py`.
Tous sur le même canevas de 1024 × 1024, à pleine taille : ils se superposent sans réglage.
L'icône elle-même est `swift/Vestora/AppIcon.icon` (à ouvrir dans Icon Composer pour l'ajuster).

| Fichier | Contenu | Dans l'icône |
|---|---|---|
| `1-fond.svg` | Dégradé indigo → violet → orange | Référence : l'icône utilise le dégradé de fond d'Icon Composer (#7C3AED → #EF6C2C) |
| `2-anneau.svg` | Anneau en quatre quarts | Groupe « Anneau » |
| `3-pattes.svg` | Pattes de la puce | Groupe « Puce » |
| `4-puce.svg` | Corps doré de la puce | Groupe « Puce » |
| `5-fleche.svg` | Flèche de tendance | Groupe « Puce », au-dessus |

Pas de coins arrondis, d'ombre ni de reflet : macOS les ajoute lui-même, et adapte l'icône
aux styles clair, sombre, transparent et teinté.
