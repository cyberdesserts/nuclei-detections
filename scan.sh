#!/bin/sh
# Check your own WordPress sites for the CVE-2026-119977 upgrade window and
# print what the result means. A convenience wrapper: it runs the same
# template as
#
#   nuclei -t templates/CVE-2026-119977-upgrade-folder.yaml -u <target>
#
# and explains the result name. The template stands alone and needs nothing
# from this repository, so the nuclei command above is always available
# instead.
#
# Usage:
#   ./scan.sh https://www.example.com
#   ./scan.sh https://www.example.com https://blog.example.com
#   ./scan.sh -l targets.txt
#
# Scan only systems you own or are authorised to test.
set -e
cd "$(dirname "$0")"

TEMPLATE=templates/CVE-2026-119977-upgrade-folder.yaml

if [ $# -eq 0 ]; then
  echo "usage: $0 <url> [url ...]" >&2
  echo "       $0 -l <file of urls>" >&2
  echo "example: $0 https://www.example.com" >&2
  exit 2
fi

command -v nuclei >/dev/null 2>&1 || {
  echo "nuclei not found. Install it from https://github.com/projectdiscovery/nuclei" >&2
  exit 1
}
[ -f "$TEMPLATE" ] || {
  echo "$TEMPLATE not found; run from the repository root" >&2
  exit 1
}

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

if [ "$1" = "-l" ]; then
  [ -f "${2:-}" ] || { echo "list file not found: ${2:-}" >&2; exit 2; }
  TARGETS=$2
else
  for u in "$@"; do echo "$u"; done > "$WORK/targets"
  TARGETS=$WORK/targets
fi
set -- -l "$TARGETS"

echo "Scanning ..."
# -duc so the scan does not pause to check for template updates.
nuclei -t "$TEMPLATE" "$@" -silent -duc -nc > "$WORK/out.txt" 2>"$WORK/err.txt" || {
  echo "nuclei exited non-zero:" >&2
  cat "$WORK/err.txt" >&2
  exit 1
}

echo
if [ ! -s "$WORK/out.txt" ]; then
  echo "No result. Either the site runs a fixed WordPress release, or it is not"
  echo "a WordPress site. Nothing here is a clean bill of health for a site you"
  echo "could not reach: check that the URL answers."
  exit 0
fi

echo "What the result means"
echo "---------------------"
# Nuclei prints one line per matching response, so a single site can produce
# several lines carrying the same result name. Report one line per target.
while IFS= read -r target; do
  [ -n "$target" ] || continue
  base=$(printf '%s' "$target" | sed 's:/*$::')
  name=$(grep -F "$base" "$WORK/out.txt" 2>/dev/null |
         sed -n 's/^\[[^]:]*:\([^]]*\)\].*/\1/p' | sort -u | paste -sd+ - | tr -d ' ')
  [ -n "$name" ] || continue
  case "$name" in
    denied)
      msg="A deny rule refuses the folder. Protected for the update window. Still update: the rule is a mitigation, not a fix." ;;
    listable)
      msg="The folder is served AND lists its contents. Update now, and deny the folder over the web until you have." ;;
    exposed-on-next-update)
      msg="The folder is served. Files staged by the next core update are reachable. Deny the folder over the web, then update." ;;
    undetermined)
      msg="No core update has run yet, and no rule is visible from outside. NOT a clean bill: an Apache <Directory> rule cannot be seen until the folder exists. Check the server configuration on the host." ;;
    version-unreadable-folder-served)
      msg="The folder is served but the version could not be read, so this site cannot be cleared. Check the version on the host." ;;
    *)
      msg="See templates/README.md." ;;
  esac
  printf '%s\n  %s\n  %s\n\n' "$target" "$name" "$msg"
done < "$TARGETS"

# With several targets, say which ones reported nothing rather than leaving
# them off the list silently.
quiet=""
while IFS= read -r target; do
  [ -n "$target" ] || continue
  base=$(printf '%s' "$target" | sed 's:/*$::')
  grep -qF "$base" "$WORK/out.txt" 2>/dev/null || quiet="$quiet $target"
done < "$TARGETS"
if [ -n "$quiet" ]; then
  echo "No result for:$quiet"
  echo "  A fixed release, or not a WordPress site. Not a clean bill of health"
  echo "  for a site that did not answer."
  echo
fi
echo "Full reference: templates/README.md"
