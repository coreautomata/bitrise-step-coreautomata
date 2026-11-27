# CoreAutomata run (Bitrise step)

<!-- coreautomata-mirror-header -->
> This repository is the published copy of the CoreAutomata Bitrise step. The files in this
> repository are under the MIT licence (see `LICENSE`). The CoreAutomata service they call
> and the CoreAutomata CLI (`@coreautomata/cli`) they run are proprietary, commercial
> software: they need a CoreAutomata account and follow the CoreAutomata terms of service
> (https://www.coreautomata.com/terms). The MIT licence covers only the files in this
> repository, not the service or the CLI.
>
> Releases are published here from CoreAutomata's own source; this repository is not where the
> code is developed, so pull requests are not merged here. Report problems through CoreAutomata
> support or as an issue in `coreautomata/bitrise-step-coreautomata`.
<!-- /coreautomata-mirror-header -->

Runs test cases from your [CoreAutomata](https://www.coreautomata.com) project library on
your own paired Android and iOS devices, waits for the result, writes a JUnit report for
the Bitrise Tests tab and fails the step on test failures.

> CoreAutomata is a proprietary, commercial service: you need a CoreAutomata account and
> an API key. This step is a thin wrapper, MIT-licensed (see [LICENSE](LICENSE)), around
> the CoreAutomata CLI (`@coreautomata/cli`), which it downloads from npm and runs with
> `npx`. The MIT licence covers this repository only, not the CoreAutomata service or CLI.

Development happens in the CoreAutomata CLI repository; this repository is a published
copy. Issues are welcome here.

## Setup

1. On the CoreAutomata **Integrations** page, create a key just for CI:
   - scopes `read` and `run` only, never `author`;
   - limited to the projects CI runs;
   - a monthly action budget and a daily device-minute limit;
   - an expiry date.
2. In Bitrise, add it as a **Secret** named `COREAUTOMATA_API_KEY`. Leave "Expose for Pull
   Requests" off, so builds of pull requests from forks never get the key.
3. Add the step after your build step, then **Deploy to Bitrise.io** with
   `is_always_run: true` so the JUnit report reaches the Tests tab.

```yaml
workflows:
  android-coreautomata:
    steps:
      - git-clone@8: {}
      - android-build@1:
          inputs:
            - variant: release
      - git::https://github.com/coreautomata/bitrise-step-coreautomata.git@1.0.0:
          title: CoreAutomata smoke run
          inputs:
            - project: <project_id>
            - smoke: "yes"
            - app: $BITRISE_APK_PATH
      - deploy-to-bitrise-io@2:
          is_always_run: true
```

For iOS, use `app: $BITRISE_IPA_PATH` after your archive/export step. Leave `app` empty
to run against the newest build already in CoreAutomata (or set `build`). Once the step
is in the Bitrise StepLib, reference it as `coreautomata-run@1` instead of the `git::`
URL.

The stack needs Node.js 20.3 or newer (current Bitrise Ubuntu and Xcode stacks ship it).

## Inputs

| Input | Default | Notes |
|---|---|---|
| `api_key` | `$COREAUTOMATA_API_KEY` | Sensitive. Pass a Secret; never paste the key. |
| `project` | | Required. The CoreAutomata project id. |
| `tag` / `cases` / `folder` / `smoke` | | Exactly one: tags or case ids (comma-separated), a library folder id or "/"-path, or `smoke: "yes"`. |
| `build` | | `latest` or a build id; empty for the newest build with cases. |
| `app` | | An `.apk`, `.xapk` or `.ipa` to upload (carrying cases from the latest build) and install before the run. Use `build` or `app`, not both. |
| `devices` | `auto` | `auto` or up to 5 device ids. |
| `wait` | `yes` | Wait for the result (needed for the JUnit report and the step status). |
| `junit_path` | `$BITRISE_DEPLOY_DIR/coreautomata-junit.xml` | |
| `fail_on` | `failed` | `never` fails the step only on errors, not on test failures. |
| `timeout` | `3600` | Seconds to wait once the run started. Exit 4 when reached. |
| `queue_timeout` | `900` | Seconds to keep retrying while the key's run limit or the device is busy. |
| `idempotency_key` | | Empty: derived from `BITRISE_BUILD_SLUG`, the inputs and the app content. |
| `base_url` | | Empty for `https://api.coreautomata.com`. |
| `cli_package` | `@coreautomata/cli@0.4.0` | The exact CLI version this step release was tested with. |

The inputs mirror the CoreAutomata GitHub Action's (`api-key` is `api_key`, and so on),
plus `timeout` and `queue_timeout`.

## Outputs

| Output | Value |
|---|---|
| `COREAUTOMATA_RUN_ID` | The run id (empty when the run did not start). |
| `COREAUTOMATA_RUN_STATUS` | `passed`, `failed`, `cancelled`, `error`, `skipped`, an open status (`queued`, `running`, `cancelling`) without `wait` or when `timeout` is reached, or `not_started`. |
| `COREAUTOMATA_BOARD_URL` | The run's page in CoreAutomata. |
| `COREAUTOMATA_JUNIT_PATH` | The JUnit report. |
| `COREAUTOMATA_SUMMARY_PATH` | A Markdown summary in `$BITRISE_DEPLOY_DIR` (counts, a link to the run, up to 20 failures). |

The outputs are set whenever the CoreAutomata API answered (also when the run could not
start: status `not_started`). Input errors found before any request, such as a missing
key or two selectors, set no outputs.

## Step result

| CLI exit | Meaning | Step |
|---|---|---|
| 0 | passed (or started, without `wait`) | success |
| 1 | test failures | failed (success with `fail_on: never`) |
| 2 | input or key problem (including a rejected key) | failed |
| 3 | API, device or infrastructure error, or `queue_timeout` reached | failed |
| 4 | `timeout` reached; the run keeps going on the server | failed |

`timeout` + `queue_timeout` (900 s by default) + the upload time must stay below your
Bitrise build time limit, together with the rest of the workflow, so the step, not
Bitrise, ends the wait and still writes the JUnit report and the outputs.

## Retries and rebuilds

The default idempotency key comes from `BITRISE_BUILD_SLUG`. It makes the CLI's own
request retries, and a repeat of the step with the same inputs inside one build, return
the run already started (`replayed`) instead of starting and charging a second one. A
rebuild gets a new `BITRISE_BUILD_SLUG` and starts a new, charged run. Two CoreAutomata
steps with identical inputs in one build need their own `idempotency_key`.

`cli_package` must be CLI 0.3.0 or newer: the step uses its `--outputs-file` and
`--summary-md` options.

## What the step sends

The step runs `npx --yes --package=<cli_package> -- coreautomata run ...`, which downloads
the pinned CLI from npm. The CLI calls the CoreAutomata API (`https://api.coreautomata.com`)
with your key and the inputs above, and uploads the `app` file when you set one. The key
goes to the CLI only through its environment and is never printed.

## Tested with

| | Version |
|---|---|
| `@coreautomata/cli` | 0.4.0 |
| Node.js | 20.3 or newer (tested on 26.0.0) |
| Bitrise CLI | not yet run locally (pending) |

## Developing the step

`bitrise.yml` has three workflows: `test` runs this directory (`path::./`) against a
local fake CoreAutomata API (`test/fake-api.mjs`, never the real service), `audit-this-step` runs
`stepman audit`, and `share-this-step` opens a StepLib share.
