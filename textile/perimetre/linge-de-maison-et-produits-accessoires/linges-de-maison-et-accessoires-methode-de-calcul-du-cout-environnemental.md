# Linges de maison et accessoires méthode de calcul du coût environnemental

Dec 10, 2026 · @P

## Contexte et objectif

Cette page décrit la méthode de calcul du coût environnemental des **linges de maison** et des **accessoires textiles** : 25 catégories de produits qui complètent les 11 catégories d'habillement déjà couvertes par la méthode textile d'Ecobalyse.

Les linges de maison et les accessoires suivent le même cycle de vie et la même logique de calcul que l'habillement (matières, filature, tissage ou tricotage, ennoblissement, confection, transport, utilisation, fin de vie), tels que décrits dans la page [Cycle de vie des produits textiles](https://fabrique-numerique.gitbook.io/ecobalyse/textile/cycle-de-vie-des-produits-textiles) et dans la [notice méthodologique réglementaire](https://www.ecologie.gouv.fr/sites/default/files/documents/2025%20_%2009_30%20Notice%20m%C3%A9thodologique%20r%C3%A9glementaire_V0.pdf). Cette page ne documente que ce qui est propre à ces nouvelles catégories : leur périmètre, leurs tailles de référence et leurs paramètres de modélisation par défaut.

Les catégories se répartissent ainsi :

* **Linges de maison** (16 catégories) : linges de lit (5), linges de bain (4), linges de table et de nettoyage (6) et puériculture (1) ;
* **Accessoires** (9 catégories).

### Statut de la méthode

La méthode a été présentée lors du webinaire méthodologique du 26 novembre 2026, après un atelier dédié au linge de maison (21 septembre) et un atelier accessoires et lingerie (29 septembre). Elle est en consultation jusqu'au 26 janvier 2027, puis sera figée en février 2027 : les valeurs de cette page peuvent encore évoluer d'ici là, et les points restant à définir sont signalés comme tels (section Durabilité).

Trois entrées coexistent dans le menu des simulateurs textile :

* _Habillement (version stable 7.0.0)_ : la méthode réglementaire stable, sur laquelle seront ajoutés les linges de maison et les accessoires ;
* _Habillement_ : la méthode « courante », en cours de suppression ;
* _Mode et linge de maison (bêta)_ : une méthode fondée sur le modèle générique multi-composant, non stabilisée.

## Périmètre produits

Le périmètre couvre les produits textiles soumis à la filière REP TLC, à l'exclusion des produits rembourrés (garnis). Les produits enduits sont aussi exclus des catégories « housse de protection » et « nappe ». Chaque catégorie regroupe plusieurs produits qui partagent la même modélisation.

### Linges de maison

| Sous-secteur                    | Catégorie                | Produits inclus                                                                                                                                              |
| ------------------------------- | ------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Linges de lit                   | Taie d'oreiller          | Taie d'oreiller, housse d'oreiller, taie de traversin, housse de traversin                                                                                   |
| Linges de lit                   | Housse de protection     | Alèse, protège-matelas, housse de protection oreiller, housse de protection traversin, housse d'édredon, housse de matelas à langer                          |
| Linges de lit                   | Drap                     | Drap plat, drap housse, drap bébé                                                                                                                            |
| Linges de lit                   | Housse de couette        | Housse de couette, housse de couette bébé                                                                                                                    |
| Linges de lit                   | Couverture               | Couverture, plaid, couvre-lit, dessus-de-lit, jeté de canapé, couverture bébé                                                                                |
| Linges de bain                  | Serviette                | Drap de bain, drap de douche, serviette de plage, drap de plage, serviette ronde de plage, fouta, serviette de toilette, essuie-main, serviette pour cheveux |
| Linges de bain                  | Peignoir                 | Peignoir, poncho de bain, cape de bain, poncho de bain bébé, cape de bain bébé, sortie de bain bébé                                                          |
| Linges de bain                  | Tapis                    | Tapis de bain, tapis de zone humide, tapis de cuisine                                                                                                        |
| Linges de bain                  | Gant de toilette         | Gant de toilette                                                                                                                                             |
| Linges de table et de nettoyage | Nappe                    | Nappe textile non jetable et non enduite, set de table, chemin de table                                                                                      |
| Linges de table et de nettoyage | Serviette de table       | Serviette de table, serviette invité, carré invité                                                                                                           |
| Linges de table et de nettoyage | Torchon                  | Torchon, chiffon de nettoyage, chiffon microfibre, lingette nettoyante                                                                                       |
| Linges de table et de nettoyage | Serpillère               | Serpillère, mopette 100 % textile, lavette microfibre pour balais                                                                                            |
| Linges de table et de nettoyage | Tablier                  | Tablier                                                                                                                                                      |
| Linges de table et de nettoyage | Gant de cuisine          | Gant de cuisine, manique, gant de nettoyage microfibre                                                                                                       |
| Puériculture                    | Gigoteuse non rembourrée | Gigoteuse non rembourrée, nid d'ange, turbulette, douillette, chancelière                                                                                    |

### Accessoires

| Catégorie                      | Produits inclus                                                                         |
| ------------------------------ | --------------------------------------------------------------------------------------- |
| Bonnet                         | Bonnet, cagoule, passe-montagne                                                         |
| Casquette                      | Casquette, bob, chapeau souple, casquette plate, visière, béret, chapeau rigide, chapka |
| Voile                          | Voile, foulard, chèche, bandana, étole, châle, lacet                                    |
| Bandeau                        | Bandeau, turban, tour de cou                                                            |
| Écharpe                        | Écharpe, snood                                                                          |
| Cravate et accessoires formels | Cravate, nœud papillon, lavallière, ascot, masque de nuit                               |
| Gants et moufles               | Gants, gants de sport, mitaines, moufles                                                |
| Ceinture                       | Ceinture textile, bretelles                                                             |
| Tote bag                       | Tote bag, dust bag, pochon                                                              |

## Tailles de référence

Le calcul du coût environnemental d'un produit se fait pour une taille de référence. Les règles diffèrent entre linges de maison et accessoires.

### Linges de maison

* Si la déclinaison des tailles du produit suit celle de l'habillement (par exemple le tablier, le peignoir ou la gigoteuse), le calcul se fait selon les tailles de référence du tableau 8 de la notice méthodologique d'habillement.
* Sinon, le calcul se fait pour chaque déclinaison de taille du produit.

### Accessoires

Les accessoires reprennent les tailles de référence de l'habillement, enrichies de trois grandeurs : la taille de gant, le tour de tête et la longueur de ceinture.

| Catégorie           | Taille FR | Taille UE       | Taille US | Taille UK | International | Taille de gant | Tour de tête | Longueur de ceinture |
| ------------------- | --------- | --------------- | --------- | --------- | ------------- | -------------- | ------------ | -------------------- |
| Bébé (0 à 36 mois)  | 74 cm     | 12 mois (74 cm) | 74 cm     | 74 cm     |               |                | 41 cm        |                      |
| Enfant (2 à 14 ans) | 128 cm    | 8 ans (128 cm)  | 128 cm    | 128 cm    |               |                | 48 cm        | 85 cm                |
| Femme               | 38        | 38              | 8         | 10        | M             | 6,5            | 57 cm        | 90 cm                |
| Homme (haut)        | 42        | 50              | 20        | 22        | L             | 8,5            | 59 cm        | 95 cm                |
| Mixte               | 42        | 50              | 32        | 32        | L             | 8,5            | 59 cm        | 95 cm                |

## Fabrication

Quatre paramètres propres à la catégorie de produit définissent l'étape de fabrication : le type d'étoffe, le grammage, le titrage des fils et la confection (temps et taux de pertes). Le reste de la chaîne suit la matière première, comme pour l'habillement.

| Étape               | Définie par                                                                |
| ------------------- | -------------------------------------------------------------------------- |
| Filature / filage   | La matière première                                                        |
| Tissage / tricotage | La catégorie de produit (grammage)                                         |
| Ennoblissement      | La matière première                                                        |
| Confection          | La catégorie de produit (temps de confection et taux de pertes à la coupe) |

### Étoffe, titrage et grammage

La plupart des catégories sont tissées. Quatre accessoires sont tricotés : le bonnet (tricotage circulaire), le bandeau et l'écharpe (tricotage rectiligne), les gants et moufles (tricotage fully-fashioned). Le titrage des fils (Nm) est regroupé en quatre valeurs (25, 30, 40 et 50 Nm), d'autant plus fines que le grammage de l'étoffe est faible.

### Confection

Le temps de confection est fixé par niveau de complexité, en retenant la borne haute de chaque tranche :

| Complexité  | Tranche        | Temps retenu |
| ----------- | -------------- | ------------ |
| Très simple | moins de 5 min | 5 min        |
| Simple      | de 5 à 15 min  | 15 min       |
| Moyen       | de 15 à 30 min | 30 min       |
| Complexe    | de 30 à 60 min | 60 min       |

Le taux de pertes à la coupe est propre à chaque catégorie. Comme pour l'habillement, un taux de stocks dormants de 15 % est appliqué à toutes les catégories ; il couvre les stocks dormants de produits finis et de produits semi-finis (tissu, fil).

Sources : norme BP X30-323-24 et contributions pour les linges de maison ; contributions pour les accessoires.

| Catégorie                      | Étoffe                    | Titrage (Nm) | Grammage (g/m²) | Complexité  | Temps de confection (min) | Taux de pertes |
| ------------------------------ | ------------------------- | ------------ | --------------- | ----------- | ------------------------- | -------------- |
| Taie d'oreiller                | Tissage                   | 50           | 110             | Très simple | 5                         | 3 %            |
| Housse de protection           | Tissage                   | 40           | 220             | Très simple | 5                         | 3 %            |
| Drap                           | Tissage                   | 50           | 110             | Très simple | 5                         | 3 %            |
| Housse de couette              | Tissage                   | 50           | 110             | Simple      | 15                        | 3 %            |
| Couverture                     | Tissage                   | 30           | 350             | Moyen       | 30                        | 3 %            |
| Serviette                      | Tissage                   | 25           | 500             | Très simple | 5                         | 3 %            |
| Peignoir                       | Tissage                   | 25           | 500             | Simple      | 15                        | 15 %           |
| Tapis                          | Tissage                   | 25           | 700             | Simple      | 15                        | 3 %            |
| Gant de toilette               | Tissage                   | 30           | 450             | Simple      | 15                        | 3 %            |
| Nappe                          | Tissage                   | 40           | 200             | Moyen       | 30                        | 10 %           |
| Serviette de table             | Tissage                   | 40           | 200             | Très simple | 5                         | 3 %            |
| Torchon                        | Tissage                   | 40           | 200             | Très simple | 5                         | 3 %            |
| Serpillère                     | Tissage                   | 30           | 400             | Très simple | 5                         | 3 %            |
| Tablier                        | Tissage                   | 40           | 200             | Moyen       | 30                        | 15 %           |
| Gant de cuisine                | Tissage                   | 30           | 450             | Simple      | 15                        | 25 %           |
| Gigoteuse non rembourrée       | Tissage                   | 40           | 200             | Complexe    | 60                        | 20 %           |
| Bonnet                         | Tricotage circulaire      | 30           | 300             | Très simple | 5                         | 10 %           |
| Casquette                      | Tissage                   | 40           | 220             | Simple      | 15                        | 20 %           |
| Voile                          | Tissage                   | 50           | 100             | Très simple | 5                         | 10 %           |
| Bandeau                        | Tricotage rectiligne      | 50           | 150             | Très simple | 5                         | 10 %           |
| Écharpe                        | Tricotage rectiligne      | 30           | 300             | Très simple | 5                         | 10 %           |
| Cravate et accessoires formels | Tissage                   | 50           | 100             | Moyen       | 30                        | 25 %           |
| Gants et moufles               | Tricotage fully-fashioned | 40           | 250             | Moyen       | 30                        | 25 %           |
| Ceinture                       | Tissage                   | 30           | 450             | Simple      | 15                        | 10 %           |
| Tote bag                       | Tissage                   | 40           | 280             | Très simple | 5                         | 10 %           |

## Accessoires par défaut

Cinq catégories intègrent par défaut un accessoire (fermeture ou attache) dans leur modélisation. Les vingt autres catégories n'en ont pas.

| Catégorie                      | Accessoire par défaut                |
| ------------------------------ | ------------------------------------ |
| Housse de couette              | 7 boutons en plastique               |
| Gigoteuse non rembourrée       | 1 zip long et 2 boutons en plastique |
| Casquette                      | Velcro (4 g de plastique)            |
| Cravate et accessoires formels | Attache (1,7 g de métal)             |
| Ceinture                       | Boucle et œillets (30 g de métal)    |

Les composants mineurs, comme les élastiques des draps-housses ou les renforts des casquettes, sont négligés : ils sont modélisés comme faisant partie de la structure textile.

## Utilisation

L'étape d'utilisation repose sur deux jeux d'hypothèses : un pour les linges de maison, issu des propositions du BP X30-323-24 pour les linges de lit et transposé à tous les linges de maison, un pour les accessoires, issu du cadre PEFCR Apparel & Footwear.

### Hypothèses communes par famille

| Paramètre                                      | Linges de maison                                                                         | Accessoires                                 |
| ---------------------------------------------- | ---------------------------------------------------------------------------------------- | ------------------------------------------- |
| Nombre de lavages (cycles d'entretien)         | 100, et 10 pour les couvertures                                                          | 5                                           |
| Nombre d'utilisations                          | Propre à chaque catégorie (tableau ci-dessous)                                           | 100                                         |
| Fréquence de lavage                            | Propre à chaque catégorie                                                                | Toutes les 20 utilisations                  |
| Types de lavage                                | Non précisé dans les hypothèses proposées                                                | 29 % à la main, 47 % en machine, 24 % à sec |
| Température de lavage                          | Non précisée dans les hypothèses proposées                                               | 30 °C                                       |
| Énergie de lavage et de séchage hors repassage | 0,3522 kWh par kg                                                                        | 0,2249 kWh par kg                           |
| Part de séchage électrique                     | 50 % en machine (période hivernale), 50 % à l'air libre                                  | 12 % en machine, 88 % à l'air libre         |
| Part d'articles repassés                       | 50 % pour les produits repassés (voir tableau), les autres ne le sont pas                | 25 %                                        |
| Temps de repassage                             | 3 min pour les taies et les serviettes de table, 5 min pour les autres produits repassés | 2 min                                       |

L'électricité de repassage par cycle d'entretien en découle : 0,0375 kWh pour une taie d'oreiller ou une serviette de table, 0,06225 kWh pour un drap, une housse de couette ou une nappe, 0,012375 kWh pour un accessoire (valeurs correspondant à une puissance de repassage de 1,5 kW).

### Linges de maison : paramètres par catégorie

| Catégorie                | Nombre d'utilisations | Utilisations entre deux lavages | Cycles d'entretien | Repassage                |
| ------------------------ | --------------------- | ------------------------------- | ------------------ | ------------------------ |
| Taie d'oreiller          | 1 825                 | 18,25                           | 100                | 50 % des articles, 3 min |
| Housse de protection     | 3 650                 | 36,5                            | 100                | Non repassée             |
| Drap                     | 1 825                 | 18,25                           | 100                | 50 % des articles, 5 min |
| Housse de couette        | 1 825                 | 18,25                           | 100                | 50 % des articles, 5 min |
| Couverture               | 1 825                 | 182,5                           | 10                 | Non repassée             |
| Serviette                | 1 825                 | 18,25                           | 100                | Non repassée             |
| Peignoir                 | 1 825                 | 18,25                           | 100                | Non repassé              |
| Tapis                    | 1 825                 | 18,25                           | 100                | Non repassé              |
| Gant de toilette         | 1 825                 | 18,25                           | 100                | Non repassé              |
| Nappe                    | 1 825                 | 18,25                           | 100                | 50 % des articles, 5 min |
| Serviette de table       | 1 000                 | 10                              | 100                | 50 % des articles, 3 min |
| Torchon                  | 500                   | 5                               | 100                | Non repassé              |
| Serpillère               | 100                   | 1                               | 100                | Non repassée             |
| Tablier                  | 1 825                 | 18,25                           | 100                | Non repassé              |
| Gant de cuisine          | 3 650                 | 36,5                            | 100                | Non repassé              |
| Gigoteuse non rembourrée | 1 000                 | 10                              | 100                | Non repassée             |

## Transport et volume

Chaque catégorie dispose d'un volume par défaut, mobilisé dans le calcul du transport sur tout le cycle de vie.

* **Accessoires** : 0,0012 m³ par produit, valeur du PEFCR appliquée à tous les accessoires. Le peignoir et le tablier reprennent cette même valeur.
* **Linges de maison** : volume calculé à partir de dimensions théoriques par catégorie (longueur × largeur × épaisseur).

| Catégorie                | Longueur (m)       | Largeur (m) | Épaisseur (m) | Volume (m³) |
| ------------------------ | ------------------ | ----------- | ------------- | ----------- |
| Taie d'oreiller          | 0,65               | 0,65        | 0,002         | 0,000845    |
| Housse de protection     | 1,6                | 2           | 0,003         | 0,0096      |
| Drap                     | 2,4                | 2,6         | 0,002         | 0,01248     |
| Housse de couette        | 2,4                | 2,2         | 0,002         | 0,01056     |
| Couverture               | 2,4                | 2,2         | 0,02          | 0,1056      |
| Serviette                | 0,7                | 1,4         | 0,01          | 0,0098      |
| Peignoir                 | valeur accessoires |             |               | 0,0012      |
| Tapis                    | 0,6                | 1           | 0,02          | 0,012       |
| Gant de toilette         | 0,2                | 0,2         | 0,01          | 0,0004      |
| Nappe                    | 1,4                | 2           | 0,002         | 0,0056      |
| Serviette de table       | 0,4                | 0,6         | 0,002         | 0,00048     |
| Torchon                  | 0,5                | 0,7         | 0,002         | 0,0007      |
| Serpillère               | 0,4                | 0,6         | 0,01          | 0,0024      |
| Tablier                  | valeur accessoires |             |               | 0,0012      |
| Gant de cuisine          | 0,2                | 0,3         | 0,03          | 0,0018      |
| Gigoteuse non rembourrée | 0,6                | 1,2         | 0,03          | 0,0216      |

## Fin de vie

La modélisation de la fin de vie de l'habillement s'applique à l'identique aux linges de maison et aux accessoires. Les données de Refashion ne révèlent pas de différence marquante entre les vêtements, les accessoires textiles et les linges de maison pour leurs flux en fin de vie : les linges de maison sont par exemple exportés pour réutilisation au même titre que les vêtements. Ce choix est conservateur.

## Durabilité

La durabilité extrinsèque des linges de maison et des accessoires est en cours de définition : la structure de la note est proposée, mais plusieurs paramètres sont encore à arrêter lors de la consultation.

### Constat

Les volumes mis sur le marché augmentent alors que la durée de vie effective des produits baisse. Entre 2017 et 2025, le nombre de pièces de linge de maison mises sur le marché passe de l'indice 100 à 166, contre 100 à 127 pour l'ensemble des articles TLC (source : [filières REP, ADEME](https://filieres-rep.ademe.fr/filieres-REP/filiere-TLC)).

### Structure de la note de durabilité extrinsèque

La note de durabilité se compose de deux critères pondérés à parts égales :

* **Incitation à la réparation (50 %)** : existence d'un service de réparation et coût de la réparation. Le coût de réparation par catégorie est proposé dans le tableau ci-dessous ; sa définition reste à finaliser.
* **Largeur de gamme (50 %)** : le périmètre de la largeur de gamme et ses seuils sont à définir.

### Segments de marché proposés

La largeur de gamme se mesure par segment de marché. Plusieurs découpages sont soumis à la consultation.

|                             | Option 1                                                             | Option 2                                                                            | Option 3                                                 |
| --------------------------- | -------------------------------------------------------------------- | ----------------------------------------------------------------------------------- | -------------------------------------------------------- |
| Linges de maison            | 1 segment : tous les produits textiles du segment linge de maison    | 2 segments : linge de lit et de bain, linge de table                                | 3 segments : linge de lit, linge de bain, linge de table |
| Accessoires et puériculture | 1 segment : tous les produits textiles du segment accessoire textile | 4 segments identiques à ceux de l'habillement : vêtement femme, enfant, homme, bébé |                                                          |

Pour les accessoires, une taille est comptabilisée par référence. Pour les linges de maison, la question de comptabiliser par déclinaison de taille reste ouverte.

### Prix et coût de réparation par défaut

Le coût de réparation provient du Fonds réemploi-réutilisation et réparation de la filière TLC (2022). Il est de 9 € pour tous les accessoires et pour la gigoteuse.

| Catégorie                      | Prix par défaut (€) | Coût de réparation (€) |
| ------------------------------ | ------------------- | ---------------------- |
| Taie d'oreiller                | 5                   | 14                     |
| Housse de protection           | 30                  | 14                     |
| Drap                           | 14                  | 14                     |
| Housse de couette              | 25                  | 14                     |
| Couverture                     | 30                  | 20                     |
| Serviette                      | 10                  | 12                     |
| Peignoir                       | 20                  | 12                     |
| Tapis                          | 8                   | 12                     |
| Gant de toilette               | 2                   | 12                     |
| Nappe                          | 18                  | 20                     |
| Serviette de table             | 6                   | 20                     |
| Torchon                        | 3                   | 5                      |
| Serpillère                     | 5                   | 5                      |
| Tablier                        | 10                  | 15                     |
| Gant de cuisine                | 7                   | 12                     |
| Gigoteuse non rembourrée       | 20                  | 9                      |
| Bonnet                         | 10                  | 9                      |
| Casquette                      | 10                  | 9                      |
| Voile                          | 10                  | 9                      |
| Bandeau                        | 10                  | 9                      |
| Écharpe                        | 15                  | 9                      |
| Cravate et accessoires formels | 10                  | 9                      |
| Gants et moufles               | 5                   | 9                      |
| Ceinture                       | 10                  | 9                      |
| Tote bag                       | 5                   | 9                      |

## Sources

* Norme BP X30-323-24 : nombre de lavages, séchage, repassage et confection des linges de maison.
* Cadre PEFCR Apparel & Footwear : hypothèses d'utilisation et volume des accessoires.
* Contributions des participants aux ateliers de septembre 2026 : paramètres de confection des accessoires.
* Données Refashion : flux de fin de vie.
* Fonds réemploi-réutilisation et réparation de la filière TLC (2022) : coût de la réparation.
* [Filières REP, ADEME](https://filieres-rep.ademe.fr/filieres-REP/filiere-TLC) : mises sur le marché de la filière TLC.
* Webinaire méthodologique ADEME du 26 novembre 2026 et tableur de modélisation associé.
