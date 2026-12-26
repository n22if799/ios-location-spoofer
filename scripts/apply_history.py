#!/usr/bin/env python3
"""Apply roadmap-feature replacement pairs to project sources.

Every patches_*.json file at the repo root describes one batch:
  {"target": "App/SomeView.swift", "pairs": [[old, new], ...]}
("target" defaults to App/MapHomeView.swift for backward compatibility.)
Idempotent: old is checked FIRST (so shrinking replacements still apply when
their old text is present), and a pair whose old text is gone but whose new
text is already present is skipped.
Exits non-zero if a pair matches neither old nor new (source drifted).
"""
import json
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def main() -> int:
    ok = True
    for pairs_file in sorted(REPO.glob("patches_*.json")):
        data = json.loads(pairs_file.read_text(encoding="utf-8"))
        target = REPO / data.get("target", "App/MapHomeView.swift")
        src = target.read_text(encoding="utf-8")
        applied = 0
        skipped = 0
        for i, (old, new) in enumerate(data["pairs"]):
            # old first: apply whenever the old text is present, even if the new
            # text is also present (shrinking replacements); the new text is only
            # a skip-marker once the old text is gone.
            if old in src:
                src = src.replace(old, new, 1)
                applied += 1
                continue
            if new in src:
                skipped += 1
                continue
            print(f"{pairs_file.name} pair {i}: NEITHER old nor new found (target {target.name} drifted). old starts: {old[:70]!r}")
            ok = False
        target.write_text(src, encoding="utf-8")
        print(f"{pairs_file.name}: applied {applied}, skipped {skipped} -> {target.name}")
    print("OK" if ok else "FAILED")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
