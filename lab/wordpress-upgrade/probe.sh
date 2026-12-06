#!/usr/bin/env bash
# Records how each case answers three ordinary GET requests (the detection
# template makes a fourth, for the feed's query-string address):
#   /feed/                                                   (where the library template reads the version)
#   /wp-content/upgrade/                                     (the folder itself)
#   /wp-content/upgrade/cyberdesserts-probe-nonexistent.txt  (a file that does not exist, inside the folder)
# Nothing here requests a staged package, an installer or any PHP file.
# Control cases run no WordPress, and answer all three from a server rule.
#
# If Nuclei is installed, also runs two templates against each case and
# records which named matcher fired:
#   the public library template for CVE-2026-119977, which reads the version
#     only. Set NUCLEI_TEMPLATE to a local copy to use that instead of
#     downloading the current one from the main branch.
#   this repository's template, templates/CVE-2026-119977-upgrade-folder.yaml,
#     which makes the version check at both feed addresses and the two
#     folder requests. Set
#     DETECTION_TEMPLATE to run a different file.
#
# Output: results/<timestamp>/ with results.tsv, versions.txt and the raw
# headers and bodies. The expected columns in cases.tsv hold what the first
# full run measured; this script reports differences, it does not fail.
# For a pass or fail exit code, run ../run-tests.sh instead, which calls this
# script and then compares every case against cases.tsv.
set -euo pipefail
cd "$(dirname "$0")"

ts=$(date -u +%Y%m%dT%H%M%SZ)
out="results/$ts"
mkdir -p "$out/raw"
CHILD="cyberdesserts-probe-nonexistent.txt"
LIB_URL="https://raw.githubusercontent.com/projectdiscovery/nuclei-templates/main/http/cves/2026/CVE-2026-119977.yaml"
DET_TMPL="${DETECTION_TEMPLATE:-../../templates/CVE-2026-119977-upgrade-folder.yaml}"

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -c1-64; else shasum -a 256 "$1" | cut -c1-64; fi; }

# Nuclei colours its banner even with -nc, and these files are kept as text.
strip_ansi() { sed "s/$(printf '\033')\[[0-9;]*m//g"; }

{
  echo "run: $ts (UTC)"
  echo "host: $(uname -srm)"
  docker --version
  docker compose version
  echo "curl: $(curl --version | head -1)"
  echo
  docker compose images
} > "$out/versions.txt" 2>&1

# The two templates, if Nuclei is available.
nuclei_tmpl=""
nuclei_det=""
if command -v nuclei >/dev/null; then
  tmpl="$out/library-CVE-2026-119977.yaml"
  if [ -n "${NUCLEI_TEMPLATE:-}" ]; then
    cp "$NUCLEI_TEMPLATE" "$tmpl" || true
  else
    curl -fsS "$LIB_URL" -o "$tmpl" || true
  fi
  # A template that could not be fetched leaves the library column at
  # not-run. This script records what happened; it does not stop.
  if [ -s "$tmpl" ]; then
    nuclei_tmpl="$tmpl"
  else
    rm -f "$tmpl"
    echo "The library template could not be read. Carrying on without it." >&2
  fi

  # This repository's template. A copy goes in the run, so a recorded run
  # carries the exact file it was measured with.
  if [ -s "$DET_TMPL" ]; then
    nuclei_det="$out/detection-CVE-2026-119977-upgrade-folder.yaml"
    cp "$DET_TMPL" "$nuclei_det"
  else
    echo "No detection template at $DET_TMPL. Carrying on without it." >&2
  fi

  {
    echo
    nuclei -version 2>&1 | strip_ansi | grep -i "Engine Version" || true
    [ -n "$nuclei_tmpl" ] && echo "library template sha256: $(sha256 "$nuclei_tmpl")"
    [ -n "$nuclei_det" ] && echo "detection template: $DET_TMPL"
    [ -n "$nuclei_det" ] && echo "detection template sha256: $(sha256 "$nuclei_det")"
  } >> "$out/versions.txt"
fi

# run_template FILE CASE TAG: runs one template against $base and prints the
# names of the matchers that fired, joined by "+". A template whose matchers
# are unnamed prints "match". Nothing fired prints "no-match"; a non-zero exit
# prints "nuclei-error", which is a Nuclei failure rather than a clean miss.
# More than one name means the matchers are not mutually exclusive, and shows
# up as a difference rather than being hidden.
run_template() {
  local tmpl=$1 case_id=$2 tag=$3 rc=0 names
  nuclei -t "$tmpl" -u "$base" -silent -duc -nc < /dev/null \
    > "$out/raw/$case_id-$tag.txt" 2> "$out/raw/$case_id-$tag.err" || rc=$?
  if [ "$rc" -ne 0 ]; then echo "nuclei-error"; return; fi
  if [ ! -s "$out/raw/$case_id-$tag.txt" ]; then echo "no-match"; return; fi
  names=$(sed -n 's/^\[[^]:]*:\([^]]*\)\].*/\1/p' "$out/raw/$case_id-$tag.txt" \
          | sort -u | paste -sd+ - | tr -d ' ')
  if [ -n "$names" ]; then echo "$names"; else echo "match"; fi
}

# fetch NAME URL: saves headers and body, prints the status code.
fetch() {
  : > "$out/raw/$1.body"; : > "$out/raw/$1.headers"
  curl -s -m 15 -o "$out/raw/$1.body" -D "$out/raw/$1.headers" -w '%{http_code}' "$2" || true
}

# classify NAME STATUS: a short label for what came back.
classify() {
  local body="$out/raw/$1.body" status=$2 size
  size=$(wc -c < "$body" | tr -d ' ')
  if [ "$status" = "200" ] && grep -qi '<title>Index of' "$body"; then echo "200-listing"
  elif [ "$status" = "200" ] && [ "$size" -eq 0 ]; then echo "200-empty"
  # A 200 with a body that is neither a listing nor empty: a page was served
  # at this path. On the folder requests that means a catch-all rather than a
  # staging folder.
  elif [ "$status" = "200" ]; then echo "200-body"
  elif [ "$status" = "403" ]; then echo "403"
  # WordPress's canonical redirect adds a trailing slash to an unknown path on
  # a site with plain permalinks, so the missing-file request can answer 301.
  elif [ "$status" = "301" ] || [ "$status" = "302" ]; then echo "$status-redirect"
  elif [ "$status" = "404" ] && grep -q 'error404' "$body"; then echo "404-wp"
  elif [ "$status" = "404" ] && grep -qi 'nginx' "$body"; then echo "404-nginx"
  elif [ "$status" = "404" ] && grep -qi 'apache' "$body"; then echo "404-apache"
  else echo "$status-other(${size}b)"
  fi
}

printf 'case\tfeed_status\tgenerator\tdir\tchild\tlibrary_template\tdetection\tdir_vs_expected\tchild_vs_expected\tlibrary_vs_expected\tdetection_vs_expected\twhat_it_tests\n' > "$out/results.tsv"

tail -n +2 cases.tsv | while IFS=$'\t' read -r case_id port server version permalinks upgrade generator htaccess_deny e_dir e_child e_lib e_det what; do
  base="http://127.0.0.1:$port"

  feed_status=$(fetch "$case_id-feed" "$base/feed/")
  gen=$(grep -o '<generator>[^<]*' "$out/raw/$case_id-feed.body" 2>/dev/null | head -1 | sed 's/<generator>//') || true
  [ -n "$gen" ] || gen="none"

  dir=$(classify "$case_id-dir" "$(fetch "$case_id-dir" "$base/wp-content/upgrade/")")
  child=$(classify "$case_id-child" "$(fetch "$case_id-child" "$base/wp-content/upgrade/$CHILD")")

  lib="not-run"
  [ -n "$nuclei_tmpl" ] && lib=$(run_template "$nuclei_tmpl" "$case_id" nuclei)
  det="not-run"
  [ -n "$nuclei_det" ] && det=$(run_template "$nuclei_det" "$case_id" detection)

  # A "?" in an expected column means the case has not been measured yet.
  vs() {
    if [ "$1" = "not-run" ]; then echo "-"
    elif [ "$2" = "?" ]; then echo "TO MEASURE"
    elif [ "$1" = "$2" ]; then echo "as expected"
    else echo "DIFFERENT (expected $2)"
    fi
  }

  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$case_id" "$feed_status" "$gen" "$dir" "$child" "$lib" "$det" \
    "$(vs "$dir" "$e_dir")" "$(vs "$child" "$e_child")" \
    "$(vs "$lib" "$e_lib")" "$(vs "$det" "$e_det")" "$what" \
    >> "$out/results.tsv"
done

echo "Results in $out/results.tsv"
echo
# Readable summary without needing `column`.
awk -F'\t' '{ printf "%-5s %-12s %-12s %-9s %-32s %s | %s | %s | %s\n", $1, $4, $5, $6, $7, $8, $9, $10, $11 }' "$out/results.tsv"
