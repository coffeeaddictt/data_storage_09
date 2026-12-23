# L6 · Classement CAP / PACELC de nos choix

CAP : en cas de **P**artition réseau, on choisit la **C**ohérence ou la **D**isponibilité (A). PACELC ajoute : sinon (**E**lse, pas de partition), on choisit la **L**atence ou la **C**ohérence.

| Composant | Rôle dans la plateforme | CAP | PACELC | Preuve dans le projet |
|---|---|---|---|---|
| Oracle, schéma du siège (ventes, package, trigger) | source de vérité des billets | CP | PC/EC : on accepte l'attente du verrou (3,5 s mesurées) pour ne jamais dépasser la capacité | `evidence/L4b_concurrence.txt` |
| Oracle, vues globales par liens (agrégats du siège) | tableaux de bord multi-sites | AP | PA/EL : en cas de panne d'un site la réponse reste donnée, signalée « partielle » ; en fonctionnement normal on lit les fragments à distance sans coordination | `evidence/L6b_panne_reprise.txt` |
| Oracle, fragment d'un site | ventes locales d'un site | CP pour son périmètre | PC/EC : écritures locales cohérentes (Nancy a continué d'écrire pendant la panne de Metz) | `evidence/L6b_panne_reprise.txt` |
| MongoDB shardé (séances enrichies) | recherche, recommandation | CP par défaut (écritures sur le primaire de chaque shard) ; lectures sur secondaire = AP | PC/EL avec lecture sur le primaire ; PA/EL si lecture sur secondaire acceptée | `evidence/L6_mongo_sharding.txt` |
| Redis (compteur des dernières places, classements) | filtre de pic devant Oracle | AP (copie volatile, non source de vérité) | PA/EL : latence sous la milliseconde ; atomicité garantie par le script Lua sur un seul serveur | `evidence/L7_redis.txt` |

Lecture : les ventes (argent, capacité) vont vers la cohérence ; ce qui sert à regarder, chercher ou recommander va vers la disponibilité et la latence.
