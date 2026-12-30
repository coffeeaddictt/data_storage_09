SET DEFINE OFF PAGESIZE 100 LINESIZE 250 FEEDBACK OFF SERVEROUTPUT ON
COLUMN controle FORMAT A8
COLUMN brut     FORMAT A100
COLUMN modele   FORMAT A100
COLUMN resultat FORMAT A10
COLUMN element  FORMAT A45
COLUMN jour     FORMAT A10

CREATE OR REPLACE VIEW V_CTRL_OPS_BRUTES AS
SELECT TO_NUMBER(b.id_billet)                                                       AS id_billet,
       NVL(REGEXP_REPLACE(LOWER(p.email), '[[:space:]]', ''), 'ligne_' || TRIM(p.id_spectateur)) AS personne,
       TRIM(b.statut)                                                               AS statut,
       TRIM(b.id_groupe)                                                            AS id_groupe,
       TO_NUMBER(b.nb_places)                                                       AS nb_places,
       TO_NUMBER(b.montant)                                                         AS montant,
       TO_TIMESTAMP(b.date_billet, 'YYYY-MM-DD HH24:MI:SS')                         AS date_billet,
       TO_NUMBER(s.id_seance)                                                       AS id_seance,
       TO_NUMBER(s.id_cinema)                                                       AS id_cinema,
       TRIM(s.categorie)                                                            AS categorie,
       TO_NUMBER(s.capacite)                                                        AS capacite,
       TRIM(c.ville)                                                                AS site,
       CASE WHEN s.id_seance IS NULL                                                THEN 'SEANCE_INCONNUE'
            WHEN TO_NUMBER(b.montant) < 0                                           THEN 'MONTANT_NEGATIF'
            WHEN TO_TIMESTAMP(b.date_billet, 'YYYY-MM-DD HH24:MI:SS')
               > TO_TIMESTAMP(s.debut, 'YYYY-MM-DD HH24:MI:SS')                     THEN 'DATE_APRES_DEBUT'
       END                                                                          AS motif
FROM STG_BILLETS b
LEFT JOIN STG_SEANCES s     ON TO_NUMBER(s.id_seance)     = TO_NUMBER(b.id_seance)
LEFT JOIN STG_CINEMAS c     ON TO_NUMBER(c.id_cinema)     = TO_NUMBER(s.id_cinema)
LEFT JOIN STG_SPECTATEURS p ON TO_NUMBER(p.id_spectateur) = TO_NUMBER(b.id_spectateur);

CREATE OR REPLACE VIEW V_CTRL_COMPARAISON AS
WITH valides AS (SELECT * FROM V_CTRL_OPS_BRUTES WHERE motif IS NULL),
brut AS (
  SELECT 'C1' AS k, TO_CHAR(COUNT(DISTINCT NVL(REGEXP_REPLACE(LOWER(email), '[[:space:]]', ''),
                                              'ligne_' || TRIM(id_spectateur)))) AS v
  FROM STG_SPECTATEURS
  UNION ALL
  SELECT 'C2', (SELECT TO_CHAR(COUNT(*)) FROM V_CTRL_OPS_BRUTES WHERE motif IS NOT NULL) || ' ' ||
               (SELECT LISTAGG(motif || '=' || n, ' ') WITHIN GROUP (ORDER BY motif)
                FROM (SELECT motif, COUNT(*) n FROM V_CTRL_OPS_BRUTES WHERE motif IS NOT NULL GROUP BY motif))
  FROM dual
  UNION ALL
  SELECT 'C3', TO_CHAR(COUNT(*)) FROM valides WHERE statut = 'CONFIRMEE'
  UNION ALL
  SELECT 'C4', (SELECT TO_CHAR(jour, 'YYYY-MM-DD') || ' ' || nb
                FROM (SELECT TRUNC(date_billet) jour, COUNT(*) nb FROM valides GROUP BY TRUNC(date_billet)
                      ORDER BY nb DESC, jour FETCH FIRST 1 ROW ONLY))
  FROM dual
  UNION ALL
  SELECT 'C5', LISTAGG(site || '=' || ca, ' ') WITHIN GROUP (ORDER BY site)
  FROM (SELECT site, SUM(montant) ca FROM valides WHERE statut = 'CONFIRMEE' GROUP BY site)
  UNION ALL
  SELECT 'C6', TO_CHAR(COUNT(*))
  FROM (SELECT personne FROM valides GROUP BY personne HAVING COUNT(DISTINCT id_cinema) >= 2)
  UNION ALL
  SELECT 'C7', TO_CHAR(COUNT(*))
  FROM (SELECT id_seance FROM valides WHERE statut = 'CONFIRMEE'
        GROUP BY id_seance, capacite HAVING SUM(nb_places) > capacite)
  UNION ALL
  SELECT 'C8', TO_CHAR(COUNT(*))
  FROM (SELECT id_groupe FROM valides WHERE id_groupe IS NOT NULL
        GROUP BY id_groupe HAVING COUNT(DISTINCT id_cinema) >= 2)
  UNION ALL
  SELECT 'C9', LISTAGG(categorie || '=' || p, ' ') WITHIN GROUP (ORDER BY categorie)
  FROM (SELECT categorie, SUM(nb_places) p FROM valides WHERE statut = 'CONFIRMEE' GROUP BY categorie)
),
modele AS (
  SELECT 'C1' AS k, TO_CHAR(COUNT(*)) AS v FROM SPECTATEURS
  UNION ALL
  SELECT 'C2', (SELECT TO_CHAR(COUNT(*)) FROM REJETS_BILLETS) || ' ' ||
               (SELECT LISTAGG(motif || '=' || n, ' ') WITHIN GROUP (ORDER BY motif)
                FROM (SELECT motif, COUNT(*) n FROM REJETS_BILLETS GROUP BY motif))
  FROM dual
  UNION ALL
  SELECT 'C3', TO_CHAR(COUNT(*)) FROM BILLETS WHERE statut = 'CONFIRMEE'
  UNION ALL
  SELECT 'C4', (SELECT TO_CHAR(jour, 'YYYY-MM-DD') || ' ' || nb
                FROM (SELECT TRUNC(date_billet) jour, COUNT(*) nb FROM BILLETS GROUP BY TRUNC(date_billet)
                      ORDER BY nb DESC, jour FETCH FIRST 1 ROW ONLY))
  FROM dual
  UNION ALL
  SELECT 'C5', LISTAGG(ville || '=' || ca, ' ') WITHIN GROUP (ORDER BY ville)
  FROM (SELECT c.ville, SUM(b.montant) ca
        FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance JOIN CINEMAS c ON c.id_cinema = s.id_cinema
        WHERE b.statut = 'CONFIRMEE' GROUP BY c.ville)
  UNION ALL
  SELECT 'C6', TO_CHAR(COUNT(*))
  FROM (SELECT b.id_spectateur FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
        GROUP BY b.id_spectateur HAVING COUNT(DISTINCT s.id_cinema) >= 2)
  UNION ALL
  SELECT 'C7', TO_CHAR(COUNT(*))
  FROM (SELECT s.id_seance FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
        WHERE b.statut = 'CONFIRMEE' GROUP BY s.id_seance, s.capacite HAVING SUM(b.nb_places) > s.capacite)
  UNION ALL
  SELECT 'C8', TO_CHAR(COUNT(*))
  FROM (SELECT b.id_groupe FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
        WHERE b.id_groupe IS NOT NULL GROUP BY b.id_groupe HAVING COUNT(DISTINCT s.id_cinema) >= 2)
  UNION ALL
  SELECT 'C9', LISTAGG(categorie || '=' || p, ' ') WITHIN GROUP (ORDER BY categorie)
  FROM (SELECT s.categorie, SUM(b.nb_places) p FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
        WHERE b.statut = 'CONFIRMEE' GROUP BY s.categorie)
)
SELECT b.k AS controle, b.v AS brut, m.v AS modele,
       CASE WHEN b.v = m.v THEN 'IDENTIQUE' ELSE 'DIFFERENT' END AS resultat
FROM brut b JOIN modele m ON m.k = b.k;

PROMPT ===== C1 a C9 : recalcul depuis les lignes brutes des CSV (STG_*) et depuis le modele =====
SELECT controle, brut, modele, resultat FROM V_CTRL_COMPARAISON ORDER BY controle;

PROMPT
PROMPT ===== Rapprochement des volumes : rien n'est perdu sans trace =====
SELECT 'lignes billets.csv'                         AS element, COUNT(*) AS nb FROM STG_BILLETS
UNION ALL SELECT '  dont operations valides (BILLETS)',  COUNT(*) FROM BILLETS
UNION ALL SELECT '  dont operations non valides (REJETS)', COUNT(*) FROM REJETS_BILLETS
UNION ALL SELECT 'lignes spectateurs.csv',                 COUNT(*) FROM STG_SPECTATEURS
UNION ALL SELECT '  dont personnes (SPECTATEURS)',         COUNT(*) FROM SPECTATEURS
UNION ALL SELECT '  dont doublons fusionnes',              COUNT(*) FROM SPECTATEURS_DOUBLONS
UNION ALL SELECT '  dont lignes sans e-mail',              COUNT(*) FROM STG_SPECTATEURS WHERE TRIM(email) IS NULL;

PROMPT
PROMPT ===== C1 : sensibilite a la lecture de "suppression des espaces" =====
SELECT 'espaces en bordure retires (TRIM)'         AS element,
       COUNT(DISTINCT NVL(LOWER(TRIM(email)), 'ligne_' || id_spectateur)) AS nb FROM STG_SPECTATEURS
UNION ALL
SELECT 'tous les blancs retires (REGEXP_REPLACE)',
       COUNT(DISTINCT NVL(REGEXP_REPLACE(LOWER(email), '[[:space:]]', ''), 'ligne_' || id_spectateur)) FROM STG_SPECTATEURS
UNION ALL
SELECT 'e-mails avec un blanc interieur',
       COUNT(*) FROM STG_SPECTATEURS WHERE REGEXP_LIKE(TRIM(email), '[[:space:]]');

PROMPT
PROMPT ===== C2 : operations qui cumulent plusieurs defauts (un seul motif retenu, par priorite) =====
SELECT 'montant negatif ET passe apres le debut' AS element, COUNT(*) AS nb
FROM V_CTRL_OPS_BRUTES o JOIN STG_SEANCES s ON TO_NUMBER(s.id_seance) = o.id_seance
WHERE o.montant < 0 AND o.date_billet > TO_TIMESTAMP(s.debut, 'YYYY-MM-DD HH24:MI:SS');

PROMPT
PROMPT ===== C4 : les trois jours les plus charges (pas d'ex aequo en tete) =====
SELECT TO_CHAR(TRUNC(date_billet), 'YYYY-MM-DD') AS jour, COUNT(*) AS nb
FROM BILLETS GROUP BY TRUNC(date_billet) ORDER BY nb DESC, jour FETCH FIRST 3 ROWS ONLY;

DECLARE
  v_diff NUMBER;
BEGIN
  SELECT COUNT(*) INTO v_diff FROM V_CTRL_COMPARAISON WHERE resultat <> 'IDENTIQUE';
  IF v_diff > 0 THEN
    RAISE_APPLICATION_ERROR(-20090, v_diff || ' valeur(s) de controle differente(s) entre les CSV et le modele');
  END IF;
  DBMS_OUTPUT.PUT_LINE('Controle : les 9 valeurs sont identiques entre les lignes brutes et le modele.');
END;
/
