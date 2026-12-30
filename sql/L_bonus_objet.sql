SET DEFINE OFF SERVEROUTPUT ON FEEDBACK OFF PAGESIZE 100 LINESIZE 200
COLUMN type_reel   FORMAT A15
COLUMN affichage   FORMAT A110
COLUMN titre       FORMAT A22
COLUMN film_a      FORMAT A22
COLUMN film_b      FORMAT A22
COLUMN categorie   FORMAT A16
COLUMN ville       FORMAT A8
COLUMN recommande  FORMAT A10
COLUMN resultat    FORMAT A10

BEGIN EXECUTE IMMEDIATE 'DROP TABLE FILMS_OBJ PURGE'; EXCEPTION WHEN OTHERS THEN NULL; END;
/
BEGIN EXECUTE IMMEDIATE 'DROP TYPE T_FILM_ENRICHI FORCE'; EXCEPTION WHEN OTHERS THEN NULL; END;
/
BEGIN EXECUTE IMMEDIATE 'DROP TYPE T_FILM FORCE'; EXCEPTION WHEN OTHERS THEN NULL; END;
/

CREATE OR REPLACE TYPE T_FILM AS OBJECT (
  id_film       NUMBER(8),
  titre         VARCHAR2(200),
  realisateur   VARCHAR2(200),
  duree_minutes NUMBER(5),
  MEMBER FUNCTION affichage RETURN VARCHAR2,
  ORDER MEMBER FUNCTION compare (autre T_FILM) RETURN INTEGER
) NOT FINAL;
/

CREATE OR REPLACE TYPE BODY T_FILM AS
  MEMBER FUNCTION affichage RETURN VARCHAR2 IS
  BEGIN
    RETURN titre || ' (' || realisateur || ', ' || duree_minutes || ' min)';
  END;

  ORDER MEMBER FUNCTION compare (autre T_FILM) RETURN INTEGER IS
  BEGIN
    IF SELF.duree_minutes < autre.duree_minutes THEN RETURN -1;
    ELSIF SELF.duree_minutes > autre.duree_minutes THEN RETURN 1;
    ELSIF SELF.titre < autre.titre THEN RETURN -1;
    ELSIF SELF.titre > autre.titre THEN RETURN 1;
    END IF;
    RETURN 0;
  END;
END;
/

CREATE OR REPLACE TYPE T_FILM_ENRICHI UNDER T_FILM (
  categorie       VARCHAR2(30),
  nb_seances      NUMBER(6),
  capacite_totale NUMBER(10),
  places_vendues  NUMBER(10),
  recette         NUMBER(12,2),
  OVERRIDING MEMBER FUNCTION affichage RETURN VARCHAR2,
  MEMBER FUNCTION taux_remplissage RETURN NUMBER,
  MEMBER FUNCTION est_recommande (p_seuil NUMBER) RETURN VARCHAR2
);
/

CREATE OR REPLACE TYPE BODY T_FILM_ENRICHI AS
  OVERRIDING MEMBER FUNCTION affichage RETURN VARCHAR2 IS
  BEGIN
    RETURN (SELF AS T_FILM).affichage() || ' - ' || categorie || ', ' || nb_seances || ' seances, '
           || places_vendues || ' places, remplissage ' || TO_CHAR(SELF.taux_remplissage(), 'FM990.00') || ' %';
  END;

  MEMBER FUNCTION taux_remplissage RETURN NUMBER IS
  BEGIN
    IF NVL(capacite_totale, 0) = 0 THEN RETURN 0; END IF;
    RETURN ROUND(100 * places_vendues / capacite_totale, 2);
  END;

  MEMBER FUNCTION est_recommande (p_seuil NUMBER) RETURN VARCHAR2 IS
  BEGIN
    IF SELF.taux_remplissage() >= p_seuil THEN RETURN 'OUI'; END IF;
    RETURN 'NON';
  END;
END;
/

CREATE TABLE FILMS_OBJ OF T_FILM (
  CONSTRAINT PK_FILMS_OBJ    PRIMARY KEY (id_film),
  CONSTRAINT NN_FOBJ_TITRE   CHECK (titre IS NOT NULL),
  CONSTRAINT NN_FOBJ_REAL    CHECK (realisateur IS NOT NULL),
  CONSTRAINT CK_FOBJ_DUREE   CHECK (duree_minutes > 0)
);

INSERT INTO FILMS_OBJ
WITH ventes AS (
  SELECT id_seance, SUM(nb_places) AS places, SUM(montant) AS recette
  FROM BILLETS WHERE statut = 'CONFIRMEE' GROUP BY id_seance),
par_categorie AS (
  SELECT s.categorie, COUNT(*) AS nb_seances, SUM(s.capacite) AS capacite,
         SUM(NVL(v.places, 0)) AS places, SUM(NVL(v.recette, 0)) AS recette
  FROM SEANCES s LEFT JOIN ventes v ON v.id_seance = s.id_seance
  GROUP BY s.categorie),
film_categorie AS (
  SELECT DISTINCT p.id_film, s.categorie
  FROM PROGRAMMATION p JOIN SEANCES s ON s.id_seance = p.id_seance)
SELECT T_FILM_ENRICHI(f.id_film, f.titre, f.realisateur, f.duree_minutes,
                      c.categorie, c.nb_seances, c.capacite, c.places, c.recette)
FROM FILMS f
JOIN film_categorie fc ON fc.id_film = f.id_film
JOIN par_categorie c   ON c.categorie = fc.categorie;

INSERT INTO FILMS_OBJ VALUES (T_FILM(900, 'Le Dernier Quai', 'Nadia Benali', 101));
INSERT INTO FILMS_OBJ VALUES (T_FILM(901, 'Lumiere d''Hiver', 'Hugo Lemaire', 128));
COMMIT;

PROMPT ===== B1 : polymorphisme, affichage() appelle la version du type reel de chaque ligne =====
SELECT f.id_film,
       CASE WHEN VALUE(f) IS OF (ONLY T_FILM) THEN 'T_FILM' ELSE 'T_FILM_ENRICHI' END AS type_reel,
       f.affichage() AS affichage
FROM FILMS_OBJ f
ORDER BY f.id_film;

PROMPT
PROMPT ===== B2 : tri par la methode ORDER compare() (duree puis titre) =====
SELECT f.titre, f.duree_minutes
FROM FILMS_OBJ f
ORDER BY VALUE(f);

PROMPT
PROMPT ===== B3 : comparaison deux a deux par compare() =====
SELECT a.titre AS film_a, b.titre AS film_b, a.compare(VALUE(b)) AS compare_a_b
FROM FILMS_OBJ a JOIN FILMS_OBJ b ON a.id_film < b.id_film
WHERE a.id_film IN (1, 2, 900)
ORDER BY a.id_film, b.id_film;

PROMPT
PROMPT ===== B4 : sous-type seulement, TREAT et methodes taux_remplissage() et est_recommande(60) =====
SELECT TREAT(VALUE(f) AS T_FILM_ENRICHI).categorie                  AS categorie,
       f.titre,
       TREAT(VALUE(f) AS T_FILM_ENRICHI).nb_seances                 AS nb_seances,
       TREAT(VALUE(f) AS T_FILM_ENRICHI).places_vendues             AS places_vendues,
       TREAT(VALUE(f) AS T_FILM_ENRICHI).taux_remplissage()         AS taux,
       TREAT(VALUE(f) AS T_FILM_ENRICHI).est_recommande(60)         AS recommande
FROM FILMS_OBJ f
WHERE VALUE(f) IS OF (T_FILM_ENRICHI)
ORDER BY taux DESC;

PROMPT
PROMPT ===== B5 : jointure avec le modele relationnel, films recommandes par site =====
SELECT c.ville, f.titre, p.tarif_special,
       TREAT(VALUE(f) AS T_FILM_ENRICHI).est_recommande(60) AS recommande
FROM FILMS_OBJ f
JOIN PROGRAMMATION p ON p.id_film = f.id_film
JOIN CINEMAS c       ON c.id_cinema = p.id_cinema
WHERE VALUE(f) IS OF (T_FILM_ENRICHI)
  AND TREAT(VALUE(f) AS T_FILM_ENRICHI).est_recommande(60) = 'OUI'
ORDER BY c.ville;

PROMPT
PROMPT ===== B6 : coherence avec C9 (places vendues de l objet = places confirmees par categorie) =====
SELECT TREAT(VALUE(f) AS T_FILM_ENRICHI).categorie AS categorie,
       TREAT(VALUE(f) AS T_FILM_ENRICHI).places_vendues AS places_objet,
       (SELECT SUM(b.nb_places) FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
        WHERE b.statut = 'CONFIRMEE' AND s.categorie = TREAT(VALUE(f) AS T_FILM_ENRICHI).categorie) AS places_c9,
       CASE WHEN TREAT(VALUE(f) AS T_FILM_ENRICHI).places_vendues =
                 (SELECT SUM(b.nb_places) FROM BILLETS b JOIN SEANCES s ON s.id_seance = b.id_seance
                  WHERE b.statut = 'CONFIRMEE' AND s.categorie = TREAT(VALUE(f) AS T_FILM_ENRICHI).categorie)
            THEN 'IDENTIQUE' ELSE 'DIFFERENT' END AS resultat
FROM FILMS_OBJ f
WHERE VALUE(f) IS OF (T_FILM_ENRICHI)
ORDER BY 1;

PROMPT
PROMPT ===== B7 : appel des methodes en PL/SQL (substitution d un sous-type dans une variable T_FILM) =====
DECLARE
  v_film T_FILM;
  v_meilleur T_FILM;
BEGIN
  FOR r IN (SELECT VALUE(f) AS obj FROM FILMS_OBJ f ORDER BY f.id_film) LOOP
    v_film := r.obj;
    IF v_meilleur IS NULL OR v_film.compare(v_meilleur) > 0 THEN
      v_meilleur := v_film;
    END IF;
  END LOOP;
  DBMS_OUTPUT.PUT_LINE('film le plus long : ' || v_meilleur.affichage());
  IF v_meilleur IS OF (T_FILM_ENRICHI) THEN
    DBMS_OUTPUT.PUT_LINE('recommande : ' || TREAT(v_meilleur AS T_FILM_ENRICHI).est_recommande(60));
  ELSE
    DBMS_OUTPUT.PUT_LINE('pas encore programme : aucune statistique de vente');
  END IF;
END;
/
