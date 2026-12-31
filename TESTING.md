<!-- SPDX-License-Identifier: MIT -->
<!-- Copyright (C) 2026 Tecno Consultores -->

# Testing — `hostgrid-lab`

All tests execute strictly under **QA-11X Rule Zero** (`QA_MAX_CONCURRENT_CONTAINERS=1`, non-root ephemeral Docker, `--read-only --cap-drop=ALL --network none`, zero `/var/run/docker.sock`):

```bash
# Static analysis (ruff, bandit, shellcheck)
make qa-lint

# Harness CLI & Rule Zero security tests (BATS)
make qa-bats

# Full 7-scenario Ground-Truth suite against ../HostGrid (:ro)
./harness/run-lab.sh --json all && ./harness/run-lab.sh --json clean
```

- **Zero-Footprint Proof:** `run-lab.sh` computes pre- and post-execution SHA-256 fingerprints across `scenarios/` and mounts `../HostGrid` read-only (`:ro`).
- **Dual-UX Output:** `--json` emits minified JSON (`<= 2 KB` PASS, `<= 8 KB` FAIL, zero ANSI escapes) with exit codes `0=PASS`, `1=FAIL`, `2=CLI/Rule-Zero`.
