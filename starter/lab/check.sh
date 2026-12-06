#!/bin/sh
# Runs the starter template against the three stub servers and checks each one
# reports the result its row in cases.tsv expects. Start the stubs first:
#
#   docker compose up -d
#
# Exits 0 if all three match, 1 if any does not, 2 if the stubs are not up.
# Needs Nuclei and curl.
set -eu
cd "$(dirname "$0")"

TEMPLATE=${STARTER_TEMPLATE:-../version-and-condition.yaml}
[ -f "$TEMPLATE" ] || { echo "template not found: $TEMPLATE" >&2; exit 2; }
command -v nuclei >/dev/null 2>&1 || { echo "nuclei not found" >&2; exit 1; }

# Every stub has to answer before checking, so a stopped lab does not read as
# three wrong results.
for port in $(awk -F'\t' 'NR>1 && NF>1 {print $2}' cases.tsv); do
  code=$(curl -s -o /dev/null -m 5 -w '%{http_code}' "http://127.0.0.1:$port/where-the-version-shows" || echo 000)
  [ "$code" = "200" ] || {
    echo "stub on port $port did not answer (got $code)." >&2
    echo "Start them first: docker compose up -d" >&2
    exit 2
  }
done

printf '%-10s %-6s %-14s %-14s %s\n' case port expected actual verdict
fail=0
while IFS=$(printf '\t') read -r name port what expected; do
  [ "$name" = "case" ] && continue
  [ -n "${name:-}" ] || continue
  # Nuclei prints one line per matching response, so reduce to unique names.
  # More than one name means the matchers are not mutually exclusive.
  actual=$(nuclei -t "$TEMPLATE" -u "http://127.0.0.1:$port" -silent -duc -nc < /dev/null 2>/dev/null |
           sed -n 's/^\[[^]:]*:\([^]]*\)\].*/\1/p' | sort -u | paste -sd+ - | tr -d ' ')
  [ -n "$actual" ] || actual="(nothing)"
  if [ "$actual" = "$expected" ]; then verdict="ok"; else verdict="DIFFERENT"; fail=1; fi
  printf '%-10s %-6s %-14s %-14s %s\n' "$name" "$port" "$expected" "$actual" "$verdict"
done < cases.tsv

echo
if [ "$fail" -eq 0 ]; then
  echo "All three stubs reported the expected result."
else
  echo "A stub did not report what cases.tsv expects." >&2
fi
exit "$fail"
