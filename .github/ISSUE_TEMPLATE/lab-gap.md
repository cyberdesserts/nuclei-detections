---
name: Result from a site the lab does not cover
about: Report what the template reported against a WordPress site, host or front end the lab has no case for
title: "Result: WordPress <version> on <platform>"
labels: results
---

**Target**

- WordPress version, from the site's admin screens if you have access:
- Web server and version (Apache, NGINX, LiteSpeed, something else):
- Permalink structure (pretty or plain):
- How `wp-content/upgrade/` is handled, if you know: no rule, a `<Directory>`
  block, an `.htaccess` rule, an NGINX `location`, a hardening plugin:
- Anything in front of it (CDN, WAF, reverse proxy), or none:

**Scan**

- Nuclei version, from `nuclei -version`:
- The exact command you ran:

**What the template reported**

Paste the output, including the result name in brackets.

**What you expected, and why**

If you know the site's real state, say how you know: the server configuration,
a file listing, or a rule you can see.

Scan only systems you own or are authorised to test. Do not paste hostnames or
addresses you would rather not publish.
