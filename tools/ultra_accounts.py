"""The credit-funded Google AI Ultra accounts the image and voice generators may use.

Their names stay on this machine, in the ignored file `.runtime/ultra-accounts.json`:
{"api": "<account of the Keychain API key>", "vertex": "<account signed in to gcloud>"}
Without a name there, nothing is approved: NONE matches no Keychain entry and no gcloud login.
"""
from __future__ import annotations

import json
from pathlib import Path

FILE = Path(__file__).resolve().parents[1] / ".runtime/ultra-accounts.json"
NONE = "no approved account (see tools/ultra_accounts.py)"


def approved(kind: str) -> str:
    """The approved account for "api" or "vertex"."""
    try:
        name = json.loads(FILE.read_text(encoding="utf-8"))[kind]
    except (OSError, ValueError, KeyError, TypeError):
        return NONE
    return name.strip() if isinstance(name, str) and name.strip() else NONE
