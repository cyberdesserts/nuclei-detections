# Security policy

## What is in this repository

Detection work only. Nothing here sends an exploit, malformed input or
anything intended to trigger the flaw it looks for.

The lab's probe makes three requests per site: the RSS feed, the WordPress
update staging folder `wp-content/upgrade/`, and one file inside that folder
which does not exist. The detection template makes a fourth, for the same feed
at its query-string address. No case stages a WordPress package, an installer or
`setup-config.php`, and no update is ever run.

## Scanning authorisation

Scan only systems you own or have written authorisation to test. Scanning
someone else's infrastructure without permission is unlawful in many
jurisdictions, including under the UK Computer Misuse Act 1990.

## The lab is deliberately vulnerable

Eighteen of the twenty-three sites in `lab/wordpress-upgrade` run a WordPress
version vulnerable to CVE-2026-119977, an unpatched remote code execution
flaw. Three run fixed releases, so that a run shows what the detection reports
on a site that is not affected, and two run no WordPress at all.

Every port binds to 127.0.0.1 and nothing is exposed to a network. Do not
change those bindings, and do not run the lab on a host reachable from an
untrusted network.

The lab's database password is in `docker-compose.yml` in the clear. It is a
local throwaway and reaches nothing outside the lab. Each site's WordPress
admin password is random and never printed, because nothing in the lab logs
in.

## Reporting a problem

Open an issue describing what you scanned, what was reported and what you
expected. Include the Nuclei version, the template you ran, and the target's
WordPress version and web server.

A detection reporting the wrong state is a correctness bug, not a
vulnerability, so please report it in the open. If you believe something here
is genuinely unsafe to run, say so in the issue and leave out any detail that
would help misuse it.
