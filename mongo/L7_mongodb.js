const fs = require('fs');
const FICHIER = (typeof globalThis.FICHIER !== 'undefined') ? globalThis.FICHIER : 'evidence/seances_enrichies.json';
const docs = EJSON.parse(fs.readFileSync(FICHIER, 'utf8'));
const dbc = db.getSiblingDB('cinema_db');
const DATE_REF = ISODate('2026-06-01T00:00:00Z');

function etapes(p, acc) {
  if (!p) return acc;
  if (p.stage) acc.push(p.stage);
  if (p.queryPlan) etapes(p.queryPlan, acc);
  if (p.winningPlan) etapes(p.winningPlan, acc);
  if (p.inputStage) etapes(p.inputStage, acc);
  (p.inputStages || []).forEach(s => etapes(s, acc));
  (p.shards || []).forEach(s => etapes(s, acc));
  return acc;
}
function mesurer(titre, curseur) {
  const e = curseur.explain('executionStats');
  const s = e.executionStats;
  const plan = [...new Set(etapes(e.queryPlanner.winningPlan, []))].join(' > ');
  print(`  ${titre.padEnd(14)} plan ${plan}`);
  print(`  ${''.padEnd(14)} documents examines ${s.totalDocsExamined} | cles examinees ${s.totalKeysExamined} | resultats ${s.nReturned} | ${s.executionTimeMillis} ms`);
  return s;
}

print('=== 0. Collection programme : schema valide a l ecriture ===');
dbc.programme.drop();
dbc.createCollection('programme', {
  validator: { $jsonSchema: {
    bsonType: 'object',
    required: ['_id', 'libelle', 'categorie', 'site_id', 'debut', 'capacite', 'prix_unitaire', 'film'],
    properties: {
      categorie: { enum: ['avant-première', 'VO', 'VF', 'ciné-club', 'jeune public'] },
      site_id: { enum: [2, 3, 4] },
      debut: { bsonType: 'date' },
      capacite: { bsonType: 'number', minimum: 1 },
      prix_unitaire: { bsonType: 'number', minimum: 0, exclusiveMinimum: true },
      places_confirmees: { bsonType: 'number', minimum: 0 },
      film: { bsonType: 'object', required: ['titre', 'realisateur'] }
    } } },
  validationLevel: 'strict', validationAction: 'error' });
for (let i = 0; i < docs.length; i += 1000) dbc.programme.insertMany(docs.slice(i, i + 1000));
print(`  documents charges : ${dbc.programme.countDocuments()} (fichier : ${docs.length})`);
print('  par site : ' + dbc.programme.aggregate([
  { $group: { _id: '$site.ville', n: { $sum: 1 } } }, { $sort: { _id: 1 } }]).toArray()
  .map(r => `${r._id}=${r.n}`).join('  '));
try {
  dbc.programme.insertOne({ _id: 999999, libelle: 'Seance test', categorie: 'documentaire', site_id: 3,
    debut: new Date(), capacite: 0, prix_unitaire: 5, film: { titre: 'X', realisateur: 'Y' } });
  print('  document invalide accepte');
} catch (e) {
  print(`  document invalide refuse : ${e.errmsg || e.message.split('\n')[0]} (code ${e.code})`);
}

print('\n=== 1. Recherche : "avant-premieres de Metz a partir du 01/06/2026", 5 prochaines ===');
const filtre = { site_id: 3, categorie: 'avant-première', debut: { $gte: DATE_REF } };
const tri = { debut: 1 };
print(`  seances qui repondent au filtre : ${dbc.programme.countDocuments(filtre)}`);
const avant = mesurer('sans index', dbc.programme.find(filtre).sort(tri).limit(5));
dbc.programme.createIndex({ site_id: 1, categorie: 1, debut: 1 }, { name: 'idx_site_categorie_debut' });
const apres = mesurer('index ESR', dbc.programme.find(filtre).sort(tri).limit(5));
print(`  gain : ${avant.totalDocsExamined} -> ${apres.totalDocsExamined} documents examines`);
dbc.programme.find(filtre, { _id: 1, libelle: 1, debut: 1, 'film.titre': 1, capacite: 1, places_confirmees: 1 })
  .sort(tri).limit(5).forEach(d => print(`    ${d._id}  ${d.debut.toISOString().slice(0, 16)}  ${d.film.titre.padEnd(16)} ${d.places_confirmees}/${d.capacite} places`));

print('\n=== 2. Recherche plein texte (titre, realisateur, etiquettes) ===');
dbc.programme.createIndex({ libelle: 'text', 'film.titre': 'text', 'film.realisateur': 'text', 'film.tags': 'text' },
  { name: 'idx_texte', default_language: 'french', weights: { 'film.titre': 10, 'film.realisateur': 5, 'film.tags': 2, libelle: 1 } });
['horizons', 'blanchard', 'nuit blanche nancy'].forEach(mots => {
  const n = dbc.programme.countDocuments({ $text: { $search: mots } });
  const top = dbc.programme.find({ $text: { $search: mots }, debut: { $gte: DATE_REF } },
    { score: { $meta: 'textScore' }, 'film.titre': 1, 'site.ville': 1, debut: 1 })
    .sort({ score: { $meta: 'textScore' }, debut: 1 }).limit(3).toArray();
  print(`  "${mots}" : ${n} seances ; 3 premieres a venir : ` +
    top.map(d => `${d._id} ${d.film.titre} ${d.site.ville} ${d.debut.toISOString().slice(0, 10)} (score ${d.score.toFixed(2)})`).join(' | '));
});

print('\n=== 3. Recommandation : seances proches d une seance consultee ===');
const ref = dbc.programme.find(filtre).sort(tri).limit(1).next();
print(`  seance consultee : ${ref._id} ${ref.libelle} (${ref.film.titre}, ${ref.site.ville}, ${ref.debut.toISOString().slice(0, 16)})`);
const fin = new Date(ref.debut.getTime() + 30 * 24 * 3600 * 1000);
const pipeline = [
  { $match: { site_id: ref.site_id, categorie: ref.categorie, debut: { $gt: ref.debut, $lte: fin }, _id: { $ne: ref._id } } },
  { $match: { $expr: { $lt: ['$places_confirmees', '$capacite'] } } },
  { $addFields: { places_restantes: { $subtract: ['$capacite', '$places_confirmees'] } } },
  { $sort: { taux_remplissage: -1, debut: 1 } },
  { $limit: 5 },
  { $project: { _id: 1, libelle: 1, debut: 1, taux_remplissage: 1, places_restantes: 1 } }];
dbc.programme.aggregate(pipeline).forEach(d =>
  print(`    ${d._id}  ${d.debut.toISOString().slice(0, 16)}  rempli a ${d.taux_remplissage} %  ${d.places_restantes} places restantes`));
print('  autres films du meme site, les plus demandes sur les 30 jours suivants :');
dbc.programme.aggregate([
  { $match: { site_id: ref.site_id, debut: { $gt: ref.debut, $lte: fin }, categorie: { $ne: ref.categorie } } },
  { $group: { _id: '$film.titre', seances: { $sum: 1 }, taux_moyen: { $avg: '$taux_remplissage' } } },
  { $sort: { taux_moyen: -1 } }, { $limit: 3 }]).forEach(r =>
  print(`    ${r._id.padEnd(22)} ${r.seances} seances, remplissage moyen ${r.taux_moyen.toFixed(1)} %`));

print('\n=== 4. Tableau de bord par site : categories les plus remplies ===');
dbc.programme.aggregate([
  { $group: { _id: { ville: '$site.ville', categorie: '$categorie' }, taux: { $avg: '$taux_remplissage' },
              places: { $sum: '$places_confirmees' }, recette: { $sum: '$recette' } } },
  { $sort: { '_id.ville': 1, taux: -1 } },
  { $group: { _id: '$_id.ville', top: { $push: { c: '$_id.categorie', t: '$taux' } },
              places: { $sum: '$places' }, recette: { $sum: '$recette' } } },
  { $project: { top: { $slice: ['$top', 2] }, places: 1, recette: 1 } },
  { $sort: { _id: 1 } }]).forEach(r =>
  print(`  ${r._id.padEnd(6)} recette ${r.recette} | places ${r.places} | ` + r.top.map(t => `${t.c} ${t.t.toFixed(1)} %`).join(', ')));
print('  places confirmees par categorie : ' + dbc.programme.aggregate([
  { $group: { _id: '$categorie', p: { $sum: '$places_confirmees' } } }, { $sort: { _id: 1 } }]).toArray()
  .map(r => `${r._id}=${r.p}`).join('  '));
print('  (recettes par site = C5, places par categorie = C9 : meme regle de validite que la base Oracle)');

print('\n=== 5. Mise a jour apres une vente (cle complete site_id + _id) ===');
const r1 = dbc.programme.updateOne({ site_id: ref.site_id, _id: ref._id, $expr: { $lte: [{ $add: ['$places_confirmees', 2] }, '$capacite'] } },
  [{ $set: { places_confirmees: { $add: ['$places_confirmees', 2] } } },
   { $set: { taux_remplissage: { $round: [{ $multiply: [100, { $divide: ['$places_confirmees', '$capacite'] }] }, 1] } } }]);
print(`  vente de 2 places sur ${ref._id} : ${r1.modifiedCount} document modifie`);
const r2 = dbc.programme.updateOne({ site_id: ref.site_id, _id: ref._id, $expr: { $lte: [{ $add: ['$places_confirmees', 100000] }, '$capacite'] } },
  { $inc: { places_confirmees: 100000 } });
print(`  vente de 100000 places : ${r2.modifiedCount} document modifie (refusee par la condition sur la capacite)`);
dbc.programme.updateOne({ _id: ref._id }, [{ $set: { places_confirmees: ref.places_confirmees, taux_remplissage: ref.taux_remplissage } }]);

print('\n=== 6. Index de la collection ===');
dbc.programme.getIndexes().forEach(i => print(`  ${i.name.padEnd(26)} ${JSON.stringify(i.key)}`));
print('  aucune donnee personnelle dans la collection : ' +
  (dbc.programme.countDocuments({ $or: [{ email: { $exists: true } }, { id_spectateur: { $exists: true } }, { nom: { $exists: true } }] }) === 0 ? 'verifie' : 'NON'));
