# Starter template

[`version-and-condition.yaml`](version-and-condition.yaml) is a skeleton for a
new CVE whose conditions a web request can see. It is the template from
[How to Write Nuclei Templates That Check Real Conditions](https://blog.cyberdesserts.com/write-nuclei-templates/),
shipped here so you can download it rather than copy it out of the article.

It is not a detection. Every value in it is a placeholder, so it reports
nothing useful until you fill it in. The working detection built from this
shape is [`../templates/CVE-2026-119977-upgrade-folder.yaml`](../templates/CVE-2026-119977-upgrade-folder.yaml).

## What it does

Four requests, read together with `req-condition: true`:

| Request | What it is for |
|---|---|
| 1 | where the version shows |
| 2 | a second place the version shows, for a site where the first is hidden |
| 3 | the path or setting the flaw needs |
| 4 | a made-up name under that path, which a real path never answers with 200 |

Three named results, which are mutually exclusive by construction:

| Result | When |
|---|---|
| `exposed` | affected version, the path is served, and the made-up name is not |
| `protected` | affected version, and a deny rule refuses both |
| `undetermined` | affected version, and the path has not been created, so no rule is visible from outside |

A fixed version reports nothing.

## Filling it in

Four things from the advisory:

1. **Where the version shows.** Replace paths 1 and 2, and the `found_version`
   extractor's regex. A second address matters more than it looks: a site can
   serve the same information at a different URL, and reading only the first
   reports a readable version as unknown.
2. **The affected ranges**, one `compare_versions` per branch. They are written
   once in the `&affected` YAML anchor and referenced by every matcher with
   `*affected`, so a correction is made in one place.
3. **The path or setting the flaw needs**, as path 3.
4. **What that path returns when it is protected**, which decides the
   `protected` matcher. A deny rule usually covers everything beneath the path,
   so the made-up name is refused as well.

Then:

```sh
nuclei -validate -duc -t starter/version-and-condition.yaml
```

## Two rules worth keeping

**Make every matcher read the last response.** With `req-condition: true`,
Nuclei prints one line per matching response. Conditions that reference only
the earlier responses can report the same site more than once.

**Keep the result names mutually exclusive.** If two can fire at once, a site
reports both and the output stops meaning one thing. The stub lab below is how
you check that: each stub should produce exactly one name.

## The stub lab

[`lab/`](lab) runs three nginx stubs, one per result. No product and no
database: every answer is a `return` directive, so it starts in seconds and
holds nothing vulnerable.

```sh
cd starter/lab
docker compose up -d
./check.sh
docker compose down
```

`check.sh` runs the starter against each stub and compares the result with
[`lab/cases.tsv`](lab/cases.tsv). It exits non-zero if any stub reports
something other than the one name expected, which is what catches matchers
that are not mutually exclusive.

| Stub | Port | Path 3 | Path 4 | Expected |
|---|---|---|---|---|
| exposed | 9501 | 200 | 404 | `exposed` |
| protected | 9502 | 403 | 403 | `protected` |
| missing | 9503 | 404 | 404 | `undetermined` |

All three stubs serve `Example Product version 2.0.3`, which falls inside the
starter's first affected range, so the version test passes on all three and
only the path behaviour differs.

When you adapt the starter, adapt `stubs.conf` with it: a result with no stub
behind it is a result nobody has tested.
