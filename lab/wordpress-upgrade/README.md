# Lab: how `wp-content/upgrade/` answers from outside

This lab maps what a scanner sees when it requests WordPress's update staging
folder, `wp-content/upgrade/`, across the folder states measured here. The
flaw it is built for is the WordPress upgrade-window remote code execution,
CVE-2026-119977, which needs that folder to be reachable over the web while a
core update runs.

Twenty-three cases on four containers. Each run measures four things per case: how
the folder answers, how a missing file inside it answers, what the public
library template reports, and what this repository's detection template
reports. The `expected_*` columns in `cases.tsv` hold what a full run measured.
`probe.sh` records a run and reports where it differs from those columns;
`../run-tests.sh` does the same and exits non-zero if any case differs or has
not been measured yet.

## What it does not do

- No case stages a WordPress package, an installer or `setup-config.php`. The
  folder states are created directly on disk.
- No update is run, and nothing requests a file under the folder except one
  that does not exist (`cyberdesserts-probe-nonexistent.txt`), used to tell a
  denied folder from one that is served but not listed.
- Twenty-one of the twenty-three sites run WordPress: eighteen a version
  vulnerable to CVE-2026-119977, three a fixed release for comparison. The
  other two are controls that run no WordPress. Every port binds to
  `127.0.0.1` only. Do not expose the ports to a network.

## The requests

| Request | Why |
|---|---|
| `GET /feed/` | Where the public Nuclei library template for CVE-2026-119977 reads the WordPress version (the RSS `<generator>` tag). It needs pretty permalinks: case a8 answers 404 |
| `GET /wp-content/upgrade/` | The folder itself: missing, listed, empty, or refused |
| `GET /wp-content/upgrade/cyberdesserts-probe-nonexistent.txt` | A missing file inside the folder. A deny rule covers the whole folder, so it answers 403; a served folder passes the request on, so WordPress (or the web server) answers 404 |

Both templates are run against every case as well, and the detection template
makes these three and a fourth, `GET /?feed=rss2`: the same feed at its
query-string address, which WordPress serves whatever the permalink structure
is. A site with plain permalinks does not answer `/feed/` as a feed, so
reading only the first address reports a readable version as unknown. Cases a8
and n7 are those sites, on Apache and on NGINX.

## What the two folder requests separate

The main result, measured across the twenty-one WordPress cases:

| Folder request | Missing-file request | Means | Cases |
|---|---|---|---|
| 403 | 403 | Denied | a4, a5, a12, n4, n6 |
| 403 | 404 | Served, not listable | a2, a7, a8, a9, n2 |
| 403 | 301 redirect | Served, not listable, with WordPress's canonical redirect answering the missing file | n7, n8 |
| 200, "Index of" page | 404 | Listable | a3, n3 |
| 200, empty | 404 | Served, folder holds an index file | a6, a10, a13, n5 |
| 404 | 404 | No update has run yet, and the folder is not denied by URL | a1, a11, n1 |

The folder request on its own cannot separate the first two rows: a denied
folder and a served but unlisted one both answer 403.

The 200, empty row needs the version as well. a13 is vulnerable and a6, a10
and n5 are fixed, and all four answer the same way on both requests.

The two controls are not folder states at all. c1 answers 200 to every path
and c2 answers 404 to every path, and neither runs WordPress.

The last row is the limit, and it is a limit on what a scan can confirm rather
than on what a rule protects. A deny rule written against the URL, in
`.htaccess` or an NGINX `location`, answers 403 before the folder exists, so it
can be confirmed straight away (a12, n6). An Apache `<Directory>` block matches
a path on disk: it protects the folder as soon as the folder exists, which a4
shows, but until then a11 answers 404 and 404, the same as a1, which has no
rule at all. The signature means no update has run yet, and nothing more. See
`../../tests/README.md`.

## Cases

Twenty-three cases on four containers: thirteen on Apache
(`wordpress:php8.3-apache`), ten on NGINX (`nginx:stable`, eight of them with
`wordpress:php8.3-fpm` behind it), and one MariaDB for the WordPress sites.
Each case changes one thing. See `cases.tsv` for the full table and the
expected results.

| Case | Server | WordPress | Folder | Other |
|---|---|---|---|---|
| a1 | Apache | 7.1.3 | absent | |
| a2 | Apache | 7.1.3 | empty | image default, which does not list folders |
| a3 | Apache | 7.1.3 | empty | `Options +Indexes` on the folder |
| a4 | Apache | 7.1.3 | empty | `Require all denied` on the folder |
| a5 | Apache | 7.1.3 | empty | `RedirectMatch 403` in the root `.htaccess` |
| a6 | Apache | 7.1.4 | `index.php` only | fixed version |
| a7 | Apache | 7.1.3 | empty | feed generator tag removed |
| a8 | Apache | 7.1.3 | empty | plain permalinks |
| a9 | Apache | 6.8.11 | empty | older branch, vulnerable |
| a10 | Apache | 6.8.12 | `index.php` only | older branch, first fixed release |
| a11 | Apache | 7.1.3 | absent | `Require all denied` on the folder, which does not exist yet |
| a12 | Apache | 7.1.3 | absent | `RedirectMatch 403` in the root `.htaccess`, folder not created yet |
| a13 | Apache | 7.1.3 | `index.php` only | vulnerable version, index file added by hand |
| n1 | NGINX | 7.1.3 | absent | |
| n2 | NGINX | 7.1.3 | empty | defaults (autoindex off) |
| n3 | NGINX | 7.1.3 | empty | `autoindex on` for the folder |
| n4 | NGINX | 7.1.3 | empty | `deny all` for the folder |
| n5 | NGINX | 7.1.4 | `index.php` only | fixed version |
| n6 | NGINX | 7.1.3 | absent | `deny all` for the folder, which does not exist yet |
| n7 | NGINX | 7.1.3 | empty | plain permalinks |
| n8 | NGINX | 7.1.3 | empty | plain permalinks and the generator filtered |
| c1 | NGINX | none | none | control: answers 200 to every path |
| c2 | NGINX | none | none | control: answers 404 to every path |

a4 and a11 hold the same rule, and a5 and a12 hold the same rule, with the
folder present in one and absent in the other. n4 and n6 are the same pair on
NGINX. a13 pairs with a6: the same folder state on a vulnerable version rather
than a fixed one.

a8 and n7 are the pair the query-string feed address is measured on, one per
web server. They fail the first address differently: on Apache `/feed/`
answers 404, and on NGINX it answers 200 with the front page and no
`<generator>` tag. n8 is n7 with the generator filtered too, so neither
address carries a version and the result stays
`version-unreadable-folder-served`.

c1 and c2 run no WordPress and no PHP: their NGINX server block answers every
path itself, so `setup.sh` installs nothing for them. c1 is the case that keeps
the detection template honest about a 200: a server answering every path gives
200 for the folder and 200 for a missing file inside it, which a real folder
never does.

On `wordpress:php8.3-apache` the image switches directory listing off for the
whole `/var/www` tree, in `conf-enabled/docker-php.conf`, so a3 switches it
back on for the folder. Without that, a2 and a3 answer identically.

## Run it

You need Docker with Compose, curl, internet access for the first run (WP-CLI
downloads WordPress from wordpress.org, and Docker pulls the images), and about
3 GB of disk. Nuclei is needed to check the library template column.

```sh
# from the repository root, so lab/run-tests.sh is on the path given
(cd lab/wordpress-upgrade && ./setup.sh)         # builds the twenty-three sites, then starts the web servers
lab/run-tests.sh lab/wordpress-upgrade           # probes, then passes or fails
(cd lab/wordpress-upgrade && ./teardown.sh)      # removes containers, database and site files
```

`setup.sh` takes a few minutes the first time. It ends with `docker compose ps`
listing the four containers, `db`, `apache`, `fpm` and `nginx`, as running.

`probe.sh` on its own records a run without a pass or fail exit code:

```sh
./probe.sh      # writes results/<timestamp>/
```

To pin the library template to a copy you already have, rather than the current
file on the main branch:

```sh
NUCLEI_TEMPLATE=~/nuclei-templates/http/cves/2026/CVE-2026-119977.yaml ./probe.sh
```

`../run-tests.sh` passes that variable through. `DETECTION_TEMPLATE` does the
same for this repository's template, which otherwise comes from
`../../templates/CVE-2026-119977-upgrade-folder.yaml`.

## What a run writes

`results/<timestamp>/` holds `results.tsv` (one row per case, with
`as expected`, `DIFFERENT` or `TO MEASURE` in the four comparison columns),
`versions.txt` (Docker, image and Nuclei versions, and both templates'
hashes), a copy of each template as it was run, and `raw/` (headers, bodies
and each template's output, for checking any surprise).

`results/` is gitignored. A run that is being quoted anywhere goes in `tests/`
as a report, written by passing a second argument to `../run-tests.sh`.

## Labels in results.tsv

| Label | Meaning |
|---|---|
| `200-listing` | 200 with an "Index of" page |
| `200-empty` | 200 with an empty body (the folder's own `index.php`) |
| `200-body` | 200 with a body that is neither a listing nor empty: a page was served at this path, so the server is answering every path rather than serving a folder |
| `403` | Refused. A `404-wp` child means the folder is served but not listable; a `403` child means it is denied |
| `404-wp` | 404 rendered by WordPress (the request reached WordPress) |
| `404-nginx`, `404-apache` | 404 from the web server itself |
| `301-redirect`, `302-redirect` | A redirect. WordPress's canonical redirect adds a trailing slash to an unknown path on a site with plain permalinks, so the missing-file request can answer 301 |
| `<status>-other(<size>b)` | Anything else; check `raw/` |
| `match`, `no-match` | A template with unnamed matchers fired, or nothing fired |
| `denied`, `listable`, `exposed-on-next-update`, `undetermined`, `version-unreadable-folder-served` | Which matcher of the detection template fired. See `../../templates/README.md` |
| `a+b` | More than one matcher fired, so they are not mutually exclusive |
| `nuclei-error` | Nuclei exited non-zero, so the column says nothing; check `raw/<case>-<template>.err` |
| `not-run` | Nuclei is not installed, or the template could not be read |

## Checking it by hand

Nuclei is not in the containers: it runs on your own machine against
`127.0.0.1`. Every site's URL, the paths worth requesting, and the case pairs
worth comparing are in [`../../MANUAL-TESTING.md`](../../MANUAL-TESTING.md).

## Adding a case

A case is one row in `cases.tsv`, a port added to the range in
`docker-compose.yml`, and whatever `apache/lab.conf`, `nginx/lab.conf` or
`setup-case.sh` need to build it. Put `?` in the four expected columns and run
the lab: `../run-tests.sh` exits non-zero while any `?` remains. Fill them in
from the run, never from what the server ought to do.
