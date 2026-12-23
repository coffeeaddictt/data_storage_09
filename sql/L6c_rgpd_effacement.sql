-- ============================================================
-- L6c · Droit à l'effacement (RGPD) : l'anonymisation d'un spectateur est propagée à TOUTES ses
-- copies (schéma du siège + fragments des 3 sites). Les billets restent (obligation comptable),
-- dissociés de toute identité. Démonstration avec un spectateur fictif (id 900001).
-- Prérequis : L6_distribution.sql (liens et fragments)
-- ============================================================
SET DEFINE OFF SERVEROUTPUT ON FEEDBACK OFF PAGESIZE 100 LINESIZE 180
DROP TABLE IF EXISTS JOURNAL_EFFACEMENT PURGE;
CREATE TABLE JOURNAL_EFFACEMENT (
  id_spectateur NUMBER(8)   CONSTRAINT NN_JEFF_SPEC NOT NULL,
  date_effacement TIMESTAMP DEFAULT SYSTIMESTAMP,
  copies_traitees NUMBER(2) CONSTRAINT NN_JEFF_COPIES NOT NULL
);

CREATE OR REPLACE PROCEDURE PRC_EFFACER_SPECTATEUR (p_id IN NUMBER) IS
  v_copies NUMBER := 0;
BEGIN
  UPDATE SPECTATEURS SET nom = 'ANONYME', prenom = 'ANONYME', telephone = NULL, ville = NULL,
         email = 'efface_' || id_spectateur || '@rgpd.local' WHERE id_spectateur = p_id;
  v_copies := v_copies + SQL%ROWCOUNT;
  UPDATE spectateurs@lnk_nancy SET nom = 'ANONYME', prenom = 'ANONYME', telephone = NULL, ville = NULL,
         email = 'efface_' || id_spectateur || '@rgpd.local' WHERE id_spectateur = p_id;
  v_copies := v_copies + SQL%ROWCOUNT;
  UPDATE spectateurs@lnk_metz SET nom = 'ANONYME', prenom = 'ANONYME', telephone = NULL, ville = NULL,
         email = 'efface_' || id_spectateur || '@rgpd.local' WHERE id_spectateur = p_id;
  v_copies := v_copies + SQL%ROWCOUNT;
  UPDATE spectateurs@lnk_reims SET nom = 'ANONYME', prenom = 'ANONYME', telephone = NULL, ville = NULL,
         email = 'efface_' || id_spectateur || '@rgpd.local' WHERE id_spectateur = p_id;
  v_copies := v_copies + SQL%ROWCOUNT;
  INSERT INTO JOURNAL_EFFACEMENT (id_spectateur, copies_traitees) VALUES (p_id, v_copies);
  COMMIT;
  DBMS_OUTPUT.PUT_LINE('spectateur ' || p_id || ' : ' || v_copies || ' copie(s) anonymisee(s)');
END;
/

-- Démonstration : un spectateur fictif présent au siège et dans le fragment de Nancy
DELETE FROM SPECTATEURS WHERE id_spectateur = 900001;
DELETE FROM spectateurs@lnk_nancy WHERE id_spectateur = 900001;
INSERT INTO SPECTATEURS (id_spectateur, nom, prenom, email, telephone, ville, id_cinema, date_inscription)
VALUES (900001, 'Test', 'Rgpd', 'test.rgpd@example.org', '0600000000', 'Nancy', 2, DATE '2026-01-01');
INSERT INTO spectateurs@lnk_nancy (id_spectateur, nom, prenom, email, telephone, ville, id_cinema, date_inscription)
VALUES (900001, 'Test', 'Rgpd', 'test.rgpd@example.org', '0600000000', 'Nancy', 2, DATE '2026-01-01');
COMMIT;
COLUMN nom FORMAT A10
COLUMN email FORMAT A30
PROMPT ===== AVANT effacement : les 2 copies =====
SELECT 'siege' AS copie, nom, prenom, email, telephone FROM SPECTATEURS WHERE id_spectateur = 900001
UNION ALL SELECT 'fragment Nancy', nom, prenom, email, telephone FROM spectateurs@lnk_nancy WHERE id_spectateur = 900001;
EXEC PRC_EFFACER_SPECTATEUR(900001)
PROMPT ===== APRES effacement =====
SELECT 'siege' AS copie, nom, prenom, email, telephone FROM SPECTATEURS WHERE id_spectateur = 900001
UNION ALL SELECT 'fragment Nancy', nom, prenom, email, telephone FROM spectateurs@lnk_nancy WHERE id_spectateur = 900001;
SELECT id_spectateur, copies_traitees FROM JOURNAL_EFFACEMENT;
-- Nettoyage de la démonstration
DELETE FROM SPECTATEURS WHERE id_spectateur = 900001;
DELETE FROM spectateurs@lnk_nancy WHERE id_spectateur = 900001;
COMMIT;
