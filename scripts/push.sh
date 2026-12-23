#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"; push_repo && echo "dépôt copié dans $ORACLE_CONTAINER:$REMOTE_DIR"
