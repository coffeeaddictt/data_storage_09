#!/usr/bin/env bash
# ============================================================
# L4 · Anomalie de concurrence reproduite avec DEUX sessions sqlplus simultanées.
# Phase 1 (sans protection)  : le trigger TRG_CHECK_CAPACITE est désactivé -> sur-réservation.
# Phase 2 (avec protection)  : le trigger (verrou sur la ligne SEANCES) est actif -> une session est refusée.
# Les deux phases utilisent exactement le même code client.
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."
source scripts/lib.sh
OUT=evidence/L4b_concurrence.txt
sq() { docker exec -i -e NLS_LANG=.AL32UTF8 "$ORACLE_CONTAINER" sqlplus -s "cinema/cinema@$ORACLE_SERVICE" "$@"; }
total() { printf 'SET HEADING OFF FEEDBACK OFF\nSELECT '"'"'places confirmees = '"'"'||SUM(nb_places)||'"'"' pour une capacite de 10'"'"' FROM BILLETS WHERE id_seance = 900010 AND statut = '"'"'CONFIRMEE'"'"';\nEXIT\n' | sq; }
{
echo "################ PREPARATION ################"
printf '@%s/sql/L4b_prepare.sql\nEXIT\n' "$REMOTE_DIR" | sq

echo; echo "################ PHASE 1 : SANS PROTECTION (trigger desactive) ################"
printf 'ALTER TRIGGER TRG_CHECK_CAPACITE DISABLE;\nEXIT\n' | sq >/dev/null
printf '@%s/sql/L4b_session.sql 11 SESSION_A 3 4\n' "$REMOTE_DIR" | sq > /tmp/sessA.txt &
sleep 0.5
printf '@%s/sql/L4b_session.sql 12 SESSION_B 3 0\n' "$REMOTE_DIR" | sq > /tmp/sessB.txt &
wait
cat /tmp/sessA.txt /tmp/sessB.txt | sort -s -k1,1 | grep -v '^$'
total
echo ">>> ANOMALIE : les deux sessions ont lu 'il reste 2 places' puis inséré -> sur-réservation."

echo; echo "################ PHASE 2 : AVEC PROTECTION (trigger actif, verrou sur la séance) ################"
printf 'DELETE FROM BILLETS WHERE id_seance = 900010 AND id_spectateur IN (11,12);\nCOMMIT;\nALTER TRIGGER TRG_CHECK_CAPACITE ENABLE;\nEXIT\n' | sq >/dev/null
printf '@%s/sql/L4b_session.sql 11 SESSION_A 3 4\n' "$REMOTE_DIR" | sq > /tmp/sessA.txt &
sleep 0.5
printf '@%s/sql/L4b_session.sql 12 SESSION_B 3 0\n' "$REMOTE_DIR" | sq > /tmp/sessB.txt &
wait
cat /tmp/sessA.txt /tmp/sessB.txt | sort -s -k1,1 | grep -v '^$'
total
echo ">>> CORRECTION : la seconde insertion attend le COMMIT de la première (verrou), recompte, puis est refusée."

printf '@%s/sql/L4b_cleanup.sql\nEXIT\n' "$REMOTE_DIR" | sq
} 2>&1 | tee "$OUT"
