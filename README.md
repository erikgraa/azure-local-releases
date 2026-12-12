# Azure Local Lifecycle

Keep on top of your Azure Local releases and support status. A static site that lists every [Azure Local](https://learn.microsoft.com/en-us/azure/azure-local/) release with its release date and Microsoft's support classification. It is rebuilt daily from [Microsoft's release information](https://learn.microsoft.com/en-us/azure/azure-local/release-information-23h2) and hosted on GitHub Pages at https://lifecycle.azl.graa.dev/ (repository: `azure-local-releases`).

[![Build and deploy site](https://github.com/erikgraa/azure-local-releases/actions/workflows/pages.yml/badge.svg)](https://github.com/erikgraa/azure-local-releases/actions/workflows/pages.yml) [![GitHub release](https://img.shields.io/github/v/release/erikgraa/azure-local-releases)](https://github.com/erikgraa/azure-local-releases/releases)

> [!IMPORTANT]  
> This tool only covers generic Azure Local releases as parsed from [Microsoft's documentation](https://learn.microsoft.com/en-us/azure/azure-local/release-information-23h2). Please verify with specific OEM hardware vendors' documentation for supported installation/upgrade paths according to their particular compatibility matrices

## ✨ What's new

This repository used to offer a PowerShell cmdlet and a [Pode](https://badgerati.github.io/Pode) API hosted as an Azure Container App. It is now a static site on GitHub Pages:

- **Redesigned site "Azure Local Lifecycle" (v0.9.0)**: a version checker with a clear verdict and update path, at-a-glance tiles, a support timeline of every release train, a card per supported train and a collapsible table of retired trains, all driven by the generated JSON data. See [Versioning](#versioning).
- **Feeds**: an RSS feed, a JSON Feed, an end of support calendar (ICS) and a JSON data file (plus the plain JSON array that was already committed here).
- **Safe by design**: generated files are validated before anything is published, so a broken parser can never replace good data with empty or partial data, and the owner is alerted through a GitHub issue when a run fails, see [Failure protection and alerts](#failure-protection-and-alerts).
- **Fixed cmdlet and parser**: `Get-AzureLocalRelease` had stopped working because Microsoft changed the layout of the release documentation (the committed JSON had not been updated since February 2026). The parser has been rewritten for the current layout and now also handles builds that supersede earlier ones.
- **N-6 support window** from Microsoft's supported/unsupported tables, without invented future deadlines, see [How end of support is determined](#how-end-of-support-is-determined).
- **Daily automatic refresh** through a GitHub Actions workflow, see [Deployment](#deployment).
- **Removed**: the Pode app, the `Dockerfile`, the container app workflow and the query API, see [What was removed](#-what-was-removed).

## 🎬 Site

Live at https://lifecycle.azl.graa.dev/.

[![Azure Local releases site](/assets/demo.png)](https://lifecycle.azl.graa.dev/)

- **Version checker**: pick the build you run, including superseded builds, for a verdict (**Supported**, **Out of support**). Your choice is kept in the URL and remembered in the browser. There are no date countdowns or time-based progress bars under N-6.
- **At a glance**: the release recommended for new deployments, the latest release, the oldest supported train and the number of supported trains
- **Support window**: each train's current status, with a link to its details, rather than a timeline with estimated deadlines.
- **Release train cards**: one card per supported train with first availability, every build (click to copy, including superseded builds), top feature highlights (with a *Preview* marker) and links to what's new, security updates, known issues and the solution update ZIP. Retired trains are in a collapsible *Out of support* table.
- **Search and filters**: search by version, release train (`train:2610`), OS build or feature and filter by OS version (24H2/23H2). The view is kept in the URL so it can be shared.
- **Subscribe**: copyable links to the calendar, the calendar with reminders, the RSS/JSON Feed and the JSON data, plus a short *How this works* section
- The GitHub and Microsoft documentation links, a community-driven disclaimer and the site version in the footer
- Follows your light or dark system theme, with a theme button in the header (your choice is remembered in the browser), a mobile layout and separate light and dark icons (the browser tab icon follows the system theme) plus a social share image
- Works offline once loaded: a small service worker caches the site and data (network first). Support status reflects the last retrieved tables, including when offline; the browser cannot predict future releases. The footer shows when the data last changed (a daily run without changes writes nothing).

## 📡 Feeds and data

| Artifact | URL |
| --- | --- |
| RSS 2.0 feed of new releases | https://lifecycle.azl.graa.dev/feed.xml |
| JSON Feed 1.1 of new releases | https://lifecycle.azl.graa.dev/feed.json |
| End of support calendar (ICS) | https://lifecycle.azl.graa.dev/calendar.ics |
| The same calendar with reminders | https://lifecycle.azl.graa.dev/calendar-reminders.ics |
| Releases and release trains as JSON | https://lifecycle.azl.graa.dev/data/releases.json |
| Plain array of releases (also committed to this repository) | [json/azure-local-releases.json](json/azure-local-releases.json) |

`data/releases.json` looks like this:

```json
{
  "generatedAt": "2026-10-31T06:00:00Z",
  "source": "https://learn.microsoft.com/en-us/azure/azure-local/release-information-23h2",
  "supportPolicy": { "type": "release-window", "releasesBehind": 6, "description": "..." },
  "calendarCancellations": [],
  "newDeployments": [ "12.2610.1004.41" ],
  "trains": [ { "releaseTrain": "2610", "osVersions": [ "24H2" ], "firstAvailabilityDate": "2026-10-22", "endOfSupportDate": null, "supported": true, "versions": [ "12.2610.1004.41" ] } ],
  "releases": [
    {
      "version": "12.2610.1004.41",
      "availabilityDate": "2026-10-22",
      "firstAvailabilityDate": "2026-10-22",
      "newDeployments": true,
      "osBuild": "26100.33650",
      "osVersion": "24H2",
      "releaseTrain": "2610",
      "release": "2610.1004.41",
      "releaseShortened": "2610.1004",
      "baselineRelease": true,
      "endOfSupportDate": null,
      "supported": true,
      "supersedes": [],
      "features": [
        { "title": "Rack aware clusters with SAN", "summary": "Rack aware clusters now support disaggregated SAN deployments, …", "preview": true }
      ],
      "solutionUpdate": { "uri": "https://...", "fileHash": "..." },
      "urls": { "security": "https://...", "news": "https://...", "issues": "https://..." }
    }
  ]
}
```

`supported` is Microsoft's classification at generation time. Refresh the JSON to follow changes; do not calculate status from elapsed days. **Consumer migration:** `endOfSupportDate` is now nullable in releases, trains and the legacy plain array. `supportPolicy.days` is replaced by `type: "release-window"` and `releasesBehind: 6`. Handle null as "date not published", not as an expired date.

### Calendar (ICS)

Exact end dates cannot be predicted from N-6. Both calendar URLs remain available, but publish **cancellations of the old inferred deadlines**, not new estimates. Existing subscribers should keep their subscription long enough to retrieve the correction. Subscribe by URL rather than importing the file:

- **Outlook**: *Add calendar → Subscribe from web*, paste `https://lifecycle.azl.graa.dev/calendar.ics`
- **Google Calendar**: *Other calendars → From URL*
- **Apple Calendar**: *File → New Calendar Subscription*, or open `webcal://lifecycle.azl.graa.dev/calendar.ics`

`calendar-reminders.ics` also removes the old 30-day and 7-day alarms. Cancellation tombstones retain the original `UID` and date, set `STATUS:CANCELLED` and `SEQUENCE:1`, and contain no alarms. They persist across future builds in `calendarCancellations` so infrequently refreshed subscriptions can catch up. Calendar clients control refresh and cancellation display; manually imported copies cannot be updated automatically.

Technical notes: valid RFC 5545 (CRLF line endings, folded lines, escaped text), events are transparent (they do not mark you busy). Both calendars use the same stable `UID`, persisted as `calendarUid` on each release in `data/releases.json` (not in the legacy plain array). Keep that published data as the build baseline: existing UIDs are retained, including the older train-based IDs such as `azure-local-12.2610-eos@releases.azurelocal.graa.dev`. The first build after this change records those existing IDs without renaming any events. The identifier deliberately keeps the original domain `releases.azurelocal.graa.dev` even though the site now lives at `lifecycle.azl.graa.dev`.

An unchanged version keeps its UID. A later build inherits the UID of its superseded published row, excluding rows still present as separate releases. If several predecessors remain, `firstAvailabilityDate` distinguishes their support periods; an unambiguous predecessor can also carry its UID through a corrected support date. Ambiguous identity claims fail the build rather than duplicating or reassigning events. New events (or builds without a published baseline) receive deterministic IDs incorporating the major version and shortened release, first availability date, and lowest version in their build history. These do not change when another row shares the train or release key, or when input order changes. Restoring the published baseline is necessary to retain historical IDs when rebuilding from scratch; a replacement build whose history no longer identifies its published predecessor cannot inherit that predecessor's UID.

Cancelled event names explicitly identify withdrawn estimates. A fresh build without a published baseline has valid empty calendars because no exact dates are known. The calendar suggests a daily refresh (`REFRESH-INTERVAL`); clients decide how often they poll. Use RSS and JSON to follow releases and current support status.

### Feature highlights

`features` lists up to five highlights per release, taken from the matching *Features and improvements in 2610* (and so on for each release train) section of Microsoft's [What's new](https://learn.microsoft.com/en-us/azure/azure-local/whats-new) article (the full notes are linked from `urls.news`). It is best effort:

- Each entry has a `title`, a short `summary` (link sentences removed, truncated at 220 characters) and a `preview` flag for features marked as preview.
- Boilerplate entries that appear in nearly every release (OS changes, .NET and PowerShell updates, Azure Migrate, documentation updates) are skipped.
- All releases in the same train share the same highlights, for example 11.2510 and 12.2510.
- `features` is an empty array for releases without highlights, such as older trains the article no longer covers or releases that only contain boilerplate. The site then links to the release notes instead.
- If the article can't be parsed during a run, highlights already published are kept rather than dropped.
- The three first highlights are also added to the description of each RSS and JSON Feed item.

### How end of support is determined

Microsoft specifies an inclusive **N-6 released-build window**. Its example is 2611 as N and 2605 as the oldest supported train, not six individual cumulative patches or 180 elapsed days. The parser reads the supported/unsupported table classifications directly, including the OS-specific retirement information, rather than guessing from dates or version arithmetic. Superseded builds remain supported within the window. Exact end dates are not published, so `endOfSupportDate` is null for both supported and unsupported releases; the site does not invent past retirement dates either.

Separate `Superseded by` rows are reconstructed into complete `supersedes` histories. Inline `Supersedes` rows remain supported, but a repeated legacy row does not create another lifecycle if the new table explicitly supersedes it. An explicitly recommended older deployment build stays in the top-level `newDeployments` list and is marked `newDeployments: true` in its history entry; the newer build is not automatically recommended instead. `availabilityDate` describes the latest build and `firstAvailabilityDate` describes its earliest known history, neither a support clock. Cycles, missing successor rows and conflicting support classifications fail safely. Published calendar identities are preserved on surviving releases or as cancellation tombstones when a redundant row is absorbed.

## 🐳 Run it as a container

The site is also published as a small, self-contained container image (nginx, runs as a non-root user, no runtime network access or build tooling needed). The site content and data are baked in.

```sh
# Docker
docker run -d --name azure-local-lifecycle -p 8080:8080 ghcr.io/erikgraa/azure-local-releases:latest

# Podman (rootless works; the image already runs as a non-root user)
podman run -d --name azure-local-lifecycle -p 8080:8080 ghcr.io/erikgraa/azure-local-releases:latest
```

Then open <http://localhost:8080>. The container listens on **8080** (use `-p 80:8080` to publish it on port 80; rootless Podman cannot bind ports below 1024 by default, so put a reverse proxy in front or lower `net.ipv4.ip_unprivileged_port_start`). Endpoints: `/`, `/data/releases.json`, `/feed.xml`, `/feed.json`, `/calendar.ics`, `/calendar-reminders.ics` and `/healthz` (health check).

**Docker Compose / Podman Compose** (`compose.yaml`, run with `docker compose up -d` or `podman compose up -d`):

```yaml
services:
  azure-local-lifecycle:
    image: ghcr.io/erikgraa/azure-local-releases:latest
    ports:
      - "8080:8080"
    restart: unless-stopped
    healthcheck:
      test: ["CMD", "wget", "-q", "-O", "/dev/null", "http://127.0.0.1:8080/healthz"]
      interval: 30s
```

**Podman Quadlet** (rootless: `~/.config/containers/systemd/azure-local-lifecycle.container`, then `systemctl --user daemon-reload && systemctl --user start azure-local-lifecycle`; run `loginctl enable-linger` to keep it running after logout):

```ini
[Unit]
Description=Azure Local Lifecycle

[Container]
Image=ghcr.io/erikgraa/azure-local-releases:latest
PublishPort=8080:8080
AutoUpdate=registry
HealthCmd=wget -q -O /dev/null http://127.0.0.1:8080/healthz
HealthInterval=30s

[Service]
Restart=always

[Install]
WantedBy=default.target
```

The container does not use volumes, so no SELinux relabeling (`:Z`) is needed. `AutoUpdate=registry` together with `systemctl --user enable --now podman-auto-update.timer` picks up the daily rebuilds.

**Health check:** `curl -fsS http://localhost:8080/healthz` returns `ok`. The image defines a `HEALTHCHECK`, which Docker honors; Podman ignores it for OCI-format images, so pass `--health-cmd 'wget -q -O /dev/null http://127.0.0.1:8080/healthz'` (as in the Quadlet above) if you want Podman to track health.

**Pinning:** pull a specific day with `docker pull ghcr.io/erikgraa/azure-local-releases:2026-11-03`, or pin an immutable digest with `ghcr.io/erikgraa/azure-local-releases@sha256:<digest>` (shown on the package page and printed by `docker buildx imagetools inspect ghcr.io/erikgraa/azure-local-releases:latest`).

| Tag | Meaning |
| --- | --- |
| `latest` | The newest published site |
| `X.Y.Z` / `X.Y` | The site version from [`VERSION`](VERSION) (for example `0.9.0` and `0.9`), with the newest data for that version |
| `YYYY-MM-DD` | The build date (UTC), handy for pinning |
| `<short sha>` | The commit the image was built from |

- **Rebuilt** after the daily data refresh (06:00 UTC), but only when the data changed, so `latest` always matches what the website serves. It is also rebuilt on manual runs and when `site/`, the `Dockerfile` or `container/` change on `main`. Pull regularly (or use a tool such as Watchtower) to stay current.
- **Platforms:** `linux/amd64` and `linux/arm64`. Images carry an SBOM and build provenance attestation (`gh attestation verify oci://ghcr.io/erikgraa/azure-local-releases:latest --owner erikgraa`).
- **Labels:** the standard `org.opencontainers.image.*` labels (`version` is the site version), plus `dev.graa.azl.data-updated` with the `generatedAt` timestamp of the data in the image.
- **Behind a reverse proxy:** terminate TLS in the proxy and forward to port 8080. All paths are relative, so the site also works under a sub-path if the proxy strips the prefix. Responses already carry cache headers (data, feeds, calendars and the service worker are always revalidated) and security headers.
- **Offline and air-gapped:** nothing is fetched at runtime. Run `docker save` on a connected machine, move the archive and `docker load` it. The data only changes when you load a newer image. The *Microsoft release information* links in the page still point to the internet.
- **Build it yourself:** `docker build -t azure-local-lifecycle .` (or `podman build`) bakes in whatever is in `site/`. Run `./scripts/test-container.sh` against the running container to smoke test it.

The package is private when first created: after the first publish, open the package on GitHub (*Packages* > *azure-local-releases* > *Package settings*), set the visibility to **Public** and make sure it is linked to this repository. This is needed once.

## 🧰 PowerShell cmdlet

The cmdlet `Get-AzureLocalRelease` retrieves Azure Local releases from Microsoft's documentation and is what generates the data above.

[![Cmdlet](/assets/cmdlet.png)](https://github.com/erikgraa/azure-local-releases/tree/main/scripts/Get-AzureLocalRelease.ps1)

```powershell
git clone https://github.com/erikgraa/azure-local-releases.git
. .\azure-local-releases\scripts\Get-AzureLocalRelease.ps1

Get-AzureLocalRelease
Get-AzureLocalRelease -SupportedReleases
```

Parameters: `-Uri` (documentation URL), `-SupportedReleases` (only releases not yet at end of support), `-OutputType String|Version` (type of `version`) and `-SkipFeatures` (don't retrieve feature highlights from the What's new article).

What changed in the cmdlet:

- Parses the current layout of Microsoft's release information, including the "Older versions" tables for 26100.xxx (12.x), 25398.xxx (11.x) and 25398.xxx (10.x), instead of relying on tab ids and a column layout that no longer exist.
- Follows both inline `Supersedes` histories and separate `Superseded by` rows, independent of row order. `version` and `availabilityDate` are the latest build, `firstAvailabilityDate` is when the release first became available and `supersedes` lists earlier builds.
- Reads which build is meant for new deployments (`newDeployments`) from the "New deployments of this software use the … build" note.
- Adds `firstAvailabilityDate`, `osVersion` (`24H2`/`23H2`), `supersedes` and `features`. `supported` follows the source tables and `endOfSupportDate` is null under N-6.
- Retrieves feature highlights per release train from the What's new article, see [Feature highlights](#feature-highlights).
- Falls back to the general documentation pages when a row has no links, ignores the offline update ZIP lookup if it is unavailable (with a warning) and throws if no releases are found, so a documentation change is noticed rather than producing empty data.

## 🛠 Development

The site is plain HTML, CSS and JavaScript in [site](site) with no build step and no external dependencies or fonts (all paths are relative, so it works under a Pages project path). Generate the data and preview it locally (requires PowerShell 7):

```powershell
./scripts/Build-Site.ps1

cd site
python -m http.server 8000   # or any other static file server
```

`Build-Site.ps1` writes `site/data/releases.json`, `site/feed.xml`, `site/feed.json`, `site/calendar.ics`, `site/calendar-reminders.ics` and `json/azure-local-releases.json`. These files are committed: the existing `site/data/releases.json` is the baseline the next run is compared against, see [Deployment](#deployment).

```powershell
./scripts/Build-Site.ps1          # writes files only if the content changed
./scripts/Build-Site.ps1 -Force   # always write, for instance after changing the site URL

./scripts/Test-SiteOutput.ps1     # validate the generated files in site/ and json/
Invoke-Pester ./tests             # offline tests (Pester 5), also run by the workflow
node --test tests/app.test.js     # UI behavior tests, no npm dependencies
```

### Versioning

The site follows [semantic versioning](https://semver.org/), starting at 0.9.0. The [`VERSION`](VERSION) file is the single source of truth. The site footer shows the version and links to its GitHub release, and releases are tagged `vX.Y.Z`. A Pester test fails if the footer and `VERSION` disagree, so bump both together. Daily data refreshes do not change the version. The container image is also tagged with the version (`X.Y.Z` and `X.Y`), and those tags move to the newest data, so pin a date tag or a digest if you need a fixed data set.

### Deployment

The workflow [`.github/workflows/pages.yml`](.github/workflows/pages.yml) ("Build and deploy site") keeps the site and data up to date.

| Trigger | When | Deploys |
| --- | --- | --- |
| Schedule | Daily at 06:00 UTC (`cron: "0 6 * * *"`) | Only if the data changed |
| Push to `main` | When `scripts/**`, `site/**`, `tests/**`, the `Dockerfile`, `container/**` or the workflow itself changes | Always, so site changes go live |
| Manual | *Run workflow* on the Actions tab (`workflow_dispatch`), optionally with *force* | Always |

What it does:

1. **build** job: runs the Pester tests, then `scripts/Build-Site.ps1` with PowerShell 7. The script fetches Microsoft's release information and What's new article, generates every output in a temporary directory, validates it (see [Failure protection](#failure-protection-and-alerts)) and compares the result with the committed `site/data/releases.json`, **ignoring the `generatedAt` timestamp**. If the content is identical it writes nothing and reports `changed=false`.
2. If the content changed, the files are replaced atomically (JSON data, RSS feed, JSON Feed, both calendars and `json/azure-local-releases.json`, with a new `generatedAt`) and the workflow commits them to `main` as `github-actions[bot]` (commit message "Auto updating Azure Local Releases"). Commits made with the workflow token do not retrigger the workflow.
3. Validates the files once more with `scripts/Test-SiteOutput.ps1` and checks the data freshness, then uploads `site/` as a Pages artifact, unless this is a scheduled run where nothing changed.
4. **deploy** job (only on `main`): publishes the artifact with `actions/deploy-pages`. It is skipped on scheduled runs where nothing changed, unless a `parser-broken` issue is open (so a deployment that failed earlier is retried).
5. **image** job (only on `main`, after a successful **deploy**): downloads the exact validated `site/` from the build job, builds the container (see [Run it as a container](#-run-it-as-a-container)), smoke-tests it with `scripts/test-container.sh` and pushes it to GHCR. Because it needs a successful deploy, a failed or invalid run never publishes an image.
6. **notify** job: opens, updates or closes the alert issues, see [Alerts](#alerts). An image failure raises the same alert, and the next scheduled run retries while it is open.

So on a day where Microsoft's documentation has not changed, a scheduled run fetches, compares and stops: **no commit and no redeploy**. Data changes that count include a new release, new feature highlights, a changed support classification and a different recommended build. N-6 support status changes only when refreshed source data changes, not when a browser countdown expires.

If `main` has branch protection that blocks pushes from `github-actions[bot]`, allow the bot to bypass it or the data commit step will fail.

Permissions are scoped per job: `contents: write` (to commit the data), `pages: write` (for `actions/configure-pages`) and `issues: read` (to see open alerts) for the build job, `pages: write` plus `id-token: write` for the deploy job, which uses the `github-pages` environment, and `issues: write` for the notify job. The artifact is `site/`, including `site/CNAME`. No extra secrets are used.

### Failure protection and alerts

#### Failure protection

A parser or script failure must never publish empty or degraded files. `Build-Site.ps1` builds all outputs in a temporary directory and runs `scripts/Test-SiteOutput.ps1` on them before any real file is touched; only if that passes are the files replaced, one by one, each atomically (written next to the target and renamed over it). Any problem makes the step fail with the reason listed: the committed data, feeds and calendars stay as they were, nothing is committed and nothing is deployed, so the last good site stays live. The checks cover all outputs (JSON data, RSS, JSON Feed, both ICS calendars and the plain JSON array):

- at least 20 releases, at least one supported release and a recommended build for new deployments
- required fields present (version, dates, OS build, release train, links), version format, unique versions
- sane availability dates: valid `yyyy-MM-dd`, not in the future, first availability not after the latest build; end of support must be null under N-6
- not more than 10% fewer releases than the committed data, and the newest release not older than the newest committed one
- RSS and JSON Feed are well formed, non-empty, list the same items and contain the newest release
- both calendars are structurally valid RFC 5545 with unique UIDs and the same events; migrated estimates must be cancelled with their original dates and no alarms, and fresh N-6 calendars may be empty

The tests in [tests](tests) (`Invoke-Pester ./tests` and `node --test tests/app.test.js`, run before every build) cover split and inline source layouts, N-6 status, selectable superseded builds, ICS cancellation migration and UID stability, and failure cases (empty or too small result, big drop, missing fields, bad dates, nothing supported, garbage input) asserting that every existing file is byte-for-byte unchanged afterwards. Historical dated-calendar tests retain coverage of the old UID migration logic. The workflow also validates the working tree once more right before committing and uploading, including runs where nothing changed.

#### Alerts

The `notify` job uses only the built-in `GITHUB_TOKEN`:

- **Run failed** (parsing, validation, tests, commit or deployment): opens an issue labelled `parser-broken` with a link to the failed run and the validation error. If one is already open, a comment with the new run is added instead (once per run, so the issue never gets duplicates). The issue is **closed automatically** with a comment when a later run succeeds. While it is open, scheduled runs redeploy even if the data did not change.
- **Data looks stale**: the data changes at least monthly (a new release, or a release reaching end of support), so if `generatedAt` in `data/releases.json` is older than 60 days an issue labelled `data-stale` is opened (the build still succeeds). This catches a parser that runs fine but no longer finds anything new. It closes automatically once the data is refreshed. Change the limit with the repository variable `STALE_AFTER_DAYS`.
- The labels are created on first use. Watch the repository (or just the issues) to get the alert by email or in the GitHub notifications.
- **Email**: GitHub also emails the owner about **failed scheduled workflow runs** by default (to the person who last changed the cron schedule in the workflow file), as long as notifications for Actions are enabled in *Settings → Notifications → Actions*. That email works even if the issue alert itself fails.
- Scheduled workflows in a public repository are disabled by GitHub after 60 days without repository activity. The daily run commits data changes, but if you see a "workflow disabled" notice, re-enable it on the Actions tab. If nothing runs, nothing alerts; the stale check is only evaluated when the workflow runs.

### Dependency updates

[Dependabot](.github/dependabot.yml) checks weekly for new versions of the GitHub Actions used by the workflow (all in one grouped pull request) and of the nginx base image in the `Dockerfile` (minor and patch updates grouped), labelled `dependencies`. Pull requests run the tests and the site build, but never deploy or publish an image: those jobs only run on `main`. PowerShell has no Dependabot ecosystem, so the scripts have no dependencies to track.

### One-time setup

The repository is already set up for Pages with GitHub Actions as the source and the custom domain `lifecycle.azl.graa.dev`. In a fork, or if you change the domain:

1. **Source**: **Settings → Pages → Build and deployment → Source** must be **GitHub Actions**. Without this the deploy job cannot publish.
2. **Custom domain**: set it under **Settings → Pages → Custom domain** and keep [`site/CNAME`](site/CNAME) in sync. The file is part of the published artifact, and `Build-Site.ps1` uses it as the base URL for the absolute links in the feeds (override with the repository variable `SITE_URL` or `-SiteUrl`). Changing the domain regenerates the feeds on the next run. Without a custom domain, delete `site/CNAME` and the site is served from `https://<owner>.github.io/<repo>/`, which works too because all site links are relative.
3. **DNS**: the domain needs a `CNAME` record pointing to `<owner>.github.io` (for `lifecycle.azl.graa.dev`: `erikgraa.github.io`). If it still points at the old Azure Container App, change it. It can take a while before GitHub provisions the certificate.
4. **HTTPS**: once the certificate is ready, tick **Enforce HTTPS** under Pages.
5. Run the workflow once from the Actions tab (or push to `main`) to publish the first version.

## 🗑 What was removed

| Removed | Why / replacement |
| --- | --- |
| `pode/` (Pode server, views, OpenAPI/Swagger) | Replaced by the static site in `site/` |
| `Dockerfile` (Pode image) | The Pode server is gone. A new, unrelated `Dockerfile` serves the static site with nginx, see [Run it as a container](#-run-it-as-a-container) |
| `.github/workflows/containerapp.yml` (Docker Hub, ACR and Azure Container App deploy) | Replaced by `pages.yml`. The Azure Container App, its registry and the related repository secrets (`DOCKERHUB_*`, `AZURE_CREDENTIALS`, `REGISTRY_*`, `CONTAINER_APP_NAME`, `RESOURCE_GROUP`) and variable `CONTAINER_IMAGE_NAME` are no longer used and can be deleted |
| `.github/workflows/json.yml` | Merged into `pages.yml`, which also keeps `json/azure-local-releases.json` updated |
| `assets/pode.png` | No longer relevant |
| Query API `/api/releases` (`supported`, `releaseTrain`, `baselineRelease`, `osBuild`, `version`, `newDeployments`, `solutionUpdate`, `latest`) and `/api/releasetrains` | A static site cannot filter server side. Fetch `data/releases.json` and filter client side, for example `jq '.releases[] \| select(.supported)'` or `Where-Object supported`. `trains` in the JSON replaces `/api/releasetrains` and `newDeployments` replaces `?newDeployments=true`. |

The previous demo at `releases.azurelocal.graa.dev` was hosted by the container app. The site now lives at `lifecycle.azl.graa.dev` on GitHub Pages, so the DNS record for the new domain has to point at GitHub Pages, see [One-time setup](#one-time-setup).

## ✍ Blog post

See the related blog posts at https://blog.graa.dev for possible use cases:
* https://blog.graa.dev/AzureLocal-Releases
* https://blog.graa.dev/AzureLocal-LimitedConnectivity

## 🌳 Repository

```plaintext
│   LICENSE
│   README.md
│   VERSION
│
├───.github
│   └───workflows
│           pages.yml
│
├───assets
│       cmdlet.png
│       demo.png
│
├───json
│       azure-local-releases.json
│
├───scripts
│       Build-Site.ps1
│       Get-AzureLocalRelease.ps1
│       Test-SiteOutput.ps1
│
├───tests
│       Build-Site.Tests.ps1
│
└───site
    │   apple-touch-icon.png
    │   app.js
    │   calendar-reminders.ics
    │   calendar.ics
    │   CNAME
    │   favicon-32-dark.png
    │   favicon-32.png
    │   favicon.svg
    │   feed.json
    │   feed.xml
    │   icon-192.png
    │   icon-512.png
    │   icon-dark.svg
    │   icon-light.svg
    │   index.html
    │   og-image.png
    │   site.webmanifest
    │   style.css
    │   sw.js
    │   theme.js
    │
    └───data
            releases.json
```

## 👏 Contributions

Any contributions are welcome and appreciated! Issues and pull requests are welcome.

## ⚖️ Disclaimer

This is an independent, community-driven project. It is not affiliated with, endorsed by, or sponsored by Microsoft, and Azure and Azure Local are trademarks of Microsoft Corporation. Dates are derived from [Microsoft's public release documentation](https://learn.microsoft.com/en-us/azure/azure-local/release-information-23h2), so verify them against the official docs and your OEM vendor's guidance before planning upgrades.
