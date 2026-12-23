-- ============================================================
-- L5 (2/2) · Sécurité : rôles, vues de restriction, sécurité par ligne (VPD),
-- masquage (Data Redaction). Les preuves de ce que voit chaque compte sont
-- dans L5c_preuves.sql.
-- Principe de minimisation : aucun compte applicatif n'a de droit sur les tables ;
-- chacun passe par une vue qui ne contient que les colonnes nécessaires à son métier.
-- ============================================================
SET DEFINE OFF SERVEROUTPUT ON FEEDBACK ON PAGESIZE 100 LINESIZE 180

-- Rôles (recréés à chaque exécution)
BEGIN
  FOR r IN (SELECT column_value AS role FROM TABLE(SYS.ODCIVARCHAR2LIST('ROLE_DIRECTION','ROLE_CAISSE','ROLE_SITE_NANCY'))) LOOP
    BEGIN EXECUTE IMMEDIATE 'DROP ROLE ' || r.role; EXCEPTION WHEN OTHERS THEN NULL; END;
  END LOOP;
END;
/
CREATE ROLE ROLE_DIRECTION;
CREATE ROLE ROLE_CAISSE;
CREATE ROLE ROLE_SITE_NANCY;

-- DIRECTION : statistiques, aucune donnée personnelle (pas d'id_spectateur, de nom, d'e-mail)
CREATE OR REPLACE VIEW V_BILLETS_STATS AS
SELECT b.id_billet, b.id_seance, s.categorie, c.ville AS site, TRUNC(b.date_billet) AS jour,
       b.nb_places, b.montant, b.statut, b.id_groupe
FROM BILLETS b
JOIN SEANCES s ON s.id_seance = b.id_seance
JOIN CINEMAS c ON c.id_cinema = s.id_cinema;

-- CAISSE : voit qui a réservé quoi (nom, prénom), mais ni e-mail ni téléphone
CREATE OR REPLACE VIEW V_BILLETS_CAISSE AS
SELECT b.id_billet, sp.id_spectateur, sp.nom, sp.prenom, s.libelle AS seance, s.debut,
       c.ville AS site, b.nb_places, b.montant, b.statut
FROM BILLETS b
JOIN SPECTATEURS sp ON sp.id_spectateur = b.id_spectateur
JOIN SEANCES s      ON s.id_seance      = b.id_seance
JOIN CINEMAS c      ON c.id_cinema      = s.id_cinema;

-- CAISSE : recherche d'un client ; e-mail et téléphone sont masqués par la politique Data Redaction
CREATE OR REPLACE VIEW V_SPECTATEURS_CAISSE AS
SELECT id_spectateur, nom, prenom, email, telephone, ville, id_cinema FROM SPECTATEURS;

-- SITE NANCY : billets de ses séances uniquement (filtre imposé par la politique VPD ci-dessous)
CREATE OR REPLACE VIEW V_BILLETS_SITE AS
SELECT s.id_cinema AS site_id, b.id_billet, b.id_seance, s.categorie, b.date_billet,
       b.nb_places, b.montant, b.statut
FROM BILLETS b
JOIN SEANCES s ON s.id_seance = b.id_seance;

GRANT SELECT ON V_BILLETS_STATS       TO ROLE_DIRECTION;
GRANT SELECT ON MV_CA_SITE_CATEGORIE  TO ROLE_DIRECTION;
GRANT SELECT ON V_BILLETS_CAISSE      TO ROLE_CAISSE;
GRANT SELECT ON V_SPECTATEURS_CAISSE  TO ROLE_CAISSE;
GRANT SELECT ON V_BILLETS_SITE        TO ROLE_SITE_NANCY;

GRANT ROLE_DIRECTION  TO direction_user;
GRANT ROLE_CAISSE     TO caisse_user;
GRANT ROLE_SITE_NANCY TO nancy_user;

-- ------------------------------------------------------------
-- Mécanisme 1 : sécurité par ligne (Virtual Private Database)
-- nancy_user ne voit que les billets des séances de Nancy ; un compte inconnu ne voit rien.
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION F_RLS_SITE (p_schema IN VARCHAR2, p_objet IN VARCHAR2) RETURN VARCHAR2 IS
  v_user VARCHAR2(128) := SYS_CONTEXT('USERENV', 'SESSION_USER');
BEGIN
  IF v_user = 'CINEMA' THEN
    RETURN NULL;                                   -- propriétaire : aucune restriction
  ELSIF v_user = 'NANCY_USER' THEN
    RETURN 'site_id = (SELECT id_cinema FROM cinema.cinemas WHERE ville = ''Nancy'')';
  ELSE
    RETURN '1 = 0';                                -- refus par défaut
  END IF;
END;
/
BEGIN
  BEGIN DBMS_RLS.DROP_POLICY('CINEMA', 'V_BILLETS_SITE', 'POL_SITE'); EXCEPTION WHEN OTHERS THEN NULL; END;
  DBMS_RLS.ADD_POLICY(object_schema   => 'CINEMA',
                      object_name     => 'V_BILLETS_SITE',
                      policy_name     => 'POL_SITE',
                      function_schema => 'CINEMA',
                      policy_function => 'F_RLS_SITE',
                      statement_types => 'SELECT');
END;
/

-- ------------------------------------------------------------
-- Mécanisme 2 : masquage (Data Redaction) de l'e-mail et du téléphone
-- Appliqué à tous les comptes sauf le propriétaire CINEMA.
-- ------------------------------------------------------------
BEGIN
  BEGIN DBMS_REDACT.DROP_POLICY('CINEMA', 'SPECTATEURS', 'POL_MASQUE_CONTACT'); EXCEPTION WHEN OTHERS THEN NULL; END;
  DBMS_REDACT.ADD_POLICY(object_schema => 'CINEMA',
                         object_name   => 'SPECTATEURS',
                         policy_name   => 'POL_MASQUE_CONTACT',
                         column_name   => 'EMAIL',
                         function_type => DBMS_REDACT.REGEXP,
                         expression    => 'SYS_CONTEXT(''USERENV'',''SESSION_USER'') <> ''CINEMA''',
                         regexp_pattern        => DBMS_REDACT.RE_PATTERN_EMAIL_ADDRESS,
                         regexp_replace_string => DBMS_REDACT.RE_REDACT_EMAIL_NAME);
  DBMS_REDACT.ALTER_POLICY(object_schema => 'CINEMA',
                           object_name   => 'SPECTATEURS',
                           policy_name   => 'POL_MASQUE_CONTACT',
                           action        => DBMS_REDACT.ADD_COLUMN,
                           column_name   => 'TELEPHONE',
                           function_type => DBMS_REDACT.PARTIAL,
                           function_parameters => 'VVVVVVVVVV,VVVVVVVVVV,*,3,10');
END;
/
COLUMN object_name FORMAT A18
COLUMN policy_name FORMAT A22
COLUMN function FORMAT A14
SELECT object_name, policy_name, enable FROM redaction_policies;
SELECT object_name, policy_name, function FROM user_policies;
PROMPT L5b : roles, vues, VPD et masquage crees.
