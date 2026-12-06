# Contributing

## Results from states the lab does not cover

The most useful contribution. The lab covers twenty-three cases on four
containers: folder states, three kinds of deny rule, two web servers, both
permalink structures, the two version branches either side of the fix, and two
servers that run no WordPress as controls. Results from other hosting setups
are welcome as issues, in particular a host behind a CDN or WAF, a multisite
install, or a server where `wp-content` has been moved or renamed.

Include the Nuclei version, the template you ran, the WordPress version, the
web server and its configuration for `wp-content/upgrade/`, and what the two
requests returned.

## Changing the template or the lab

Everything here is detection only. A change that stages a package, an
installer or `setup-config.php`, or that sends anything intended to trigger
the flaw, will not be merged.

Before opening a pull request (needs Docker with Compose in Linux containers
mode, a POSIX shell, curl, Nuclei and about 3 GB of disk; on Windows use WSL2
or Git Bash, and see the platform notes in
[`MANUAL-TESTING.md`](MANUAL-TESTING.md#platforms)):

1. Build the lab and record a run, from the repository root:

   ```sh
   (cd lab/wordpress-upgrade && ./setup.sh)
   lab/run-tests.sh lab/wordpress-upgrade
   ```

2. `lab/run-tests.sh` exits non-zero if any case differs from its row in
   `cases.tsv`, or if any case still has a `?` in an expected column. It must
   exit zero. Measure the exit code directly, not after a pipe.

   It runs both the detection template and the public library template against
   every case. `nuclei -validate -duc -t templates/<file>` must also pass.

3. A second argument writes a full report to that path, which is what goes in
   `tests/` when recording a run:

   ```sh
   lab/run-tests.sh lab/wordpress-upgrade tests/lab-run-$(date +%F)-raw.txt
   ```

4. Tear the lab down when finished:

   ```sh
   cd lab/wordpress-upgrade && ./teardown.sh
   ```

## Adding a case

A case is one row in `cases.tsv` plus whatever the server configuration and
`setup-case.sh` need to build it. Put `?` in the four expected columns, run
the lab, then fill them in from the run. Never fill one in by reasoning about
what the server ought to do.

If you change what a case should return, change `cases.tsv` and
`lab/wordpress-upgrade/README.md` together, and say why in the pull request.

## Changing what the template reports

A new result name needs a case that produces it and a row in
`templates/README.md`. The names have to stay mutually exclusive: the runner
records every matcher that fired, joined by `+`, so a case firing two shows up
as a difference rather than passing quietly.

A new case needs a port nobody else uses, added to the port range in
`docker-compose.yml` and to the server configuration for that web server.

## Recording a run

Every figure quoted in a README needs a tracked run in `tests/` behind it. The
`results/` folder a probe writes is gitignored and does not count.

## Continuous integration

`.github/workflows/lab.yml` validates the template, builds the lab and runs
every case on each push and pull request, then tears the lab down. It is the
same command you run locally, so a green local run should mean a green one
there.

It runs twice: on the Nuclei version `tests/` records, and on the latest
release. **Only the pinned leg decides the badge.** The latest leg is
`continue-on-error`, so a new Nuclei release that changes a result shows up as
a failed job without turning the badge red before anyone has looked at it. If
that leg fails, re-run the lab locally on the new version and re-record before
bumping the pin; do not bump the pin to make it pass.

A pull request that leaves the pinned leg red will not be merged.

## Changing the starter template

`starter/version-and-condition.yaml` is the skeleton from the article, so keep
it recognisable as the thing a reader is told to copy. It ships with three
nginx stubs, one per result:

```sh
(cd starter/lab && docker compose up -d)
starter/lab/check.sh
```

`check.sh` exits non-zero if a stub reports anything other than the single
result its row in `starter/lab/cases.tsv` expects, which is what catches two
matchers that can fire at once. Adding a result means adding a stub for it.

## Watching upstream

`.github/workflows/upstream.yml` runs weekly and compares the two upstream
things the recorded results depend on with the pins in
[`tests/upstream-pins.tsv`](tests/upstream-pins.tsv): the Nuclei release the
figures were measured on, and the public library template this repository's
template is compared against. If either has moved it opens an issue labelled
`upstream`, and comments on that issue rather than opening a second one the
next week.

The same comparison runs locally:

```sh
./check-upstream.sh
```

Exit 0 means nothing moved, 1 means something did, and 2 means the check could
not be made, which the workflow treats as a failure rather than as "no
change". When it reports drift, re-run the lab and re-record. Do not edit a
recorded number to make it pass.

Two things to know about the schedule: GitHub runs a scheduled workflow from
the default branch only, so it has to be merged to take effect, and it
disables the schedule after 60 days with no activity in the repository.
