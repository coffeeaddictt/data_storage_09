-- ============================================================
-- 00 · Préparation de l'instance (à exécuter en SYS AS SYSDBA, PDB FREEPDB1)
-- Groupe 09 · Cinéma indépendant multi-sites
-- ============================================================
-- Crée le schéma propriétaire CINEMA, les trois schémas-sites
-- (fragments L6) et les comptes de test de la partie sécurité (L5).
-- Script rejouable : supprime d'abord les comptes du projet.
-- ============================================================
SET DEFINE OFF
SET SERVEROUTPUT ON

BEGIN
  FOR u IN (SELECT username FROM dba_users
            WHERE username IN ('CINEMA','CINEMA_NANCY','CINEMA_METZ','CINEMA_REIMS',
                               'CAISSE_USER','DIRECTION_USER','NANCY_USER')) LOOP
    EXECUTE IMMEDIATE 'DROP USER ' || u.username || ' CASCADE';
  END LOOP;
  FOR r IN (SELECT role FROM dba_roles
            WHERE role IN ('ROLE_CAISSE','ROLE_DIRECTION','ROLE_SITE_NANCY')) LOOP
    EXECUTE IMMEDIATE 'DROP ROLE ' || r.role;
  END LOOP;
END;
/

-- Propriétaire du schéma (siège)
CREATE USER cinema IDENTIFIED BY cinema
  DEFAULT TABLESPACE users TEMPORARY TABLESPACE temp QUOTA UNLIMITED ON users;
GRANT CREATE SESSION, CREATE TABLE, CREATE VIEW, CREATE SEQUENCE, CREATE PROCEDURE,
      CREATE TRIGGER, CREATE TYPE, CREATE MATERIALIZED VIEW, CREATE DATABASE LINK,
      CREATE ROLE, CREATE SYNONYM TO cinema;
-- lecture de V$SQL pour mesurer les blocs lus (L5)
GRANT SELECT_CATALOG_ROLE TO cinema;
-- sécurité par ligne (VPD) et masquage (Data Redaction), L5
GRANT EXECUTE ON dbms_rls TO cinema;
GRANT EXECUTE ON dbms_redact TO cinema;
GRANT ADMINISTER REDACTION POLICY TO cinema;

-- Schémas-sites (fragments)
CREATE USER cinema_nancy IDENTIFIED BY nancy2026
  DEFAULT TABLESPACE users TEMPORARY TABLESPACE temp QUOTA UNLIMITED ON users;
CREATE USER cinema_metz  IDENTIFIED BY metz2026
  DEFAULT TABLESPACE users TEMPORARY TABLESPACE temp QUOTA UNLIMITED ON users;
CREATE USER cinema_reims IDENTIFIED BY reims2026
  DEFAULT TABLESPACE users TEMPORARY TABLESPACE temp QUOTA UNLIMITED ON users;
GRANT CREATE SESSION, CREATE TABLE, CREATE VIEW TO cinema_nancy, cinema_metz, cinema_reims;

-- Comptes de démonstration (L5) : aucun droit direct sur les tables
CREATE USER caisse_user    IDENTIFIED BY caisse2026;
CREATE USER direction_user IDENTIFIED BY direction2026;
CREATE USER nancy_user     IDENTIFIED BY nancy_user2026;
GRANT CREATE SESSION TO caisse_user, direction_user, nancy_user;

PROMPT 00 : instance preparee (CINEMA, CINEMA_NANCY/METZ/REIMS, comptes de test).
