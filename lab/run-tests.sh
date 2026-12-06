#!/bin/sh
# Runs a lab's probe and compares every case with the expected columns in its
# cases file. Exits non-zero if any case differs or has not been measured yet.
#
# Usage, from the repository root:
#   lab/run-tests.sh <lab-dir> [report.txt]
#
# Examples:
#   lab/run-tests.sh lab/wordpress-upgrade
#   lab/run-tests.sh lab/wordpress-upgrade tests/lab-run-$(date +%F)-raw.txt
#
# With a second argument it also writes a full report there: environment and
# versions, the results table, the folder and missing-file signatures, and any
# mismatch. That is the file to keep in tests/ when recording a run.
#
# Start the lab first:
#   cd lab/wordpress-upgrade && ./setup.sh
#
# Environment:
#   NUCLEI_TEMPLATE    passed through to probe.sh, to pin the library template
#   RESULTS            check an existing results/<timestamp>/ instead of
#                      probing again
#   ALLOW_NO_NUCLEI=1  treat a missing Nuclei as a skip rather than a failure
#
# Exit codes: 0 every case matches, 1 a case differs or is unmeasured, 2 usage
# or a lab that is not running. Needs curl, awk and Docker; Nuclei unless
# ALLOW_NO_NUCLEI is set.
set -eu

LAB=${1:-}
REPORT=${2:-}
[ -n "$LAB" ] || { echo "usage: $0 <lab-dir> [report.txt]" >&2; exit 2; }
LAB=${LAB%/}
[ -f "$LAB/cases.tsv" ] && [ -x "$LAB/probe.sh" ] || {
  echo "$LAB is not a lab: needs cases.tsv and an executable probe.sh" >&2
  exit 2
}

sha256() {
  if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d' ' -f1
  elif command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  else echo "unknown"
  fi
}

if ! command -v nuclei >/dev/null 2>&1 && [ "${ALLOW_NO_NUCLEI:-0}" != "1" ]; then
  echo "Nuclei not found. Install it, or set ALLOW_NO_NUCLEI=1 to check the" >&2
  echo "HTTP states only and leave the library template column unchecked." >&2
  exit 2
fi

# Probe, unless asked to check a run that already exists. Re-checking a
# recorded run needs no lab, so the reachability check is skipped for it.
if [ -n "${RESULTS:-}" ]; then
  OUT=${RESULTS%/}
  [ -f "$OUT/results.tsv" ] || { echo "$OUT/results.tsv not found" >&2; exit 2; }
else
  # Every case has to answer before probing, otherwise a stopped lab reads as
  # a wall of differences.
  echo "Checking the lab is up..."
  down=""
  for port in $(awk -F'\t' 'NR>1 && NF>1 {print $2}' "$LAB/cases.tsv"); do
    code=$(curl -s -o /dev/null -m 5 -w '%{http_code}' "http://127.0.0.1:$port/" || echo 000)
    [ "$code" = "000" ] && down="$down $port"
  done
  if [ -n "$down" ]; then
    echo "No answer on port(s):$down" >&2
    echo "Start the lab first: cd $LAB && ./setup.sh" >&2
    exit 2
  fi

  ( cd "$LAB" && ./probe.sh ) > /dev/null
  OUT="$LAB/$(ls -1d "$LAB"/results/*/ 2>/dev/null | sort | tail -1 | sed "s|^$LAB/||;s|/$||")"
  [ -f "$OUT/results.tsv" ] || { echo "probe.sh wrote no results.tsv" >&2; exit 1; }
fi

TOTAL=$(awk -F'\t' 'NR>1 && NF>1' "$OUT/results.tsv" | wc -l | tr -d ' ')

# Compare here rather than trusting the comparison columns probe.sh wrote, so
# that a recorded run can be re-checked against an edited cases.tsv.
# cases.tsv:   1 case ... 9 expected_dir 10 expected_child 11 expected_library
#              12 expected_detection
# results.tsv: 1 case 2 feed_status 3 generator 4 dir 5 child 6 library
#              7 detection
verdicts() {
  awk -F'\t' '
    FILENAME == cases && FNR > 1 && NF > 1 {
      e_dir[$1] = $9; e_child[$1] = $10; e_lib[$1] = $11; e_det[$1] = $12; next
    }
    FNR > 1 && NF > 1 {
      split("", note)
      bad = 0; todo = 0; skip = 0
      n = 0
      n++; actual[n] = $4; expect[n] = e_dir[$1];   label[n] = "folder"
      n++; actual[n] = $5; expect[n] = e_child[$1]; label[n] = "missing file"
      n++; actual[n] = $6; expect[n] = e_lib[$1];   label[n] = "library template"
      n++; actual[n] = $7; expect[n] = e_det[$1];   label[n] = "detection template"
      for (i = 1; i <= n; i++) {
        if (expect[i] == "") { bad = 1; note[i] = "no row in cases.tsv" }
        else if (actual[i] == "not-run") { skip = 1; note[i] = "not run" }
        else if (expect[i] == "?") { todo = 1; note[i] = actual[i] " (not yet measured)" }
        else if (actual[i] == expect[i]) { note[i] = "as expected" }
        else { bad = 1; note[i] = actual[i] " (expected " expect[i] ")" }
      }
      state = bad ? "DIFFERENT" : todo ? "TO MEASURE" : skip ? "match (a template not run)" : "match"
      printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", \
        $1, state, $4, $5, $6, $7, note[1], note[2], note[3], note[4], $2, $3
    }' cases="$LAB/cases.tsv" "$LAB/cases.tsv" "$OUT/results.tsv"
}

table() {
  printf 'case  verdict     folder        missing-file  library    detection\n'
  verdicts | awk -F'\t' '{ printf "%-5s %-11s %-13s %-13s %-10s %s\n", $1, $2, $3, $4, $5, $6 }'
}

signatures() {
  printf 'folder        missing-file  detection                         cases\n'
  verdicts | awk -F'\t' '{ key = sprintf("%-13s %-13s %-33s", $3, $4, $6); seen[key] = seen[key] " " $1 }
    END { for (k in seen) print k seen[k] }' | sort
}

MATCHED=$(verdicts | awk -F'\t' '$2 ~ /^match/' | wc -l | tr -d ' ')
DIFFERENT=$(verdicts | awk -F'\t' '$2 == "DIFFERENT"' | wc -l | tr -d ' ')
UNMEASURED=$(verdicts | awk -F'\t' '$2 == "TO MEASURE"' | wc -l | tr -d ' ')

RC=0
[ "$DIFFERENT" -eq 0 ] && [ "$UNMEASURED" -eq 0 ] || RC=1

if [ -n "$REPORT" ]; then
  mkdir -p "$(dirname "$REPORT")"
  {
    echo "Lab run: $LAB"
    echo "Lab run: $LAB" | sed 's/./=/g'
    echo
    echo "Results: $MATCHED of $TOTAL cases match, $DIFFERENT differ, $UNMEASURED not yet measured"
    echo "Raw run: $OUT"
    printf 'Host: %s %s %s\n' "$(uname -s)" "$(uname -r)" "$(uname -m)"
    printf 'cases.tsv sha256: %s\n' "$(sha256 "$LAB/cases.tsv")"
    printf 'probe.sh sha256: %s\n' "$(sha256 "$LAB/probe.sh")"
    printf 'run-tests.sh sha256: %s\n' "$(sha256 "$0")"
    echo
    echo "Environment"
    echo "-----------"
    cat "$OUT/versions.txt"
    echo
    echo "Results"
    echo "-------"
    table
    echo
    echo "What the two requests separate"
    echo "------------------------------"
    signatures
    echo
    echo "Differences from cases.tsv"
    echo "--------------------------"
    if [ "$DIFFERENT" -eq 0 ] && [ "$UNMEASURED" -eq 0 ]; then
      echo "None."
    else
      verdicts | awk -F'\t' '$2 != "match" && $2 !~ /^match \(/ {
        printf "%s: %s\n  folder: %s\n  missing file: %s\n  library template: %s\n  detection template: %s\n", \
          $1, $2, $7, $8, $9, $10 }'
    fi
  } > "$REPORT"
  echo "Report written to $REPORT"
fi

table
echo
echo "$MATCHED of $TOTAL cases match. $DIFFERENT differ, $UNMEASURED not yet measured."
exit "$RC"
