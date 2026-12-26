#!/usr/bin/env python3
"""Apply the spoof-session-history integration edits to App/MapHomeView.swift.

Reads replacement pairs from patches_history.json ("pairs": [[old, new], ...]).
Idempotent: a pair whose new text is already present is skipped.
Exits non-zero if a pair matches neither old nor new (source drifted).
"""
import json
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
TARGET = REPO / "App" / "MapHomeView.swift"
PAIRS = REPO / "patches_history.json"


def main() -> int:
    src = TARGET.read_text(encoding="utf-8")
    data = json.loads(PAIRS.read_text(encoding="utf-8"))
    applied = 0
    ok = True
    for i, (old, new) in enumerate(data["pairs"]):
        if new in src:
            print(f"pair {i}: already applied, skip")
            continue
        if old in src:
            src = src.replace(old, new, 1)
            applied += 1
            print(f"pair {i}: applied")
            continue
        print(f"pair {i}: NEITHER old nor new found — source drifted. old starts: {old[:70]!r}")
        ok = False
    if not ok:
        return 1
    TARGET.write_text(src, encoding="utf-8")
    print(f"done: {applied} replacement(s) applied")
    return 0


if __name__ == "__main__":
    sys.exit(main())
