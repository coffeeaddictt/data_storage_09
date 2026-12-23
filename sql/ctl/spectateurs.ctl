OPTIONS (SKIP=1, ROWS=20000)
LOAD DATA
CHARACTERSET UTF8
INFILE '/tmp/projet9/data/spectateurs.csv'
BADFILE '/tmp/projet9/evidence/spectateurs.bad'
APPEND INTO TABLE STG_SPECTATEURS
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
TRAILING NULLCOLS
(id_spectateur, nom, prenom, email, telephone, ville, id_cinema, date_inscription)
