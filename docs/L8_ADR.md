# L8 · Architecture Decision Records — groupe 09, cinéma indépendant (Nancy, Metz, Reims)

Toutes les mesures citées viennent des traces du dépôt (`evidence/`), produites par `scripts/run_all.sh` sur nos CSV : 20 820 lignes de spectateurs, 7 519 séances, 378 708 billets.

---

## ADR-01 · Garantir l'opération groupée multi-sites dans Oracle, par une procédure qui verrouille les séances

**Statut :** accepté le 23/12/2026.

### 1. Contexte
L'opération groupée est la carte d'abonnement avec séances spéciales communes : un spectateur prend des places sur des séances de plusieurs sites sous un même `id_groupe`. Elle doit être tout ou rien et ne jamais dépasser la capacité d'une séance, y compris au pic des avant-premières, quand beaucoup de clients visent les dernières places de la même séance. Volumes : 2 169 `id_groupe`, 6 514 billets concernés (1,7 % des 378 708 lignes) ; 1 522 groupes engagent au moins deux sites (C8), 647 sont mono-site. Le jour le plus chargé compte 16 042 opérations valides (C4, 11/02/2026).
**Contrainte imposée :** le chargement des CSV conserve les données reçues (on ne retire rien sans le dire) ; or 20 séances reçues sont déjà en sur-réservation (C7).

### 2. Options envisagées
- **A.** Oracle : colonne `id_groupe` dans `BILLETS`, procédure `PKG_CINEMA.RESERVER_GROUPE` qui verrouille les séances (`SELECT … FOR UPDATE`, ordre croissant des identifiants) et trigger composé `TRG_CHECK_CAPACITE` pour les insertions directes.
- **B.** Oracle : table `FORFAITS` (une ligne par groupe) reliée aux billets, contrôle de capacité par contrainte différée sur une colonne `places_vendues` de `SEANCES`.
- **C.** Redis : compteur de places par séance décrémenté par un script Lua atomique ; Oracle écrit les billets ensuite, en asynchrone.
- **D.** MongoDB : un document par groupe contenant toutes ses lignes, écrit en une transaction multi-documents avec les compteurs des séances.

### 3. Critères
| Critère | A · Oracle + verrou | B · table FORFAITS | C · Redis d'abord | D · document MongoDB |
|---|---|---|---|---|
| Cohérence (tout ou rien, capacité) | ++ (0 sur-réservation sous deux sessions, mesuré) | ++ (ACID) | − (compteur juste, mais billet écrit plus tard : perte possible entre les deux) | + (transaction multi-documents, plus lente, hors du schéma relationnel) |
| Disponibilité au pic | + (une session attend le verrou de la séance) | + (même verrou, sur `SEANCES`) | ++ (aucune attente) | + (primaire de chaque shard) |
| Latence | + (attente de 3,5 s mesurée dans le pire cas) | + | ++ (débit mesuré par `redis-benchmark`, `evidence/L7_redis.txt`) | + |
| Volumétrie | ++ (6 514 lignes ; aucune table de plus) | + (2 169 lignes d'une table sans attribut propre) | ++ | + (deux copies du billet : MongoDB et Oracle) |
| Coût | ++ (aucun composant de plus) | + (une table, une colonne à maintenir) | − (un serveur de plus, reprise à écrire) | −− (cluster et synchronisation avec Oracle) |
| Sécurité, chiffrement | ++ (rôles, VPD, masquage et audit de L5 s'appliquent ; chiffrement en transit TCPS à activer) | ++ (idem) | − (pas de rôle par ligne ; chiffrement TLS à activer) | + (rôles par collection, TLS à activer) |

### 4. Mesures
- **Concurrence**, deux sessions sur une séance de capacité 10 dont 8 places prises (`evidence/L4b_concurrence.txt`) : sans protection, les deux lisent « il reste 2 places » et la séance finit à 12 places pour 10 ; avec le verrou, la seconde session attend 3,5 s le `COMMIT` de la première, recompte et reçoit `ORA-20001` : 10 places pour 10.
- **Package** (`evidence/L4_fiabilite.txt`) : groupe sur 2 sites accepté ; groupe dont une séance est pleine refusé, 2 places confirmées avant comme après (aucun billet partiel) ; groupe mono-site refusé.
- **C7 = 20** séances déjà sur-réservées dans les données reçues : une contrainte `CHECK` ou différée (option B) rejetterait le chargement ; le trigger de A ne contrôle que les séances touchées par une nouvelle instruction.
- **C8 = 1 522 / 2 169** : un groupe n'a aucun attribut propre (ni prix, ni date distincts des billets) : la table de B serait vide de sens.
- **Redis** (`evidence/L7_redis.txt`) : 2 000 demandes en parallèle sur 100 places donnent 100 acceptées et 1 900 refusées ; en revanche un `GET` suivi d'un `DECR` par deux clients amène la séance à −1 : sans Lua, Redis sur-réserve aussi.

### 5. Décision
Nous choisissons **A** parce que c'est la seule option qui garantit tout ou rien et capacité dans le même moteur que les billets, sans composant de plus, et qu'elle respecte la contrainte de conservation (les 20 séances reçues restent telles quelles). Redis (option C) est gardé en **filtre devant le guichet** pendant le pic, jamais comme source de vérité.

### 6. Conséquences et risques
- **Facile** : une seule transaction ; l'audit (`AUDIT_BILLETS`), la sécurité par ligne et le masquage de L5 couvrent les groupes sans travail de plus ; une annulation passe par `ANNULER_GROUPE`.
- **Difficile** : le verrou sérialise les réservations d'une même séance ; une avant-première très demandée devient un point de contention.
- **Risque d'interblocage** entre deux groupes qui partagent des séances. Parade : verrouillage dans l'ordre croissant des `id_seance`.
- **Risque** : les 20 séances sur-réservées reçues. Parade : aucun nouveau billet confirmé n'y est accepté ; elles sont listées par C7 et par la requête R8.
- **Seuil de révision** : si l'attente moyenne sur le verrou dépasse 1 s au pic, ou si plus de 5 % des sessions attendent plus de 3 s, nous reprendrons l'option C avec écriture Oracle synchrone derrière le compteur Redis.

### 7. Volet RGPD
- **Données personnelles concernées** : `id_spectateur` dans `BILLETS` (pseudonyme), relié à nom, prénom, e-mail et téléphone dans `SPECTATEURS` ; le journal `AUDIT_BILLETS` ne garde que l'identifiant et les montants.
- **Minimisation (qui voit quoi)** : la direction lit `V_BILLETS_STATS` (aucun identifiant de personne) ; la caisse lit `V_BILLETS_CAISSE` (nom et prénom, jamais e-mail ni téléphone, masqués en `xxxx@example.org` et `06********`) ; le compte de Nancy ne voit que les 81 962 billets de Nancy (VPD) ; tout accès direct aux tables est refusé (`ORA-00942`). Preuve : `evidence/L5c_preuves.txt`.
- **Conservation** (proposition du groupe, à valider avec le délégué à la protection des données) : identité d'un spectateur 3 ans après sa dernière activité ; billets et montants 10 ans pour la comptabilité, sans identité après anonymisation ; journal d'audit 1 an. Mécanisme : purge planifiée appelant `PRC_EFFACER_SPECTATEUR` pour les spectateurs sans billet depuis 3 ans.
- **Effacement, copies comprises** : `PRC_EFFACER_SPECTATEUR` anonymise la ligne du siège et celles des fragments de Nancy, Metz et Reims, puis écrit `JOURNAL_EFFACEMENT` (démonstration : 2 copies traitées, `evidence/L6c_rgpd_effacement.txt`). Les billets restent, sans identité. Redis et MongoDB ne contiennent aucune donnée personnelle (vérifié en fin de `L7_redis.sh` et `L7_mongodb.js`) : rien à y effacer. Sauvegardes (politique proposée : 30 jours) : elles contiennent encore l'identité jusqu'à leur expiration ; après toute restauration, la procédure est rejouée pour chaque identifiant de `JOURNAL_EFFACEMENT`.
- **Localisation et transferts** : conteneurs Oracle, MongoDB et Redis sur le même poste, dans l'Union européenne ; aucun transfert hors UE ; un service managé (AWS RDS) ne serait retenu qu'en région UE (Paris ou Francfort).

### 8. Liens
L1 (RG12, RG13), L4 (`sql/L4_fiabilite.sql`, `scripts/demo_concurrence.sh`), L5 (`sql/L5b_securite.sql`), L7 (`redis/L7_redis.sh`), ADR-02.

---

## ADR-02 · Répartir les données selon le site de la séance : un schéma Oracle par site et une clé de sharding MongoDB {site_id, _id} avec une zone par site

**Statut :** accepté le 24/12/2026.

### 1. Contexte
Le réseau a un siège (Paris) et trois sites. Les opérations se répartissent très inégalement : Metz porte 46,1 % des séances et 46,1 % des billets, Nancy moins du quart.

| Site | Séances | Billets valides | CA confirmé (C5) |
|---|---|---|---|
| Nancy | 1 621 (21,6 %) | 81 962 | 1 593 780 |
| Metz | 3 467 (46,1 %) | 174 453 | 3 376 836 |
| Reims | 2 431 (32,3 %) | 121 813 | 2 341 345 |

Les requêtes courantes sont mono-site (programme, ventes, tableau de bord du site) ; seuls le siège et 12 469 spectateurs multi-sites (C6) ont besoin d'une vue globale.
**Contrainte imposée :** l'énoncé exige une fragmentation par site avec plusieurs schémas, des liens et des vues globales, et une collection MongoDB shardée dont la clé est justifiée par la répartition mesurée.

### 2. Options envisagées
- **A.** Oracle, un seul schéma au siège, sécurité par ligne par site (VPD de L5) ; MongoDB non shardé.
- **B.** Oracle, un schéma par site (`CINEMA_NANCY`, `CINEMA_METZ`, `CINEMA_REIMS`) : séances par site, billets par fragmentation dérivée, spectateurs par site d'inscription ; vues globales par liens au siège. MongoDB shardé sur **{site_id, _id}** avec une zone par site.
- **C.** Même fragmentation Oracle que B ; MongoDB shardé sur **{site_id}** seul.
- **D.** Même fragmentation Oracle que B ; MongoDB shardé sur une **clé hachée `_id`** (répartition uniforme, sans zone).

### 3. Critères
| Critère | A · un schéma + VPD | B · fragments + {site_id, _id} zones | C · {site_id} | D · haché `_id` |
|---|---|---|---|---|
| Cohérence | ++ (une seule base) | + (chaque site fait foi pour ses billets ; vues globales en lecture seule) | + | + |
| Disponibilité (panne d'un site) | −− (le siège tombe : tout tombe) | + (Nancy continue d'écrire pendant la panne de Metz, mesuré) | + | − (chaque shard porte des séances des trois sites) |
| Latence requête de site | + | ++ (1 shard interrogé, mesuré) | ++ (1 shard) | − (3 shards interrogés, mesuré) |
| Volumétrie, équilibre | + | + (21,6 / 46,1 / 32,3 %) | −− (100 % sur un shard, 1 chunk indivisible) | ++ (33,5 / 33,1 / 33,4 %) |
| Coût | ++ (un serveur) | − (trois schémas, trois liens, trois shards) | − | − |
| Sécurité, chiffrement | + (VPD) | + (un compte par site, propriétaire de son seul fragment ; liens à chiffrer en TCPS ; droit de copie initiale à révoquer) | ++ | − (données de tous les sites sur chaque shard) |

### 4. Mesures
- **Clés MongoDB** testées sur les mêmes 7 519 documents, cluster du kit à trois shards (`evidence/L6_mongo_sharding.txt`) : {site_id} met 100 % des documents sur un shard (3 valeurs, 1 chunk) ; {site_id, _id} + zones donne 21,6 / 46,1 / 32,3 % et la requête « séances de Metz » ne touche qu'un shard ; le haché donne 33,5 / 33,1 / 33,4 % mais la même requête touche les 3 shards.
- **Fragmentation Oracle complète et disjointe** (`evidence/L6_distribution.txt`) : 7 519 séances, 378 228 billets et 20 732 spectateurs au siège égalent la somme des fragments ; aucun billet dans deux fragments ; C3 = 348 539 et C5 recalculés par les liens identiques au siège ; le plan d'une requête globale montre trois accès `REMOTE`.
- **Panne de Metz** (`evidence/L6b_panne_reprise.txt`) : la vue globale échoue (`ORA-28000` via `ORA-02063`) ; `PRC_ETAT_SITES` répond « réponse partielle, 2 sites sur 3 » ; Nancy enregistre une vente pendant la panne ; après reprise, 3 sites sur 3 et la vente est comptée.
- **Recherche L7** (`evidence/L7_mongodb.txt`) : les requêtes de l'application filtrent toujours `site_id` (programme d'un site, recommandation dans le même site).

### 5. Décision
Nous choisissons **B** parce que la répartition mesurée est inégale mais stable (Metz 46 %) et que les requêtes courantes sont mono-site : un fragment par site garde chaque site ouvert pendant la panne d'un autre, et la clé {site_id, _id} avec zones envoie chaque requête de site vers un seul shard tout en restant découpable, ce que {site_id} seul ne permet pas.

### 6. Conséquences et risques
- **Facile** : les ventes d'un site restent locales ; un compte de site ne voit que son fragment ; la recherche d'un site ne touche qu'un shard.
- **Difficile** : les agrégats globaux traversent trois liens et deviennent partiels pendant une panne (choix « disponibilité avant exactitude » pour les tableaux de bord, pas pour les ventes) ; un spectateur multi-sites (12 469 personnes, C6) a des billets dans plusieurs fragments.
- **Risque** : le shard de Metz porte 46,1 % des documents, contre 33 % idéal. **Seuil de révision** : si un shard dépasse 60 % des documents, ou si Metz dépasse 100 000 séances, nous scinderons la zone de Metz par plages d'`_id` sur deux shards ; si les requêtes globales deviennent majoritaires, nous reprendrons la clé hachée (option D).
- **Risque** : une recherche par `_id` seul interroge les trois shards. Parade : l'application passe toujours `site_id` (règle de code vérifiée en L7).
- **Risque** : un spectateur est copié dans le fragment de son site d'inscription ; une nouvelle copie oubliée rendrait l'effacement incomplet. Parade : toute nouvelle réplique est ajoutée à `PRC_EFFACER_SPECTATEUR`, qui compte les copies traitées.

### 7. Volet RGPD
- **Données personnelles concernées** : tables `SPECTATEURS` du siège et des fragments (nom, prénom, e-mail, téléphone, ville) ; `id_spectateur` dans les billets des fragments. Les documents MongoDB n'en contiennent aucune (séances, films, agrégats).
- **Minimisation (qui voit quoi)** : chaque fragment ne contient que les spectateurs inscrits du site et les billets de ses séances ; les comptes `CINEMA_NANCY/METZ/REIMS` n'ont aucun droit sur les autres fragments ; les vues globales du siège ne sont lisibles que par le propriétaire, la direction passant par `V_BILLETS_STATS` sans identifiant. Écart connu : le droit `SELECT` sur `SEANCES`, `BILLETS` et `SPECTATEURS` du siège, donné aux comptes de site pour la copie initiale (`sql/L6_distribution.sql`), n'est pas révoqué ensuite ; en production il serait retiré (`REVOKE SELECT … FROM cinema_nancy, cinema_metz, cinema_reims`) une fois les fragments construits.
- **Conservation** : identique à l'ADR-01 (identité 3 ans après la dernière activité) ; la purge appelle `PRC_EFFACER_SPECTATEUR`, qui traite le siège et les trois fragments dans la même transaction ; les collections MongoDB sont régénérées à chaque chargement, sans historique.
- **Effacement, copies et répliques comprises** : `PRC_EFFACER_SPECTATEUR` anonymise le siège et les fragments puis journalise le nombre de copies (2 dans la démonstration, `evidence/L6c_rgpd_effacement.txt`). Les membres de replica set MongoDB ne portent pas de donnée personnelle. Les sauvegardes de chaque schéma (politique proposée : 30 jours) sont traitées en rejouant `JOURNAL_EFFACEMENT` après restauration.
- **Localisation et transferts** : les fragments Oracle et les trois shards MongoDB tournent en conteneurs sur le même poste, dans l'UE ; en production, chaque fragment serait hébergé dans la région de son site, et une offre managée (MongoDB Atlas) ne serait retenue qu'avec des zones en région UE.

### 8. Liens
L6 (`sql/L6_distribution.sql`, `scripts/demo_panne.sh`, `sql/L6c_rgpd_effacement.sql`, `mongo/L6_sharding.js`), `docs/L6_cap_pacelc.md`, L7 (`mongo/L7_mongodb.js`), ADR-01.
