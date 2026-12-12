#!/usr/bin/env python3
"""Writes Bin/Resources/Credits.rtf, the Sparkle notices About Bin shows (macOS's standard About panel reads
Credits.rtf from the app's Resources). Of the packages Bin builds in, Sparkle is the one fetched from outside (the XLD core, cdparanoia and libFLAC are vendored; PRD › The ripping core), whose
license asks for its notices in every copy; the two bundled fonts carry their licenses beside them.
scripts/release.sh runs this after resolving packages, so the notices always follow the Sparkle that's built in.

    scripts/acknowledgements.py [<SourcePackages/checkouts>]   (default: build/DerivedData's)
"""

import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CHECKOUTS = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build/DerivedData/SourcePackages/checkouts"
OUT = ROOT / "Bin/Resources/Credits.rtf"
PACKAGES = [("Sparkle", "https://sparkle-project.org", "updates")]


def rtf(text: str) -> str:
    out = []
    for ch in text:
        if ch in "\\{}":
            out.append("\\" + ch)
        elif ch == "\n":
            out.append("\\\n")
        elif ord(ch) > 127:
            out.append(f"\\u{ord(ch) if ord(ch) < 32768 else ord(ch) - 65536}?")
        else:
            out.append(ch)
    return "".join(out)


parts = ["{\\rtf1\\ansi\\ansicpg1252\\cocoartf2\n{\\fonttbl\\f0\\fswiss Helvetica;\\f1\\fmodern Menlo-Regular;}\n"]
for name, site, use in PACKAGES:
    license = CHECKOUTS / name / "LICENSE"
    if not license.is_file():
        sys.exit(f"{license} not found: resolve the packages first (scripts/build-cue.sh does)")
    parts.append(f"\\pard\\f0\\fs22 Bin uses {name} ({site}) for {use}, under these terms:\\\n\\\n")
    parts.append("\\f1\\fs18 " + rtf(license.read_text().strip()) + "\\\n\\\n")
parts.append("\\f0\\fs22 The Silkscreen and VT323 fonts are under the SIL Open Font License, whose texts are in the app's "
             "Resources (Silkscreen-OFL.txt, VT323-OFL.txt).\\\n")
parts.append("}\n")
text = "".join(parts)
if not OUT.exists() or OUT.read_text() != text:
    OUT.write_text(text)
    print(f"wrote {OUT.relative_to(ROOT)}: new or changed, commit it")
