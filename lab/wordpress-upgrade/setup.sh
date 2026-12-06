#!/usr/bin/env bash
# Builds every case in cases.tsv, then starts Apache, php-fpm and NGINX.
# Needs Docker with Compose and internet access (WP-CLI downloads
# WordPress from wordpress.org). Takes a few minutes the first time.
set -euo pipefail
cd "$(dirname "$0")"

# Git Bash on Windows rewrites arguments that look like POSIX paths, which
# mangles the container side of a -v mount and the paths passed to a container
# command. These two variables switch that off. They are ignored on macOS and
# Linux.
export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL='*'

mkdir -p sites
# The WP-CLI container writes here as uid 33. On Linux the host user usually
# differs, so open the folder up. It holds lab files only. On macOS the bind
# mount ignores host ownership, and on Windows chmod does nothing, so this
# line matters on Linux and is harmless elsewhere.
chmod 0777 sites 2>/dev/null || true

echo "Starting the database..."
docker compose up -d --wait db

tail -n +2 cases.tsv | while IFS=$'\t' read -r case_id port server version permalinks upgrade generator htaccess_deny _rest; do
  docker compose run --rm -T \
    -v "$PWD/setup-case.sh:/setup-case.sh:ro" \
    cli sh /setup-case.sh "$case_id" "$port" "$server" "$version" \
      "$permalinks" "$upgrade" "$generator" "$htaccess_deny" < /dev/null
done

echo "Starting the web servers..."
docker compose up -d apache fpm nginx
docker compose ps
echo
echo "Lab ready. Run ./probe.sh to record how each case answers."
