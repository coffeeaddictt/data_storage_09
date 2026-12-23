-- ============================================================
-- L6b · Outils de la démonstration de panne : état des sites, réponse partielle
-- ============================================================
SET DEFINE OFF SERVEROUTPUT ON FEEDBACK OFF
CREATE OR REPLACE PROCEDURE PRC_ETAT_SITES IS
  TYPE t_sites IS TABLE OF VARCHAR2(10);
  v_sites t_sites := t_sites('Nancy', 'Metz', 'Reims');
  v_ca    NUMBER;
  v_total NUMBER := 0;
  v_ok    PLS_INTEGER := 0;
BEGIN
  FOR i IN 1 .. v_sites.COUNT LOOP
    BEGIN
      EXECUTE IMMEDIATE 'SELECT NVL(SUM(montant),0) FROM billets@lnk_' || LOWER(v_sites(i)) ||
                        ' WHERE statut = ''CONFIRMEE''' INTO v_ca;
      v_total := v_total + v_ca; v_ok := v_ok + 1;
      DBMS_OUTPUT.PUT_LINE(RPAD(v_sites(i), 6) || ' : DISPONIBLE   CA confirme = ' || v_ca);
    EXCEPTION WHEN OTHERS THEN
      DBMS_OUTPUT.PUT_LINE(RPAD(v_sites(i), 6) || ' : INDISPONIBLE ' || REPLACE(SUBSTR(SQLERRM, 1, 70), CHR(10), ' '));
    END;
  END LOOP;
  DBMS_OUTPUT.PUT_LINE('Reponse ' || CASE WHEN v_ok = 3 THEN 'COMPLETE' ELSE 'PARTIELLE' END ||
                       ' : ' || v_ok || ' site(s) sur 3, CA cumule = ' || v_total);
END;
/
