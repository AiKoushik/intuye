#!/usr/bin/env python3
"""Accessibility lint for the iPhone app (P8, docs/research/accessibility).

Flags patterns that break VoiceOver, Dynamic Type or Reduce Motion:
  * an icon-only Button with no accessibilityLabel
  * an onTapGesture with no accessibility trait or action next to it
  * withAnimation or .animation(...) that ignores Reduce Motion
  * a fixed .system(size:) font outside the reviewed list
Run from the repository root. Exits 1 when it finds something.
"""
from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1] / "ios"
# Reviewed: decorative tiles hidden from VoiceOver, and the mic glyph inside a fixed 72 pt control.
FIXED_FONT_OK = {"DesignSystem/Tint.swift", "DesignSystem/VoiceControls.swift", "Features/Skills/Skills.swift"}
# Animations that are fine with Reduce Motion: fades and level meters.
ANIMATION_OK = re.compile(r"easeOut\(duration: 0\.(1|2)\d*\)|reduceMotion|Motion\.animate")


def check(path: pathlib.Path) -> list[str]:
    rel = str(path.relative_to(ROOT / "Intuye")) if (ROOT / "Intuye") in path.parents else str(path.relative_to(ROOT))
    lines = path.read_text().split("\n")
    out = []
    for i, line in enumerate(lines):
        window = "\n".join(lines[max(0, i - 2): i + 8])
        where = f"{path.relative_to(ROOT.parent)}:{i + 1}"
        if re.search(r"label:\s*\{\s*Image\(systemName:", line) and "accessibilityLabel" not in window and "accessibilityHidden" not in window:
            out.append(f"{where}: icon-only button needs .accessibilityLabel")
        if ".onTapGesture" in line and not re.search(r"accessibility(Action|AddTraits)", window):
            out.append(f"{where}: onTapGesture needs .accessibilityAction or .accessibilityAddTraits(.isButton)")
        if re.search(r"withAnimation\s*\{|\.animation\(", line) and not ANIMATION_OK.search(line):
            out.append(f"{where}: animation should check accessibilityReduceMotion")
        if ".system(size:" in line and "relativeTo" not in line and rel not in FIXED_FONT_OK:
            out.append(f"{where}: fixed font size doesn't follow Dynamic Type (use a text style or @ScaledMetric)")
    return out


def main() -> int:
    problems = [p for f in sorted(ROOT.rglob("*.swift")) if "Packages" not in f.parts for p in check(f)]
    for p in problems:
        print(p)
    print(f"{len(problems)} accessibility problem(s)" if problems else "No accessibility problems found")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
