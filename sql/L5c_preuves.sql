-- ============================================================
-- L5c · Preuve de ce que voit (et ne voit pas) chaque compte
-- Le script se reconnecte successivement avec chaque compte de test.
-- Les refus attendus sont capturés et affichés en clair (« REFUSE : ... »).
-- ============================================================
SET DEFINE OFF SERVEROUTPUT ON FEEDBACK OFF PAGESIZE 100 LINESIZE 180
COLUMN utilisateur FORMAT A15
COLUMN column_name FORMAT A20
COLUMN site FORMAT A8
COLUMN nom FORMAT A12
COLUMN prenom FORMAT A12
COLUMN email FORMAT A34
COLUMN telephone FORMAT A12

-- Procédure d'essai : exécute une requête et affiche le résultat ou le refus
-- (créée dans chaque session avec un bloc anonyme, pas d'objet partagé)

PROMPT ##############################################################
PROMPT # COMPTE 0 : CINEMA (proprietaire, reference)
PROMPT ##############################################################
CONNECT cinema/cinema@//localhost:1521/FREEPDB1
SET SERVEROUTPUT ON FORMAT WRAPPED
SELECT USER AS utilisateur FROM dual;
SELECT id_spectateur, nom, prenom, email, telephone FROM SPECTATEURS WHERE id_spectateur IN (1, 2) ORDER BY 1;

PROMPT ##############################################################
PROMPT # COMPTE 1 : CAISSE_USER (role ROLE_CAISSE)
PROMPT ##############################################################
CONNECT caisse_user/caisse2026@//localhost:1521/FREEPDB1
SET SERVEROUTPUT ON FORMAT WRAPPED
SELECT USER AS utilisateur FROM dual;
DECLARE
  PROCEDURE essai (p_sql VARCHAR2) IS v NUMBER;
  BEGIN
    EXECUTE IMMEDIATE p_sql INTO v;
    DBMS_OUTPUT.PUT_LINE('ACCEPTE : ' || p_sql || ' -> ' || v);
  EXCEPTION WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('REFUSE  : ' || p_sql || ' -> ' || SQLERRM);
  END;
BEGIN
  essai('SELECT COUNT(*) FROM cinema.billets');
  essai('SELECT COUNT(*) FROM cinema.spectateurs');
  essai('SELECT COUNT(*) FROM cinema.v_billets_stats');
  essai('SELECT COUNT(*) FROM cinema.v_billets_caisse');
  essai('SELECT COUNT(*) FROM cinema.v_spectateurs_caisse');
END;
/
PROMPT -- colonnes de V_BILLETS_CAISSE (pas d'e-mail ni de telephone) :
SELECT column_name FROM all_tab_columns WHERE owner = 'CINEMA' AND table_name = 'V_BILLETS_CAISSE' ORDER BY column_id;
PROMPT -- V_SPECTATEURS_CAISSE : e-mail et telephone masques par Data Redaction :
SELECT id_spectateur, nom, prenom, email, telephone FROM cinema.v_spectateurs_caisse WHERE id_spectateur IN (1, 2) ORDER BY 1;

PROMPT ##############################################################
PROMPT # COMPTE 2 : DIRECTION_USER (role ROLE_DIRECTION)
PROMPT ##############################################################
CONNECT direction_user/direction2026@//localhost:1521/FREEPDB1
SET SERVEROUTPUT ON FORMAT WRAPPED
SELECT USER AS utilisateur FROM dual;
DECLARE
  PROCEDURE essai (p_sql VARCHAR2) IS v NUMBER;
  BEGIN
    EXECUTE IMMEDIATE p_sql INTO v;
    DBMS_OUTPUT.PUT_LINE('ACCEPTE : ' || p_sql || ' -> ' || v);
  EXCEPTION WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('REFUSE  : ' || p_sql || ' -> ' || SQLERRM);
  END;
BEGIN
  essai('SELECT COUNT(*) FROM cinema.billets');
  essai('SELECT COUNT(*) FROM cinema.spectateurs');
  essai('SELECT COUNT(*) FROM cinema.v_billets_caisse');
  essai('SELECT COUNT(*) FROM cinema.v_billets_stats');
  essai('SELECT COUNT(*) FROM cinema.mv_ca_site_categorie');
END;
/
PROMPT -- colonnes de V_BILLETS_STATS (aucune donnee personnelle : pas d'id_spectateur) :
SELECT column_name FROM all_tab_columns WHERE owner = 'CINEMA' AND table_name = 'V_BILLETS_STATS' ORDER BY column_id;
PROMPT -- chiffre d'affaires par site (vue materialisee) :
SELECT site, SUM(ca) AS ca FROM cinema.mv_ca_site_categorie GROUP BY site ORDER BY site;

PROMPT ##############################################################
PROMPT # COMPTE 3 : NANCY_USER (role ROLE_SITE_NANCY, securite par ligne)
PROMPT ##############################################################
CONNECT nancy_user/nancy_user2026@//localhost:1521/FREEPDB1
SET SERVEROUTPUT ON FORMAT WRAPPED
SELECT USER AS utilisateur FROM dual;
DECLARE
  PROCEDURE essai (p_sql VARCHAR2) IS v NUMBER;
  BEGIN
    EXECUTE IMMEDIATE p_sql INTO v;
    DBMS_OUTPUT.PUT_LINE('ACCEPTE : ' || p_sql || ' -> ' || v);
  EXCEPTION WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('REFUSE  : ' || p_sql || ' -> ' || SQLERRM);
  END;
BEGIN
  essai('SELECT COUNT(*) FROM cinema.billets');
  essai('SELECT COUNT(*) FROM cinema.v_billets_stats');
  essai('SELECT COUNT(*) FROM cinema.v_billets_site');
  essai('SELECT COUNT(*) FROM cinema.v_billets_site WHERE site_id <> 2');
END;
/
PROMPT -- billets visibles par site_id (VPD : seul le site 2 = Nancy apparait) :
SELECT site_id, COUNT(*) AS nb_billets FROM cinema.v_billets_site GROUP BY site_id ORDER BY 1;

PROMPT ##############################################################
PROMPT # CONTROLE : le proprietaire voit les 3 sites (reference)
PROMPT ##############################################################
CONNECT cinema/cinema@//localhost:1521/FREEPDB1
SET SERVEROUTPUT ON FORMAT WRAPPED
SELECT site_id, COUNT(*) AS nb_billets FROM v_billets_site GROUP BY site_id ORDER BY 1;
