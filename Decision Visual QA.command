#!/bin/sh
CDPATH= cd -- "$(dirname -- "$0")" || exit 1
exec python3 ./tools/decision_visual_qa.py "$@"
