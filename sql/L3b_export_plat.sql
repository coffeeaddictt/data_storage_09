-- ============================================================
-- L3b · Export du fichier « à plat » (une ligne par billet, avec usager et séance)
--  - evidence/billets_a_plat.csv        : fichier complet (378 228 lignes, non versionné)
--  - docs/billets_a_plat_extrait.csv    : 200 premières lignes (versionné)
-- ============================================================
ALTER SESSION SET NLS_DATE_FORMAT = 'YYYY-MM-DD' NLS_TIMESTAMP_FORMAT = 'YYYY-MM-DD HH24:MI:SS';
SET MARKUP CSV ON QUOTE ON
SET FEEDBACK OFF PAGESIZE 0 TERMOUT OFF LINESIZE 4000 TRIMSPOOL ON
SPOOL /tmp/projet9/evidence/billets_a_plat.csv
SELECT * FROM V_BILLETS_PLAT ORDER BY id_billet;
SPOOL OFF
SPOOL /tmp/projet9/docs/billets_a_plat_extrait.csv
SELECT * FROM V_BILLETS_PLAT ORDER BY id_billet FETCH FIRST 200 ROWS ONLY;
SPOOL OFF
SET MARKUP CSV OFF
SET TERMOUT ON FEEDBACK ON PAGESIZE 100
PROMPT L3b : fichier a plat exporte.
