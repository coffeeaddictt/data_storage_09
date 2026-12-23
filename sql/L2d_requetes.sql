-- ============================================================
-- L2d · Dix requêtes métier R1 à R10
-- Constructions demandées :
--   jointure externe R2 · HAVING R3 · sous-requête corrélée R4
--   division R5 · fonction de fenêtrage R6, R10 · requête hiérarchique R9
-- Les résultats sont enregistrés dans evidence/L2d_requetes.txt
-- ============================================================
SET PAGESIZE 100 LINESIZE 180 FEEDBACK ON
COLUMN site FORMAT A8
COLUMN nom FORMAT A14
COLUMN prenom FORMAT A12
COLUMN libelle FORMAT A28
COLUMN categorie FORMAT A15
COLUMN ville FORMAT A8
COLUMN mois FORMAT A8

PROMPT ===== R1 : Top 10 des spectateurs par depense confirmee =====
-- Énoncé : quels spectateurs ont le plus dépensé en billets confirmés (nom, site d'inscription, total) ?
SELECT sp.id_spectateur, sp.nom, sp.prenom, c.ville AS site,
       COUNT(*) AS nb_billets, SUM(b.montant) AS total_depense
FROM BILLETS b
JOIN SPECTATEURS sp ON sp.id_spectateur = b.id_spectateur
JOIN CINEMAS c      ON c.id_cinema      = sp.id_cinema
WHERE b.statut = 'CONFIRMEE'
GROUP BY sp.id_spectateur, sp.nom, sp.prenom, c.ville
ORDER BY total_depense DESC, sp.id_spectateur
FETCH FIRST 10 ROWS ONLY;

PROMPT ===== R2 (jointure externe) : seances sans aucune annulation, par site =====
-- Énoncé : combien de séances n'ont enregistré aucune annulation, et quelle part du site cela représente ?
-- (la jointure externe garde les séances sans billet annulé ; on les repère par b.id_billet IS NULL)
SELECT c.ville AS site,
       COUNT(*)                                          AS nb_seances,
       COUNT(CASE WHEN b.id_billet IS NULL THEN 1 END)   AS sans_annulation,
       ROUND(100 * COUNT(CASE WHEN b.id_billet IS NULL THEN 1 END) / COUNT(*), 1) AS pct_sans_annulation
FROM (SELECT s.id_seance, s.id_cinema, MIN(b.id_billet) AS id_billet
      FROM SEANCES s
      LEFT JOIN BILLETS b ON b.id_seance = s.id_seance AND b.statut = 'ANNULEE'
      GROUP BY s.id_seance, s.id_cinema) b
JOIN CINEMAS c ON c.id_cinema = b.id_cinema
GROUP BY c.ville
ORDER BY c.ville;

PROMPT ===== R3 (HAVING) : mois de recette confirmee superieure a 150 000 par site =====
-- Énoncé : pour chaque site, quels mois dépassent 150 000 EUR de recettes confirmées ?
SELECT c.ville AS site, TO_CHAR(b.date_billet,'YYYY-MM') AS mois, SUM(b.montant) AS ca_mois
FROM BILLETS b
JOIN SEANCES s ON s.id_seance = b.id_seance
JOIN CINEMAS c ON c.id_cinema = s.id_cinema
WHERE b.statut = 'CONFIRMEE'
GROUP BY c.ville, TO_CHAR(b.date_billet,'YYYY-MM')
HAVING SUM(b.montant) > 150000
ORDER BY ca_mois DESC
FETCH FIRST 15 ROWS ONLY;

PROMPT ===== R4 (sous-requete correlee) : spectateurs depensant plus que la moyenne de leur site =====
-- Énoncé : quels spectateurs ont une dépense confirmée supérieure à la moyenne des spectateurs de leur site ?
WITH depense AS (
  SELECT sp.id_spectateur, sp.id_cinema, SUM(b.montant) AS total
  FROM BILLETS b JOIN SPECTATEURS sp ON sp.id_spectateur = b.id_spectateur
  WHERE b.statut = 'CONFIRMEE'
  GROUP BY sp.id_spectateur, sp.id_cinema
)
SELECT c.ville AS site, COUNT(*) AS nb_spectateurs_au_dessus_moyenne,
       ROUND(MIN(d.total),2) AS depense_min_du_groupe
FROM depense d
JOIN CINEMAS c ON c.id_cinema = d.id_cinema
WHERE d.total > (SELECT AVG(d2.total) FROM depense d2 WHERE d2.id_cinema = d.id_cinema)  -- corrélation sur le site
GROUP BY c.ville
ORDER BY c.ville;

PROMPT ===== R5 (division) : spectateurs ayant un billet confirme dans CHACUN des 3 sites =====
-- Énoncé : quelles personnes ont fréquenté tous les sites ? (division : aucun site ne leur manque)
SELECT COUNT(*) AS nb_spectateurs_sur_les_3_sites
FROM SPECTATEURS sp
WHERE NOT EXISTS (
  SELECT c.id_cinema FROM CINEMAS c WHERE c.role = 'site'
  MINUS
  SELECT s.id_cinema FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
  WHERE b.id_spectateur = sp.id_spectateur AND b.statut = 'CONFIRMEE'
);

PROMPT ===== R6 (fenetrage RANK + cumul) : 3 meilleures seances par site =====
-- Énoncé : pour chaque site, les 3 séances qui rapportent le plus et le cumul de recette.
SELECT * FROM (
  SELECT c.ville AS site, s.id_seance, s.libelle, s.categorie,
         SUM(b.montant) AS recette,
         RANK() OVER (PARTITION BY c.id_cinema ORDER BY SUM(b.montant) DESC) AS rang_site,
         SUM(SUM(b.montant)) OVER (PARTITION BY c.id_cinema ORDER BY SUM(b.montant) DESC, s.id_seance
                                   ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumul_site
  FROM BILLETS b
  JOIN SEANCES s ON s.id_seance = b.id_seance
  JOIN CINEMAS c ON c.id_cinema = s.id_cinema
  WHERE b.statut = 'CONFIRMEE'
  GROUP BY c.id_cinema, c.ville, s.id_seance, s.libelle, s.categorie
) WHERE rang_site <= 3
ORDER BY site, rang_site;

PROMPT ===== R7 : taux de remplissage par categorie et par site =====
-- Énoncé : quel est le taux de remplissage (places confirmées / capacité) par catégorie et par site ?
SELECT c.ville AS site, s.categorie, COUNT(*) AS nb_seances,
       SUM(s.capacite) AS places_offertes,
       SUM(NVL(v.places,0)) AS places_confirmees,
       ROUND(100 * SUM(NVL(v.places,0)) / SUM(s.capacite), 1) AS taux_pct
FROM SEANCES s
JOIN CINEMAS c ON c.id_cinema = s.id_cinema
LEFT JOIN (SELECT id_seance, SUM(nb_places) AS places FROM BILLETS
           WHERE statut = 'CONFIRMEE' GROUP BY id_seance) v ON v.id_seance = s.id_seance
GROUP BY c.ville, s.categorie
ORDER BY taux_pct DESC
FETCH FIRST 10 ROWS ONLY;

PROMPT ===== R8 : seances en sur-reservation (detail de C7) =====
-- Énoncé : quelles séances ont plus de places confirmées que de capacité ?
SELECT s.id_seance, c.ville AS site, s.categorie, s.capacite,
       SUM(b.nb_places) AS places_confirmees,
       SUM(b.nb_places) - s.capacite AS depassement
FROM SEANCES s
JOIN CINEMAS c ON c.id_cinema = s.id_cinema
JOIN BILLETS b ON b.id_seance = s.id_seance AND b.statut = 'CONFIRMEE'
GROUP BY s.id_seance, c.ville, s.categorie, s.capacite
HAVING SUM(b.nb_places) > s.capacite
ORDER BY depassement DESC
FETCH FIRST 10 ROWS ONLY;

PROMPT ===== R9 (hierarchique, association reflexive CINEMAS.id_siege) : CA du reseau =====
-- Énoncé : afficher l'arbre siège -> sites avec la recette confirmée de chaque site.
COLUMN arbre FORMAT A22
SELECT LPAD(' ', 3*(LEVEL-1)) || h.ville AS arbre, h.role,
       NVL((SELECT SUM(b.montant) FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
            WHERE s.id_cinema = h.id_cinema AND b.statut = 'CONFIRMEE'), 0) AS ca_confirme
FROM CINEMAS h
START WITH h.id_siege IS NULL
CONNECT BY PRIOR h.id_cinema = h.id_siege
ORDER SIBLINGS BY h.ville;

PROMPT ===== R10 (fenetrage SUM OVER) : part de chaque categorie dans le CA du site =====
-- Énoncé : pour chaque site, quelle part du chiffre d'affaires confirmé revient à chaque catégorie ?
SELECT c.ville AS site, s.categorie, SUM(b.montant) AS ca,
       ROUND(100 * SUM(b.montant) / SUM(SUM(b.montant)) OVER (PARTITION BY c.id_cinema), 1) AS part_pct
FROM BILLETS b
JOIN SEANCES s ON s.id_seance = b.id_seance
JOIN CINEMAS c ON c.id_cinema = s.id_cinema
WHERE b.statut = 'CONFIRMEE' AND c.role = 'site'
GROUP BY c.id_cinema, c.ville, s.categorie
ORDER BY c.ville, ca DESC;
