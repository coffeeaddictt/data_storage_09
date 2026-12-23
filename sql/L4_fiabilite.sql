-- ============================================================
-- L4 · Fiabilité : triggers, package de l'opération groupée, tests
-- Prérequis : L1 + L2 (base chargée). La concurrence à deux sessions est dans
-- scripts/demo_concurrence.sh (sql/L4b_*.sql).
-- ============================================================
SET DEFINE OFF SERVEROUTPUT ON SIZE UNLIMITED PAGESIZE 100 LINESIZE 180

-- ------------------------------------------------------------
-- Journal d'audit (trigger 1)
-- ------------------------------------------------------------
BEGIN
  FOR t IN (SELECT table_name FROM user_tables WHERE table_name = 'AUDIT_BILLETS') LOOP
    EXECUTE IMMEDIATE 'DROP TABLE AUDIT_BILLETS PURGE';
  END LOOP;
END;
/
CREATE TABLE AUDIT_BILLETS (
  id_audit        NUMBER GENERATED ALWAYS AS IDENTITY CONSTRAINT PK_AUDIT PRIMARY KEY,
  operation       VARCHAR2(10)  CONSTRAINT NN_AUD_OP NOT NULL,
  id_billet       NUMBER(10),
  id_spectateur   NUMBER(8),
  id_seance       NUMBER(8),
  ancien_statut   VARCHAR2(10),
  nouveau_statut  VARCHAR2(10),
  ancien_montant  NUMBER(10,2),
  nouveau_montant NUMBER(10,2),
  utilisateur     VARCHAR2(100) DEFAULT USER,
  date_operation  TIMESTAMP     DEFAULT SYSTIMESTAMP,
  CONSTRAINT CK_AUD_OP CHECK (operation IN ('INSERT','UPDATE','DELETE'))
);

CREATE OR REPLACE TRIGGER TRG_AUDIT_BILLETS
AFTER INSERT OR UPDATE OR DELETE ON BILLETS
FOR EACH ROW
BEGIN
  IF INSERTING THEN
    INSERT INTO AUDIT_BILLETS (operation, id_billet, id_spectateur, id_seance, nouveau_statut, nouveau_montant)
    VALUES ('INSERT', :NEW.id_billet, :NEW.id_spectateur, :NEW.id_seance, :NEW.statut, :NEW.montant);
  ELSIF UPDATING THEN
    INSERT INTO AUDIT_BILLETS (operation, id_billet, id_spectateur, id_seance,
                               ancien_statut, nouveau_statut, ancien_montant, nouveau_montant)
    VALUES ('UPDATE', :NEW.id_billet, :NEW.id_spectateur, :NEW.id_seance,
            :OLD.statut, :NEW.statut, :OLD.montant, :NEW.montant);
  ELSE
    INSERT INTO AUDIT_BILLETS (operation, id_billet, id_spectateur, id_seance, ancien_statut, ancien_montant)
    VALUES ('DELETE', :OLD.id_billet, :OLD.id_spectateur, :OLD.id_seance, :OLD.statut, :OLD.montant);
  END IF;
END;
/

-- ------------------------------------------------------------
-- Trigger 2 : refus de la sur-réservation (RG13)
-- Trigger composé : un trigger de ligne qui lirait BILLETS lèverait ORA-04091
-- (table en mutation). On note les séances touchées ligne par ligne, puis on contrôle
-- après l'instruction. Le verrou posé sur la ligne SEANCES sérialise les sessions
-- concurrentes : la seconde attend le COMMIT de la première, puis voit ses places.
-- ------------------------------------------------------------
CREATE OR REPLACE TRIGGER TRG_CHECK_CAPACITE
FOR INSERT OR UPDATE OF nb_places, statut, id_seance ON BILLETS
COMPOUND TRIGGER
  TYPE t_seances IS TABLE OF PLS_INTEGER INDEX BY PLS_INTEGER;
  g_seances t_seances;

  AFTER EACH ROW IS
  BEGIN
    IF :NEW.statut = 'CONFIRMEE' THEN
      g_seances(:NEW.id_seance) := 1;          -- clé triée : verrous pris dans l'ordre des id
    END IF;
  END AFTER EACH ROW;

  AFTER STATEMENT IS
    v_id      PLS_INTEGER;
    v_capa    SEANCES.capacite%TYPE;
    v_prises  NUMBER;
  BEGIN
    v_id := g_seances.FIRST;
    WHILE v_id IS NOT NULL LOOP
      SELECT capacite INTO v_capa FROM SEANCES WHERE id_seance = v_id FOR UPDATE;
      SELECT NVL(SUM(nb_places), 0) INTO v_prises
        FROM BILLETS WHERE id_seance = v_id AND statut = 'CONFIRMEE';
      IF v_prises > v_capa THEN
        g_seances.DELETE;
        RAISE_APPLICATION_ERROR(-20001, 'Capacite depassee pour la seance ' || v_id ||
          ' : ' || v_prises || ' places confirmees > capacite ' || v_capa);
      END IF;
      v_id := g_seances.NEXT(v_id);
    END LOOP;
    g_seances.DELETE;
  END AFTER STATEMENT;
END TRG_CHECK_CAPACITE;
/

-- ------------------------------------------------------------
-- Package : opération groupée multi-sites, tout ou rien
-- ------------------------------------------------------------
CREATE OR REPLACE PACKAGE PKG_CINEMA AS
  TYPE T_LIGNE IS RECORD (id_spectateur NUMBER, id_seance NUMBER, nb_places NUMBER);
  TYPE T_LIGNES IS TABLE OF T_LIGNE INDEX BY PLS_INTEGER;

  -- Réserve toutes les lignes ou aucune. Refuse : moins de 2 sites, séance inconnue,
  -- séance commencée à la date de l'opération, sur-réservation.
  PROCEDURE RESERVER_GROUPE (p_lignes   IN  T_LIGNES,
                             p_date_op  IN  TIMESTAMP,
                             p_id_groupe OUT VARCHAR2,
                             p_statut   OUT VARCHAR2,
                             p_message  OUT VARCHAR2);

  PROCEDURE ANNULER_GROUPE (p_id_groupe IN VARCHAR2, p_statut OUT VARCHAR2, p_message OUT VARCHAR2);
END PKG_CINEMA;
/

CREATE OR REPLACE PACKAGE BODY PKG_CINEMA AS

  PROCEDURE RESERVER_GROUPE (p_lignes   IN  T_LIGNES,
                             p_date_op  IN  TIMESTAMP,
                             p_id_groupe OUT VARCHAR2,
                             p_statut   OUT VARCHAR2,
                             p_message  OUT VARCHAR2) IS
    TYPE t_num IS TABLE OF NUMBER INDEX BY PLS_INTEGER;
    TYPE t_demande IS TABLE OF NUMBER INDEX BY PLS_INTEGER;   -- id_seance -> places demandées
    v_demande t_demande;
    v_site    t_num;                    -- id_cinema -> 1 (sites distincts)
    v_seance  SEANCES%ROWTYPE;
    v_id      PLS_INTEGER;
    v_prises  NUMBER;
    v_billet  NUMBER;
    v_groupe  VARCHAR2(12);
  BEGIN
    p_id_groupe := NULL;
    IF p_lignes.COUNT < 2 THEN
      p_statut := 'ERREUR'; p_message := 'Une operation groupee contient au moins 2 billets.'; RETURN;
    END IF;

    SAVEPOINT debut_groupe;
    -- total demandé par séance (la même séance peut apparaître plusieurs fois)
    FOR i IN p_lignes.FIRST .. p_lignes.LAST LOOP
      IF p_lignes(i).nb_places IS NULL OR p_lignes(i).nb_places <= 0 THEN
        p_statut := 'ERREUR'; p_message := 'nb_places doit etre > 0 (ligne ' || i || ').'; RETURN;
      END IF;
      IF v_demande.EXISTS(p_lignes(i).id_seance) THEN
        v_demande(p_lignes(i).id_seance) := v_demande(p_lignes(i).id_seance) + p_lignes(i).nb_places;
      ELSE
        v_demande(p_lignes(i).id_seance) := p_lignes(i).nb_places;
      END IF;
    END LOOP;

    -- verrouille chaque séance dans l'ordre croissant des id (pas d'interblocage entre groupes),
    -- puis contrôle existence, date et capacité
    v_id := v_demande.FIRST;
    WHILE v_id IS NOT NULL LOOP
      BEGIN
        SELECT * INTO v_seance FROM SEANCES WHERE id_seance = v_id FOR UPDATE;
      EXCEPTION WHEN NO_DATA_FOUND THEN
        ROLLBACK TO debut_groupe;
        p_statut := 'ERREUR'; p_message := 'Seance ' || v_id || ' inconnue.'; RETURN;
      END;
      IF p_date_op > v_seance.debut THEN
        ROLLBACK TO debut_groupe;
        p_statut := 'ERREUR'; p_message := 'Seance ' || v_id || ' deja commencee (RG09).'; RETURN;
      END IF;
      SELECT NVL(SUM(nb_places), 0) INTO v_prises
        FROM BILLETS WHERE id_seance = v_id AND statut = 'CONFIRMEE';
      IF v_prises + v_demande(v_id) > v_seance.capacite THEN
        ROLLBACK TO debut_groupe;
        p_statut := 'ERREUR';
        p_message := 'Seance ' || v_id || ' pleine : ' || v_prises || ' + ' || v_demande(v_id) ||
                     ' > capacite ' || v_seance.capacite || '. Aucun billet cree.';
        RETURN;
      END IF;
      v_site(v_seance.id_cinema) := 1;
      v_id := v_demande.NEXT(v_id);
    END LOOP;

    IF v_site.COUNT < 2 THEN
      ROLLBACK TO debut_groupe;
      p_statut := 'ERREUR'; p_message := 'Operation groupee mono-site refusee : au moins 2 sites requis (RG12).'; RETURN;
    END IF;

    SELECT 'G' || LPAD(SEQ_GROUPE.NEXTVAL, 6, '0') INTO v_groupe FROM dual;
    FOR i IN p_lignes.FIRST .. p_lignes.LAST LOOP
      SELECT SEQ_BILLET.NEXTVAL INTO v_billet FROM dual;
      INSERT INTO BILLETS (id_billet, id_spectateur, id_seance, date_billet, nb_places, montant, statut, id_groupe)
      SELECT v_billet, p_lignes(i).id_spectateur, s.id_seance, p_date_op, p_lignes(i).nb_places,
             p_lignes(i).nb_places * s.prix_unitaire, 'CONFIRMEE', v_groupe
      FROM SEANCES s WHERE s.id_seance = p_lignes(i).id_seance;
    END LOOP;
    COMMIT;
    p_id_groupe := v_groupe; p_statut := 'OK';
    p_message := 'Groupe ' || v_groupe || ' reserve : ' || p_lignes.COUNT || ' billets sur ' || v_site.COUNT || ' sites.';
  EXCEPTION
    WHEN OTHERS THEN
      ROLLBACK TO debut_groupe;
      p_id_groupe := NULL; p_statut := 'ERREUR'; p_message := SQLERRM;
  END RESERVER_GROUPE;

  PROCEDURE ANNULER_GROUPE (p_id_groupe IN VARCHAR2, p_statut OUT VARCHAR2, p_message OUT VARCHAR2) IS
    v_nb NUMBER;
  BEGIN
    UPDATE BILLETS SET statut = 'ANNULEE' WHERE id_groupe = p_id_groupe AND statut = 'CONFIRMEE';
    v_nb := SQL%ROWCOUNT;
    IF v_nb = 0 THEN
      ROLLBACK; p_statut := 'ERREUR'; p_message := 'Aucun billet confirme pour ' || p_id_groupe;
    ELSE
      COMMIT; p_statut := 'OK'; p_message := v_nb || ' billet(s) annule(s) pour ' || p_id_groupe;
    END IF;
  END ANNULER_GROUPE;
END PKG_CINEMA;
/
SHOW ERRORS

-- ------------------------------------------------------------
-- Séances de démonstration (supprimées en fin de script)
-- 900001 Nancy capacité 10 · 900002 Metz capacité 4 · 900003 Nancy capacité 10
-- ------------------------------------------------------------
INSERT INTO SEANCES VALUES (900001, 'DEMO L4 Nancy', 'VO', 2, TIMESTAMP '2027-03-01 20:00:00', 90, 10, 8);
INSERT INTO SEANCES VALUES (900002, 'DEMO L4 Metz',  'VO', 3, TIMESTAMP '2027-03-01 20:00:00', 90,  4, 8);
INSERT INTO SEANCES VALUES (900003, 'DEMO L4 Nancy 2','VO', 2, TIMESTAMP '2027-03-01 21:00:00', 90, 10, 8);
COMMIT;

PROMPT ===== Test A : operation groupee valide (Nancy + Metz) =====
DECLARE
  l PKG_CINEMA.T_LIGNES; g VARCHAR2(12); s VARCHAR2(10); m VARCHAR2(400);
BEGIN
  l(1).id_spectateur := 1; l(1).id_seance := 900001; l(1).nb_places := 2;
  l(2).id_spectateur := 1; l(2).id_seance := 900002; l(2).nb_places := 2;
  PKG_CINEMA.RESERVER_GROUPE(l, TIMESTAMP '2027-02-01 10:00:00', g, s, m);
  DBMS_OUTPUT.PUT_LINE('statut=' || s || ' | groupe=' || g || ' | ' || m);
END;
/
SELECT id_groupe, id_seance, nb_places, montant, statut FROM BILLETS WHERE id_seance IN (900001,900002) ORDER BY id_seance;

PROMPT ===== Test B : tout ou rien (la 2e seance n'a plus assez de places : 2 prises + 3 > 4) =====
DECLARE
  l PKG_CINEMA.T_LIGNES; g VARCHAR2(12); s VARCHAR2(10); m VARCHAR2(400);
BEGIN
  l(1).id_spectateur := 2; l(1).id_seance := 900001; l(1).nb_places := 3;   -- passerait seule
  l(2).id_spectateur := 2; l(2).id_seance := 900002; l(2).nb_places := 3;   -- depasse la capacite
  PKG_CINEMA.RESERVER_GROUPE(l, TIMESTAMP '2027-02-01 10:00:00', g, s, m);
  DBMS_OUTPUT.PUT_LINE('statut=' || s || ' | ' || m);
END;
/
SELECT 'places confirmees seance 900001 (doit rester 2)' AS controle, SUM(nb_places) AS valeur
FROM BILLETS WHERE id_seance = 900001 AND statut = 'CONFIRMEE';

PROMPT ===== Test C : operation groupee mono-site refusee =====
DECLARE
  l PKG_CINEMA.T_LIGNES; g VARCHAR2(12); s VARCHAR2(10); m VARCHAR2(400);
BEGIN
  l(1).id_spectateur := 3; l(1).id_seance := 900001; l(1).nb_places := 1;
  l(2).id_spectateur := 3; l(2).id_seance := 900003; l(2).nb_places := 1;
  PKG_CINEMA.RESERVER_GROUPE(l, TIMESTAMP '2027-02-01 10:00:00', g, s, m);
  DBMS_OUTPUT.PUT_LINE('statut=' || s || ' | ' || m);
END;
/

PROMPT ===== Test D : le trigger refuse une insertion directe qui depasse la capacite =====
BEGIN
  INSERT INTO BILLETS (id_billet, id_spectateur, id_seance, date_billet, nb_places, montant, statut)
  VALUES (SEQ_BILLET.NEXTVAL, 4, 900002, TIMESTAMP '2027-02-01 10:00:00', 3, 24, 'CONFIRMEE');
  COMMIT;
  DBMS_OUTPUT.PUT_LINE('ERREUR : insertion acceptee');
EXCEPTION WHEN OTHERS THEN
  ROLLBACK;
  DBMS_OUTPUT.PUT_LINE('refuse : ' || SQLERRM);
END;
/

PROMPT ===== Test E : annulation du groupe (UPDATE audite) =====
DECLARE s VARCHAR2(10); m VARCHAR2(400); g VARCHAR2(12);
BEGIN
  SELECT MIN(id_groupe) INTO g FROM BILLETS WHERE id_seance = 900001;
  PKG_CINEMA.ANNULER_GROUPE(g, s, m);
  DBMS_OUTPUT.PUT_LINE('statut=' || s || ' | ' || m);
END;
/

PROMPT ===== Journal d'audit (trigger 1) =====
COLUMN operation FORMAT A9
COLUMN utilisateur FORMAT A10
SELECT operation, id_billet, id_seance, ancien_statut, nouveau_statut, nouveau_montant, utilisateur
FROM AUDIT_BILLETS ORDER BY id_audit;

-- Nettoyage : les données de démonstration disparaissent (la trace reste dans AUDIT_BILLETS)
DELETE FROM BILLETS  WHERE id_seance IN (900001, 900002, 900003);
DELETE FROM SEANCES  WHERE id_seance IN (900001, 900002, 900003);
COMMIT;

PROMPT ===== Controle : la base de depart est intacte (C3 = 348539, C7 = 20) =====
SELECT (SELECT COUNT(*) FROM BILLETS WHERE statut = 'CONFIRMEE') AS c3,
       (SELECT COUNT(*) FROM (SELECT s.id_seance FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
                              WHERE b.statut = 'CONFIRMEE' GROUP BY s.id_seance, s.capacite
                              HAVING SUM(b.nb_places) > s.capacite)) AS c7
FROM dual;
