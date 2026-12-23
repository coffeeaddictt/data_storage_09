#!/usr/bin/env bash
# Fonctions communes : exécution de scripts SQL dans le conteneur Oracle du kit du cours.
# Variables surchargeables : ORACLE_CONTAINER, ORACLE_SERVICE, SYSTEM_PWD
ORACLE_CONTAINER="${ORACLE_CONTAINER:-oracle-bdd}"
ORACLE_SERVICE="${ORACLE_SERVICE:-//localhost:1521/FREEPDB1}"
SYSTEM_PWD="${SYSTEM_PWD:-oracle}"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REMOTE_DIR=/tmp/projet9

# Copie le dépôt dans le conteneur (le conteneur lit les CSV et les scripts)
push_repo() {
  docker exec -u root "$ORACLE_CONTAINER" rm -rf "$REMOTE_DIR"
  docker cp "$REPO_DIR" "$ORACLE_CONTAINER:$REMOTE_DIR"
  docker exec -u root "$ORACLE_CONTAINER" chmod -R a+rwX "$REMOTE_DIR"
}

# run_sql <user/pass> <fichier.sql relatif au dépôt> [fichier de trace]
run_sql() {
  local cred="$1" file="$2" log="${3:-}"
  echo ">>> $file  (connexion $(echo "$cred" | cut -d/ -f1))"
  local out suffix=""
  [[ "$cred" == sys/* ]] && suffix=" as sysdba"
  out=$(printf 'WHENEVER SQLERROR EXIT SQL.SQLCODE\nSET ECHO OFF LINESIZE 200 PAGESIZE 200 FEEDBACK OFF VERIFY OFF TRIMSPOOL ON\n@%s/%s\nEXIT\n' "$REMOTE_DIR" "$file" |
    docker exec -i -e NLS_LANG=.AL32UTF8 "$ORACLE_CONTAINER" sqlplus -s "$cred@$ORACLE_SERVICE$suffix")
  local rc=$?
  echo "$out"
  [ -n "$log" ] && echo "$out" > "$REPO_DIR/evidence/$log"
  if [ $rc -ne 0 ] || echo "$out" | grep -q -E '^(ORA|SP2|PLS)-[0-9]+|^ERROR|compilation errors'; then
    echo "!!! ERREUR dans $file" >&2; return 1
  fi
}

# run_sqlldr <fichier.ctl>
run_sqlldr() {
  local ctl="$1"
  echo ">>> SQL*Loader $ctl"
  docker exec -e NLS_LANG=.AL32UTF8 "$ORACLE_CONTAINER" \
    sqlldr userid="cinema/cinema@$ORACLE_SERVICE" control="$REMOTE_DIR/sql/ctl/$ctl" \
    log="$REMOTE_DIR/evidence/${ctl%.ctl}.log" errors=0 silent=header,feedback | tail -3
  docker exec "$ORACLE_CONTAINER" grep -E "Rows successfully loaded|not loaded" "$REMOTE_DIR/evidence/${ctl%.ctl}.log"
}

# Récupère les traces produites dans le conteneur
pull_evidence() {
  docker cp "$ORACLE_CONTAINER:$REMOTE_DIR/evidence/." "$REPO_DIR/evidence/" 2>/dev/null || true
}
