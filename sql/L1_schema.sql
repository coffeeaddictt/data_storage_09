-- ============================================================
-- L1 · Modèle relationnel — Cinéma indépendant multi-sites
-- Groupe 09 · Data Storage Systems · EFREI
-- Connexion : CINEMA / cinema @ FREEPDB1 (créé par 00_setup_system.sql)
-- ============================================================
SET DEFINE OFF

-- ============================================================
-- Nettoyage (rejouable)
-- ============================================================
BEGIN
  FOR t IN (SELECT table_name FROM user_tables
            WHERE table_name IN ('BILLETS','PROGRAMMATION','FILMS','SEANCES',
                                 'SPECTATEURS','SPECTATEURS_DOUBLONS','CINEMAS',
                                 'REJETS_BILLETS','AUDIT_BILLETS')) LOOP
    EXECUTE IMMEDIATE 'DROP TABLE ' || t.table_name || ' CASCADE CONSTRAINTS PURGE';
  END LOOP;
  FOR s IN (SELECT sequence_name FROM user_sequences
            WHERE sequence_name IN ('SEQ_CINEMA','SEQ_SPECTATEUR','SEQ_SEANCE','SEQ_BILLET',
                                    'SEQ_REJET','SEQ_FILM','SEQ_PROG','SEQ_GROUPE')) LOOP
    EXECUTE IMMEDIATE 'DROP SEQUENCE ' || s.sequence_name;
  END LOOP;
END;
/

-- ============================================================
-- Règles de gestion (16)
-- RG01 Un cinéma a un rôle : « siège » ou « site ».
-- RG02 Il existe un seul siège (Paris) ; chaque site est rattaché au siège
--      (association réflexive CINEMAS.id_siege -> CINEMAS.id_cinema).
-- RG03 Les trois sites sont Nancy, Metz et Reims.
-- RG04 Chaque spectateur est inscrit dans un cinéma du réseau.
-- RG05 L'adresse e-mail identifie une personne : unique après mise en minuscules
--      et suppression des espaces (les doublons sont fusionnés et tracés, RG14).
-- RG06 Une séance est projetée dans un seul cinéma ; sa capacité est > 0.
-- RG07 Le prix unitaire d'une séance est > 0 ; sa durée est > 0.
-- RG08 Catégories de séance : avant-première, VO, VF, ciné-club, jeune public.
-- RG09 Un billet est valide s'il est passé avant ou au début de la séance.
-- RG10 Le montant d'un billet est >= 0 ; le nombre de places est > 0.
-- RG11 Le statut d'un billet est CONFIRMEE ou ANNULEE.
-- RG12 Un id_groupe non nul regroupe les billets d'une même opération groupée ;
--      une opération groupée créée par PKG_CINEMA engage au moins deux sites.
--      (Les données reçues contiennent aussi des groupes mono-site : conservés, mesurés en C8.)
-- RG13 Les places confirmées d'une séance ne dépassent pas sa capacité pour toute
--      nouvelle opération (trigger L4) ; les données reçues contiennent des
--      sur-réservations conservées et mesurées (C7).
-- RG14 Un spectateur sans e-mail reçoit l'e-mail SPECTATEUR_<id>@INCONNU.LOCAL ;
--      un doublon d'e-mail est rattaché à la personne conservée (table SPECTATEURS_DOUBLONS).
-- RG15 Un film est programmé dans un cinéma sur une séance (association ternaire
--      porteuse PROGRAMMATION, attribut tarif_special) ; une séance projette un seul film.
-- RG16 La durée d'un film est > 0.
-- ============================================================

CREATE SEQUENCE SEQ_CINEMA     START WITH 10;
CREATE SEQUENCE SEQ_SPECTATEUR START WITH 100000;
CREATE SEQUENCE SEQ_SEANCE     START WITH 100000;
CREATE SEQUENCE SEQ_BILLET     START WITH 1000000;
CREATE SEQUENCE SEQ_REJET      START WITH 1;
CREATE SEQUENCE SEQ_FILM       START WITH 1;
CREATE SEQUENCE SEQ_PROG       START WITH 1;
-- nouveaux groupes : G100000, G100001... (le fichier reçu va jusqu'à G02169)
CREATE SEQUENCE SEQ_GROUPE     START WITH 100000;

-- CINEMAS : siège + 3 sites. Association réflexive id_siege (RG02)
CREATE TABLE CINEMAS (
  id_cinema NUMBER(5)     CONSTRAINT PK_CINEMA PRIMARY KEY,
  nom       VARCHAR2(100) CONSTRAINT NN_CINEMA_NOM   NOT NULL,
  ville     VARCHAR2(100) CONSTRAINT NN_CINEMA_VILLE NOT NULL,
  role      VARCHAR2(10)  CONSTRAINT NN_CINEMA_ROLE  NOT NULL,
  id_siege  NUMBER(5),
  CONSTRAINT CK_CINEMA_ROLE  CHECK (role IN ('siège','site')),
  CONSTRAINT FK_CINEMA_SIEGE FOREIGN KEY (id_siege) REFERENCES CINEMAS(id_cinema),
  CONSTRAINT CK_CINEMA_SIEGE CHECK ((role = 'siège' AND id_siege IS NULL)
                                 OR (role = 'site'  AND id_siege IS NOT NULL))
);

-- SPECTATEURS : une ligne par personne (e-mail normalisé unique)
CREATE TABLE SPECTATEURS (
  id_spectateur    NUMBER(8)     CONSTRAINT PK_SPECTATEUR PRIMARY KEY,
  nom              VARCHAR2(100) CONSTRAINT NN_SPEC_NOM    NOT NULL,
  prenom           VARCHAR2(100) CONSTRAINT NN_SPEC_PRENOM NOT NULL,
  email            VARCHAR2(200) CONSTRAINT NN_SPEC_EMAIL  NOT NULL,
  telephone        VARCHAR2(20),
  ville            VARCHAR2(100),
  id_cinema        NUMBER(5)     CONSTRAINT NN_SPEC_CINEMA NOT NULL,
  date_inscription DATE          CONSTRAINT NN_SPEC_DATE   NOT NULL,
  CONSTRAINT UQ_SPEC_EMAIL  UNIQUE (email),
  CONSTRAINT CK_SPEC_EMAIL  CHECK (email = LOWER(TRIM(email))),
  CONSTRAINT FK_SPEC_CINEMA FOREIGN KEY (id_cinema) REFERENCES CINEMAS(id_cinema)
);

-- Trace des doublons fusionnés (rien n'est retiré sans être dit : RG14)
CREATE TABLE SPECTATEURS_DOUBLONS (
  id_spectateur_source  NUMBER(8) CONSTRAINT PK_SPEC_DOUBLON PRIMARY KEY,
  id_spectateur_retenu  NUMBER(8) CONSTRAINT NN_DOUBLON_RETENU NOT NULL,
  email_normalise       VARCHAR2(200),
  CONSTRAINT FK_DOUBLON_RETENU FOREIGN KEY (id_spectateur_retenu)
    REFERENCES SPECTATEURS(id_spectateur)
);

-- SEANCES : les ressources datées
CREATE TABLE SEANCES (
  id_seance     NUMBER(8)     CONSTRAINT PK_SEANCE PRIMARY KEY,
  libelle       VARCHAR2(200) CONSTRAINT NN_SEA_LIBELLE NOT NULL,
  categorie     VARCHAR2(30)  CONSTRAINT NN_SEA_CATEG   NOT NULL,
  id_cinema     NUMBER(5)     CONSTRAINT NN_SEA_CINEMA  NOT NULL,
  debut         TIMESTAMP     CONSTRAINT NN_SEA_DEBUT   NOT NULL,
  duree_minutes NUMBER(5)     CONSTRAINT NN_SEA_DUREE   NOT NULL,
  capacite      NUMBER(5)     CONSTRAINT NN_SEA_CAPA    NOT NULL,
  prix_unitaire NUMBER(8,2)   CONSTRAINT NN_SEA_PRIX    NOT NULL,
  CONSTRAINT FK_SEA_CINEMA FOREIGN KEY (id_cinema) REFERENCES CINEMAS(id_cinema),
  CONSTRAINT CK_SEA_CATEG  CHECK (categorie IN ('avant-première','VO','VF','ciné-club','jeune public')),
  CONSTRAINT CK_SEA_CAPA   CHECK (capacite > 0),
  CONSTRAINT CK_SEA_PRIX   CHECK (prix_unitaire > 0),
  CONSTRAINT CK_SEA_DUREE  CHECK (duree_minutes > 0)
);

-- BILLETS : les opérations valides (les autres vont dans REJETS_BILLETS)
CREATE TABLE BILLETS (
  id_billet     NUMBER(10)   CONSTRAINT PK_BILLET PRIMARY KEY,
  id_spectateur NUMBER(8)    CONSTRAINT NN_BIL_SPEC NOT NULL,
  id_seance     NUMBER(8)    CONSTRAINT NN_BIL_SEA  NOT NULL,
  date_billet   TIMESTAMP    CONSTRAINT NN_BIL_DATE NOT NULL,
  nb_places     NUMBER(4)    CONSTRAINT NN_BIL_NB   NOT NULL,
  montant       NUMBER(10,2) CONSTRAINT NN_BIL_MONT NOT NULL,
  statut        VARCHAR2(10) CONSTRAINT NN_BIL_STAT NOT NULL,
  id_groupe     VARCHAR2(12),                 -- ex. G00001 (texte dans le fichier reçu)
  CONSTRAINT FK_BIL_SPEC    FOREIGN KEY (id_spectateur) REFERENCES SPECTATEURS(id_spectateur),
  CONSTRAINT FK_BIL_SEA     FOREIGN KEY (id_seance)     REFERENCES SEANCES(id_seance),
  CONSTRAINT CK_BIL_STATUT  CHECK (statut IN ('CONFIRMEE','ANNULEE')),
  CONSTRAINT CK_BIL_MONTANT CHECK (montant >= 0),
  CONSTRAINT CK_BIL_PLACES  CHECK (nb_places > 0)
);

-- REJETS_BILLETS : rejet tracé des opérations non valides (RG09, RG10, séance inconnue)
CREATE TABLE REJETS_BILLETS (
  id_rejet      NUMBER(10)    CONSTRAINT PK_REJET PRIMARY KEY,
  id_billet_src NUMBER(10),
  motif         VARCHAR2(60)  CONSTRAINT NN_REJ_MOTIF NOT NULL,
  ligne_csv     VARCHAR2(400),
  date_rejet    DATE DEFAULT SYSDATE,
  CONSTRAINT CK_REJ_MOTIF CHECK (motif IN ('SEANCE_INCONNUE','MONTANT_NEGATIF','DATE_APRES_DEBUT'))
);

-- FILMS (ajout du groupe : le fichier reçu ne contient pas de films)
CREATE TABLE FILMS (
  id_film       NUMBER(8)     CONSTRAINT PK_FILM PRIMARY KEY,
  titre         VARCHAR2(200) CONSTRAINT NN_FILM_TITRE NOT NULL,
  realisateur   VARCHAR2(200) CONSTRAINT NN_FILM_REAL  NOT NULL,
  duree_minutes NUMBER(5)     CONSTRAINT NN_FILM_DUREE NOT NULL,
  synopsis      VARCHAR2(1000),
  CONSTRAINT UQ_FILM_TITRE_REAL UNIQUE (titre, realisateur),
  CONSTRAINT CK_FILM_DUREE CHECK (duree_minutes > 0)
);

-- PROGRAMMATION : association ternaire porteuse FILM x CINEMA x SEANCE (RG15)
CREATE TABLE PROGRAMMATION (
  id_prog       NUMBER(10) CONSTRAINT PK_PROG PRIMARY KEY,
  id_film       NUMBER(8)  CONSTRAINT NN_PROG_FILM   NOT NULL,
  id_cinema     NUMBER(5)  CONSTRAINT NN_PROG_CINEMA NOT NULL,
  id_seance     NUMBER(8)  CONSTRAINT NN_PROG_SEA    NOT NULL,
  tarif_special NUMBER(8,2),
  CONSTRAINT FK_PROG_FILM   FOREIGN KEY (id_film)   REFERENCES FILMS(id_film),
  CONSTRAINT FK_PROG_CINEMA FOREIGN KEY (id_cinema) REFERENCES CINEMAS(id_cinema),
  CONSTRAINT FK_PROG_SEA    FOREIGN KEY (id_seance) REFERENCES SEANCES(id_seance),
  CONSTRAINT UQ_PROG_SEA    UNIQUE (id_seance),
  CONSTRAINT CK_PROG_TARIF  CHECK (tarif_special IS NULL OR tarif_special > 0)
);

-- Index de jointure
CREATE INDEX IDX_BIL_SPEC    ON BILLETS(id_spectateur);
CREATE INDEX IDX_BIL_SEA     ON BILLETS(id_seance);
CREATE INDEX IDX_BIL_GROUPE  ON BILLETS(id_groupe);
CREATE INDEX IDX_SEA_CINEMA  ON SEANCES(id_cinema);
CREATE INDEX IDX_SPEC_CINEMA ON SPECTATEURS(id_cinema);
CREATE INDEX IDX_PROG_FILM   ON PROGRAMMATION(id_film);
CREATE INDEX IDX_PROG_CINEMA ON PROGRAMMATION(id_cinema);

PROMPT L1 : schema cree.
COLUMN table_name FORMAT A25
SELECT table_name, (SELECT COUNT(*) FROM user_constraints c WHERE c.table_name = t.table_name
                    AND constraint_name NOT LIKE 'SYS\_%' ESCAPE '\') AS contraintes_nommees
FROM user_tables t WHERE table_name IN
 ('CINEMAS','SPECTATEURS','SPECTATEURS_DOUBLONS','SEANCES','BILLETS','REJETS_BILLETS','FILMS','PROGRAMMATION')
ORDER BY 1;
