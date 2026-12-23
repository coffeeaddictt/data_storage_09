#!/usr/bin/env bash
# Usage : scripts/step.sh <user/pass> <fichier.sql> [trace]   (le dépôt doit être poussé : scripts/push.sh)
source "$(dirname "$0")/lib.sh"; run_sql "$@"
