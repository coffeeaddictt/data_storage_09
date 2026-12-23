#!/usr/bin/env bash
# ============================================================
# L6 · Panne d'un site et reprise.
# Le site de Metz est rendu indisponible en verrouillant son compte (les liens du siège
# vers CINEMA_METZ échouent), puis rétabli. Un site vivant (Nancy) continue d'écrire.
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."
source scripts/lib.sh
OUT=evidence/L6b_panne_reprise.txt
sq() { docker exec -i -e NLS_LANG=.AL32UTF8 "$ORACLE_CONTAINER" sqlplus -s "$1@$ORACLE_SERVICE" ; }
sys_q() { printf '%s\nEXIT\n' "$1" | docker exec -i "$ORACLE_CONTAINER" sqlplus -s "sys/$SYSTEM_PWD@$ORACLE_SERVICE as sysdba"; }
HQ=cinema/cinema
Q() { printf 'SET SERVEROUTPUT ON FEEDBACK OFF PAGESIZE 0 HEADING OFF LINESIZE 180\n%s\nEXIT\n' "$1" | sq "${2:-$HQ}"; }
{
echo "################ 0. OUTILS ################"
printf '@%s/sql/L6b_panne_outils.sql\nEXIT\n' "$REMOTE_DIR" | sq $HQ
echo "################ 1. ETAT NORMAL ################"
Q "EXEC PRC_ETAT_SITES"
Q "SELECT 'billets confirmes via la vue globale = '||COUNT(*) FROM v_billets_global WHERE statut='CONFIRMEE';"

echo; echo "################ 2. PANNE : le site de Metz devient indisponible ################"
sys_q "ALTER USER cinema_metz ACCOUNT LOCK;"
echo "-- requete globale classique (echoue : un fragment est injoignable) :"
Q "SELECT COUNT(*) FROM v_billets_global WHERE statut='CONFIRMEE';" | grep -E "ORA-" | head -3
echo "-- requete tolerante a la panne (reponse partielle signalee) :"
Q "EXEC PRC_ETAT_SITES"
echo "-- le site de Nancy continue d'enregistrer des ventes pendant la panne de Metz :"
Q "INSERT INTO billets@lnk_nancy (id_billet, id_spectateur, id_seance, date_billet, nb_places, montant, statut)
   SELECT 9000001, 1, MIN(id_seance), TIMESTAMP '2026-01-01 10:00:00', 1, 6, 'CONFIRMEE' FROM seances@lnk_nancy;
COMMIT;
SELECT 'billet ajoute a Nancy pendant la panne : ' || COUNT(*) FROM billets@lnk_nancy WHERE id_billet = 9000001;"

echo; echo "################ 3. REPRISE : le site de Metz revient ################"
sys_q "ALTER USER cinema_metz ACCOUNT UNLOCK;"
Q "EXEC PRC_ETAT_SITES"
Q "SELECT 'billets confirmes via la vue globale apres reprise = '||COUNT(*)||' (348539 au depart + 1 vente de la panne)' FROM v_billets_global WHERE statut='CONFIRMEE';"

echo; echo "################ 4. NETTOYAGE (la vente de demonstration est retiree) ################"
Q "DELETE FROM billets@lnk_nancy WHERE id_billet = 9000001;
COMMIT;
SELECT 'billets confirmes via la vue globale = '||COUNT(*) FROM v_billets_global WHERE statut='CONFIRMEE';"
} 2>&1 | tee "$OUT"
