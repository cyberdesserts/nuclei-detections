# Manual testing

Two things this covers: using Nuclei with the template in this repository, and
checking the lab by hand rather than through the runner.

For what each result means, see [`templates/README.md`](templates/README.md).
For the measured results, see [`tests/README.md`](tests/README.md).

## Platforms

Everything in `tests/` was measured on **macOS on Apple Silicon**. The lab is
Linux containers throughout, so the host matters less than it looks, but the
host shell and Docker setup do.

| Host | Status |
|---|---|
| macOS, Apple Silicon | Measured. Every figure in `tests/` comes from here |
| macOS, Intel | Expected to work. Same images, native `amd64`. Not measured |
| Linux, x86-64 | Continuous integration builds the lab and runs every case here on each push |
| Windows 10 or 11, WSL2 | Expected to work, with the notes below. Not measured |
| Windows, Git Bash | Expected to work, with the notes below. Not measured |

### Architecture: nothing runs under emulation

All five images are multi-architecture, with native builds for both
`linux/amd64` and `linux/arm64v8`:

| Image | Architectures published |
|---|---|
| `mariadb:11.4` | amd64, arm64v8, ppc64le, s390x |
| `wordpress:cli-php8.3` | amd64, arm64v8, 386, armv6, armv7, ppc64le, riscv64, s390x |
| `wordpress:php8.3-apache` | amd64, arm64v8, 386, armv5, armv7, ppc64le, riscv64, s390x |
| `wordpress:php8.3-fpm` | as above |
| `nginx:stable` | as above |

So an Intel Mac, an Apple Silicon Mac, an x86-64 Windows or Linux host and an
ARM Windows host all pull a native image. No QEMU, and no `platform:` pinning
in `docker-compose.yml`. If you see an emulation warning, Docker is resolving a
different tag than the one in the compose file.

`nuclei` runs on the host, not in a container, so it has to be a build for your
own machine. Both macOS architectures, Linux and Windows have official builds.

### Windows

**Docker Desktop has to be in Linux containers mode**, which is the default.
The lab has no Windows container equivalent.

**You need a POSIX shell.** WSL2 is the route to prefer; Git Bash works.
Nothing here runs in `cmd` or PowerShell. Running the template on its own does:

```
nuclei.exe -t templates\CVE-2026-119977-upgrade-folder.yaml -u https://www.example.com
```

`scan.sh`, `check-upstream.sh`, `lab/run-tests.sh` and the lab scripts all need
bash or sh.

Five things specific to Windows, four of them already handled:

1. **Line endings.** A shell script checked out with CRLF fails with
   `bad interpreter: no such file or directory`. `.gitattributes` forces LF on
   checkout for every text file, so a clone is fine. If you copied the files in
   rather than cloning, check with `file lab/wordpress-upgrade/setup.sh`.
2. **Git Bash rewrites paths.** It converts arguments that look like POSIX
   paths, which mangles the container side of a `-v` mount. `setup.sh` and
   `teardown.sh` export `MSYS_NO_PATHCONV=1` and `MSYS2_ARG_CONV_EXCL='*'`
   themselves, so this is handled.
3. **`chmod 0777 sites` does nothing on Windows.** It exists for Linux hosts,
   where the host user is not uid 33. It is non-fatal, so it is skipped
   quietly.
4. **Clone inside the WSL2 filesystem**, not under `/mnt/c`. The lab writes
   thousands of WordPress files into `sites/`, and a bind mount through a
   Windows drive is far slower and handles ownership differently. This is the
   one not handled for you.
5. **Reserved ports.** Windows reserves TCP ranges for Hyper-V and WSL, and the
   lab binds 9101 to 9113, 9201 to 9208, and 9301 to 9302. Check for an overlap
   in an administrator prompt:

   ```
   netsh int ipv4 show excludedportrange protocol=tcp
   ```

   If a range overlaps, change the ports in `cases.tsv`, `docker-compose.yml`,
   `apache/lab.conf` and `nginx/lab.conf` together, then re-run the lab:
   `cases.tsv` carries the port per case and `lab/run-tests.sh` reads it from
   there.

### Disk and memory

About 3 GB of disk for the images and the WordPress trees, and the default
Docker Desktop memory allocation is enough. `teardown.sh` reclaims the
WordPress trees; the images stay cached.

---

## Nuclei is not part of the lab

The lab containers serve WordPress. None of them contains Nuclei:

| Image | What it is |
|---|---|
| `mariadb:11.4` | one database for all the WordPress sites |
| `wordpress:cli-php8.3` | WP-CLI, used by `setup.sh` only |
| `wordpress:php8.3-apache` | serves the thirteen Apache sites |
| `wordpress:php8.3-fpm` | PHP for the NGINX sites |
| `nginx:stable` | serves the NGINX sites and the two controls |

**Nuclei runs on your own machine**, against `127.0.0.1`, and has to be
installed separately. `probe.sh` finds it on `PATH`. Without it the two
template columns record `not-run` and the folder measurements still work;
`lab/run-tests.sh` refuses to run at all unless you pass `ALLOW_NO_NUCLEI=1`,
so that a missing tool cannot look like a pass.

### Installing it

```sh
# Go, which pins a version
go install github.com/projectdiscovery/nuclei/v3/cmd/nuclei@v3.11.1

# or Homebrew
brew install nuclei
```

Everything recorded in `tests/` was measured on **v3.11.1**, which was the
latest release when the results were recorded (published 8 August 2026, checked
again on 5 December 2026). Check yours with `nuclei -version`.

Continuous integration runs the lab on that pinned version and on the latest
release, so a newer Nuclei that changes a result shows up there. To check by
hand whether either the Nuclei release or the upstream library template has
moved since the results were recorded:

```sh
./check-upstream.sh
```

Official documentation: [docs.projectdiscovery.io/tools/nuclei](https://docs.projectdiscovery.io/tools/nuclei/overview),
and the template syntax reference at
[docs.projectdiscovery.io/templates](https://docs.projectdiscovery.io/templates/introduction).

---

## Part 1: running the template

### The basics

```sh
# one target
nuclei -t templates/CVE-2026-119977-upgrade-folder.yaml -u http://127.0.0.1:9102

# a list of targets
nuclei -t templates/CVE-2026-119977-upgrade-folder.yaml -l sites.txt

# check the template parses before running it
nuclei -validate -duc -nc -t templates/CVE-2026-119977-upgrade-folder.yaml
```

### Flags worth knowing

| Flag | Why |
|---|---|
| `-t <file>` | the template to run |
| `-u <url>` | one target. `-l <file>` for a list |
| `-silent` | print results only, no banner. What scripts should use |
| `-nc` | no colour, so output is safe to save to a file |
| `-duc` | do not check for template updates. Stops the scan pausing on a slow network |
| `-v` | show each request as it is sent. The quickest way to see all four requests |
| `-debug` | show full requests and responses. `-debug-resp` for responses only |
| `-jsonl` | one JSON object per result, with the matcher name in `matcher-name` (a hyphen, not an underscore) |
| `-timeout 5 -retries 0` | fail fast against a target that is not answering |
| `-fh2` | force HTTP/2. Needed only if you are testing HTTP/2 behaviour |

### Reading the output

```
[wordpress-upgrade-folder-cve-2026-119977:denied] [http] [info] http://127.0.0.1:9104/wp-content/upgrade/
 └ template id ───────────────────────┘ └ result ┘  └ proto ┘ └ sev ┘ └ the request that matched ┘
```

**The result is the matcher name after the colon**, not the severity. The
severity is `info` for every result, because two of the six describe a site
that is not exposed.

Nuclei prints **one line per matching response**, so a single site can produce
more than one line carrying the same result name. The URL at the end is the
request that matched, not the site you asked about. To get one line per site:

```sh
nuclei -t templates/CVE-2026-119977-upgrade-folder.yaml -u http://127.0.0.1:9102 \
  -silent -duc -nc | sed -n 's/^\[[^]:]*:\([^]]*\)\].*/\1/p' | sort -u
```

`./scan.sh` does that for you and prints what the result means.

### Only the exposed results

The severity cannot separate them, so filter on the name:

```sh
nuclei -t templates/CVE-2026-119977-upgrade-folder.yaml -l sites.txt -jsonl -silent -duc |
  grep -E '"matcher-name":"(listable|exposed-on-next-update|version-unreadable-folder-served)"'
```

### Both templates side by side

What the runner does, by hand. The public library template reads the version
only:

```sh
curl -O https://raw.githubusercontent.com/projectdiscovery/nuclei-templates/main/http/cves/2026/CVE-2026-119977.yaml

nuclei -t CVE-2026-119977.yaml -u http://127.0.0.1:9108 -silent -duc -nc            # reports nothing
nuclei -t templates/CVE-2026-119977-upgrade-folder.yaml -u http://127.0.0.1:9108 -silent -duc -nc
```

Case a8 on port 9108 is the one to try: the library template passes over it in
silence because `/feed/` is not served as a feed, and this one reads the
version at `/?feed=rss2` instead.

---

## Part 2: checking the lab by hand

```sh
(cd lab/wordpress-upgrade && ./setup.sh)
```

Every port binds to `127.0.0.1` only. The sites run unpatched WordPress, so
keep them off any network you do not control.

### The sites

| Case | URL | WordPress | Permalinks | Folder | Deny rule | Generator |
|---|---|---|---|---|---|---|
| a1 | http://127.0.0.1:9101/ | 7.1.3 | pretty | absent | none | on |
| a2 | http://127.0.0.1:9102/ | 7.1.3 | pretty | empty | none | on |
| a3 | http://127.0.0.1:9103/ | 7.1.3 | pretty | empty | none | on |
| a4 | http://127.0.0.1:9104/ | 7.1.3 | pretty | empty | Apache `<Directory>` | on |
| a5 | http://127.0.0.1:9105/ | 7.1.3 | pretty | empty | `.htaccess` RedirectMatch | on |
| a6 | http://127.0.0.1:9106/ | 7.1.4 | pretty | `index.php` only | none | on |
| a7 | http://127.0.0.1:9107/ | 7.1.3 | pretty | empty | none | filtered |
| a8 | http://127.0.0.1:9108/ | 7.1.3 | plain | empty | none | on |
| a9 | http://127.0.0.1:9109/ | 6.8.11 | pretty | empty | none | on |
| a10 | http://127.0.0.1:9110/ | 6.8.12 | pretty | `index.php` only | none | on |
| a11 | http://127.0.0.1:9111/ | 7.1.3 | pretty | absent | Apache `<Directory>` | on |
| a12 | http://127.0.0.1:9112/ | 7.1.3 | pretty | absent | `.htaccess` RedirectMatch | on |
| a13 | http://127.0.0.1:9113/ | 7.1.3 | pretty | `index.php` only | none | on |
| n1 | http://127.0.0.1:9201/ | 7.1.3 | pretty | absent | none | on |
| n2 | http://127.0.0.1:9202/ | 7.1.3 | pretty | empty | none | on |
| n3 | http://127.0.0.1:9203/ | 7.1.3 | pretty | empty | none | on |
| n4 | http://127.0.0.1:9204/ | 7.1.3 | pretty | empty | NGINX `deny all` | on |
| n5 | http://127.0.0.1:9205/ | 7.1.4 | pretty | `index.php` only | none | on |
| n6 | http://127.0.0.1:9206/ | 7.1.3 | pretty | absent | NGINX `deny all` | on |
| n7 | http://127.0.0.1:9207/ | 7.1.3 | plain | empty | none | on |
| n8 | http://127.0.0.1:9208/ | 7.1.3 | plain | empty | none | filtered |
| c1 | http://127.0.0.1:9301/ | none | n/a | n/a | none | n/a |
| c2 | http://127.0.0.1:9302/ | none | n/a | n/a | none | n/a |

`none` under WordPress means the case runs no WordPress at all: c1 answers 200
to every path and c2 answers 404 to every path.

### Paths worth requesting

Append to any site URL:

| Path | Why |
|---|---|
| `/feed/` | where the library template reads the version, from `<generator>` |
| `/?feed=rss2` | the same feed at its query-string address, which WordPress serves whatever the permalink structure is |
| `/wp-content/upgrade/` | the staging folder |
| `/wp-content/upgrade/cyberdesserts-probe-nonexistent.txt` | a file inside the folder that does not exist |
| `/` | the front page, which carries `<meta name="generator" content="WordPress ...">` |
| `/wp-links-opml.php` | carries `generator="WordPress/..."`, a second place the version appears |
| `/wp-json/` | the REST API index |
| `/readme.html` | ships with WordPress, so a 200 confirms an install. It does **not** name the core version in 7.1.x or 6.8.x: the numbers in it are the PHP and MySQL requirements |
| `/wp-admin/` | redirects (302) to the login page. **Nothing can log in**: each admin password is random and never printed |

### The two requests, by hand

This is the whole detection idea in two curl commands. A deny rule covers the
folder and the missing file; a served folder passes the missing file on to
WordPress or the web server:

```sh
base=http://127.0.0.1:9104          # a4, denied in the Apache server config
curl -s -o /dev/null -w '%{http_code}\n' $base/wp-content/upgrade/
curl -s -o /dev/null -w '%{http_code}\n' $base/wp-content/upgrade/cyberdesserts-probe-nonexistent.txt
# 403 then 403: denied

base=http://127.0.0.1:9102          # a2, served but not listable
curl -s -o /dev/null -w '%{http_code}\n' $base/wp-content/upgrade/
curl -s -o /dev/null -w '%{http_code}\n' $base/wp-content/upgrade/cyberdesserts-probe-nonexistent.txt
# 403 then 404: served, so exposed on the next update
```

The folder request alone gives 403 for both. That is why there are two.

### Four comparisons worth making

| Pair | Ports | What it shows |
|---|---|---|
| **a4 vs a11** | 9104, 9111 | The same Apache deny rule, folder present and absent. a4 answers 403 and 403; a11 answers 404 and 404, the same as a1 with no rule at all. A scan cannot confirm an Apache `<Directory>` rule before the first update |
| **a6 vs a13** | 9106, 9113 | The same folder state on a fixed release and a vulnerable one. Identical on both requests, so only the version check separates them |
| **a8 vs n7** | 9108, 9207 | Plain permalinks on each web server. Apache answers 404 for `/feed/`, NGINX answers 200 with the front page and no `<generator>` tag. Both read at `/?feed=rss2` |
| **a7 vs n8** | 9107, 9208 | The generator filtered. Neither feed address carries a version, so both stay `version-unreadable-folder-served` whatever else is true |

### Checking a case against its recorded result

`cases.tsv` holds what a full run measured. To check one case yourself:

```sh
awk -F'\t' '$1=="a8"' lab/wordpress-upgrade/cases.tsv
```

The columns are case, port, server, WordPress version, permalinks, folder
state, generator, `.htaccess` deny, then the four expected results: the folder
request, the missing-file request, the library template, and this template.

To re-measure everything and have the differences reported:

```sh
lab/run-tests.sh lab/wordpress-upgrade
```

It exits non-zero if any case disagrees with `cases.tsv`, or if any case still
has a `?` in an expected column. The raw headers and bodies of the last run
are under `lab/wordpress-upgrade/results/<timestamp>/raw/`, which is
gitignored.

### Finished

```sh
cd lab/wordpress-upgrade && ./teardown.sh
```

That removes the containers, the database, the site files and the downloaded
WordPress cores. It leaves `results/` alone, and the Docker images stay cached
so the next run skips the downloads.
