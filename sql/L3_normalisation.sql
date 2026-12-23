-- ============================================================
-- L3 · Normalisation
-- Fichier des opérations « à plat » = une ligne par billet avec l'usager
-- et la séance (comme un export tableur). Toutes les dépendances
-- fonctionnelles proposées ci-dessous sont VÉRIFIÉES sur les données.
-- ============================================================
SET PAGESIZE 100 LINESIZE 180 FEEDBACK OFF
COLUMN dependance FORMAT A95
COLUMN violations FORMAT 999999

CREATE OR REPLACE VIEW V_BILLETS_PLAT AS
SELECT b.id_billet, b.id_groupe, b.statut, b.date_billet, b.nb_places, b.montant,
       b.id_spectateur, sp.nom AS spec_nom, sp.prenom AS spec_prenom, sp.email AS spec_email,
       sp.telephone AS spec_telephone, sp.ville AS spec_ville, sp.id_cinema AS spec_id_cinema,
       sp.date_inscription AS spec_date_inscription,
       b.id_seance, s.libelle AS sea_libelle, s.categorie AS sea_categorie, s.debut AS sea_debut,
       s.duree_minutes AS sea_duree, s.capacite AS sea_capacite, s.prix_unitaire AS sea_prix_unitaire,
       s.id_cinema AS cinema_id, c.nom AS cinema_nom, c.ville AS cinema_ville, c.role AS cinema_role
FROM BILLETS b
JOIN SPECTATEURS sp ON sp.id_spectateur = b.id_spectateur
JOIN SEANCES s      ON s.id_seance      = b.id_seance
JOIN CINEMAS c      ON c.id_cinema      = s.id_cinema;

PROMPT ===== Taille du fichier a plat =====
SELECT COUNT(*) AS lignes_a_plat, 25 AS colonnes FROM V_BILLETS_PLAT;

PROMPT ===== Verification des dependances fonctionnelles (0 violation = la DF tient) =====
-- Une DF X -> Y tient si aucune valeur de X n'a deux valeurs distinctes de Y.
SELECT 'DF1 id_billet -> toutes les colonnes (cle)' AS dependance,
       COUNT(*) - COUNT(DISTINCT id_billet) AS violations FROM V_BILLETS_PLAT
UNION ALL
SELECT 'DF2 id_spectateur -> nom, prenom, email, telephone, ville, id_cinema, date_inscription',
       COUNT(*) FROM (SELECT id_spectateur FROM V_BILLETS_PLAT GROUP BY id_spectateur
         HAVING COUNT(DISTINCT spec_nom||spec_prenom||spec_email||spec_telephone||spec_ville||spec_id_cinema||spec_date_inscription) > 1)
UNION ALL
SELECT 'DF3 id_seance -> libelle, categorie, debut, duree, capacite, prix_unitaire, cinema_id',
       COUNT(*) FROM (SELECT id_seance FROM V_BILLETS_PLAT GROUP BY id_seance
         HAVING COUNT(DISTINCT sea_libelle||sea_categorie||sea_debut||sea_duree||sea_capacite||sea_prix_unitaire||cinema_id) > 1)
UNION ALL
SELECT 'DF4 cinema_id -> nom, ville, role du cinema',
       COUNT(*) FROM (SELECT cinema_id FROM V_BILLETS_PLAT GROUP BY cinema_id
         HAVING COUNT(DISTINCT cinema_nom||cinema_ville||cinema_role) > 1)
UNION ALL
SELECT 'DF5 spec_email -> id_spectateur (e-mail = cle candidate)',
       COUNT(*) FROM (SELECT spec_email FROM V_BILLETS_PLAT GROUP BY spec_email
         HAVING COUNT(DISTINCT id_spectateur) > 1)
UNION ALL
SELECT 'DF6 (nb_places, sea_prix_unitaire) -> montant (attribut derive)',
       COUNT(*) FROM (SELECT nb_places, sea_prix_unitaire FROM V_BILLETS_PLAT GROUP BY nb_places, sea_prix_unitaire
         HAVING COUNT(DISTINCT montant) > 1)
UNION ALL
SELECT 'Contre-exemple : id_spectateur -> id_seance (ne doit PAS tenir)',
       COUNT(*) FROM (SELECT id_spectateur FROM V_BILLETS_PLAT GROUP BY id_spectateur
         HAVING COUNT(DISTINCT id_seance) > 1);

PROMPT ===== Verification de la dependance montant = nb_places x prix_unitaire =====
SELECT COUNT(*) AS billets_montant_different_du_calcul
FROM V_BILLETS_PLAT WHERE ABS(montant - nb_places * sea_prix_unitaire) > 0.005;

/*
ANALYSE
- Clé du fichier à plat : id_billet (DF1).
- 2NF : le fichier à plat viole la 2NF seulement si la clé est composée ; ici elle est simple,
  mais il viole la 3NF : les attributs de l'usager (DF2) et de la séance (DF3) dépendent de
  id_spectateur et id_seance, qui ne sont pas la clé ; les attributs du cinéma (DF4)
  dépendent de cinema_id, lui-même déterminé par id_seance (dépendance transitive).
- Redondance mesurée : les 25 colonnes répètent 378 228 fois les données de 20 732 usagers,
  7 519 séances et 4 cinémas.

DÉCOMPOSITION EN 3NF (et BCNF, chaque déterminant est une clé) = schéma de L1 :
  CINEMAS(id_cinema, nom, ville, role, id_siege)
  SPECTATEURS(id_spectateur, nom, prenom, email, telephone, ville, id_cinema, date_inscription)
  SEANCES(id_seance, libelle, categorie, id_cinema, debut, duree_minutes, capacite, prix_unitaire)
  BILLETS(id_billet, id_spectateur, id_seance, date_billet, nb_places, montant, statut, id_groupe)
  La décomposition est sans perte (jointures sur les clés primaires/étrangères) et conserve les
  dépendances : DF2 -> SPECTATEURS, DF3 -> SEANCES, DF4 -> CINEMAS, DF1 -> BILLETS.

DÉNORMALISATION ASSUMÉE : BILLETS.montant
  DF6 (nb_places, prix_unitaire) -> montant : montant est dérivable. Dans BILLETS le déterminant
  (nb_places, prix de la séance) n'est pas une clé : BILLETS n'est donc pas en BCNF.
  Nous gardons montant pour trois raisons :
   1. il conserve le prix réellement payé si le tarif d'une séance change ensuite (tarif réduit, groupe) ;
   2. les agrégats financiers (C5, R1, R3, R10) lisent le montant dans BILLETS sans calcul ; la
      mesure complémentaire de sql/L5_performance.sql compare SUM(montant) (1 912 blocs lus) à
      SUM(nb_places x prix_unitaire) avec jointure vers SEANCES (2 340 blocs), soit environ 18 % de blocs en moins ;
   3. CK_BIL_MONTANT et le chargement (L2b) rejettent les montants négatifs.
  Coût : risque d'incohérence si on modifie nb_places sans recalculer montant. Contrôle ci-dessus
  (billets_montant_different_du_calcul) et le package PKG_CINEMA (L4) qui calcule montant = nb_places x prix.
*/
