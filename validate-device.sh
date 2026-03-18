#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PORT="${CATENA_PORT:-6254}"
SLOT="${1:-0}"
OUTFILE="${REPO_ROOT}/device.test.json"
VALIDATOR="${REPO_ROOT}/smpte/tools/validate.js"
SERVER_PID=""

dim="\033[2m"
bold="\033[1m"
cyan="\033[36m"
green="\033[32m"
red="\033[31m"
yellow="\033[33m"
reset="\033[0m"

step() { printf "\n${cyan}${bold} >> ${reset}${bold}%s${reset}\n" "$1"; }
info() { printf "    ${dim}%s${reset}\n" "$1"; }
pass() { printf "    ${green}%s${reset}\n" "$1"; }
fail() { printf "    ${red}%s${reset}\n" "$1"; }

cleanup() {
    if [[ -n "$SERVER_PID" ]] && kill -0 "$SERVER_PID" 2>/dev/null; then
        kill "$SERVER_PID" 2>/dev/null
        wait "$SERVER_PID" 2>/dev/null || true
    fi
}
trap cleanup EXIT

printf "\n${cyan}${bold}  ┌─────────────────────────────────┐${reset}\n"
printf "${cyan}${bold}  │  Device Proto Validator [REST]  │${reset}\n"
printf "${cyan}${bold}  └─────────────────────────────────┘${reset}\n"
info "slot: ${SLOT}  port: ${PORT}"

step "Building getDevice_REST"
cd "${REPO_ROOT}/sdks/go"
if go build -o /tmp/getDevice_REST ./examples/getDevice_REST/ 2>&1; then
    pass "build ok"
else
    fail "build failed"
    exit 1
fi

step "Starting server"
CATENA_PORT="$PORT" /tmp/getDevice_REST >/dev/null 2>&1 &
SERVER_PID=$!
printf "    "
for i in $(seq 1 30); do
    if curl -s -o /dev/null "http://localhost:${PORT}/st2138-api/v1/${SLOT}" 2>/dev/null; then
        printf "\n"
        pass "server ready (pid ${SERVER_PID})"
        break
    fi
    if ! kill -0 "$SERVER_PID" 2>/dev/null; then
        printf "\n"
        fail "server exited unexpectedly"
        exit 1
    fi
    printf "${dim}.${reset}"
    sleep 0.2
done

step "Fetching GET /st2138-api/v1/${SLOT}"
HTTP_CODE=$(curl -s -o "$OUTFILE" -w "%{http_code}" "http://localhost:${PORT}/st2138-api/v1/${SLOT}")
if [[ "$HTTP_CODE" != "200" ]]; then
    fail "HTTP ${HTTP_CODE}"
    cat "$OUTFILE"
    exit 1
fi
BYTES=$(wc -c < "$OUTFILE" | tr -d ' ')
pass "HTTP 200  ${dim}(${BYTES} bytes -> device.test.json)${reset}"

step "Running SMPTE validator"
if node "$VALIDATOR" "$OUTFILE"; then
    printf "\n${green}${bold}  ✓ Validation passed${reset}\n\n"
else
    printf "\n${red}${bold}  ✗ Validation failed${reset}\n\n"
    exit 1
fi
