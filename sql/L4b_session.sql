-- L4b · Une session cliente : "regarder s'il reste 2 places, puis réserver 2 places"
-- Arguments : &1 = id du spectateur, &2 = nom de la session,
--             &3 = pause (s) entre contrôle et insertion, &4 = délai (s) entre insertion et COMMIT
SET DEFINE ON SERVEROUTPUT ON FEEDBACK OFF VERIFY OFF
DECLARE
  v_capa NUMBER; v_prises NUMBER;
  FUNCTION t RETURN VARCHAR2 IS BEGIN RETURN TO_CHAR(SYSTIMESTAMP, 'HH24:MI:SS.FF2'); END;
BEGIN
  SELECT capacite INTO v_capa FROM SEANCES WHERE id_seance = 900010;
  SELECT NVL(SUM(nb_places), 0) INTO v_prises FROM BILLETS WHERE id_seance = 900010 AND statut = 'CONFIRMEE';
  DBMS_OUTPUT.PUT_LINE(t || ' [&2] controle : ' || v_prises || ' places prises sur ' || v_capa ||
                       ' -> il reste ' || (v_capa - v_prises) || ' places');
  IF v_prises + 2 > v_capa THEN
    DBMS_OUTPUT.PUT_LINE(t || ' [&2] refus applicatif : plus assez de places'); RETURN;
  END IF;
  DBMS_SESSION.SLEEP(&3);                      -- l'autre session fait le même contrôle pendant ce temps
  DBMS_OUTPUT.PUT_LINE(t || ' [&2] INSERT de 2 places');
  INSERT INTO BILLETS (id_billet, id_spectateur, id_seance, date_billet, nb_places, montant, statut)
  VALUES (SEQ_BILLET.NEXTVAL, &1, 900010, TIMESTAMP '2027-02-02 09:00:00', 2, 16, 'CONFIRMEE');
  DBMS_SESSION.SLEEP(&4);                      -- la transaction reste ouverte : le verrou est tenu
  COMMIT;
  DBMS_OUTPUT.PUT_LINE(t || ' [&2] COMMIT : reservation acceptee');
EXCEPTION WHEN OTHERS THEN
  ROLLBACK;
  DBMS_OUTPUT.PUT_LINE(t || ' [&2] REFUSEE par la base : ' || SQLERRM);
END;
/
EXIT
