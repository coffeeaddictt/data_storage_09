-- L4b · Séance de démonstration pour la concurrence : capacité 10, 8 places déjà confirmées (2 libres)
SET DEFINE OFF FEEDBACK OFF
DELETE FROM BILLETS WHERE id_seance = 900010;
DELETE FROM SEANCES WHERE id_seance = 900010;
INSERT INTO SEANCES VALUES (900010, 'DEMO concurrence', 'avant-première', 2, TIMESTAMP '2027-03-01 20:00:00', 90, 10, 8);
INSERT INTO BILLETS (id_billet, id_spectateur, id_seance, date_billet, nb_places, montant, statut)
VALUES (SEQ_BILLET.NEXTVAL, 10, 900010, TIMESTAMP '2027-02-01 10:00:00', 4, 32, 'CONFIRMEE');
INSERT INTO BILLETS (id_billet, id_spectateur, id_seance, date_billet, nb_places, montant, statut)
VALUES (SEQ_BILLET.NEXTVAL, 10, 900010, TIMESTAMP '2027-02-01 10:05:00', 4, 32, 'CONFIRMEE');
COMMIT;
SET FEEDBACK ON
PROMPT Seance 900010 : capacite 10, places confirmees :
SELECT capacite, (SELECT SUM(nb_places) FROM BILLETS WHERE id_seance = 900010 AND statut = 'CONFIRMEE') AS confirmees
FROM SEANCES WHERE id_seance = 900010;
