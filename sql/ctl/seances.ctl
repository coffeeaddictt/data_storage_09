OPTIONS (SKIP=1, ROWS=20000)
LOAD DATA
CHARACTERSET UTF8
INFILE '/tmp/projet9/data/seances.csv'
BADFILE '/tmp/projet9/evidence/seances.bad'
APPEND INTO TABLE STG_SEANCES
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
TRAILING NULLCOLS
(id_seance, libelle, categorie, id_cinema, debut, duree_minutes, capacite, prix_unitaire)
