-- ============================================================
-- L6 (1/2) · Distribution : fragmentation par site avec plusieurs schémas,
-- liens de base de données et vues globales au siège.
-- Schémas : CINEMA (siège, vues globales) · CINEMA_NANCY · CINEMA_METZ · CINEMA_REIMS
-- Fragmentation horizontale :
--   SEANCES      : par site de la séance (id_cinema)
--   BILLETS      : fragmentation dérivée : le site d'un billet est celui de sa séance
--   SPECTATEURS  : par site d'inscription (id_cinema)
--   CINEMAS      : table de référence (4 lignes), conservée au siège
-- Les comptes CINEMA_* sont créés par 00_setup_system.sql.
-- ============================================================
SET DEFINE OFF FEEDBACK OFF PAGESIZE 100 LINESIZE 180 SERVEROUTPUT ON

-- Le masquage de L5b (Data Redaction) interdit de copier la table SPECTATEURS vers un autre schéma
-- (ORA-28081). On le suspend le temps de construire les fragments, puis on le réactive en fin de script.
BEGIN
  DBMS_REDACT.DISABLE_POLICY('CINEMA', 'SPECTATEURS', 'POL_MASQUE_CONTACT');
EXCEPTION WHEN OTHERS THEN NULL;     -- politique pas encore créée : rien à suspendre
END;
/

-- Droits de lecture donnés aux sites pour construire leur fragment (copie initiale)
GRANT SELECT ON SEANCES     TO cinema_nancy, cinema_metz, cinema_reims;
GRANT SELECT ON BILLETS     TO cinema_nancy, cinema_metz, cinema_reims;
GRANT SELECT ON SPECTATEURS TO cinema_nancy, cinema_metz, cinema_reims;

-- ---------------- Fragment NANCY (id_cinema = 2) ----------------
CONNECT cinema_nancy/nancy2026@//localhost:1521/FREEPDB1
DROP TABLE IF EXISTS BILLETS PURGE;
DROP TABLE IF EXISTS SEANCES CASCADE CONSTRAINTS PURGE;
DROP TABLE IF EXISTS SPECTATEURS CASCADE CONSTRAINTS PURGE;
CREATE TABLE SEANCES AS SELECT * FROM cinema.seances WHERE id_cinema = 2;
CREATE TABLE BILLETS AS SELECT b.* FROM cinema.billets b JOIN cinema.seances s ON s.id_seance = b.id_seance WHERE s.id_cinema = 2;
CREATE TABLE SPECTATEURS AS SELECT * FROM cinema.spectateurs WHERE id_cinema = 2;
ALTER TABLE SEANCES     ADD CONSTRAINT PK_N_SEANCE PRIMARY KEY (id_seance);
ALTER TABLE BILLETS     ADD CONSTRAINT PK_N_BILLET PRIMARY KEY (id_billet);
ALTER TABLE SPECTATEURS ADD CONSTRAINT PK_N_SPEC   PRIMARY KEY (id_spectateur);
ALTER TABLE SEANCES     ADD CONSTRAINT CK_N_SITE   CHECK (id_cinema = 2);
ALTER TABLE SPECTATEURS ADD CONSTRAINT CK_N_SSITE  CHECK (id_cinema = 2);
ALTER TABLE BILLETS     ADD CONSTRAINT FK_N_BIL_SEA FOREIGN KEY (id_seance) REFERENCES SEANCES(id_seance);
CREATE INDEX IDX_N_BIL_SEA ON BILLETS(id_seance);

-- ---------------- Fragment METZ (id_cinema = 3) ----------------
CONNECT cinema_metz/metz2026@//localhost:1521/FREEPDB1
DROP TABLE IF EXISTS BILLETS PURGE;
DROP TABLE IF EXISTS SEANCES CASCADE CONSTRAINTS PURGE;
DROP TABLE IF EXISTS SPECTATEURS CASCADE CONSTRAINTS PURGE;
CREATE TABLE SEANCES AS SELECT * FROM cinema.seances WHERE id_cinema = 3;
CREATE TABLE BILLETS AS SELECT b.* FROM cinema.billets b JOIN cinema.seances s ON s.id_seance = b.id_seance WHERE s.id_cinema = 3;
CREATE TABLE SPECTATEURS AS SELECT * FROM cinema.spectateurs WHERE id_cinema = 3;
ALTER TABLE SEANCES     ADD CONSTRAINT PK_M_SEANCE PRIMARY KEY (id_seance);
ALTER TABLE BILLETS     ADD CONSTRAINT PK_M_BILLET PRIMARY KEY (id_billet);
ALTER TABLE SPECTATEURS ADD CONSTRAINT PK_M_SPEC   PRIMARY KEY (id_spectateur);
ALTER TABLE SEANCES     ADD CONSTRAINT CK_M_SITE   CHECK (id_cinema = 3);
ALTER TABLE SPECTATEURS ADD CONSTRAINT CK_M_SSITE  CHECK (id_cinema = 3);
ALTER TABLE BILLETS     ADD CONSTRAINT FK_M_BIL_SEA FOREIGN KEY (id_seance) REFERENCES SEANCES(id_seance);
CREATE INDEX IDX_M_BIL_SEA ON BILLETS(id_seance);

-- ---------------- Fragment REIMS (id_cinema = 4) ----------------
CONNECT cinema_reims/reims2026@//localhost:1521/FREEPDB1
DROP TABLE IF EXISTS BILLETS PURGE;
DROP TABLE IF EXISTS SEANCES CASCADE CONSTRAINTS PURGE;
DROP TABLE IF EXISTS SPECTATEURS CASCADE CONSTRAINTS PURGE;
CREATE TABLE SEANCES AS SELECT * FROM cinema.seances WHERE id_cinema = 4;
CREATE TABLE BILLETS AS SELECT b.* FROM cinema.billets b JOIN cinema.seances s ON s.id_seance = b.id_seance WHERE s.id_cinema = 4;
CREATE TABLE SPECTATEURS AS SELECT * FROM cinema.spectateurs WHERE id_cinema = 4;
ALTER TABLE SEANCES     ADD CONSTRAINT PK_R_SEANCE PRIMARY KEY (id_seance);
ALTER TABLE BILLETS     ADD CONSTRAINT PK_R_BILLET PRIMARY KEY (id_billet);
ALTER TABLE SPECTATEURS ADD CONSTRAINT PK_R_SPEC   PRIMARY KEY (id_spectateur);
ALTER TABLE SEANCES     ADD CONSTRAINT CK_R_SITE   CHECK (id_cinema = 4);
ALTER TABLE SPECTATEURS ADD CONSTRAINT CK_R_SSITE  CHECK (id_cinema = 4);
ALTER TABLE BILLETS     ADD CONSTRAINT FK_R_BIL_SEA FOREIGN KEY (id_seance) REFERENCES SEANCES(id_seance);
CREATE INDEX IDX_R_BIL_SEA ON BILLETS(id_seance);

-- ---------------- Siège : liens et vues globales ----------------
CONNECT cinema/cinema@//localhost:1521/FREEPDB1
SET SERVEROUTPUT ON FEEDBACK OFF

BEGIN
  FOR l IN (SELECT db_link FROM user_db_links WHERE db_link LIKE 'LNK\_%' ESCAPE '\') LOOP
    EXECUTE IMMEDIATE 'DROP DATABASE LINK ' || l.db_link;
  END LOOP;
END;
/
CREATE DATABASE LINK lnk_nancy CONNECT TO cinema_nancy IDENTIFIED BY nancy2026 USING '//localhost:1521/FREEPDB1';
CREATE DATABASE LINK lnk_metz  CONNECT TO cinema_metz  IDENTIFIED BY metz2026  USING '//localhost:1521/FREEPDB1';
CREATE DATABASE LINK lnk_reims CONNECT TO cinema_reims IDENTIFIED BY reims2026 USING '//localhost:1521/FREEPDB1';

CREATE OR REPLACE VIEW V_SEANCES_GLOBAL AS
  SELECT 'Nancy' AS site, s.id_seance, s.libelle, s.categorie, s.id_cinema, s.debut, s.duree_minutes, s.capacite, s.prix_unitaire FROM seances@lnk_nancy s
  UNION ALL
  SELECT 'Metz',  s.id_seance, s.libelle, s.categorie, s.id_cinema, s.debut, s.duree_minutes, s.capacite, s.prix_unitaire FROM seances@lnk_metz s
  UNION ALL
  SELECT 'Reims', s.id_seance, s.libelle, s.categorie, s.id_cinema, s.debut, s.duree_minutes, s.capacite, s.prix_unitaire FROM seances@lnk_reims s;

CREATE OR REPLACE VIEW V_BILLETS_GLOBAL AS
  SELECT 'Nancy' AS site, b.id_billet, b.id_spectateur, b.id_seance, b.date_billet, b.nb_places, b.montant, b.statut, b.id_groupe FROM billets@lnk_nancy b
  UNION ALL
  SELECT 'Metz',  b.id_billet, b.id_spectateur, b.id_seance, b.date_billet, b.nb_places, b.montant, b.statut, b.id_groupe FROM billets@lnk_metz b
  UNION ALL
  SELECT 'Reims', b.id_billet, b.id_spectateur, b.id_seance, b.date_billet, b.nb_places, b.montant, b.statut, b.id_groupe FROM billets@lnk_reims b;

CREATE OR REPLACE VIEW V_SPECTATEURS_GLOBAL AS
  SELECT 'Nancy' AS site, p.id_spectateur, p.nom, p.prenom, p.email, p.id_cinema FROM spectateurs@lnk_nancy p
  UNION ALL
  SELECT 'Metz',  p.id_spectateur, p.nom, p.prenom, p.email, p.id_cinema FROM spectateurs@lnk_metz p
  UNION ALL
  SELECT 'Reims', p.id_spectateur, p.nom, p.prenom, p.email, p.id_cinema FROM spectateurs@lnk_reims p;

BEGIN
  DBMS_REDACT.ENABLE_POLICY('CINEMA', 'SPECTATEURS', 'POL_MASQUE_CONTACT');
EXCEPTION WHEN OTHERS THEN NULL;
END;
/

SET FEEDBACK ON
COLUMN site FORMAT A8
COLUMN table_nom FORMAT A14

PROMPT ===== Repartition mesuree des donnees par site (base du choix des cles de sharding) =====
SELECT s.site, COUNT(DISTINCT s.id_seance) AS nb_seances,
       (SELECT COUNT(*) FROM v_billets_global b WHERE b.site = s.site) AS nb_billets,
       ROUND(100 * (SELECT COUNT(*) FROM v_billets_global b WHERE b.site = s.site)
             / (SELECT COUNT(*) FROM billets), 1) AS pct_billets
FROM v_seances_global s GROUP BY s.site ORDER BY s.site;

PROMPT ===== Verification de la fragmentation : completude (total = siege) et disjonction =====
SELECT 'SEANCES'     AS table_nom, (SELECT COUNT(*) FROM seances)     AS siege, (SELECT COUNT(*) FROM v_seances_global)     AS fragments FROM dual
UNION ALL
SELECT 'BILLETS',                   (SELECT COUNT(*) FROM billets),             (SELECT COUNT(*) FROM v_billets_global)     FROM dual
UNION ALL
SELECT 'SPECTATEURS',               (SELECT COUNT(*) FROM spectateurs),         (SELECT COUNT(*) FROM v_spectateurs_global) FROM dual;
SELECT COUNT(*) AS billets_presents_dans_2_fragments
FROM (SELECT id_billet FROM v_billets_global GROUP BY id_billet HAVING COUNT(*) > 1);

PROMPT ===== Les valeurs de controle calculees a travers les liens (doivent egaler C3 et C5) =====
SELECT COUNT(*) AS c3_via_vues_globales FROM v_billets_global WHERE statut = 'CONFIRMEE';
SELECT site, SUM(montant) AS c5_via_vues_globales FROM v_billets_global WHERE statut = 'CONFIRMEE' GROUP BY site ORDER BY site;

PROMPT ===== Plan d'une requete globale : les fragments sont lus a distance (REMOTE) =====
EXPLAIN PLAN FOR SELECT site, SUM(montant) FROM v_billets_global WHERE statut = 'CONFIRMEE' GROUP BY site;
SELECT plan_table_output FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, NULL, 'BASIC +REMOTE'));
