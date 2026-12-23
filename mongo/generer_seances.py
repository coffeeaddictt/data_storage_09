#!/usr/bin/env python3
"""Génère evidence/seances_enrichies.json (un document par séance) à partir des CSV du projet.
Mêmes règles de validité que sql/L2b_load.sql : séance connue, montant >= 0, billet passé avant le début.
Aucune dépendance externe."""
import csv, json, os, sys
from datetime import datetime

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
DATA, OUT = os.path.join(ROOT, "data"), os.path.join(ROOT, "evidence", "seances_enrichies.json")
FMT = "%Y-%m-%d %H:%M:%S"

def lire(nom):
    with open(os.path.join(DATA, nom), newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))

cinemas = {c["id_cinema"]: c for c in lire("cinemas.csv")}
seances = {s["id_seance"]: s for s in lire("seances.csv")}
FILM_PAR_CATEGORIE = {   # mêmes 5 films que sql/L2b_load.sql
    "avant-première": ("Le Grand Voyage", "Marie Dupont"), "VO": ("Nuit Blanche à Paris", "Jean-Luc Moreau"),
    "VF": ("L'Envol", "Sophie Blanchard"), "ciné-club": ("Horizons", "Paul Renard"),
    "jeune public": ("Petit Monde", "Claire Martin")}

places, recette, nb = {}, {}, {}
for b in lire("billets.csv"):
    s = seances.get(b["id_seance"])
    if s is None or float(b["montant"]) < 0:
        continue
    if datetime.strptime(b["date_billet"], FMT) > datetime.strptime(s["debut"], FMT):
        continue
    if b["statut"] == "CONFIRMEE":
        i = b["id_seance"]
        places[i] = places.get(i, 0) + int(b["nb_places"])
        recette[i] = recette.get(i, 0) + float(b["montant"])
        nb[i] = nb.get(i, 0) + 1

docs = []
for i, s in seances.items():
    c = cinemas[s["id_cinema"]]
    titre, real = FILM_PAR_CATEGORIE[s["categorie"]]
    capa, vendues = int(s["capacite"]), places.get(i, 0)
    docs.append({
        "_id": int(i), "libelle": s["libelle"], "categorie": s["categorie"],
        "site_id": int(s["id_cinema"]), "site": {"id": int(s["id_cinema"]), "ville": c["ville"]},
        "debut": {"$date": s["debut"].replace(" ", "T") + "Z"},
        "duree_minutes": int(s["duree_minutes"]), "capacite": capa, "prix_unitaire": float(s["prix_unitaire"]),
        "film": {"titre": titre, "realisateur": real, "tags": [s["categorie"], c["ville"].lower()]},
        "places_confirmees": vendues, "recette": round(recette.get(i, 0), 2), "nb_billets": nb.get(i, 0),
        "taux_remplissage": round(100 * vendues / capa, 1)})
os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT, "w", encoding="utf-8") as f:
    json.dump(docs, f, ensure_ascii=False)
print(f"{len(docs)} documents ecrits dans {os.path.relpath(OUT, ROOT)}")
