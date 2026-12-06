# nuclei-detections

[![lab](https://github.com/cyberdesserts/nuclei-detections/actions/workflows/lab.yml/badge.svg)](https://github.com/cyberdesserts/nuclei-detections/actions/workflows/lab.yml) [![scope: detection only](https://img.shields.io/badge/scope-detection%20only-informational)](SECURITY.md) [![licence: MIT](https://img.shields.io/github/license/cyberdesserts/nuclei-detections)](LICENSE) [![article](https://img.shields.io/badge/article-how%20this%20was%20built-informational)](https://blog.cyberdesserts.com/write-nuclei-templates/)

Nuclei templates for newly disclosed vulnerabilities, written and tested by [CyberDesserts](https://blog.cyberdesserts.com/). Each template ships with a reproducible lab and the results it was tested against.

The first template covers the WordPress upgrade-window remote code execution, CVE-2026-119977, and it is also the worked example: a vulnerability whose exploitability depends on a server's configuration, not just on a version number. The flaw needs WordPress's update staging folder, `wp-content/upgrade/`, to be reachable over the web while a core update runs. The public library template reads the version and stops there, so it flags sites that are already protected and passes over sites whose version it cannot read. [How to Write Nuclei Templates That Check Real Conditions](https://blog.cyberdesserts.com/write-nuclei-templates/) walks through building this one from the advisory up.

Everything here is **detection only**. Nothing sends an exploit, malformed input or anything intended to trigger the flaw it looks for.

**Three things you can do here:**

| | What | Who it is for |
|---|---|---|
| **1** | [Check your own sites](#1-check-your-own-sites) | Run the template against your own WordPress sites, now |
| **2** | [Learn how the template works](#2-learn-how-the-template-works) | Spin up 23 deliberately vulnerable containers and watch it decide |
| **3** | [Write a template for another CVE](#3-write-a-template-for-another-cve) | Start from a skeleton with three stub servers behind it |

Reference material is in [the template in detail](#the-template-in-detail). A map of every file is in [repository map](#repository-map). For Nuclei usage and for poking at the lab by hand, see [manual testing](MANUAL-TESTING.md).

**View the template:** [`templates/CVE-2026-119977-upgrade-folder.yaml`](templates/CVE-2026-119977-upgrade-folder.yaml) · [raw YAML](https://raw.githubusercontent.com/cyberdesserts/nuclei-detections/main/templates/CVE-2026-119977-upgrade-folder.yaml) · [what each result means](templates/README.md)

---

## 1. Check your own sites

**Scan only systems you own or have written authorisation to test.** Scanning someone else's infrastructure without permission is unlawful in many jurisdictions, including under the UK Computer Misuse Act 1990. A detection template is still a scan.

You need [Nuclei](https://github.com/projectdiscovery/nuclei). Tested on v3.11.1.

### Option A: Nuclei on its own

The template is one file and needs nothing else from this repository:

```sh
curl -O https://raw.githubusercontent.com/cyberdesserts/nuclei-detections/main/templates/CVE-2026-119977-upgrade-folder.yaml

nuclei -t CVE-2026-119977-upgrade-folder.yaml -u https://www.example.com

# several sites
nuclei -t CVE-2026-119977-upgrade-folder.yaml -l sites.txt
```

### Option B: the wrapper

Clone the repository, then:

```sh
./scan.sh https://www.example.com
./scan.sh https://www.example.com https://blog.example.com
./scan.sh -l sites.txt
```

It runs the same template and prints what each result means, one line per site.

[`MANUAL-TESTING.md`](MANUAL-TESTING.md) covers the Nuclei flags worth knowing, how to read the output, and how to filter for the exposed results only.

### Reading the result

The result is the **matcher name** in brackets, not the severity. The severity is `info` for every result, because two of them describe a site that is not exposed.

| Result | What it means and what to do |
|---|---|
| `listable` | The folder is served **and lists its contents**. Update now, and deny the folder over the web until you have |
| `exposed-on-next-update` | The folder is served. Files staged by the next core update are reachable. Deny the folder over the web, then update |
| `version-unreadable-folder-served` | The folder is served, but the version could not be read at either feed address. **Not cleared**: check the version on the host |
| `denied` | A deny rule refuses the folder. Protected for the update window. Still update: the rule is a mitigation, not a fix |
| `undetermined` | No core update has run yet, and no rule is visible from outside. **Not a clean bill**: see below |
| no result | A fixed release, or not a WordPress site |

Nuclei prints one line per matching response, so a single site can produce more than one line carrying the same result name. `scan.sh` reduces that to one line per site.

### What the results do not tell you

- **`undetermined` is not "protected" and not "exposed".** An Apache `<Directory>` deny rule matches a path on disk. It protects the folder from the moment a core update creates it, but until then it cannot be seen from outside, and the site reads exactly like one with no rule at all. Check the server configuration on the host. A rule written against the URL, in `.htaccess` or an NGINX `location`, can be confirmed straight away.
- **`version-unreadable-folder-served` is not a detection.** It means the site cannot be cleared, not that it was found to be vulnerable. The template did not read its version either.
- **No result is not a guarantee.** A site that did not answer, or that sits behind a front end supplying its own responses, produces no result for reasons that have nothing to do with its WordPress version.
- **Reaching the flaw is not the same as exploiting it.** An attacker has to win a race against a core update that is actually running. Read an exposed result as "this site is in scope for the patch", not as "this site is exploitable today".

### Getting an accurate answer

**Scan the origin, not what sits in front of it.** A CDN, WAF or reverse proxy can answer the folder request itself, so the template would be reading the front end rather than the site.

**Check the real fix first.** Update WordPress to 7.1.4, or to the patched release of the installed branch. Denying the folder over the web is a mitigation that covers the update window; it is not the fix.

---

## 2. Learn how the template works

[`lab/wordpress-upgrade`](lab/wordpress-upgrade) runs **23 cases on four containers**: 21 WordPress sites, 18 of them on a version vulnerable to CVE-2026-119977 and three on a fixed release, plus two servers that run no WordPress at all as controls.

The template reports an exposed result only when two things hold at once: the version is in an affected range, and the staging folder is reachable. The lab isolates each one.

**Two requests separate the folder states.** The folder request on its own cannot tell a denied folder from one that is served but not listable, because both answer 403. Adding a request for a file inside the folder that does not exist separates them: a deny rule covers the whole folder and refuses that too, while a served folder passes it on to WordPress or the web server, which answers 404.

**a4 and a11** hold the same Apache deny rule and differ only in whether the folder exists yet. a4 answers 403 and 403; a11 answers 404 and 404, identical to a1, which has no rule at all. That is the limit of what a scan can confirm, and it is why `undetermined` exists.

**a6 and a13** are the same folder state, `index.php` only, on a fixed release and a vulnerable one. Both answer 200 and 404 on the two requests, so the folder requests cannot separate them and the version check must.

**a8 and n7** have plain permalinks, so `/feed/` is not served as a feed. The library template reads nothing and passes over them in silence. Reading the same feed at `/?feed=rss2` reads the version on both. The two web servers fail the first address differently: Apache answers 404, NGINX answers 200 with the front page and no `<generator>` tag.

**c1** answers 200 to every path without running WordPress. A real folder never answers 200 for a file that is not there, which is what keeps the template from reporting it.

```sh
(cd lab/wordpress-upgrade && ./setup.sh)
lab/run-tests.sh lab/wordpress-upgrade
(cd lab/wordpress-upgrade && ./teardown.sh)
```

The expected result for every case is in [`lab/wordpress-upgrade/cases.tsv`](lab/wordpress-upgrade/cases.tsv), and the command exits non-zero if any case disagrees with it, or if any case has not been measured yet. It runs the public library template alongside this one, so a run shows what each reports on the same 23 sites. Recorded results are in [`tests/`](tests).

Needs Docker with Compose, curl, Nuclei and about 3 GB of disk. The first run downloads WordPress and pulls the images, and takes a few minutes. Every port binds to 127.0.0.1, and the sites run unpatched WordPress, so keep them off any network you do not control.

**Nuclei is not in the containers.** It runs on your own machine against 127.0.0.1. Without it the folder measurements still work and the two template columns record `not-run`, but `lab/run-tests.sh` refuses to run unless you pass `ALLOW_NO_NUCLEI=1`, so a missing tool cannot look like a pass.

The images are all multi-architecture, so an Intel or Apple Silicon Mac, a Linux host or Windows under WSL2 each pull a native image. The scripts need bash or sh, so on Windows use WSL2 or Git Bash rather than PowerShell. [`MANUAL-TESTING.md`](MANUAL-TESTING.md#platforms) covers the platform notes, including the Windows reserved-port range to check.

To check the lab by hand instead, [`MANUAL-TESTING.md`](MANUAL-TESTING.md) lists every site's URL, the paths worth requesting, and the four case pairs worth comparing.

---

## 3. Write a template for another CVE

[`starter/`](starter) holds the skeleton from the article: four requests, three
named results, and the four things an advisory has to tell you before a web
request can check anything. Behind it are three nginx stubs, one per result, so
you can confirm a result name fires exactly once before trusting it.

```sh
(cd starter/lab && docker compose up -d)
starter/lab/check.sh
(cd starter/lab && docker compose down)
```

[`starter/README.md`](starter/README.md) covers what to fill in and the two
rules worth keeping: make every matcher read the last response, and keep the
result names mutually exclusive.

Two parts of the published template are also independent, and either can be
lifted on its own.

**The version fallback.** Reading the feed at `/?feed=rss2` as well as `/feed/` reads the version on a site with plain permalinks, which a template reading only `/feed/` passes over. It does not depend on the folder check at all and would improve any version-only template for this CVE. Measured on a8 and n7.

**The two folder requests.** The folder plus a file inside it that does not exist separates "denied" from "served but not listable" on any server, for any predictable path, not just this one.

[`templates/README.md`](templates/README.md) documents each result, the mutual-exclusion rule the matchers follow, and where the version ranges live so a correction is made in one place.

---

## Templates

| Template | Vulnerability | Lab | Results |
|---|---|---|---|
| [`templates/CVE-2026-119977-upgrade-folder.yaml`](templates/CVE-2026-119977-upgrade-folder.yaml) | WordPress upgrade-window remote code execution, CVE-2026-119977 | [`lab/wordpress-upgrade`](lab/wordpress-upgrade) | [`templates/README.md`](templates/README.md) |

## The template in detail

### What it checks

CVE-2026-119977 is a race against a running WordPress core update. During the update window, the core package is staged in `wp-content/upgrade/` under a predictable, web-accessible path. An unauthenticated attacker who reaches it while the update runs can execute PHP as the web server user. It is fixed in 7.1.4 and in the patched release of each affected branch.

A version banner alone flags every affected site, including the ones whose staging folder is already refused over the web. This template tests both conditions that can be seen from outside:

1. **Version.** Reads the core version from the RSS2 feed `<generator>` tag, at `/feed/` and at `/?feed=rss2`.
2. **Folder state.** Requests `wp-content/upgrade/` and one file inside it that does not exist, and compares the two answers.

| Version | Folder | Missing file | Result |
|---|---|---|---|
| Affected | 403 | 403 | `denied` |
| Affected | 403 | anything but 403 | `exposed-on-next-update` |
| Affected | 200, with a listing | any | `listable` |
| Affected | 200, no listing | anything but 200 | `exposed-on-next-update` |
| Affected | 404 | 404 | `undetermined` |
| Unreadable | 403 | anything but 403 or 200 | `version-unreadable-folder-served` |
| Unreadable | 200 | anything but 200 | `version-unreadable-folder-served` |
| Fixed, or not WordPress | any | any | no result |

Any combination not in that table reports nothing. A missing file answering
200 is the catch-all guard: a real folder never answers 200 for a file that is
not there, so that pair is a server answering every path rather than a
reachable staging folder.

### The four requests

| Request | Why |
|---|---|
| `GET /feed/` | The core version, from the `<generator>` tag |
| `GET /wp-content/upgrade/` | The staging folder itself |
| `GET /wp-content/upgrade/cyberdesserts-probe-nonexistent.txt` | A file inside the folder that does not exist |
| `GET /?feed=rss2` | The same feed at its query-string address, which WordPress serves whatever the permalink structure is |

Nothing stages a package, an installer or `setup-config.php`, and nothing requests any PHP file under the folder.

### Limitations

- **The version comes from a feed.** A site that filters `the_generator` publishes no version at either address, and gets `version-unreadable-folder-served` rather than a verdict. Measured on a7 and n8.
- **An Apache server-config deny rule cannot be confirmed before the first update.** It protects the folder once the folder exists; it just cannot be seen until then. Measured on a4 and a11.
- **A folder holding an `index.php` looks the same whatever the version.** Only the version check separates an exposed site from a fixed one. Measured on a6 and a13.
- **Front ends.** A CDN, WAF or reverse proxy that answers the folder request replaces the signal the template reads.
- **Moved `wp-content`.** A site using `WP_CONTENT_DIR` serves the folder from a different path, which the template does not request.
- **Multisite, and sites served from a subdirectory**, are not covered by a lab case.
- **Version ranges beyond 7.1 and 6.8** are carried from the public library template and the upstream release notes. The lab measures those two branches either side of their fixes.
- **A real update in progress** is not covered. Every lab case is a folder state created on disk, not a running update.

[`tests/README.md`](tests/README.md) lists what each measurement showed and what is not covered.

## Repository map

| Path | What it holds |
|---|---|
| [`templates/`](templates) | The template, and what each of its results means |
| [`starter/`](starter) | A skeleton to adapt for another CVE, with three stub servers behind it |
| [`scan.sh`](scan.sh) | Wrapper: runs the template against your own sites and explains the result |
| [`lab/wordpress-upgrade/`](lab/wordpress-upgrade) | 23 cases on four containers, one per state measured here |
| [`lab/run-tests.sh`](lab/run-tests.sh) | Runs a lab's probe and compares every case with its `cases.tsv`. Exits non-zero on any difference |
| [`MANUAL-TESTING.md`](MANUAL-TESTING.md) | Nuclei usage, and how to check the lab by hand |
| [`check-upstream.sh`](check-upstream.sh) | Reports whether the Nuclei release or the upstream library template has moved since the results were recorded |
| [`tests/`](tests) | Recorded runs, and the upstream versions they were measured against |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | How to add a case or change what a result reports |
| [`SECURITY.md`](SECURITY.md) | What the traffic is, and the lab's safety boundaries |

A counterpart repository, [nmap-detections](https://github.com/cyberdesserts/nmap-detections), covers the nginx2root HTTP/2 flaws with an Nmap NSE check. Different tool, different flaw, its own lab, and no result carried between them.

## Licence

MIT. Free to use, modify and redistribute, with no warranty. See [LICENSE](LICENSE).
