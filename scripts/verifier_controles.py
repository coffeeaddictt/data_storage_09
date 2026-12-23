#!/usr/bin/env python3
"""Recalcule C1..C9 directement depuis les CSV (Python, sans Oracle) puis les compare à la base.
Sortie : evidence/verification_controles.txt. Code retour 1 si une valeur diffère."""
import csv, os, subprocess, sys
from collections import defaultdict
from datetime import datetime

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
FMT = "%Y-%m-%d %H:%M:%S"
def lire(n):
    with open(os.path.join(ROOT, "data", n), newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))

sp, se, bi = lire("spectateurs.csv"), {s["id_seance"]: s for s in lire("seances.csv")}, lire("billets.csv")
cin = {c["id_cinema"]: c["ville"] for c in lire("cinemas.csv")}

# personne = e-mail minuscule sans espaces ; sans e-mail = une personne par ligne
personne = {}
for s in sp:
    e = s["email"].strip().lower()
    personne[s["id_spectateur"]] = e if e else "sans-email-" + s["id_spectateur"]
res = {"C1": len(set(personne.values()))}

motifs, valides = defaultdict(int), []
for b in bi:
    s = se.get(b["id_seance"])
    if s is None: motifs["SEANCE_INCONNUE"] += 1; continue
    if float(b["montant"]) < 0: motifs["MONTANT_NEGATIF"] += 1; continue
    if datetime.strptime(b["date_billet"], FMT) > datetime.strptime(s["debut"], FMT): motifs["DATE_APRES_DEBUT"] += 1; continue
    valides.append((b, s))
res["C2"] = f'{sum(motifs.values())} ' + str(dict(sorted(motifs.items())))
conf = [(b, s) for b, s in valides if b["statut"] == "CONFIRMEE"]
res["C3"] = len(conf)
jours = defaultdict(int)
for b, s in valides: jours[b["date_billet"][:10]] += 1
j = max(jours, key=jours.get); res["C4"] = f"{j} {jours[j]}"
ca = defaultdict(float)
for b, s in conf: ca[cin[s["id_cinema"]]] += float(b["montant"])
res["C5"] = str({k: int(v) for k, v in sorted(ca.items())})
sites = defaultdict(set)
for b, s in valides: sites[personne[b["id_spectateur"]]].add(s["id_cinema"])
res["C6"] = sum(1 for v in sites.values() if len(v) >= 2)
pl = defaultdict(int)
for b, s in conf: pl[b["id_seance"]] += int(b["nb_places"])
res["C7"] = sum(1 for i, p in pl.items() if p > int(se[i]["capacite"]))
g = defaultdict(set)
for b, s in valides:
    if b["id_groupe"]: g[b["id_groupe"]].add(s["id_cinema"])
res["C8"] = sum(1 for v in g.values() if len(v) >= 2)
cat = defaultdict(int)
for b, s in conf: cat[s["categorie"]] += int(b["nb_places"])
res["C9"] = str(dict(sorted(cat.items())))

SQL = {
 "C1": "SELECT COUNT(*) FROM SPECTATEURS",
 "C2": "SELECT (SELECT COUNT(*) FROM REJETS_BILLETS) || ' {' || (SELECT LISTAGG('''' || motif || ''': ' || n, ', ') WITHIN GROUP (ORDER BY motif) FROM (SELECT motif, COUNT(*) n FROM REJETS_BILLETS GROUP BY motif)) || '}' FROM dual",
 "C3": "SELECT COUNT(*) FROM BILLETS WHERE statut='CONFIRMEE'",
 "C4": "SELECT TO_CHAR(jour,'YYYY-MM-DD') || ' ' || nb FROM (SELECT TRUNC(date_billet) jour, COUNT(*) nb FROM BILLETS GROUP BY TRUNC(date_billet) ORDER BY nb DESC) WHERE ROWNUM=1",
 "C5": "SELECT '{' || LISTAGG('''' || ville || ''': ' || ca, ', ') WITHIN GROUP (ORDER BY ville) || '}' FROM (SELECT c.ville, SUM(b.montant) ca FROM BILLETS b JOIN SEANCES s ON s.id_seance=b.id_seance JOIN CINEMAS c ON c.id_cinema=s.id_cinema WHERE b.statut='CONFIRMEE' GROUP BY c.ville)",
 "C6": "SELECT COUNT(*) FROM (SELECT b.id_spectateur FROM BILLETS b JOIN SEANCES s ON s.id_seance=b.id_seance GROUP BY b.id_spectateur HAVING COUNT(DISTINCT s.id_cinema)>=2)",
 "C7": "SELECT COUNT(*) FROM (SELECT s.id_seance FROM BILLETS b JOIN SEANCES s ON s.id_seance=b.id_seance WHERE b.statut='CONFIRMEE' GROUP BY s.id_seance, s.capacite HAVING SUM(b.nb_places)>s.capacite)",
 "C8": "SELECT COUNT(*) FROM (SELECT b.id_groupe FROM BILLETS b JOIN SEANCES s ON s.id_seance=b.id_seance WHERE b.id_groupe IS NOT NULL GROUP BY b.id_groupe HAVING COUNT(DISTINCT s.id_cinema)>=2)",
 "C9": "SELECT '{' || LISTAGG('''' || categorie || ''': ' || p, ', ') WITHIN GROUP (ORDER BY categorie) || '}' FROM (SELECT s.categorie, SUM(b.nb_places) p FROM BILLETS b JOIN SEANCES s ON s.id_seance=b.id_seance WHERE b.statut='CONFIRMEE' GROUP BY s.categorie)",
}
def oracle(q):
    script = "SET HEADING OFF FEEDBACK OFF PAGESIZE 0 LINESIZE 1000 TRIMOUT ON\n" + q + ";\nEXIT\n"
    out = subprocess.run(["docker", "exec", "-i", "-e", "NLS_LANG=.AL32UTF8", os.environ.get("ORACLE_CONTAINER", "oracle-bdd"),
                          "sqlplus", "-s", "cinema/cinema@//localhost:1521/FREEPDB1"], input=script, capture_output=True, text=True)
    return out.stdout.strip()

lignes, ok = ["Valeur | Python (depuis les CSV) | Oracle (depuis la base) | Resultat", "-" * 100], True
for k in sorted(res):
    o = oracle(SQL[k]); py = str(res[k])
    eq = o == py; ok &= eq
    lignes.append(f"{k} | {py} | {o} | {'IDENTIQUE' if eq else 'DIFFERENT'}")
txt = "\n".join(lignes)
print(txt)
open(os.path.join(ROOT, "evidence", "verification_controles.txt"), "w", encoding="utf-8").write(txt + "\n")
sys.exit(0 if ok else 1)
