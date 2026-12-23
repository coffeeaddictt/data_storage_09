// ============================================================
// L6 (2/2) · MongoDB shardé : choix de la clé de sharding par la mesure.
// Cluster du kit : mongos sur le port 27021, trois shards (shard1-rs, shard2-rs, shard3-rs).
// Lancement : mongosh mongodb://localhost:27021 --quiet --file mongo/L6_sharding.js
//             (variable FICHIER = chemin de evidence/seances_enrichies.json, défaut ci-dessous)
// On charge les mêmes 7 519 séances dans trois collections, chacune shardée avec une clé candidate,
// puis on mesure la répartition par shard et le nombre de shards interrogés par une requête de site.
// ============================================================
const fs = require('fs');
const FICHIER = (typeof globalThis.FICHIER !== 'undefined') ? globalThis.FICHIER : 'evidence/seances_enrichies.json';
const docs = EJSON.parse(fs.readFileSync(FICHIER, 'utf8'));
print(`Documents lus : ${docs.length}`);

const dbc = db.getSiblingDB('cinema_db');
['seances_A_site', 'seances_B_site_seance', 'seances_C_hash'].forEach(n => dbc[n].drop());
sh.enableSharding('cinema_db');

// --- Répartition réelle des données par site (le fait qui guide le choix) ---
print('\n=== 1. Repartition des seances par site (mesuree sur les donnees) ===');
const parSite = {};
docs.forEach(d => parSite[d.site.ville] = (parSite[d.site.ville] || 0) + 1);
Object.entries(parSite).forEach(([v, n]) => print(`  ${v.padEnd(6)} ${String(n).padStart(5)} seances  ${(100 * n / docs.length).toFixed(1)} %`));

// --- Zones : une zone par site, rattachée à un shard (même principe que le TP du club) ---
sh.addShardToZone('shard1-rs', 'NancyZone');
sh.addShardToZone('shard2-rs', 'MetzZone');
sh.addShardToZone('shard3-rs', 'ReimsZone');

function charger(nom) {
  for (let i = 0; i < docs.length; i += 1000) dbc[nom].insertMany(docs.slice(i, i + 1000));
}
function repartition(nom) {
  print(`\n--- ${nom} : documents et taille par shard`);
  const res = dbc[nom].aggregate([{ $collStats: { storageStats: {} } },
    { $project: { _id: 0, shard: 1, docs: '$storageStats.count', ko: { $round: [{ $divide: ['$storageStats.size', 1024] }, 0] } } },
    { $sort: { shard: 1 } }]).toArray();
  const total = res.reduce((a, r) => a + r.docs, 0);
  res.forEach(r => print(`  ${r.shard.padEnd(10)} ${String(r.docs).padStart(5)} docs  ${(100 * r.docs / total).toFixed(1).padStart(5)} %  ${String(r.ko).padStart(5)} Ko`));
  return res;
}
function shardsInterroges(nom, filtre) {
  const e = dbc[nom].find(filtre).explain();
  const w = e.queryPlanner.winningPlan;
  const shards = (w.shards || []).map(s => s.shardName);
  return `${w.stage} -> ${shards.length} shard(s) interroge(s) : ${shards.join(', ')}`;
}

// --- Candidat A : clé {site_id} (3 valeurs distinctes) ---
dbc.createCollection('seances_A_site');
sh.shardCollection('cinema_db.seances_A_site', { site_id: 1 });
charger('seances_A_site');

// --- Candidat B : clé composée {site_id, _id} + zones par site ---
dbc.createCollection('seances_B_site_seance');
sh.updateZoneKeyRange('cinema_db.seances_B_site_seance', { site_id: 2, _id: MinKey }, { site_id: 3, _id: MinKey }, 'NancyZone');
sh.updateZoneKeyRange('cinema_db.seances_B_site_seance', { site_id: 3, _id: MinKey }, { site_id: 4, _id: MinKey }, 'MetzZone');
sh.updateZoneKeyRange('cinema_db.seances_B_site_seance', { site_id: 4, _id: MinKey }, { site_id: 5, _id: MinKey }, 'ReimsZone');
sh.shardCollection('cinema_db.seances_B_site_seance', { site_id: 1, _id: 1 });
charger('seances_B_site_seance');

// --- Candidat C : clé hachée sur _id ---
sh.shardCollection('cinema_db.seances_C_hash', { _id: 'hashed' }, false, { numInitialChunks: 6 });
charger('seances_C_hash');

// Laisse l'équilibreur appliquer les zones
sleep(8000);
print('\n=== 2. Repartition par shard pour chaque cle candidate ===');
['seances_A_site', 'seances_B_site_seance', 'seances_C_hash'].forEach(repartition);

print('\n=== 3. Requete "seances du site de Metz" : shards interroges ===');
['seances_A_site', 'seances_B_site_seance', 'seances_C_hash'].forEach(n =>
  print(`  ${n.padEnd(22)} ${shardsInterroges(n, { site_id: 3 })}`));
print('\n=== 4. Requete sur une seance precise ({_id:1234}) : shards interroges ===');
['seances_A_site', 'seances_B_site_seance', 'seances_C_hash'].forEach(n =>
  print(`  ${n.padEnd(22)} ${shardsInterroges(n, { _id: 1234 })}`));
print('\n=== 5. Requete "site 3 ET seance 1234" (cle complete) ===');
['seances_B_site_seance'].forEach(n =>
  print(`  ${n.padEnd(22)} ${shardsInterroges(n, { site_id: 3, _id: 1234 })}`));

print('\n=== 6. Chunks par shard (config.chunks) ===');
['seances_A_site', 'seances_B_site_seance', 'seances_C_hash'].forEach(n => {
  const c = db.getSiblingDB('config').collections.findOne({ _id: 'cinema_db.' + n });
  const par = db.getSiblingDB('config').chunks.aggregate([{ $match: { uuid: c.uuid } },
    { $group: { _id: '$shard', chunks: { $sum: 1 } } }, { $sort: { _id: 1 } }]).toArray();
  print(`  ${n.padEnd(22)} ${par.map(p => p._id + '=' + p.chunks).join('  ')}`);
});
