#!/bin/sh
# Compares the two upstream things the recorded results depend on with the
# pins in tests/upstream-pins.tsv:
#
#   the Nuclei release every figure in tests/ was measured on
#   the public library template for CVE-2026-119977, which the lab run
#     compares this repository's template against
#
# Either one moving means the test record describes a measurement that no
# longer matches what a reader would get. The fix is to re-run the lab on the
# new version or against the new template and re-record, not to edit the
# numbers.
#
# Usage:
#   ./check-upstream.sh
#
# Exit codes: 0 both match the pins, 1 something upstream moved, 2 the check
# could not be made (no network, or an API that did not answer).
set -u

PINS=tests/upstream-pins.tsv
LIB_URL="https://raw.githubusercontent.com/projectdiscovery/nuclei-templates/main/http/cves/2026/CVE-2026-119977.yaml"
API="https://api.github.com/repos/projectdiscovery/nuclei/releases/latest"

[ -f "$PINS" ] || { echo "$PINS not found; run from the repository root" >&2; exit 2; }

pin() { awk -F'\t' -v n="$1" 'NR>1 && $1==n {print $2}' "$PINS"; }
pin_date() { awk -F'\t' -v n="$1" 'NR>1 && $1==n {print $3}' "$PINS"; }

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum | cut -d' ' -f1
  else shasum -a 256 | cut -d' ' -f1
  fi
}

PIN_ENGINE=$(pin nuclei_engine_release)
PIN_SHA=$(pin library_template_sha256)
PINNED_ON=$(pin_date library_template_sha256)
[ -n "$PIN_ENGINE" ] && [ -n "$PIN_SHA" ] || { echo "$PINS is missing a pin" >&2; exit 2; }

DRIFT=0

echo "Pins recorded on $PINNED_ON"
echo

# 1. The Nuclei release.
NOW_ENGINE=$(curl -fsS -m 30 "$API" 2>/dev/null |
  sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)
if [ -z "$NOW_ENGINE" ]; then
  echo "Nuclei release: COULD NOT CHECK (the releases API did not answer)"
  exit 2
elif [ "$NOW_ENGINE" = "$PIN_ENGINE" ]; then
  echo "Nuclei release: $NOW_ENGINE, unchanged"
else
  echo "Nuclei release: MOVED"
  echo "  pinned: $PIN_ENGINE"
  echo "  latest: $NOW_ENGINE"
  DRIFT=1
fi

# 2. The library template.
NOW_SHA=$(curl -fsS -m 30 "$LIB_URL" 2>/dev/null | sha256)
if [ -z "$NOW_SHA" ] || [ "$NOW_SHA" = "$(printf '' | sha256)" ]; then
  echo "Library template: COULD NOT CHECK (the file did not download)"
  exit 2
elif [ "$NOW_SHA" = "$PIN_SHA" ]; then
  echo "Library template: unchanged ($(echo "$NOW_SHA" | cut -c1-12))"
else
  echo "Library template: CHANGED"
  echo "  pinned: $PIN_SHA"
  echo "  now:    $NOW_SHA"
  echo "  $LIB_URL"
  DRIFT=1
fi

echo
if [ "$DRIFT" -eq 0 ]; then
  echo "Nothing upstream has moved. The test record still describes what a reader gets."
  exit 0
fi

cat <<'NOTE'
What to do, in this order:

  1. Re-run the lab against the new upstream, from the repository root:

       (cd lab/wordpress-upgrade && ./setup.sh)
       lab/run-tests.sh lab/wordpress-upgrade tests/lab-run-$(date +%F)-raw.txt
       (cd lab/wordpress-upgrade && ./teardown.sh)

  2. If a case differs, decide whether the change is correct before touching
     cases.tsv. A library template that now flags more sites changes the
     comparison in tests/README.md, not the detection.

  3. Update tests/upstream-pins.tsv, the version in .github/workflows/lab.yml
     and MANUAL-TESTING.md, and the counts in tests/README.md, together.

Do not edit a recorded number to make this check pass.
NOTE
exit 1
