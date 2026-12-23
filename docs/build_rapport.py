#!/usr/bin/env python3
"""Assemble docs/rapport.pdf : rapport + ADR, puis annexes (requêtes C1-C9, journal, déclaration IA).
Usage : python3 docs/build_rapport.py   (nécessite markdown2 et weasyprint)"""
import os, re, sys, markdown2
from weasyprint import HTML
D = os.path.dirname(os.path.abspath(__file__))
rd = lambda n: open(os.path.join(D, n), encoding="utf-8").read()
css = """@page{size:A4;margin:1.6cm 1.7cm;@bottom-right{content:counter(page) ' / ' counter(pages);font-size:8pt;color:#777}}
body{font-family:Helvetica,Arial,sans-serif;font-size:9pt;line-height:1.38;color:#1a1a1a}
h1{font-size:15pt;color:#1f3a5f;border-bottom:2px solid #1f3a5f;padding-bottom:3px;margin:0 0 6px}
h2{font-size:11.5pt;color:#1f3a5f;border-bottom:1px solid #bbb;margin:12px 0 4px}h3{font-size:10pt;margin:8px 0 2px}
table{border-collapse:collapse;width:100%;margin:4px 0 6px}th,td{border:1px solid #bbb;padding:2px 4px;vertical-align:top;font-size:8.2pt}
th{background:#e6eef8}code{font-size:8pt;background:#f2f2f2}pre{font-size:7.6pt;background:#f6f6f6;padding:4px;white-space:pre-wrap}
img{max-width:100%}.annexe{page-break-before:always}"""
def md(t): return markdown2.markdown(t, extras=["tables", "fenced-code-blocks"])
def pdf(name, body):
    html = f"<html><head><meta charset='utf-8'><style>{css}</style></head><body>{body}</body></html>"
    doc = HTML(string=html, base_url=D).render()
    doc.write_pdf(os.path.join(D, name)); return len(doc.pages)
main = md(rd("rapport.md")) + md(rd("L1_modele.md").replace("# L1 · Modèle", "## L1 · Modèle — détail", 1)) + md(rd("L8_ADR.md"))
n_main = pdf("rapport_corps.pdf", main)
annexe_a = "<h1 class='annexe'>Annexe A · Requêtes de contrôle C1 à C9</h1>" + md("```sql\n" + rd("../sql/L2c_controles.sql") + "\n```")
import glob
def cap(n): return f"<div style='page-break-inside:avoid'><h3>{n}</h3><img src='captures/{n}.png'></div>"
noms_c = [f"C{i}" for i in range(1, 10)]; noms_r = [f"R{i}" for i in range(1, 11)]
noms_l = ["L2b_bilan_chargement", "L3_dependances", "L4_tests_package_triggers", "L4_concurrence_deux_sessions",
          "L5_plan_Q1_avant_apres", "L5_synthese_blocs_lus", "L5_preuves_par_compte", "L6_fragments_et_vues_globales",
          "L6_panne_et_reprise", "L6_effacement_rgpd", "L6_mongodb_sharding", "L7_mongodb", "L7_redis",
          "Bonus_objet_relationnel", "Controles_python_vs_oracle"]
annexe_b = ("<h1 class='annexe'>Annexe B · Captures des valeurs de contrôle C1 à C9</h1>"
  "<p>Sessions SQL*Plus réelles sous la connexion <code>cinema@FREEPDB1</code> : la requête et son résultat sont visibles ensemble, avec l'invite de connexion. Générées par <code>scripts/generer_captures.py</code>.</p>"
  + "".join(cap(n) for n in noms_c)
  + "<h1 class='annexe'>Annexe C · Captures des requêtes métier R1 à R10</h1>" + "".join(cap(n) for n in noms_r)
  + "<h1 class='annexe'>Annexe D · Traces d'exécution des livrables L2 à L7 et du bonus</h1>" + "".join(cap(n) for n in noms_l))
SANS_JOURNAL = "--sans-journal-ia" in sys.argv   # n'inclut ni le journal ni la declaration IA (ajoutes a la main)
annexes = annexe_a + annexe_b
if not SANS_JOURNAL:
    annexes += "<div class='annexe'>" + md(rd("journal_de_bord.md")) + "</div><div class='annexe'>" + md(rd("declaration_IA.md")) + "</div>"
n_tot = pdf("rapport.pdf", main + annexes)
print(f"corps + ADR : {n_main} pages (limite 12) ; avec annexes : {n_tot} pages")
os.remove(os.path.join(D, "rapport_corps.pdf"))
