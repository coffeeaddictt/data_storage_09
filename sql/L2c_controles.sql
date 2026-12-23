-- ============================================================
-- L2c · Valeurs de contrôle C1 à C9 (sur la base chargée)
-- Définitions du sujet :
--   opération valide = séance existante ET montant >= 0 ET date <= début de la séance
--   (les opérations non valides sont dans REJETS_BILLETS, les valides dans BILLETS)
--   site d'une opération = site de sa séance
--   même personne = même e-mail après minuscules + suppression des espaces
--   (SPECTATEURS contient une ligne par personne, voir SPECTATEURS_DOUBLONS)
-- ============================================================
SET PAGESIZE 100 LINESIZE 160 FEEDBACK ON
COLUMN site FORMAT A12
COLUMN motif FORMAT A20
COLUMN categorie FORMAT A16

PROMPT ===== C1 : nombre de personnes distinctes =====
SELECT COUNT(*) AS c1_personnes_distinctes FROM SPECTATEURS;

PROMPT ===== C2 : operations non valides et repartition par motif =====
SELECT motif, COUNT(*) AS nb FROM REJETS_BILLETS GROUP BY motif ORDER BY motif;
SELECT COUNT(*) AS c2_operations_non_valides FROM REJETS_BILLETS;

PROMPT ===== C3 : operations valides confirmees =====
SELECT COUNT(*) AS c3_valides_confirmees FROM BILLETS WHERE statut = 'CONFIRMEE';

PROMPT ===== C4 : jour ou le plus d'operations valides ont ete passees =====
SELECT TO_CHAR(jour,'YYYY-MM-DD') AS c4_jour, nb AS c4_nb_operations
FROM (SELECT TRUNC(date_billet) AS jour, COUNT(*) AS nb
      FROM BILLETS GROUP BY TRUNC(date_billet) ORDER BY nb DESC)
WHERE ROWNUM = 1;
PROMPT -- variante (confirmees seulement) :
SELECT TO_CHAR(jour,'YYYY-MM-DD') AS jour, nb
FROM (SELECT TRUNC(date_billet) AS jour, COUNT(*) AS nb
      FROM BILLETS WHERE statut = 'CONFIRMEE' GROUP BY TRUNC(date_billet) ORDER BY nb DESC)
WHERE ROWNUM = 1;

PROMPT ===== C5 : chiffre d'affaires de chaque site (valides confirmees) =====
SELECT c.ville AS site, SUM(b.montant) AS c5_chiffre_affaires
FROM BILLETS b
JOIN SEANCES s ON s.id_seance = b.id_seance
JOIN CINEMAS c ON c.id_cinema = s.id_cinema
WHERE b.statut = 'CONFIRMEE'
GROUP BY c.ville ORDER BY c.ville;

PROMPT ===== C6 : personnes ayant des operations valides sur au moins deux sites =====
SELECT COUNT(*) AS c6_personnes_multi_sites
FROM (SELECT b.id_spectateur
      FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
      GROUP BY b.id_spectateur
      HAVING COUNT(DISTINCT s.id_cinema) >= 2);
PROMPT -- variante (operations confirmees seulement) :
SELECT COUNT(*) AS c6_variante_confirmees
FROM (SELECT b.id_spectateur
      FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
      WHERE b.statut = 'CONFIRMEE'
      GROUP BY b.id_spectateur
      HAVING COUNT(DISTINCT s.id_cinema) >= 2);

PROMPT ===== C7 : ressources en sur-reservation (places confirmees > capacite) =====
SELECT COUNT(*) AS c7_seances_surreservees
FROM (SELECT s.id_seance
      FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
      WHERE b.statut = 'CONFIRMEE'
      GROUP BY s.id_seance, s.capacite
      HAVING SUM(b.nb_places) > s.capacite);

PROMPT ===== C8 : operations groupees dont les operations valides engagent au moins deux sites =====
SELECT COUNT(*) AS c8_groupes_multi_sites
FROM (SELECT b.id_groupe
      FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
      WHERE b.id_groupe IS NOT NULL
      GROUP BY b.id_groupe
      HAVING COUNT(DISTINCT s.id_cinema) >= 2);

PROMPT ===== C9 : places confirmees par categorie de ressource =====
SELECT s.categorie, SUM(b.nb_places) AS c9_places_confirmees
FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
WHERE b.statut = 'CONFIRMEE'
GROUP BY s.categorie ORDER BY s.categorie;
