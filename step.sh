#!/usr/bin/env bash
# CoreAutomata run: a Bitrise step around the CoreAutomata CLI (@coreautomata/cli).
#
# Bitrise passes each input as an environment variable named after it. Inputs reach the CLI
# only as quoted array elements, never as shell text. The API key reaches the CLI only through
# its environment (COREAUTOMATA_API_KEY): it is never an argument and never printed.
# Never turn on shell tracing (xtrace) in this file.
set -euo pipefail

fail() {
  printf 'CoreAutomata: %s\n' "$1" >&2
  exit "${2:-2}"
}

is_yes() {
  case "${1:-}" in
    yes | true | YES | TRUE | Yes | True) return 0 ;;
    *) return 1 ;;
  esac
}

# --- Key and API base -------------------------------------------------------------------
COREAUTOMATA_API_KEY="${api_key:-}"
unset api_key
export COREAUTOMATA_API_KEY
if [ -z "$COREAUTOMATA_API_KEY" ]; then
  fail "api_key is empty. Store the key as a Bitrise Secret named COREAUTOMATA_API_KEY (the default value of api_key)."
fi
if [ -n "${base_url:-}" ]; then
  export COREAUTOMATA_API_BASE="$base_url"
fi

# --- Node.js 20.3 or newer --------------------------------------------------------------
command -v node >/dev/null 2>&1 || fail "Node.js 20.3 or newer is needed on this stack (node was not found)."
command -v npx >/dev/null 2>&1 || fail "npx was not found; install Node.js 20.3 or newer with npm."
if ! node -e 'const [a, b] = process.versions.node.split(".").map(Number); process.exit(a > 20 || (a === 20 && b >= 3) ? 0 : 1)'; then
  fail "Node.js 20.3 or newer is needed on this stack (found $(node --version))."
fi

# --- Paths ------------------------------------------------------------------------------
deploy_dir="${BITRISE_DEPLOY_DIR:-}"
if [ -z "$deploy_dir" ]; then
  deploy_dir="$(mktemp -d)"
fi
junit="${junit_path:-}"
if [ -z "$junit" ]; then
  junit="$deploy_dir/coreautomata-junit.xml"
fi
summary="$deploy_dir/coreautomata-summary.md"
mkdir -p "$(dirname -- "$junit")" "$deploy_dir"
outputs="$(mktemp)"
trap 'rm -f -- "$outputs"' EXIT
rm -f -- "$summary"

cli_package="${cli_package:-}"
if [ -z "$cli_package" ]; then
  fail "cli_package is empty (for example @coreautomata/cli@0.4.0)."
fi

# --- Arguments --------------------------------------------------------------------------
args=(run --project "${project:-}" --devices "${devices:-auto}" --fail-on "${fail_on:-failed}"
  --junit "$junit" --outputs-file "$outputs" --summary-md "$summary")
if [ -n "${tag:-}" ]; then args+=(--tag "$tag"); fi
if [ -n "${cases:-}" ]; then args+=(--cases "$cases"); fi
if [ -n "${folder:-}" ]; then args+=(--folder "$folder"); fi
if is_yes "${smoke:-no}"; then args+=(--smoke); fi
if [ -n "${build:-}" ]; then args+=(--build "$build"); fi
if [ -n "${app:-}" ]; then args+=(--app "$app"); fi
if is_yes "${wait:-yes}"; then args+=(--wait); fi
if [ -n "${timeout:-}" ]; then args+=(--timeout "$timeout"); fi
if [ -n "${queue_timeout:-}" ]; then args+=(--queue-timeout "$queue_timeout"); fi
# Empty: CLI 0.3.0 derives the key from BITRISE_BUILD_SLUG, so its own request retries (and a
# repeat with the same inputs in this build) return the run already started; a rebuild gets a
# new slug and starts a new run.
if [ -n "${idempotency_key:-}" ]; then args+=(--idempotency-key "$idempotency_key"); fi

# --- Run --------------------------------------------------------------------------------
set +e
npx --yes --package="$cli_package" -- coreautomata "${args[@]}"
code=$?
set -e

# --- Outputs ----------------------------------------------------------------------------
# The CLI writes COREAUTOMATA_* lines (single-line values) whenever the API answered the
# start; errors raised before any request (bad inputs, a missing key) write nothing.
export_output() {
  if command -v envman >/dev/null 2>&1; then
    envman add --key "$1" --value "$2"
  fi
}
while IFS= read -r line || [ -n "$line" ]; do
  name="${line%%=*}"
  value="${line#*=}"
  case "$name" in
    COREAUTOMATA_RUN_ID | COREAUTOMATA_RUN_STATUS | COREAUTOMATA_BOARD_URL | COREAUTOMATA_JUNIT_PATH)
      export_output "$name" "$value"
      ;;
  esac
done <"$outputs"
if [ -f "$summary" ]; then
  export_output COREAUTOMATA_SUMMARY_PATH "$summary"
fi

# Test Reports (the Tests tab; needs the Deploy to Bitrise.io step after this one).
if [ -n "${BITRISE_TEST_RESULT_DIR:-}" ] && [ -f "$junit" ]; then
  mkdir -p "$BITRISE_TEST_RESULT_DIR"
  cp -- "$junit" "$BITRISE_TEST_RESULT_DIR/coreautomata-junit.xml"
  printf '{"test-name":"CoreAutomata"}\n' >"$BITRISE_TEST_RESULT_DIR/test-info.json"
fi

exit "$code"
