OPTIONS (SKIP=1, ROWS=20000)
LOAD DATA
CHARACTERSET UTF8
INFILE '/tmp/projet9/data/billets.csv'
BADFILE '/tmp/projet9/evidence/billets.bad'
APPEND INTO TABLE STG_BILLETS
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
TRAILING NULLCOLS
(id_billet, id_spectateur, id_seance, date_billet, nb_places, montant, statut, id_groupe)
