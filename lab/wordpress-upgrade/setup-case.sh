#!/bin/sh
# Runs inside the WP-CLI container (see setup.sh). Builds one case.
# Usage: setup-case.sh CASE PORT SERVER VERSION PERMALINKS UPGRADE GENERATOR HTACCESS_DENY
set -eu

case_id=$1; port=$2; server=$3; version=$4
permalinks=$5; upgrade=$6; generator=$7; htaccess_deny=$8

# A control case runs no WordPress: the server configuration answers every
# path by itself, so there is nothing to install and no site directory.
if [ "$version" = "none" ]; then
  echo "$case_id: control, no WordPress, port $port"
  exit 0
fi

sites=/var/www/sites
core="$sites/_core/$version"
site="$sites/$case_id"

# Download each WordPress version once and copy it per case. WP-CLI tests
# the parent directory for writability before creating the target, so the
# whole path has to exist first.
if [ ! -f "$core/wp-includes/version.php" ]; then
  mkdir -p "$core"
  wp core download --version="$version" --path="$core" --locale=en_US --quiet
fi
rm -rf "$site"
cp -R "$core" "$site"
cd "$site"

# A database per case, on the lab's MariaDB.
wp config create --dbname="$case_id" --dbuser=root \
  --dbpass=lab-only-not-a-secret --dbhost=db --skip-check --force --quiet
wp db drop --yes --quiet 2>/dev/null || true
wp db create --quiet

# The admin password is random and never printed: nothing in the lab logs in.
pw=$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')
wp core install --url="http://127.0.0.1:$port" --title="Lab $case_id" \
  --admin_user=lab --admin_password="$pw" \
  --admin_email=lab@example.invalid --skip-email --quiet

if [ "$permalinks" = "pretty" ]; then
  wp option update permalink_structure '/%postname%/' --quiet
  wp rewrite flush --quiet
fi

# The state of wp-content/upgrade/ this case tests. No case stages a
# WordPress package or an installer file: folder states only.
rm -rf wp-content/upgrade
case "$upgrade" in
  absent) ;;
  empty)  mkdir -p wp-content/upgrade ;;
  index)  mkdir -p wp-content/upgrade
          printf '<?php\n// Silence is golden.\n' > wp-content/upgrade/index.php ;;
  *) echo "unknown upgrade state: $upgrade" >&2; exit 1 ;;
esac

# Remove the version from the RSS generator tag, as hardening plugins do.
if [ "$generator" = "off" ]; then
  mkdir -p wp-content/mu-plugins
  printf "<?php\nadd_filter( 'the_generator', '__return_empty_string' );\n" \
    > wp-content/mu-plugins/no-generator.php
fi

# Apache reads .htaccess; NGINX ignores it.
if [ "$server" = "apache" ]; then
  : > .htaccess
  if [ "$htaccess_deny" = "yes" ]; then
    cat >> .htaccess <<'EOF'
# Lab cases a5 and a12: deny the upgrade folder before WordPress's own rules.
RedirectMatch 403 ^/wp-content/upgrade(/|$)

EOF
  fi
  if [ "$permalinks" = "pretty" ]; then
    cat >> .htaccess <<'EOF'
# BEGIN WordPress
<IfModule mod_rewrite.c>
RewriteEngine On
RewriteRule .* - [E=HTTP_AUTHORIZATION:%{HTTP:Authorization}]
RewriteBase /
RewriteRule ^index\.php$ - [L]
RewriteCond %{REQUEST_FILENAME} !-f
RewriteCond %{REQUEST_FILENAME} !-d
RewriteRule . /index.php [L]
</IfModule>
# END WordPress
EOF
  fi
fi

echo "$case_id: WordPress $(wp core version) on $server, port $port, upgrade folder $upgrade, generator $generator"
