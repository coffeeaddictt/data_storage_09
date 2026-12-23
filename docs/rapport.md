# Projet Data Storage Systems — Plateforme de données du cinéma indépendant (groupe 09)

Cinéma indépendant : un siège (Paris) et trois sites (Nancy, Metz, Reims). Opération groupée : carte d'abonnement et séances spéciales communes. Pic de trafic : avant-premières. Données reçues : 20 820 lignes de spectateurs, 7 519 séances, 378 708 billets. Dépôt GitHub : *(à compléter : lien)*. Membres : *(à compléter)*.

## Valeurs de contrôle
Calculées dans la base Oracle (requêtes en annexe A) et recalculées indépendamment en Python depuis les CSV : les neuf valeurs sont identiques (`evidence/verification_controles.txt`).

| Valeur | Résultat | Remarque |
|---|---|---|
| C1 personnes distinctes | **20 732** | 20 820 lignes − 88 doublons d'e-mail ; les 44 lignes sans e-mail comptent chacune pour une personne |
| C2 opérations non valides | **480** | séance inconnue 301 · montant négatif 77 · passé après le début de la séance 102 |
| C3 valides confirmées | **348 539** | |
| C4 jour record | **2026-02-11, 16 042 opérations valides** | 14 737 si l'on ne compte que les confirmées |
| C5 chiffre d'affaires par site | **Metz 3 376 836 · Reims 2 341 345 · Nancy 1 593 780** | valides confirmées |
| C6 personnes sur au moins 2 sites | **12 469** | opérations valides ; 11 958 si l'on ne compte que les confirmées |
| C7 séances en sur-réservation | **20** | |
| C8 groupes engageant au moins 2 sites | **1 522** | sur 2 169 groupes |
| C9 places confirmées par catégorie | **VF 170 508 · VO 170 063 · avant-première 169 497 · ciné-club 173 336 · jeune public 175 205** | |

Deux définitions du sujet laissent un doute : C4 et C6 parlent d'opérations « valides » (sans « confirmées »). Nous avons pris la lecture littérale et affichons l'autre valeur à côté.

## L1 · Modèle
| Décision | Mesure ou résultat |
|---|---|
| 16 règles de gestion, 4 tables issues des CSV reçus plus `FILMS`, `PROGRAMMATION`, `SPECTATEURS_DOUBLONS` | contraintes nommées sur chaque table (`PK_`, `FK_`, `CK_`, `NN_`, `UQ_`) |
| Association ternaire porteuse `PROGRAMMATION` (film, cinéma, séance, `tarif_special`) ; réflexive `CINEMAS.id_siege` ; spécialisation siège / site | schéma entité-association et schéma relationnel : `docs/L1_modele.md` |
| Défauts traités sans rien perdre : doublons fusionnés avec trace, billets invalides rejetés avec motif | bilan du chargement : 378 708 lignes = 378 228 billets + 480 rejets, 0 perdu sans trace |

Justification. Les doublons d'e-mail sont fusionnés vers l'identifiant le plus petit, et leurs 825 billets sont rattachés à la personne conservée : supprimer ces spectateurs aurait supprimé des ventes valides. Un rejet est tracé dans `REJETS_BILLETS` avec son motif plutôt que bloqué par une contrainte, pour pouvoir compter C2.

## L2 · Chargement et requêtes
| Décision | Résultat |
|---|---|
| SQL*Loader vers des tables texte `STG_*`, puis transformation SQL | 20 820 + 7 519 + 378 708 lignes lues, 0 erreur de lecture |
| 10 requêtes métier avec énoncé et résultat (`evidence/L2d_requetes.txt`) | jointure externe R2, HAVING R3, sous-requête corrélée R4, division R5 (3 459 spectateurs sur les 3 sites), fenêtrage R6 et R10, hiérarchique R9, sur-réservations R8 |

## L3 · Normalisation
Le fichier à plat (une ligne par billet avec usager et séance, 25 colonnes, 378 228 lignes) est exporté. Les dépendances id_spectateur → usager, id_seance → séance, cinema_id → cinéma, e-mail → id_spectateur et (nb_places, prix) → montant sont vérifiées sur les données : 0 violation chacune. La décomposition en 3NF donne le schéma de L1. **Dénormalisation assumée : `BILLETS.montant`**, dérivable de nb_places × prix. Elle conserve le prix payé si le tarif change et réduit la lecture de 2 340 à 1 912 blocs (−18 %) pour la somme du chiffre d'affaires.

## L4 · Fiabilité
| Élément | Résultat |
|---|---|
| Trigger 1, journal d'audit `AUDIT_BILLETS` | INSERT, UPDATE et DELETE tracés (4 lignes dans la démonstration) |
| Trigger 2, capacité (trigger composé, verrou sur la séance) | insertion directe au-delà de la capacité refusée (ORA-20001) |
| Package `PKG_CINEMA.RESERVER_GROUPE`, tout ou rien | 2 sites : OK ; séance pleine : refus et 2 places avant comme après ; mono-site : refus |
| Anomalie de concurrence, deux sessions | sans protection : 12 places pour une capacité de 10 ; avec le verrou : 10, la seconde session attend 3,5 s puis est refusée |

Justification. Un trigger de ligne qui compte les places lève ORA-04091 ; le trigger composé note les séances touchées puis contrôle après l'instruction. Le verrou sur la ligne de la séance sérialise les sessions : la seconde recompte après le COMMIT de la première.

## L5 · Performance et sécurité
Blocs lus mesurés avec `GATHER_PLAN_STATISTICS` et `V$SQL` (`evidence/L5_performance.txt`).

| Requête lente | Optimisation | Blocs lus avant → après |
|---|---|---|
| Q1 recettes par site sur 10 jours | index couvrant `(date_billet, id_seance, statut, montant)` : lecture complète → parcours d'index | 2 393 → 155 |
| Q2 historique d'un spectateur | index `id_spectateur` | 2 349 → 116 |
| Q3 groupes multi-sites (C8) | index couvrant `(id_groupe, id_seance)` | 2 332 → 928 |
| Vue matérialisée `MV_CA_SITE_CATEGORIE` (CA par site et catégorie) | lecture de 15 lignes au lieu de 348 000 | 2 040 → 27 |

Sécurité (`evidence/L5c_preuves.txt`) : aucun compte applicatif n'a de droit sur les tables. `ROLE_DIRECTION` lit `V_BILLETS_STATS` (aucun identifiant de personne). `ROLE_CAISSE` lit nom et prénom mais jamais l'e-mail ni le téléphone, qui sont masqués (Data Redaction : `xxxx@example.org`, `06********`). `ROLE_SITE_NANCY` ne voit que les billets de Nancy (sécurité par ligne, VPD : 81 962 billets sur 378 228, 0 ligne d'un autre site). Les accès directs aux tables sont refusés (ORA-00942).

## L6 · Distribution
| Élément | Résultat |
|---|---|
| Fragmentation horizontale en 3 schémas (`CINEMA_NANCY`, `CINEMA_METZ`, `CINEMA_REIMS`) | séances par site de la séance, billets par fragmentation dérivée, spectateurs par site d'inscription |
| Liens et vues globales | totaux des fragments = siège (7 519 · 378 228 · 20 732), 0 billet dans deux fragments, C3 et C5 identiques à travers les liens |
| Panne de Metz et reprise | vue globale en erreur ; réponse partielle signalée (2 sites sur 3) ; Nancy continue d'écrire ; après reprise 3 sites sur 3 et la vente de la panne est comptée |
| Droit à l'effacement | `PRC_EFFACER_SPECTATEUR` anonymise le siège et les 3 fragments |
| MongoDB shardé, clé `{site_id, _id}` + zones | 21,6 % / 46,1 % / 32,3 % des documents par shard ; requête d'un site sur 1 seul shard |
| CAP / PACELC | `docs/L6_cap_pacelc.md` : ventes CP (PC/EC), agrégats multi-sites AP (PA/EL), MongoDB CP ou AP selon la lecture, Redis AP |

## L7 · NoSQL
MongoDB (recherche, recommandation : 3 466 → 5 documents examinés avec l'index composé) et Redis (compteur atomique : 2 000 tentatives sur 100 places donnent 100 acceptées et 1 900 refusées). Détail : `docs/L7_nosql.md`.

## Bonus objet-relationnel
Types `T_FILM` (méthodes `affichage` et `compare`) et `T_FILM_ENRICHI` (héritage, `affichage` redéfinie, `est_recommande`), table objet `FILMS_OBJ`, quatre requêtes qui appellent les méthodes (`evidence/L_bonus_objet.txt`).

## ADR
Les deux ADR suivent : ADR-01 (garantie de l'opération groupée) et ADR-02 (répartition entre les sites et clé de sharding).
