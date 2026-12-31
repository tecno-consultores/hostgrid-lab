#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Zero-dependency Rule Zero Ground-Truth Lab runner (1:1 parity with qa-11x-lab Dual-UX & Rule Zero).
set -euo pipefail

SECONDS=0
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
LAB_NAME="hostgrid-lab"
TARGET_REL="../HostGrid"
RUNTIME_KIND="python"

UPSTREAM_DIR="${LAB_UPSTREAM_DIR:-${LAB_ROOT}/${TARGET_REL}}"
SANDBOX_DIR="${SANDBOX_DIR:-/tmp/${LAB_NAME}-sandbox}"
QA_NODE_IMAGE="${QA_NODE_IMAGE:-sinfallas/base-node-ionic:26@sha256:6f47c02a88b79e8123ee461b2098fedc553ab253df81e13f9bb9a21e5a6b2a77}"
QA_PYTHON_IMAGE="${QA_PYTHON_IMAGE:-sinfallas/base-python-uv:3.15@sha256:f6a7cb6b8944065617848b8fe875580e75e0296c318fff4a0465b89f1390610c}"
QA_MAX_CONCURRENT_CONTAINERS="${QA_MAX_CONCURRENT_CONTAINERS:-1}"
export LC_ALL=C

QUIET_MODE=0
JSON_MODE=0
TAIL_LINES=40
CUSTOM_LOG_DIR=""

# shellcheck source=_sandbox-path-guard.sh
source "${SCRIPT_DIR}/_sandbox-path-guard.sh"

UPSTREAM_ABS="$(cd "${UPSTREAM_DIR}" 2>/dev/null && pwd || printf '%s' "${UPSTREAM_DIR}")"
SANDBOX_ABS=""
DOCKER_UID="$(id -u)"
DOCKER_GID="$(id -g)"

usage() {
  cat <<EOF
Usage: ./harness/run-lab.sh [global-options] <command> [options] [--json]

Global options (QA-AI-TOKEN-ECON-01):
  -q, --quiet            Pass-Quiet / Fail-Verbose mode
  --json                 Minified JSON on stdout (<=2KB PASS, <=8KB FAIL, 0 ANSI)
  --tail <N>             Trailing lines shown on failure (default: 40)
  --log-dir <dir>        Custom log directory outside repo root (mode 0700)

Commands:
  sandbox [--scenario <name>]   Copy immutable scenarios into disposable sandbox
  scenario <name>               Run a single scenario in ephemeral non-root Docker (:ro upstream)
  all                           Run all Ground-Truth scenarios sequentially
  clean                         Safely purge disposable sandbox
  help                          Show this help message

Exit codes: 0=PASS | 1=FAIL | 2=CLI/Rule-Zero error
EOF
}

json_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/}"
  s="${s//$'\t'/\\t}"
  printf '%s' "${s}"
}

strip_ansi() {
  sed -E $'s/\x1b\\[[0-9;]*[A-Za-z]//g'
}

emit_error_json() {
  local rc="$1" cmd="$2" msg="$3"
  local esc_cmd esc_msg
  esc_cmd="$(json_escape "${cmd}")"
  esc_msg="$(json_escape "$(printf '%s' "${msg}" | strip_ansi | tr '\n' ' ' | cut -c1-400)")"
  printf '{"schema_version":"1.0.0","tool":"%s","ok":false,"status":"FAIL","command":"%s","exit_code":%d,"duration_seconds":%d,"summary":"%s"}\n' \
    "${LAB_NAME}" "${esc_cmd}" "${rc}" "${SECONDS}" "${esc_msg}"
}

assert_rule_zero() {
  if [ "${DOCKER_UID}" = "0" ] && [ ! -f /.dockerenv ]; then
    echo "ERROR: Rule Zero forbids running as host UID 0." >&2
    return 2
  fi
  if [ "${QA_MAX_CONCURRENT_CONTAINERS}" != "1" ]; then
    echo "ERROR: Rule Zero requires QA_MAX_CONCURRENT_CONTAINERS=1 (got '${QA_MAX_CONCURRENT_CONTAINERS}')." >&2
    return 2
  fi
  if ! [[ "${TAIL_LINES}" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERROR: --tail must be a positive integer (got '${TAIL_LINES}')." >&2
    return 2
  fi
  local img="${QA_NODE_IMAGE}"
  if [ "${RUNTIME_KIND}" = "python" ]; then
    img="${QA_PYTHON_IMAGE}"
  fi
  if ! [[ "${img}" =~ @sha256:[0-9a-f]{64}$ ]]; then
    echo "ERROR: Container image must be pinned by @sha256:<64-hex> digest (got '${img}')." >&2
    return 2
  fi
  if [ ! -d "${UPSTREAM_ABS}" ]; then
    echo "ERROR: Upstream sibling repo not found: ${UPSTREAM_ABS}" >&2
    return 1
  fi
  local envf
  for envf in "${UPSTREAM_ABS}"/.env*; do
    [ -e "${envf}" ] || continue
    case "$(basename "${envf}")" in
      *.example|*.sample|*.template) continue ;;
    esac
    local mode
    mode="$(stat -c '%a' "${envf}" 2>/dev/null || echo '777')"
    case "${mode}" in
      600|400) ;;
      *)
        echo "ERROR [SEC-01]: Upstream secret file '${envf}' has insecure mode ${mode} (expected <=0600)." >&2
        return 1
        ;;
    esac
  done
}

resolve_sandbox() {
  if [ -z "${SANDBOX_ABS}" ]; then
    resolve_and_validate_sandbox_dest "${SANDBOX_DIR}" "${LAB_ROOT}" SANDBOX_ABS "sandbox destination" || return 1
  fi
}

scenarios_fingerprint() {
  (
    cd -P "${LAB_ROOT}/scenarios"
    find . -type f | LC_ALL=C sort | xargs sha256sum
  ) | sha256sum | awk '{print $1}'
}

with_lab_lock() {
  local lock_file="/tmp/${LAB_NAME}-rule-zero-${DOCKER_UID}.lock"
  if command -v flock >/dev/null 2>&1; then
    (
      flock -x 9
      "$@"
    ) 9>"${lock_file}"
  else
    "$@"
  fi
}

run_verifier() {
  assert_rule_zero || return $?
  resolve_sandbox || return $?
  umask 077
  mkdir -p "${SANDBOX_ABS}"
  chmod 0700 "${SANDBOX_ABS}"
  local before_sha after_sha
  before_sha="$(scenarios_fingerprint)"
  local -a env_masks=()
  local envf
  for envf in "${UPSTREAM_ABS}"/.env*; do
    [ -e "${envf}" ] || [ -L "${envf}" ] || continue
    case "$(basename "${envf}")" in
      *.example|*.sample|*.template) continue ;;
    esac
    if [ -L "${envf}" ] || [ -d "${envf}" ]; then
      echo "ERROR [SEC-01]: Refusing symlink or directory secret path '${envf}'." >&2
      return 1
    fi
    env_masks+=(-v "/dev/null:/upstream/$(basename "${envf}"):ro")
  done

  local rc=0
  if [ "${RUNTIME_KIND}" = "node" ]; then
    with_lab_lock docker run --rm --restart=no --init --network none \
      --read-only \
      --tmpfs /tmp:rw,noexec,nosuid,nodev,size=128m \
      --cpus="${QA_CPU_LIMIT:-2.0}" \
      --memory="${QA_MEM_LIMIT:-2g}" \
      --pids-limit="${QA_PIDS_LIMIT:-256}" \
      --security-opt=no-new-privileges:true \
      --cap-drop=ALL \
      -u "${DOCKER_UID}:${DOCKER_GID}" \
      -e HOME=/tmp \
      -e NO_COLOR=1 \
      -e TERM=dumb \
      -e QA_MAX_CONCURRENT_CONTAINERS=1 \
      -e LAB_UPSTREAM_DIR=/upstream \
      -e LAB_SANDBOX_DIR=/sandbox \
      -e LAB_ROOT_DIR=/lab \
      -v "${UPSTREAM_ABS}:/upstream:ro" \
      -v "${LAB_ROOT}:/lab:ro" \
      -v "${SANDBOX_ABS}:/sandbox:rw" \
      ${env_masks[@]+"${env_masks[@]}"} \
      -w /lab \
      "${QA_NODE_IMAGE}" \
      node /lab/harness/verify-lab.mjs "$@" || rc=$?
  else
    local venv_cache_dir="${XDG_CACHE_HOME:-${HOME}/.cache}/hostgrid-lab-venv"
    local lock_hash
    lock_hash="$(sha256sum "${UPSTREAM_ABS}/server/uv.lock" | awk '{print $1}')"
    if [ ! -x "${venv_cache_dir}/env/bin/python" ] || [ "$(cat "${venv_cache_dir}/.lock_hash" 2>/dev/null || true)" != "${lock_hash}" ]; then
      mkdir -p "${venv_cache_dir}"
      chmod 0700 "${venv_cache_dir}"
      with_lab_lock docker run --rm --restart=no --init --cap-drop=ALL --security-opt=no-new-privileges:true \
        --cpus="${QA_CPU_LIMIT:-2.0}" --memory="${QA_MEM_LIMIT:-2g}" --pids-limit="${QA_PIDS_LIMIT:-256}" \
        --tmpfs /tmp:rw,nosuid,nodev,size=512m \
        -u "${DOCKER_UID}:${DOCKER_GID}" \
        -e HOME=/tmp -e UV_CACHE_DIR=/tmp/uv-cache -e UV_PROJECT_ENVIRONMENT=/venv-cache/env -e UV_LINK_MODE=copy \
        -v "${UPSTREAM_ABS}/server:/src:ro" \
        -v "${venv_cache_dir}:/venv-cache:rw" \
        "${QA_PYTHON_IMAGE}" bash -euo pipefail -c \
        'rm -rf /venv-cache/env && mkdir -p /tmp/srv && cp /src/pyproject.toml /src/uv.lock /tmp/srv/ && cp -r /src/app /tmp/srv/ && cd /tmp/srv && uv sync --frozen --no-dev --no-install-project -q' >/dev/null
      printf '%s\n' "${lock_hash}" > "${venv_cache_dir}/.lock_hash"
    fi
    with_lab_lock docker run --rm --restart=no --init --network none \
      --read-only \
      --tmpfs /tmp:rw,noexec,nosuid,nodev,size=128m \
      --cpus="${QA_CPU_LIMIT:-2.0}" \
      --memory="${QA_MEM_LIMIT:-2g}" \
      --pids-limit="${QA_PIDS_LIMIT:-256}" \
      --security-opt=no-new-privileges:true \
      --cap-drop=ALL \
      -u "${DOCKER_UID}:${DOCKER_GID}" \
      -e HOME=/tmp \
      -e PYTHONDONTWRITEBYTECODE=1 \
      -e NO_COLOR=1 \
      -e TERM=dumb \
      -e QA_MAX_CONCURRENT_CONTAINERS=1 \
      -e LAB_UPSTREAM_DIR=/upstream \
      -e LAB_SANDBOX_DIR=/sandbox \
      -e LAB_ROOT_DIR=/lab \
      -v "${UPSTREAM_ABS}:/upstream:ro" \
      -v "${LAB_ROOT}:/lab:ro" \
      -v "${SANDBOX_ABS}:/sandbox:rw" \
      -v "${venv_cache_dir}:/venv-cache:ro" \
      ${env_masks[@]+"${env_masks[@]}"} \
      -w /lab \
      "${QA_PYTHON_IMAGE}" \
      /venv-cache/env/bin/python /lab/harness/verify-lab.py "$@" || rc=$?
  fi
  after_sha="$(scenarios_fingerprint)"
  if [ "${before_sha}" != "${after_sha}" ]; then
    echo "ERROR: Zero-Footprint violation — scenarios/ checksum changed during run." >&2
    return 1
  fi
  return "${rc}"
}

# Parse global options before or after command
POSITIONAL=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    -q|--quiet) QUIET_MODE=1; shift ;;
    --json) JSON_MODE=1; QUIET_MODE=1; shift ;;
    --tail)
      [ "$#" -ge 2 ] || { [ "${JSON_MODE}" -eq 1 ] && emit_error_json 2 "cli" "--tail requires value"; exit 2; }
      TAIL_LINES="$2"; shift 2 ;;
    --log-dir)
      [ "$#" -ge 2 ] || { [ "${JSON_MODE}" -eq 1 ] && emit_error_json 2 "cli" "--log-dir requires value"; exit 2; }
      CUSTOM_LOG_DIR="$2"; shift 2 ;;
    *) POSITIONAL+=("$1"); shift ;;
  esac
done

CMD="${POSITIONAL[0]:-help}"
CMD_ARGS=("${POSITIONAL[@]:1}")

if ! [[ "${TAIL_LINES}" =~ ^[1-9][0-9]*$ ]]; then
  [ "${JSON_MODE}" -eq 1 ] && emit_error_json 2 "${CMD}" "Invalid --tail value: ${TAIL_LINES}" || echo "ERROR: --tail must be a positive integer (got '${TAIL_LINES}')." >&2
  exit 2
fi

dispatch() {
  case "${CMD}" in
    help|-h|--help)
      usage
      ;;
    sandbox)
      resolve_sandbox
      "${SCRIPT_DIR}/spawn-sandbox.sh" --dest "${SANDBOX_ABS}" "${CMD_ARGS[@]+"${CMD_ARGS[@]}"}"
      ;;
    scenario)
      [ "${#CMD_ARGS[@]}" -eq 1 ] && [ -n "${CMD_ARGS[0]}" ] || { echo "ERROR: scenario requires exactly 1 non-empty scenario name" >&2; return 2; }
      assert_rule_zero || return $?
      resolve_sandbox || return $?
      "${SCRIPT_DIR}/spawn-sandbox.sh" --dest "${SANDBOX_ABS}" --scenario "${CMD_ARGS[0]}" || return $?
      run_verifier --scenario "${CMD_ARGS[0]}"
      ;;
    all)
      [ "${#CMD_ARGS[@]}" -eq 0 ] || { echo "ERROR: all accepts no extra arguments" >&2; return 2; }
      assert_rule_zero || return $?
      resolve_sandbox || return $?
      "${SCRIPT_DIR}/spawn-sandbox.sh" --dest "${SANDBOX_ABS}" || return $?
      run_verifier --all
      ;;
    clean)
      [ "${#CMD_ARGS[@]}" -eq 0 ] || { echo "ERROR: clean accepts no extra arguments" >&2; return 2; }
      resolve_sandbox
      "${SCRIPT_DIR}/clean-sandbox.sh" --dest "${SANDBOX_ABS}"
      ;;
    *)
      echo "ERROR: Unknown command '${CMD}'." >&2
      return 2
      ;;
  esac
}

if [ "${CMD}" = "help" ] || [ "${CMD}" = "-h" ] || [ "${CMD}" = "--help" ]; then
  if [ "${JSON_MODE}" -eq 1 ]; then
    printf '{"schema_version":"1.0.0","tool":"%s","ok":true,"status":"PASS","command":"help","exit_code":0,"commands":["sandbox","scenario","all","clean","help"]}\n' "${LAB_NAME}"
    exit 0
  fi
  usage
  exit 0
fi

if [ "${QUIET_MODE}" -eq 0 ]; then
  dispatch
  exit $?
fi

TEMP_LOG_DIR=""
if [ -n "${CUSTOM_LOG_DIR}" ]; then
  if [[ "${CUSTOM_LOG_DIR}" != /* ]] || [[ "${CUSTOM_LOG_DIR}" == *".."* ]] || [ -L "${CUSTOM_LOG_DIR}" ] || [ "${CUSTOM_LOG_DIR}" = "/" ] || [ "${CUSTOM_LOG_DIR}" = "/tmp" ] || [ "${CUSTOM_LOG_DIR}" = "${HOME:-}" ] || [ "${CUSTOM_LOG_DIR}" = "${LAB_ROOT}" ] || [[ "${CUSTOM_LOG_DIR}" == "${LAB_ROOT}/"* ]] || [ "${CUSTOM_LOG_DIR}" = "${UPSTREAM_ABS}" ] || [[ "${CUSTOM_LOG_DIR}" == "${UPSTREAM_ABS}/"* ]]; then
    [ "${JSON_MODE}" -eq 1 ] && emit_error_json 2 "${CMD}" "Refusing unsafe --log-dir: ${CUSTOM_LOG_DIR}" || echo "ERROR: Refusing unsafe --log-dir: ${CUSTOM_LOG_DIR}" >&2
    exit 2
  fi
  umask 077
  mkdir -p "${CUSTOM_LOG_DIR}"
  chmod 0700 "${CUSTOM_LOG_DIR}"
  LOG_DIR="${CUSTOM_LOG_DIR}"
elif [ "${CMD}" = "clean" ]; then
  TEMP_LOG_DIR="$(mktemp -d "/tmp/${LAB_NAME}-clean.XXXXXX")"
  chmod 0700 "${TEMP_LOG_DIR}"
  LOG_DIR="${TEMP_LOG_DIR}"
else
  resolve_sandbox || { rc=$?; [ "${JSON_MODE}" -eq 1 ] && emit_error_json "${rc}" "${CMD}" "Invalid sandbox path"; exit "${rc}"; }
  mkdir -p "${SANDBOX_ABS}/.logs"
  chmod 0700 "${SANDBOX_ABS}/.logs"
  LOG_DIR="${SANDBOX_ABS}/.logs"
fi

LOG_FILE="${LOG_DIR}/${CMD}-$(date -u +'%Y%m%dT%H%M%SZ')-$$.log"
set +e
(
  set -euo pipefail
  NO_COLOR=1 TERM=dumb COMPOSE_ANSI=never dispatch
) >"${LOG_FILE}" 2>&1
RUN_RC=$?
set -e
chmod 0600 "${LOG_FILE}" 2>/dev/null || true

if [ "${RUN_RC}" -eq 0 ]; then
  RAW_SUMMARY="$(grep -E 'LAB_SUMMARY:|Cleaned sandbox|Sandbox already clean|Spawned ' "${LOG_FILE}" | tail -n 1 | strip_ansi || true)"
  [ -n "${RAW_SUMMARY}" ] || RAW_SUMMARY="${CMD} completed successfully"
  if [ -n "${TEMP_LOG_DIR}" ]; then
    rm -rf -- "${TEMP_LOG_DIR}"
    LOG_FILE=""
  fi
  if [ "${JSON_MODE}" -eq 1 ]; then
    ESC_CMD="$(json_escape "${CMD}")"
    ESC_SUM="$(json_escape "$(printf '%s' "${RAW_SUMMARY}" | cut -c1-240)")"
    if [ -n "${LOG_FILE}" ]; then
      ESC_LOG="$(json_escape "${LOG_FILE}")"
      printf '{"schema_version":"1.0.0","tool":"%s","ok":true,"status":"PASS","command":"%s","exit_code":0,"duration_seconds":%d,"summary":"%s","log_path":"%s"}\n' \
        "${LAB_NAME}" "${ESC_CMD}" "${SECONDS}" "${ESC_SUM}" "${ESC_LOG}"
    else
      printf '{"schema_version":"1.0.0","tool":"%s","ok":true,"status":"PASS","command":"%s","exit_code":0,"duration_seconds":%d,"summary":"%s"}\n' \
        "${LAB_NAME}" "${ESC_CMD}" "${SECONDS}" "${ESC_SUM}"
    fi
  else
    printf 'PASS %-16s (%ds) %s\n' "${CMD}" "${SECONDS}" "${RAW_SUMMARY}"
  fi
  exit 0
fi

RAW_TAIL="$(tail -n "${TAIL_LINES}" "${LOG_FILE}" | strip_ansi | cut -c1-3500)"
if [ "${JSON_MODE}" -eq 1 ]; then
  ESC_CMD="$(json_escape "${CMD}")"
  ESC_LOG="$(json_escape "${LOG_FILE}")"
  ESC_TAIL="$(json_escape "${RAW_TAIL}")"
  printf '{"schema_version":"1.0.0","tool":"%s","ok":false,"status":"FAIL","command":"%s","exit_code":%d,"duration_seconds":%d,"summary":"%s failed (exit %d)","log_path":"%s","tail":"%s"}\n' \
    "${LAB_NAME}" "${ESC_CMD}" "${RUN_RC}" "${SECONDS}" "${ESC_CMD}" "${RUN_RC}" "${ESC_LOG}" "${ESC_TAIL}"
else
  printf 'FAIL %-16s (exit=%d, duration=%ds, log=%s)\n%s\n' "${CMD}" "${RUN_RC}" "${SECONDS}" "${LOG_FILE}" "${RAW_TAIL}" >&2
fi
exit "${RUN_RC}"
