#!/usr/bin/env bash
# ============================================================
# Exécute tout le projet, dans l'ordre, sur le conteneur Oracle du kit du cours.
# Prérequis : conteneur Oracle démarré (oracle-bdd, service FREEPDB1) ; mot de passe SYS = oracle
#             (variable SYSTEM_PWD pour un autre mot de passe) ; cluster MongoDB shardé du kit
#             (mongos sur localhost:27021) ; mongosh, python3 et docker installés sur la machine.
# Usage     : bash scripts/run_all.sh        (les traces sont écrites dans evidence/)
# Durée     : environ 2 minutes.
# ============================================================
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/lib.sh
mkdir -p evidence

push_repo
run_sql sys/$SYSTEM_PWD sql/00_setup_system.sql
C=cinema/cinema

# L1 · modèle
run_sql $C sql/L1_schema.sql                 L1_schema.txt
# L2 · chargement des CSV (SQL*Loader), défauts, C1-C9, requêtes
run_sql $C sql/L2a_staging.sql
for c in cinemas spectateurs seances billets; do run_sqlldr $c.ctl; done
run_sql $C sql/L2b_load.sql                  L2b_load.txt
run_sql $C sql/L2c_controles.sql             L2c_controles.txt
run_sql $C sql/C_controles_bruts.sql         C_controles_bruts.txt
run_sql $C sql/L2d_requetes.sql              L2d_requetes.txt
# L3 · normalisation
run_sql $C sql/L3_normalisation.sql          L3_normalisation.txt
run_sql $C sql/L3b_export_plat.sql
# L4 · fiabilité
run_sql $C sql/L4_fiabilite.sql              L4_fiabilite.txt
bash scripts/demo_concurrence.sh
# L5 · performance et sécurité
run_sql $C sql/L5_performance.sql            L5_performance.txt
# L6 · distribution (fragments, liens, vues globales, panne et reprise)
run_sql $C sql/L6_distribution.sql           L6_distribution.txt
bash scripts/demo_panne.sh
run_sql $C sql/L6c_rgpd_effacement.sql      L6c_rgpd_effacement.txt
# L5 (suite) · sécurité : rôles, VPD, masquage, preuves par compte
run_sql $C sql/L5b_securite.sql              L5b_securite.txt
run_sql $C sql/L5c_preuves.sql               L5c_preuves.txt
# Bonus objet-relationnel
run_sql $C sql/L_bonus_objet.sql             L_bonus_objet.txt
# Vérification indépendante de C1-C9 (recalcul Python depuis les CSV)
python3 scripts/verifier_controles.py
# L6 (MongoDB shardé) et L7 (MongoDB, Redis)
python3 mongo/generer_seances.py
mongosh mongodb://localhost:27021 --quiet --eval "globalThis.FICHIER='$PWD/evidence/seances_enrichies.json'" \
        --file mongo/L6_sharding.js | tee evidence/L6_mongo_sharding.txt
mongosh mongodb://localhost:27021 --quiet --file mongo/L7_mongodb.js | tee evidence/L7_mongodb.txt
bash redis/L7_redis.sh
echo "=== termine : toutes les etapes se sont executees sans erreur ==="
