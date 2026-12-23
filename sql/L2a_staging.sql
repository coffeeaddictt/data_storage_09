-- ============================================================
-- L2a · Tables de réception (staging) des quatre CSV, tout en texte
-- Remplies ensuite par SQL*Loader (sql/ctl/*.ctl, lancé par scripts/run_all.sh)
-- ============================================================
SET DEFINE OFF
BEGIN
  FOR t IN (SELECT table_name FROM user_tables
            WHERE table_name IN ('STG_CINEMAS','STG_SPECTATEURS','STG_SEANCES','STG_BILLETS','STG_SPEC_MAP')) LOOP
    EXECUTE IMMEDIATE 'DROP TABLE ' || t.table_name || ' PURGE';
  END LOOP;
END;
/
CREATE TABLE STG_CINEMAS (
  id_cinema VARCHAR2(20), nom VARCHAR2(200), ville VARCHAR2(200), role VARCHAR2(50));
CREATE TABLE STG_SPECTATEURS (
  id_spectateur VARCHAR2(20), nom VARCHAR2(200), prenom VARCHAR2(200), email VARCHAR2(400),
  telephone VARCHAR2(50), ville VARCHAR2(200), id_cinema VARCHAR2(20), date_inscription VARCHAR2(50));
CREATE TABLE STG_SEANCES (
  id_seance VARCHAR2(20), libelle VARCHAR2(400), categorie VARCHAR2(100), id_cinema VARCHAR2(20),
  debut VARCHAR2(50), duree_minutes VARCHAR2(20), capacite VARCHAR2(20), prix_unitaire VARCHAR2(20));
CREATE TABLE STG_BILLETS (
  id_billet VARCHAR2(20), id_spectateur VARCHAR2(20), id_seance VARCHAR2(20), date_billet VARCHAR2(50),
  nb_places VARCHAR2(20), montant VARCHAR2(20), statut VARCHAR2(20), id_groupe VARCHAR2(20));
PROMPT L2a : tables STG_* creees (vides).
