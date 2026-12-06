# Templates

Writing one for another CVE? Start from [`../starter/`](../starter), which is
the same shape with placeholders and a three-stub lab behind it.

## `CVE-2026-119977-upgrade-folder.yaml`

Reports the state of WordPress's update staging folder, `wp-content/upgrade/`,
on a site running a version affected by CVE-2026-119977.

The public library template for this CVE reads the core version from the RSS2
feed generator tag and stops there. That flags sites whose folder is denied,
and misses sites whose version it cannot read. This template makes the same
version check and two further requests:

| Request | Why |
|---|---|
| `GET /feed/` | The core version, from the `<generator>` tag |
| `GET /wp-content/upgrade/` | The folder itself |
| `GET /wp-content/upgrade/cyberdesserts-probe-nonexistent.txt` | A file inside the folder that does not exist |
| `GET /?feed=rss2` | The same feed at its query-string address, which WordPress serves whatever the permalink structure is |

A deny rule covers the whole folder, so the missing file is refused as well. A
served folder passes that request on to WordPress or the web server, which
answers 404. The folder request on its own cannot separate those two, because
both answer 403.

The missing file does a second job. A real folder never answers 200 for a file
that is not there, so a 200 on both requests marks a server answering every
path rather than a reachable staging folder. Both results that read a 200 on
the folder as served require `status_code_3 != 200`, and lab cases c1 and c2
are the controls for it.

### What it reports

The result is the matcher name. One fires per site, and a site running a fixed
release reports nothing.

| Result | Meaning | Lab cases |
|---|---|---|
| `denied` | A deny rule refuses the folder and the missing file | a4, a5, a12, n4, n6 |
| `listable` | The folder is served and lists its contents | a3, n3 |
| `exposed-on-next-update` | The folder is served and does not list, so files staged by the next core update are reachable | a2, a8, a9, a13, n2, n7 |
| `undetermined` | No core update has run yet, and no rule is visible from outside | a1, a11, n1 |
| `version-unreadable-folder-served` | The folder is served but the version could not be read at either feed address, so the site is not cleared | a7, n8 |
| nothing | The version is a fixed release, or the server is not a WordPress site | a6, a10, n5, c1, c2 |

`undetermined` is not a protected result, and not an exposed one. An Apache
`<Directory>` deny rule matches a folder on disk. It protects the folder once a
core update has created it, but until then a scan cannot confirm that the rule
is there: case a11 holds one and is indistinguishable from a1, which has no
rule at all. A rule written against the URL, in `.htaccess` or an NGINX
`location`, can be confirmed straight away.

### Severity

`info`, because the template reports a state rather than only a hit, and two
of its results describe a site that is not exposed. Filter on the matcher name
to pick out the exposed ones: `listable`, `exposed-on-next-update` and
`version-unreadable-folder-served`.

### Why it reads the feed twice

The library template reads `/feed/` only. A site with plain permalinks has no
rewrite rule for that path, so the version is never read there and the site is
passed over in silence. WordPress serves the same feed at `/?feed=rss2`
whatever the permalink structure is, so reading both addresses reads the
version on those sites. Lab cases a8 and n7 are that site on Apache and on
NGINX, and both moved from `version-unreadable-folder-served` to
`exposed-on-next-update` when the second address was added.

The two servers fail the first address differently: Apache answers 404, and
NGINX answers 200 with the site's front page and no `<generator>` tag. Treating
a 404 as the signal for plain permalinks would miss the NGINX case.

This change does not depend on the folder check and would stand on its own in
any version-only template for this CVE.

### Version ranges

The branches and fixed releases are those the library template uses. They are
written once in the template, in the `vulnerable_version` YAML anchor, and the
other matchers reference it, so a correction is made in one place.

The lab measures two of those branches, 7.1 and 6.8, either side of their
fixes. The rest are carried from the library template and from the upstream
release notes, and have no case behind them here.

### Run it

```sh
nuclei -t templates/CVE-2026-119977-upgrade-folder.yaml -u https://example.com
```

Against the lab, alongside the library template, with every case checked:

```sh
(cd lab/wordpress-upgrade && ./setup.sh)
lab/run-tests.sh lab/wordpress-upgrade
```

`DETECTION_TEMPLATE` runs a different file in that lab's place.

### Detection only

Three GET requests. Nothing requests a staged package, an installer or any PHP
file under the folder, and the only file requested inside the folder does not
exist. Nothing sends malformed input.
