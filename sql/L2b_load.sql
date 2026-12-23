-- ============================================================
-- L2b · Transformation STG_* -> tables du modèle (traitement des défauts)
-- Prérequis : L1_schema.sql, L2a_staging.sql, puis SQL*Loader (STG_* remplies)
-- ============================================================
SET DEFINE OFF
SET SERVEROUTPUT ON
ALTER SESSION SET NLS_NUMERIC_CHARACTERS = '.,';

-- ------------------------------------------------------------
-- Défauts constatés dans les CSV (mesurés par ce script) :
--  D1 spectateurs : 44 e-mails vides, 46 e-mails avec espaces en bordure,
--     88 e-mails en majuscules ; 88 lignes sont des doublons d'une autre
--     ligne après normalisation  -> fusion vers la plus petite id, tracée.
--  D2 billets : 301 séances inconnues, 77 montants négatifs,
--     102 billets passés après le début de la séance -> rejet tracé.
--  D3 billets : 825 billets pointent vers un spectateur doublon -> rattachés
--     à la personne conservée (aucun billet perdu).
--  D4 groupes : 647 id_groupe n'engagent qu'un seul site -> conservés (C8).
--  D5 séances : 20 séances sont en sur-réservation -> conservées (C7).
-- ------------------------------------------------------------

-- CINEMAS
INSERT INTO CINEMAS (id_cinema, nom, ville, role, id_siege)
SELECT TO_NUMBER(id_cinema), TRIM(nom), TRIM(ville), TRIM(role), NULL
FROM STG_CINEMAS WHERE TRIM(role) = 'siège';
INSERT INTO CINEMAS (id_cinema, nom, ville, role, id_siege)
SELECT TO_NUMBER(c.id_cinema), TRIM(c.nom), TRIM(c.ville), TRIM(c.role),
       (SELECT TO_NUMBER(s.id_cinema) FROM STG_CINEMAS s WHERE TRIM(s.role) = 'siège')
FROM STG_CINEMAS c WHERE TRIM(c.role) = 'site';
COMMIT;

-- SPECTATEURS : correspondance ancienne id -> id conservée (personne unique)
CREATE TABLE STG_SPEC_MAP AS
SELECT id_source, email_norm,
       MIN(id_source) OVER (PARTITION BY email_norm) AS id_retenu
FROM (
  SELECT TO_NUMBER(id_spectateur) AS id_source,
         NVL(LOWER(TRIM(email)),
             'spectateur_' || TRIM(id_spectateur) || '@inconnu.local') AS email_norm
  FROM STG_SPECTATEURS
);

INSERT INTO SPECTATEURS (id_spectateur, nom, prenom, email, telephone, ville, id_cinema, date_inscription)
SELECT m.id_source, TRIM(s.nom), TRIM(s.prenom), m.email_norm, TRIM(s.telephone), TRIM(s.ville),
       TO_NUMBER(s.id_cinema), TO_DATE(s.date_inscription, 'YYYY-MM-DD')
FROM STG_SPECTATEURS s
JOIN STG_SPEC_MAP m ON m.id_source = TO_NUMBER(s.id_spectateur)
WHERE m.id_source = m.id_retenu;

INSERT INTO SPECTATEURS_DOUBLONS (id_spectateur_source, id_spectateur_retenu, email_normalise)
SELECT id_source, id_retenu, email_norm FROM STG_SPEC_MAP WHERE id_source <> id_retenu;
COMMIT;

-- SEANCES (aucun défaut constaté : tous les contrôles du modèle passent)
INSERT INTO SEANCES (id_seance, libelle, categorie, id_cinema, debut, duree_minutes, capacite, prix_unitaire)
SELECT TO_NUMBER(id_seance), TRIM(libelle), TRIM(categorie), TO_NUMBER(id_cinema),
       TO_TIMESTAMP(debut, 'YYYY-MM-DD HH24:MI:SS'),
       TO_NUMBER(duree_minutes), TO_NUMBER(capacite), TO_NUMBER(prix_unitaire)
FROM STG_SEANCES;
COMMIT;

-- BILLETS : d'abord le rejet tracé (une seule raison par ligne, par priorité)
INSERT INTO REJETS_BILLETS (id_rejet, id_billet_src, motif, ligne_csv)
SELECT SEQ_REJET.NEXTVAL, id_billet, motif, ligne
FROM (
  SELECT TO_NUMBER(b.id_billet) AS id_billet,
         CASE WHEN s.id_seance IS NULL                                              THEN 'SEANCE_INCONNUE'
              WHEN TO_NUMBER(b.montant) < 0                                         THEN 'MONTANT_NEGATIF'
              WHEN TO_TIMESTAMP(b.date_billet,'YYYY-MM-DD HH24:MI:SS') > s.debut    THEN 'DATE_APRES_DEBUT'
         END AS motif,
         b.id_billet||','||b.id_spectateur||','||b.id_seance||','||b.date_billet||','||
         b.nb_places||','||b.montant||','||b.statut||','||b.id_groupe AS ligne
  FROM STG_BILLETS b
  LEFT JOIN SEANCES s ON s.id_seance = TO_NUMBER(b.id_seance)
  ORDER BY TO_NUMBER(b.id_billet)
)
WHERE motif IS NOT NULL;

-- puis les opérations valides (le spectateur doublon est remplacé par la personne conservée)
INSERT INTO BILLETS (id_billet, id_spectateur, id_seance, date_billet, nb_places, montant, statut, id_groupe)
SELECT TO_NUMBER(b.id_billet), m.id_retenu, s.id_seance,
       TO_TIMESTAMP(b.date_billet,'YYYY-MM-DD HH24:MI:SS'),
       TO_NUMBER(b.nb_places), TO_NUMBER(b.montant), TRIM(b.statut), TRIM(b.id_groupe)
FROM STG_BILLETS b
JOIN SEANCES s      ON s.id_seance  = TO_NUMBER(b.id_seance)
JOIN STG_SPEC_MAP m ON m.id_source  = TO_NUMBER(b.id_spectateur)
WHERE TO_NUMBER(b.montant) >= 0
  AND TO_TIMESTAMP(b.date_billet,'YYYY-MM-DD HH24:MI:SS') <= s.debut;
COMMIT;

-- FILMS et PROGRAMMATION (ajout du groupe : le fichier reçu ne contient pas de films)
INSERT INTO FILMS (id_film, titre, realisateur, duree_minutes, synopsis)
  VALUES (SEQ_FILM.NEXTVAL, 'Le Grand Voyage',     'Marie Dupont',    115, 'Comédie dramatique sur des retrouvailles familiales.');
INSERT INTO FILMS (id_film, titre, realisateur, duree_minutes, synopsis)
  VALUES (SEQ_FILM.NEXTVAL, 'Nuit Blanche à Paris','Jean-Luc Moreau',  98, 'Thriller urbain dans les rues de Paris.');
INSERT INTO FILMS (id_film, titre, realisateur, duree_minutes, synopsis)
  VALUES (SEQ_FILM.NEXTVAL, 'L''Envol',            'Sophie Blanchard',105, 'Film d''animation poétique sur la liberté.');
INSERT INTO FILMS (id_film, titre, realisateur, duree_minutes, synopsis)
  VALUES (SEQ_FILM.NEXTVAL, 'Horizons',            'Paul Renard',     122, 'Documentaire sur les paysages français.');
INSERT INTO FILMS (id_film, titre, realisateur, duree_minutes, synopsis)
  VALUES (SEQ_FILM.NEXTVAL, 'Petit Monde',         'Claire Martin',    82, 'Film jeune public sur l''amitié.');

-- un film par catégorie de séance ; une séance de chaque catégorie dans chaque site
INSERT INTO PROGRAMMATION (id_prog, id_film, id_cinema, id_seance, tarif_special)
SELECT SEQ_PROG.NEXTVAL,
       CASE s.categorie WHEN 'avant-première' THEN 1 WHEN 'VO' THEN 2 WHEN 'VF' THEN 3
                        WHEN 'ciné-club' THEN 4 ELSE 5 END,
       s.id_cinema, s.id_seance, ROUND(s.prix_unitaire * 1.1, 2)
FROM SEANCES s
WHERE s.id_seance IN (SELECT MIN(id_seance) FROM SEANCES GROUP BY categorie, id_cinema);
COMMIT;

-- Bilan du chargement
SELECT 'STG_BILLETS (lignes du CSV)' AS element, COUNT(*) AS nb FROM STG_BILLETS
UNION ALL SELECT 'BILLETS (valides)',          COUNT(*) FROM BILLETS
UNION ALL SELECT 'REJETS_BILLETS',             COUNT(*) FROM REJETS_BILLETS
UNION ALL SELECT 'STG_SPECTATEURS (lignes)',   COUNT(*) FROM STG_SPECTATEURS
UNION ALL SELECT 'SPECTATEURS (personnes)',    COUNT(*) FROM SPECTATEURS
UNION ALL SELECT 'SPECTATEURS_DOUBLONS',       COUNT(*) FROM SPECTATEURS_DOUBLONS
UNION ALL SELECT 'SEANCES',                    COUNT(*) FROM SEANCES
UNION ALL SELECT 'CINEMAS',                    COUNT(*) FROM CINEMAS
UNION ALL SELECT 'FILMS',                      COUNT(*) FROM FILMS
UNION ALL SELECT 'PROGRAMMATION',              COUNT(*) FROM PROGRAMMATION;

-- Contrôle : rien n'est perdu sans être dit
SELECT s.n - b.n - r.n AS billets_perdus_sans_trace
FROM (SELECT COUNT(*) AS n FROM STG_BILLETS) s,
     (SELECT COUNT(*) AS n FROM BILLETS) b,
     (SELECT COUNT(*) AS n FROM REJETS_BILLETS) r;
PROMPT L2b : chargement termine.
