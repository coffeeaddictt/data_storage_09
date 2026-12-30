# Valeurs de contrôle C1 à C9 — groupe 09, cinéma indépendant (Nancy, Metz, Reims)

Calculées trois fois, par trois chemins indépendants, sur les fichiers reçus (`data/*.csv`) :

| Chemin | Script | Trace |
|---|---|---|
| 1. Requêtes sur le modèle chargé (`SPECTATEURS`, `BILLETS`, `REJETS_BILLETS`, `SEANCES`, `CINEMAS`) | `sql/L2c_controles.sql` | `evidence/L2c_controles.txt`, captures `docs/captures/C1.png` à `C9.png` |
| 2. Requêtes sur les lignes brutes des CSV (`STG_*`, tout en texte, aucun nettoyage), comparées au chemin 1 ; le script s'arrête en erreur `ORA-20090` si une valeur diffère | `sql/C_controles_bruts.sql` | `evidence/C_controles_bruts.txt` |
| 3. Recalcul en Python depuis les CSV, sans Oracle, comparé à la base | `scripts/verifier_controles.py` | `evidence/verification_controles.txt` |

## Définitions appliquées (celles du sujet)
- **Opération valide** : sa séance existe, son montant est ≥ 0, sa date est ≤ au début de la séance.
- **Site d'une opération** : le cinéma de sa séance.
- **Même personne** : même e-mail après mise en minuscules et suppression des espaces ; une ligne sans e-mail compte pour une personne.

## Tableau des valeurs

| Valeur | Ce qu'elle mesure | Résultat | Requête |
|---|---|---|---|
| C1 | personnes distinctes | **20 732** | `SELECT COUNT(*) FROM SPECTATEURS` |
| C2 | opérations non valides, par motif | **480** : séance inconnue 301 · montant négatif 77 · passée après le début 102 | `REJETS_BILLETS` groupé par `motif` |
| C3 | opérations valides confirmées | **348 539** | `BILLETS WHERE statut = 'CONFIRMEE'` |
| C4 | jour du plus grand nombre d'opérations valides | **2026-02-11 : 16 042** | `BILLETS` groupé par `TRUNC(date_billet)` |
| C5 | chiffre d'affaires par site (valides confirmées) | **Metz 3 376 836 · Reims 2 341 345 · Nancy 1 593 780** | `BILLETS ⋈ SEANCES ⋈ CINEMAS`, somme de `montant` |
| C6 | personnes ayant des opérations valides sur au moins deux sites | **12 469** | `HAVING COUNT(DISTINCT id_cinema) >= 2` |
| C7 | séances en sur-réservation | **20** | places confirmées > `capacite` |
| C8 | opérations groupées dont les opérations valides engagent au moins deux sites | **1 522** (sur 2 169 `id_groupe`) | `HAVING COUNT(DISTINCT id_cinema) >= 2` par `id_groupe` |
| C9 | places confirmées par catégorie | **VF 170 508 · VO 170 063 · avant-première 169 497 · ciné-club 173 336 · jeune public 175 205** | somme de `nb_places` par `categorie` |

Les requêtes complètes sont dans `sql/L2c_controles.sql` (annexe A du rapport).

## Points d'interprétation et ce qui les tranche
| Point | Choix | Vérification |
|---|---|---|
| C1 : « suppression des espaces » = bords seulement, ou tous les blancs ? | tous les blancs dans le chemin 2, bords dans les chemins 1 et 3 | aucun e-mail n'a de blanc intérieur : les deux lectures donnent 20 732 (`C_controles_bruts.sql`, section C1) |
| C1 : 44 lignes sans e-mail | une personne par ligne (e-mail généré `spectateur_<id>@inconnu.local`) | 20 820 lignes = 20 732 personnes + 88 doublons fusionnés |
| C2 : une opération qui cumule deux défauts | comptée une fois, sous le premier motif dans l'ordre séance inconnue → montant négatif → date | nombre de cumuls affiché par `C_controles_bruts.sql` ; le total 480 ne dépend pas de l'ordre |
| C4 et C6 : « valides » sans « confirmées » | lecture littérale : annulées comprises | variantes confirmées seulement affichées par `L2c_controles.sql` : C4 = 14 737 le même jour, C6 = 11 958 |
| C4 : ex aequo possible | non : les trois premiers jours sont affichés | `C_controles_bruts.sql`, section C4 |
| C6 et doublons d'e-mail | les 825 billets des 88 doublons sont rattachés à la personne conservée | le chemin 2 travaille sur l'e-mail brut normalisé, sans la fusion, et trouve la même valeur |
| C7 et C8 : données reçues | conservées telles quelles (20 séances déjà sur-réservées, 647 groupes mono-site) | règles RG12 et RG13 appliquées aux nouvelles opérations seulement (L4) |

## Rapprochement des volumes
| Fichier | Lignes | Réparties en |
|---|---|---|
| `billets.csv` | 378 708 | 378 228 opérations valides (`BILLETS`) + 480 rejets tracés (`REJETS_BILLETS`) |
| `spectateurs.csv` | 20 820 | 20 732 personnes (`SPECTATEURS`) + 88 doublons (`SPECTATEURS_DOUBLONS`) |
| `seances.csv` | 7 519 | 7 519 séances (Nancy 1 621, Metz 3 467, Reims 2 431) |

Les valeurs C3 et C5 sont aussi recalculées à travers les liens et les vues globales des trois fragments (L6, `evidence/L6_distribution.txt`) : identiques.
