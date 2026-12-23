# L1 · Modèle — Cinéma indépendant multi-sites (groupe 09)

## Règles de gestion (16)
| N° | Règle | Où elle est appliquée |
|---|---|---|
| RG01 | Un cinéma est un « siège » ou un « site » | `CK_CINEMA_ROLE` |
| RG02 | Un seul siège (Paris) ; chaque site est rattaché au siège (association réflexive) | `FK_CINEMA_SIEGE`, `CK_CINEMA_SIEGE` |
| RG03 | Les sites sont Nancy, Metz, Reims | données `cinemas.csv` |
| RG04 | Un spectateur est inscrit dans un cinéma du réseau | `FK_SPEC_CINEMA` |
| RG05 | Une personne = un e-mail unique après minuscules et suppression des espaces | `UQ_SPEC_EMAIL`, `CK_SPEC_EMAIL`, fusion à `L2b_load.sql` |
| RG06 | Une séance appartient à un seul cinéma ; capacité > 0 | `FK_SEA_CINEMA`, `CK_SEA_CAPA` |
| RG07 | Prix unitaire > 0, durée > 0 | `CK_SEA_PRIX`, `CK_SEA_DUREE` |
| RG08 | Cinq catégories de séance | `CK_SEA_CATEG` |
| RG09 | Un billet est valide s'il est passé avant ou au début de la séance | rejet tracé au chargement ; package L4 |
| RG10 | Montant >= 0, places > 0 | `CK_BIL_MONTANT`, `CK_BIL_PLACES` |
| RG11 | Statut CONFIRMEE ou ANNULEE | `CK_BIL_STATUT` |
| RG12 | Une opération groupée créée par le package engage au moins 2 sites (les données reçues contiennent 647 groupes mono-site, conservés) | `PKG_CINEMA.RESERVER_GROUPE` |
| RG13 | Les places confirmées d'une séance ne dépassent pas la capacité pour toute nouvelle opération (20 séances reçues déjà sur-réservées, conservées) | `TRG_CHECK_CAPACITE` |
| RG14 | Spectateur sans e-mail : e-mail généré ; doublon d'e-mail : fusion tracée | `SPECTATEURS_DOUBLONS` |
| RG15 | Un film est programmé dans un cinéma sur une séance (ternaire porteuse) | `PROGRAMMATION`, `UQ_PROG_SEA` |
| RG16 | Durée d'un film > 0 | `CK_FILM_DUREE` |

## Schéma entité-association
![Schéma entité-association](L1_schema_EA.png)

- Association **ternaire porteuse** : PROGRAMMER (FILM, CINEMA, SEANCE) porte `tarif_special`.
- Association **réflexive** : RATTACHE (un site dépend du siège) ; spécialisation siège / site portée par `role`.
- Association binaire **porteuse** : RESERVER (SPECTATEUR, SEANCE) porte `date_billet`, `nb_places`, `montant`, `statut`, `id_groupe` ; elle devient la table `BILLETS`.

## Schéma relationnel
```
CINEMAS(id_cinema PK, nom, ville, role, #id_siege -> CINEMAS)
SPECTATEURS(id_spectateur PK, nom, prenom, email UNIQUE, telephone, ville, #id_cinema -> CINEMAS, date_inscription)
SPECTATEURS_DOUBLONS(id_spectateur_source PK, #id_spectateur_retenu -> SPECTATEURS, email_normalise)
SEANCES(id_seance PK, libelle, categorie, #id_cinema -> CINEMAS, debut, duree_minutes, capacite, prix_unitaire)
BILLETS(id_billet PK, #id_spectateur -> SPECTATEURS, #id_seance -> SEANCES, date_billet, nb_places, montant, statut, id_groupe)
REJETS_BILLETS(id_rejet PK, id_billet_src, motif, ligne_csv, date_rejet)
FILMS(id_film PK, titre, realisateur, duree_minutes, synopsis, UNIQUE(titre, realisateur))
PROGRAMMATION(id_prog PK, #id_film -> FILMS, #id_cinema -> CINEMAS, #id_seance -> SEANCES UNIQUE, tarif_special)
```
Script de création avec contraintes nommées : `sql/L1_schema.sql`.

## Défauts trouvés dans les données et traitement
| Défaut | Nombre | Traitement | Justification |
|---|---|---|---|
| E-mails vides | 44 | e-mail généré `spectateur_<id>@inconnu.local`, une personne par ligne | RG14, la définition du sujet compte une ligne sans e-mail comme une personne |
| E-mails avec espaces ou majuscules | 46 et 88 | normalisation `LOWER(TRIM())` | RG05 |
| Doublons d'e-mail après normalisation | 88 lignes | fusion vers la plus petite id, table `SPECTATEURS_DOUBLONS` ; leurs 825 billets sont rattachés à la personne conservée | rien n'est perdu sans trace ; C1 = 20 732 |
| Billets sur une séance inconnue | 301 | rejet tracé `SEANCE_INCONNUE` | opération non valide (C2) |
| Montants négatifs | 77 | rejet tracé `MONTANT_NEGATIF` | contrainte `CK_BIL_MONTANT` |
| Billets passés après le début de la séance | 102 | rejet tracé `DATE_APRES_DEBUT` | RG09 |
| Groupes mono-site | 647 sur 2 169 | conservés, comptés par C8 | donnée valide, règle RG12 limitée aux nouvelles opérations |
| Séances en sur-réservation | 20 | conservées, comptées par C7 | la règle RG13 protège les nouvelles opérations |
