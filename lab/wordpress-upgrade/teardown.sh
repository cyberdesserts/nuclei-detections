#!/usr/bin/env bash
# Stops the lab and removes its containers, database and site files.
set -euo pipefail
cd "$(dirname "$0")"

# Git Bash on Windows rewrites arguments that look like POSIX paths, which
# mangles the container side of a -v mount and the paths passed to a container
# command. These two variables switch that off. They are ignored on macOS and
# Linux.
export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL='*'

# The site files belong to uid 33, so remove them from inside a container.
if [ -d sites ]; then
  docker compose run --rm -T --no-deps --user 0:0 cli \
    sh -c 'rm -rf /var/www/sites/* /var/www/sites/.[!.]*' < /dev/null || true
  # macOS writes a .DS_Store into any folder that has been browsed, which can
  # reappear after the container has emptied the tree and leave folders
  # behind. Remove those, then every directory left empty, deepest first, so
  # a nested leftover such as sites/_core/<version> goes too. Only empty
  # directories are removed: anything still holding a file is left alone and
  # reported.
  find sites -name .DS_Store -delete 2>/dev/null || true
  find sites -depth -type d -empty -delete 2>/dev/null || true
  if [ -d sites ]; then
    echo "sites/ still holds files:" >&2
    find sites -type f | head -5 >&2
  fi
fi
docker compose --profile tools down -v --remove-orphans
