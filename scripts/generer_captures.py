#!/usr/bin/env python3
"""Génère les captures d'écran de l'annexe : docs/captures/*.png

Chaque capture C1..C9 et R1..R10 est une VRAIE session SQL*Plus : le bloc SQL du script est exécuté
dans le conteneur Oracle avec ECHO activé, sous la connexion `cinema`, et l'invite affiche l'utilisateur
et l'identifiant de connexion. La session est ensuite mise en image (police à chasse fixe) : la requête et
son résultat sont visibles ensemble avec le nom de la connexion, comme le demande le sujet.
Les captures des autres livrables (L3 à L7) mettent en image les traces enregistrées dans evidence/.

Prérequis : conteneur Oracle démarré, base chargée (scripts/run_all.sh), weasyprint, macOS (qlmanage).
"""
import html, os, re, subprocess, sys, datetime

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "docs", "captures")
CONT = os.environ.get("ORACLE_CONTAINER", "oracle-bdd")
SERVICE = os.environ.get("ORACLE_SERVICE", "//localhost:1521/FREEPDB1")
os.makedirs(OUT, exist_ok=True)

def blocs(fichier, prefixe):
    """Découpe un script en blocs commençant par 'PROMPT ===== <prefixe>n'. Renvoie (en-tête, {nom: texte})."""
    lignes = open(os.path.join(ROOT, "sql", fichier), encoding="utf-8").read().split("\n")
    entete, cur, res = [], None, {}
    for l in lignes:
        m = re.match(rf"PROMPT ===== ({prefixe}\d+)\b", l)
        if m:
            cur = m.group(1); res[cur] = []
        if cur is None:
            if not l.startswith("--"):
                entete.append(l)
        else:
            res[cur].append(l)
    return "\n".join(entete), {k: "\n".join(v).strip("\n") for k, v in res.items()}

def session(entete, bloc, nom):
    """Exécute le bloc dans sqlplus (ECHO ON) et renvoie la transcription."""
    script = ("SET SQLPROMPT \"_USER'@'_CONNECT_IDENTIFIER> \"\nSET ECHO ON LINESIZE 150 PAGESIZE 60 FEEDBACK ON TRIMSPOOL ON\n"
              + re.sub(r"(?im)^SET .*$", "", entete) + "\n" + bloc + "\n")
    local = f"/tmp/cap_{nom}.sql"
    open(local, "w", encoding="utf-8").write(script)
    subprocess.run(["docker", "cp", local, f"{CONT}:/tmp/cap_{nom}.sql"], check=True, capture_output=True)
    r = subprocess.run(["docker", "exec", "-i", "-e", "NLS_LANG=.AL32UTF8", CONT, "sqlplus", "-L",
                        f"cinema/cinema@{SERVICE}"], input=f"@/tmp/cap_{nom}.sql\nEXIT\n",
                       capture_output=True, text=True)
    txt = r.stdout.replace("\r", "")
    txt = re.sub(r"\n{3,}", "\n\n", txt).strip("\n")
    return txt

def image(nom, titre, texte, largeur=1500):
    lignes = texte.split("\n")
    largeur = max(900, min(1700, int(max(len(l) for l in lignes) * 7.0) + 50))
    haut = 70 + 15 * len(lignes) + 30
    corps = html.escape(texte)
    maintenant = datetime.datetime.now().strftime("%d/%m/%Y %H:%M")
    page = f"""<html><head><meta charset='utf-8'><style>
@page {{ size:{largeur}px {haut}px; margin:0 }}
body {{ margin:0; font-family:Menlo,Monaco,'Courier New',monospace; background:#fff }}
.bar {{ background:#2b3a4f; color:#fff; padding:8px 14px; font:bold 13px Helvetica,Arial,sans-serif }}
.bar span {{ float:right; font-weight:normal; color:#cfd8e3 }}
pre {{ margin:0; padding:10px 14px; font-size:11.2px; line-height:15px; color:#111; white-space:pre }}
</style></head><body><div class='bar'>{html.escape(titre)}<span>{maintenant}</span></div><pre>{corps}</pre></body></html>"""
    from weasyprint import HTML
    pdf = f"/tmp/cap_{nom}.pdf"
    HTML(string=page).write_pdf(pdf)
    sous = f"/tmp/cap_thumb"; os.makedirs(sous, exist_ok=True)
    subprocess.run(["qlmanage", "-t", "-s", "2400", "-o", sous, pdf], capture_output=True)
    src = os.path.join(sous, f"cap_{nom}.pdf.png")
    dst = os.path.join(OUT, f"{nom}.png")
    os.replace(src, dst)
    print("ecrit", os.path.relpath(dst, ROOT), f"({len(lignes)} lignes)")

TRACES = [  # (nom, fichier evidence, script source, marqueur de début, marqueur de fin)
    ("L2b_bilan_chargement", "L2b_load.txt", "sql/L2b_load.sql", None, None),
    ("L3_dependances", "L3_normalisation.txt", "sql/L3_normalisation.sql", None, None),
    ("L4_tests_package_triggers", "L4_fiabilite.txt", "sql/L4_fiabilite.sql", None, None),
    ("L4_concurrence_deux_sessions", "L4b_concurrence.txt", "scripts/demo_concurrence.sh", None, None),
    ("L5_plan_Q1_avant_apres", "L5_performance.txt", "sql/L5_performance.sql", "===== Q1 AVANT", "REQUETE LENTE 2"),
    ("L5_synthese_blocs_lus", "L5_performance.txt", "sql/L5_performance.sql", "SYNTHESE DES MESURES", None),
    ("L5_preuves_par_compte", "L5c_preuves.txt", "sql/L5c_preuves.sql", None, None),
    ("L6_fragments_et_vues_globales", "L6_distribution.txt", "sql/L6_distribution.sql", "===== Repartition", None),
    ("L6_panne_et_reprise", "L6b_panne_reprise.txt", "scripts/demo_panne.sh", None, None),
    ("L6_effacement_rgpd", "L6c_rgpd_effacement.txt", "sql/L6c_rgpd_effacement.sql", None, None),
    ("L6_mongodb_sharding", "L6_mongo_sharding.txt", "mongo/L6_sharding.js", None, None),
    ("L7_mongodb", "L7_mongodb.txt", "mongo/L7_mongodb.js", None, None),
    ("L7_redis", "L7_redis.txt", "redis/L7_redis.sh", None, None),
    ("Bonus_objet_relationnel", "L_bonus_objet.txt", "sql/L_bonus_objet.sql", "R-OBJ-1", None),
    ("Controles_python_vs_oracle", "verification_controles.txt", "scripts/verifier_controles.py", None, None),
]

def trace(nom, fichier, source, debut, fin):
    t = open(os.path.join(ROOT, "evidence", fichier), encoding="utf-8").read().replace("\r", "")
    if debut and debut in t:
        t = t[t.index(debut):]
        t = t[t.index("\n") + 0:] if False else t
    if fin and fin in t:
        t = t[:t.index(fin)]
    t = "\n".join(l.rstrip() for l in t.split("\n"))
    t = re.sub(r"\n{3,}", "\n\n", t).strip("\n")
    lignes = t.split("\n")
    if len(lignes) > 75: lignes = lignes[:75] + ["... (suite dans evidence/" + fichier + ")"]
    image(nom, f"Trace d'execution · connexion cinema@FREEPDB1 · {source}", "\n".join(lignes))

if __name__ == "__main__":
    if not sys.argv[1:] or sys.argv[1] == "traces":
        for t in TRACES: trace(*t)
        if sys.argv[1:]: sys.exit(0)
    cible = set(a for a in sys.argv[1:] if a != 'traces')
    for fichier, pre in (("L2c_controles.sql", "C"), ("L2d_requetes.sql", "R")):
        entete, bl = blocs(fichier, pre)
        for nom, texte in bl.items():
            if cible and nom not in cible: continue
            image(nom, f"SQL*Plus · connexion cinema@FREEPDB1 · sql/{fichier} · {nom}", session(entete, texte, nom))
