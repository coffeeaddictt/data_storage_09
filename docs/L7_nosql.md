# L7 · NoSQL — deux moteurs pour deux besoins réels du cinéma

Oracle reste la source de vérité des ventes (L1 à L6). Deux besoins s'y prêtent mal et sont confiés à deux moteurs NoSQL.

| Besoin de la plateforme | Moteur | Pourquoi pas Oracle seul | Script | Trace |
|---|---|---|---|---|
| Recherche dans le programme (par site, catégorie, date, texte libre) et recommandation de séances | MongoDB (cluster du kit, `mongos` 27021) | le programme est lu en entier par le site web et l'application, avec film, site et remplissage dans un même objet : un document par séance évite trois jointures à chaque affichage | `mongo/L7_mongodb.js` | `evidence/L7_mongodb.txt` |
| Pic des avant-premières : dernières places, classements en temps réel | Redis (clé-valeur en mémoire) | à l'ouverture des ventes, des milliers de demandes visent la même ligne `SEANCES` ; le verrou d'Oracle les sérialise (3,5 s d'attente mesurées en L4) | `redis/L7_redis.sh` | `evidence/L7_redis.txt` |

## MongoDB : collection `cinema_db.programme`

**Modèle orienté requêtes.** Un document par séance (7 519), produit par `mongo/generer_seances.py` avec les mêmes règles de validité que `sql/L2b_load.sql` :

```json
{ "_id": 1234, "libelle": "Seance VF 1234", "categorie": "VF", "site_id": 3,
  "site": { "id": 3, "ville": "Metz" }, "debut": ISODate("2025-01-25T20:00:00Z"),
  "duree_minutes": 120, "capacite": 223, "prix_unitaire": 7,
  "film": { "titre": "L'Envol", "realisateur": "Sophie Blanchard", "tags": ["VF", "metz"] },
  "places_confirmees": 109, "recette": 763, "nb_billets": 43, "taux_remplissage": 48.9 }
```

Le film et la ville sont imbriqués (lus à chaque affichage, modifiés rarement) ; les billets ne le sont pas (348 539 billets confirmés, ils dépasseraient la taille utile d'un document et contiennent l'identifiant du spectateur) : seuls leurs agrégats sont copiés.

| Étape du script | Ce qui est montré |
|---|---|
| 0. Validation | `$jsonSchema` (catégorie parmi 5, site parmi 2/3/4, capacité ≥ 1, prix > 0, `debut` de type date) : un document invalide est refusé (`Document failed validation`, code 121) |
| 1. Recherche filtrée | « avant-premières de Metz à partir du 01/06/2026, les 5 prochaines » : plan `COLLSCAN` sans index, puis `IXSCAN` avec l'index `{site_id, categorie, debut}` (règle égalité, tri, intervalle) ; documents examinés avant et après |
| 2. Recherche plein texte | index texte pondéré (titre 10, réalisateur 5, étiquettes 2, libellé 1), langue française ; tri par score |
| 3. Recommandation | à partir d'une séance consultée : séances du même site et de la même catégorie dans les 30 jours, non complètes, triées par remplissage ; puis les autres films du site les plus demandés |
| 4. Tableau de bord | recette et places par site, deux catégories les plus remplies ; recettes = C5 et places par catégorie = C9 |
| 5. Écriture | mise à jour d'une séance par sa clé complète `{site_id, _id}`, refusée si la capacité serait dépassée (filtre `$expr`) |

**Cohérence.** Écritures et lectures sur le primaire (`w: majority` par défaut) : une séance complète n'est jamais affichée disponible au site qui la vend. Les compteurs de la collection sont recalculés depuis Oracle par `generer_seances.py`, ils ne font pas foi.

## Redis : compteur de pic et classements

| Clé | Type | Contenu |
|---|---|---|
| `cinema:places:seance:<id>` | chaîne (entier) | places encore en vente pendant le pic, durée de vie posée après la séance |
| `cinema:acceptes:seance:<id>`, `cinema:refuses:seance:<id>` | entier | demandes acceptées et refusées |
| `cinema:classement:site:<id>` | ensemble trié | séances d'un site classées par places vendues |
| `cinema:classement:categorie:<categorie>` | ensemble trié | séances d'une catégorie, toutes villes |
| `cinema:seance:<id>` | hachage | libellé, ville, début, capacité, places (affichage rapide) |

| Étape du script | Ce qui est montré |
|---|---|
| 1. Chargement | 7 519 séances, 22 557 commandes envoyées en une fois par `redis-cli --pipe` |
| 2. Classements | `ZREVRANGE` : 5 séances les plus vendues par ville ; `ZREVRANK` d'une séance |
| 3. Pic | script Lua (test et décrémentation dans la même exécution) lancé par `redis-benchmark` : 2 000 demandes d'une place, 50 clients en parallèle, 100 places : 100 acceptées, 1 900 refusées, 0 place restante ; débit mesuré en requêtes par seconde |
| 4. Contre-exemple | `GET` puis `DECR` par deux clients sur la dernière place : la séance passe à −1 |
| 5. Expiration | `EXPIRE` sur le compteur, `TTL` relu ; une clé posée avec `EX 1` a disparu 2 s plus tard |
| 6. Minimisation | familles de clés listées : aucune clé ne contient d'identifiant de spectateur ni d'e-mail |

**Place dans le parcours de vente.** Redis répond « complet » sans toucher Oracle ; une demande acceptée par Redis passe ensuite par `PKG_CINEMA.RESERVER_GROUPE`, qui garde le dernier mot (verrou, capacité, tout ou rien). Une perte de Redis ne perd aucune vente : le compteur est reconstruit depuis `SEANCES` et `BILLETS`.

## RGPD
- Aucune donnée personnelle dans MongoDB ni dans Redis (vérifié en fin de chaque script) : identifiants de séances, films, villes et agrégats seulement. L'effacement d'un spectateur (`PRC_EFFACER_SPECTATEUR`, L6) n'a donc rien à propager dans ces moteurs.
- Les compteurs Redis expirent d'eux-mêmes ; les classements sont recalculés à chaque chargement.
- Conteneurs locaux, sans transfert hors de l'Union européenne.

## Classement CAP / PACELC
Voir `docs/L6_cap_pacelc.md` : MongoDB PC/EL en lecture sur le primaire, Redis PA/EL (copie volatile, non source de vérité).
