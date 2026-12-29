#!/usr/bin/env bash
# Makes the PDFs of docs/ in the TALOS style (submodules/talos-style):
#   docs/Iris_Sen_ICD.pdf                         <- docs/src/icd/document.typ
#   docs/Iris_IG_Architecture_and_Roadmap.pdf     <- docs/src/make_roadmap_pdf.py
# Needs: pip install typst reportlab. Run it when one of the sources changes; .github/workflows/style.yml runs it when the
# style does.
# Usage: tools/gen_pdfs.sh [icd | roadmap]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PY=""
for c in python3 python; do if "$c" -c "" >/dev/null 2>&1; then PY="$c"; break; fi; done
[ -n "$PY" ] || { echo "gen_pdfs.sh: no Python" >&2; exit 1; }
WHAT="${1:-all}"
if [ "$WHAT" != roadmap ]; then
  "$PY" "$ROOT/submodules/talos-style/pdf/make.py" --root "$ROOT" "$ROOT/docs/src/icd/document.typ" "$ROOT/docs/Iris_Sen_ICD.pdf"
fi
if [ "$WHAT" != icd ]; then
  "$PY" "$ROOT/docs/src/make_roadmap_pdf.py"
fi
