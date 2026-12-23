-- ============================================================
-- L5 (1/2) · Performance : trois requêtes lentes, plan et blocs lus AVANT / APRÈS
-- + vue matérialisée. Mesure : option GATHER_PLAN_STATISTICS puis
-- DBMS_XPLAN.DISPLAY_CURSOR(... 'ALLSTATS LAST') : colonne Buffers = blocs lus (lectures logiques),
-- et V$SQL (BUFFER_GETS, DISK_READS) pour le tableau de synthèse final.
-- Volume : 378 228 billets, 7 519 séances, 20 732 spectateurs.
-- ============================================================
SET DEFINE OFF SERVEROUTPUT OFF PAGESIZE 200 LINESIZE 200 FEEDBACK OFF
ALTER SESSION SET STATISTICS_LEVEL = ALL;

-- État de départ commun : on retire les index que la mesure « avant » ne doit pas avoir
DROP INDEX IF EXISTS IDX_BIL_SPEC;
DROP INDEX IF EXISTS IDX_BIL_GROUPE;
DROP INDEX IF EXISTS IDX_BIL_DATE;
DROP INDEX IF EXISTS IDX_BIL_GROUPE_SEA;
EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'BILLETS');
EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'SEANCES');
EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'SPECTATEURS');

PROMPT ############################################################
PROMPT # REQUETE LENTE 1 : recettes par site sur une fenetre de 10 jours
PROMPT # (BILLETS n'a aucun index sur date_billet)
PROMPT ############################################################
PROMPT ===== Q1 AVANT =====
SELECT /*+ gather_plan_statistics L5_Q1_AVANT */ c.ville AS site, COUNT(*) AS nb, SUM(b.montant) AS ca
FROM BILLETS b
JOIN SEANCES s ON s.id_seance = b.id_seance
JOIN CINEMAS c ON c.id_cinema = s.id_cinema
WHERE b.date_billet >= TIMESTAMP '2025-07-10 00:00:00' AND b.date_billet < TIMESTAMP '2025-07-20 00:00:00'
  AND b.statut = 'CONFIRMEE'
GROUP BY c.ville;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST'));

-- Optimisation : index couvrant (la requête n'a plus besoin de lire la table BILLETS)
CREATE INDEX IDX_BIL_DATE ON BILLETS(date_billet, id_seance, statut, montant);
EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'BILLETS');

PROMPT ===== Q1 APRES =====
SELECT /*+ gather_plan_statistics L5_Q1_APRES */ c.ville AS site, COUNT(*) AS nb, SUM(b.montant) AS ca
FROM BILLETS b
JOIN SEANCES s ON s.id_seance = b.id_seance
JOIN CINEMAS c ON c.id_cinema = s.id_cinema
WHERE b.date_billet >= TIMESTAMP '2025-07-10 00:00:00' AND b.date_billet < TIMESTAMP '2025-07-20 00:00:00'
  AND b.statut = 'CONFIRMEE'
GROUP BY c.ville;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST'));

PROMPT ############################################################
PROMPT # REQUETE LENTE 2 : historique d'un spectateur (billets, seance, site)
PROMPT # (pas d'index sur BILLETS.id_spectateur : lecture complete de la table)
PROMPT ############################################################
PROMPT ===== Q2 AVANT =====
SELECT /*+ gather_plan_statistics L5_Q2_AVANT */ COUNT(*) AS nb_billets, SUM(b.montant) AS total,
       COUNT(DISTINCT c.ville) AS nb_sites, TO_CHAR(MAX(b.date_billet),'YYYY-MM-DD') AS dernier_billet
FROM BILLETS b
JOIN SEANCES s ON s.id_seance = b.id_seance
JOIN CINEMAS c ON c.id_cinema = s.id_cinema
WHERE b.id_spectateur = 10919;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST'));

CREATE INDEX IDX_BIL_SPEC ON BILLETS(id_spectateur);
EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'BILLETS');

PROMPT ===== Q2 APRES =====
SELECT /*+ gather_plan_statistics L5_Q2_APRES */ COUNT(*) AS nb_billets, SUM(b.montant) AS total,
       COUNT(DISTINCT c.ville) AS nb_sites, TO_CHAR(MAX(b.date_billet),'YYYY-MM-DD') AS dernier_billet
FROM BILLETS b
JOIN SEANCES s ON s.id_seance = b.id_seance
JOIN CINEMAS c ON c.id_cinema = s.id_cinema
WHERE b.id_spectateur = 10919;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST'));

PROMPT ############################################################
PROMPT # REQUETE LENTE 3 : operations groupees multi-sites (valeur C8)
PROMPT # (id_groupe n'est pas indexe : lecture complete de BILLETS)
PROMPT ############################################################
PROMPT ===== Q3 AVANT =====
SELECT /*+ gather_plan_statistics L5_Q3_AVANT */ COUNT(*) AS groupes_multi_sites
FROM (SELECT b.id_groupe FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
      WHERE b.id_groupe IS NOT NULL
      GROUP BY b.id_groupe HAVING COUNT(DISTINCT s.id_cinema) >= 2);
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST'));

CREATE INDEX IDX_BIL_GROUPE_SEA ON BILLETS(id_groupe, id_seance);
EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'BILLETS');

PROMPT ===== Q3 APRES =====
SELECT /*+ gather_plan_statistics L5_Q3_APRES */ COUNT(*) AS groupes_multi_sites
FROM (SELECT b.id_groupe FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
      WHERE b.id_groupe IS NOT NULL
      GROUP BY b.id_groupe HAVING COUNT(DISTINCT s.id_cinema) >= 2);
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST'));

-- Index de jointure rétabli pour les autres scripts (identique à L1)
CREATE INDEX IDX_BIL_GROUPE ON BILLETS(id_groupe);

PROMPT ############################################################
PROMPT # VUE MATERIALISEE : chiffre d'affaires par site et categorie
PROMPT ############################################################
DROP MATERIALIZED VIEW IF EXISTS MV_CA_SITE_CATEGORIE;
CREATE MATERIALIZED VIEW MV_CA_SITE_CATEGORIE
  BUILD IMMEDIATE REFRESH COMPLETE ON DEMAND AS
SELECT c.ville AS site, s.categorie,
       COUNT(*) AS nb_billets, SUM(b.nb_places) AS places, SUM(b.montant) AS ca
FROM BILLETS b
JOIN SEANCES s ON s.id_seance = b.id_seance
JOIN CINEMAS c ON c.id_cinema = s.id_cinema
WHERE b.statut = 'CONFIRMEE'
GROUP BY c.ville, s.categorie;

PROMPT ===== MV AVANT : requete sur les tables de base =====
SELECT /*+ gather_plan_statistics L5_MV_AVANT */ c.ville AS site, s.categorie, SUM(b.montant) AS ca
FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance JOIN CINEMAS c ON c.id_cinema = s.id_cinema
WHERE b.statut = 'CONFIRMEE'
GROUP BY c.ville, s.categorie ORDER BY 1, 2;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST'));
PROMPT ===== MV APRES : meme resultat lu dans la vue materialisee =====
SELECT /*+ gather_plan_statistics L5_MV_APRES */ site, categorie, ca FROM MV_CA_SITE_CATEGORIE ORDER BY 1, 2;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST'));

PROMPT ############################################################
PROMPT # MESURE COMPLEMENTAIRE (denormalisation de BILLETS.montant, voir L3)
PROMPT ############################################################
SELECT /*+ gather_plan_statistics L5_DENORM_MONTANT_STOCKE */ SUM(montant) AS ca_total FROM BILLETS WHERE statut = 'CONFIRMEE';
SELECT /*+ gather_plan_statistics L5_DENORM_MONTANT_RECALCULE */ SUM(b.nb_places * s.prix_unitaire) AS ca_total
FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance WHERE b.statut = 'CONFIRMEE';

PROMPT ############################################################
PROMPT # SYNTHESE DES MESURES (V$SQL) : blocs lus = BUFFER_GETS
PROMPT ############################################################
COLUMN site FORMAT A8
COLUMN mesure FORMAT A34
COLUMN blocs_lus FORMAT 999,999,999
COLUMN lectures_disque FORMAT 999,999,999
COLUMN temps_ms FORMAT 999,999.9
SELECT REGEXP_SUBSTR(sql_text, 'L5_[A-Z0-9_]+') AS mesure,
       MAX(buffer_gets) AS blocs_lus, MAX(disk_reads) AS lectures_disque,
       ROUND(MAX(elapsed_time)/1000, 1) AS temps_ms
FROM v$sql
WHERE sql_text LIKE '%gather_plan_statistics L5_%' AND sql_text NOT LIKE '%v$sql%'
  AND parsing_schema_name = USER
GROUP BY REGEXP_SUBSTR(sql_text, 'L5_[A-Z0-9_]+')
ORDER BY 1;
