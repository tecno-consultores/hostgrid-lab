#!/usr/bin/env bats
# SPDX-License-Identifier: MIT
# Offline Rule Zero self-tests for hostgrid-lab harness scripts.

@test "run-lab.sh help --json returns compact valid JSON with exit 0" {
  run ./harness/run-lab.sh --json help
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.ok == true and .tool == "hostgrid-lab" and .command == "help"'
  [ "$(printf '%s' "$output" | wc -c)" -le 2048 ]
}

@test "run-lab.sh enforces Rule Zero concurrency and pinned @sha256 image" {
  run env QA_MAX_CONCURRENT_CONTAINERS=2 ./harness/run-lab.sh --json all
  [ "$status" -eq 2 ]
  echo "$output" | jq -e '.ok == false and .exit_code == 2'

  run env QA_PYTHON_IMAGE="python:latest" ./harness/run-lab.sh --json all
  [ "$status" -eq 2 ]
  echo "$output" | jq -e '.ok == false and .exit_code == 2'
}

@test "run-lab.sh rejects unsafe --log-dir and invalid --tail fail-closed" {
  run ./harness/run-lab.sh --json --log-dir /tmp all
  [ "$status" -eq 2 ]
  echo "$output" | jq -e '.ok == false and .exit_code == 2'

  run ./harness/run-lab.sh --json --tail abc all
  [ "$status" -eq 2 ]
  echo "$output" | jq -e '.ok == false and .exit_code == 2'
}

@test "sandbox and clean Dual-UX --json preserve immutable scenarios/" {
  local sb="/tmp/hostgrid-lab-bats-$$"
  run env SANDBOX_DIR="$sb" ./harness/run-lab.sh --json sandbox
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.ok == true and .command == "sandbox"'
  [ -f "$sb/01-virgin-bootstrap-and-rbac/expected-findings.json" ]
  [ -f "$sb/07-socketless-chaos-proxy-and-ha-contracts/expected-findings.json" ]

  run env SANDBOX_DIR="$sb" ./harness/run-lab.sh --json clean
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.ok == true and .command == "clean"'
  [ ! -e "$sb" ]
}
