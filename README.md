# Projet Data Storage Systems — Groupe 09 · Cinéma indépendant (Nancy, Metz, Reims)

Plateforme de données d'un cinéma indépendant multi-sites : Oracle (modèle, fiabilité, performance, sécurité, distribution par schémas), MongoDB shardé et Redis. Toutes les mesures du rapport viennent de ce dépôt.

## Lancer tout le projet
Prérequis : le kit du cours démarré (conteneur Oracle `oracle-bdd`, service `FREEPDB1`, mot de passe SYS `oracle` ; cluster MongoDB shardé avec mongos sur `localhost:27021`), plus `docker`, `mongosh` et `python3` (bibliothèque standard seulement).

```bash
bash scripts/run_all.sh        # environ 70 secondes ; arrêt à la première erreur ; traces dans evidence/
```
Le journal `evidence/run_all.log` contient volontairement deux lignes `ORA-28000 / ORA-02063` : c'est la panne simulée du site de Metz (L6).
Variables : `SYSTEM_PWD` (mot de passe SYS), `ORACLE_CONTAINER` (nom du conteneur).

## Ordre des scripts
| Étape | Fichier | Livrable |
|---|---|---|
| 0 | `sql/00_setup_system.sql` (SYS) | comptes `CINEMA`, `CINEMA_NANCY/METZ/REIMS`, comptes de test |
| L1 | `sql/L1_schema.sql` | modèle, contraintes nommées (`docs/L1_modele.md`) |
| L2 | `sql/L2a_staging.sql`, `sql/ctl/*.ctl` (SQL*Loader), `L2b_load.sql`, `L2c_controles.sql`, `L2d_requetes.sql` | chargement, C1 à C9, R1 à R10 |
| L3 | `sql/L3_normalisation.sql`, `L3b_export_plat.sql` | fichier à plat, dépendances, 3NF |
| L4 | `sql/L4_fiabilite.sql`, `scripts/demo_concurrence.sh` | triggers, package, deux sessions |
| L5 | `sql/L5_performance.sql`, `L5b_securite.sql`, `L5c_preuves.sql` | plans et blocs lus, rôles, VPD, masquage |
| L6 | `sql/L6_distribution.sql`, `scripts/demo_panne.sh`, `sql/L6c_rgpd_effacement.sql`, `mongo/L6_sharding.js` | fragments, liens, panne, effacement, sharding |
| Bonus | `sql/L_bonus_objet.sql` | objet-relationnel |
| Contrôle | `scripts/verifier_controles.py` | recalcul indépendant de C1 à C9 |
| L7 | `mongo/L7_mongodb.js`, `redis/L7_redis.sh` | MongoDB et Redis |
| L8 | `docs/L8_ADR.md` | deux ADR |
| Captures | `scripts/generer_captures.py` | annexes du rapport (`docs/captures/`) |

## Valeurs de contrôle
C1 20 732 · C2 480 (SEANCE_INCONNUE 301, MONTANT_NEGATIF 77, DATE_APRES_DEBUT 102) · C3 348 539 · C4 2026-02-11 (16 042) · C5 Metz 3 376 836, Nancy 1 593 780, Reims 2 341 345 · C6 12 469 · C7 20 · C8 1 522 · C9 VF 170 508, VO 170 063, avant-première 169 497, ciné-club 173 336, jeune public 175 205. Détail et comparaison avec un recalcul Python : `evidence/verification_controles.txt`.

## Documents
`docs/rapport.md` (rapport), `docs/L8_ADR.md`, `docs/L6_cap_pacelc.md`, `docs/L7_nosql.md`, `docs/journal_de_bord.md`, `docs/declaration_IA.md`, `docs/captures_a_faire.md`. PDF du rapport : `python3 docs/build_rapport.py` (weasyprint et markdown2).

## Équipe et dépôt
Chaque membre commit sous son propre compte GitHub, sur son propre travail ; le dépôt est partagé avec l'enseignante.
