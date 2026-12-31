<!-- SPDX-License-Identifier: MIT -->
<!-- Copyright (C) 2026 Tecno Consultores -->

# `hostgrid-lab` — QA-11X Ground-Truth Laboratory (`v1.1.0`)

Independent Zero-Footprint laboratory for [`HostGrid`](https://github.com/tecno-consultores/HostGrid) (`../HostGrid`, mounted strictly `:ro`).

```bash
./harness/run-lab.sh --json all
./harness/run-lab.sh --json clean
```

## Scenarios (7)

1. `01-virgin-bootstrap-and-rbac` — Production OSHP headers, `401` enforcement, disabled OpenAPI docs, and Launchpad-only Linux packaging contract (`v0.3.3`).
2. `02-nominal-agent-enrollment-and-worm` — Acyclic CVE ecosystem leaf + HMAC-SHA256 WORM chain verification (`SEG-11`).
3. `03-degraded-xff-proto-and-multiworker-trap` — Rightmost untrusted XFF hop + multi-worker/memory fail-fast (`SEG-10`/`ARQ-03`).
4. `04-degraded-worm-hmac-tamper-trap` — Direct DB WORM tamper detection + `NOSUPERUSER NOBYPASSRLS` role bootstrap (`SEG-11`).
5. `05-degraded-ed25519-gzipbomb-and-ssrf-trap` — Ed25519 fail-closed without PUBKEY, gzip-bomb decompression cap, CGNAT/IMDS SSRF (`SEG-12`/`SEG-13`).
6. `06-degraded-session-ttl-and-mcp-poisoning` — Absolute session `sat` TTL, Mode 1 (`$0`) MCP Tool-Poisoning, zero `docker.sock` (`SEG-02`/`SEG-03`/`SEG-14`/`SEG-18`).
7. `07-socketless-chaos-proxy-and-ha-contracts` — Socketless chaos-proxy (`0 docker.sock`), non-blocking `SyslogSiemSink`, `180s` upload timeout parity (`ARQ-01`/`ARQ-08`/`ARQ-12`).

## QA-11X Rule Zero Guarantees

- Serialized non-root ephemeral Docker (`QA_MAX_CONCURRENT_CONTAINERS=1`, `flock`, `--read-only --cap-drop=ALL --security-opt=no-new-privileges:true --network none`).
- Pinned digest container runtime (`sinfallas/base-python-uv:3.15@sha256:...`).
- Upstream `../HostGrid` mounted strictly read-only (`:ro`), with `.env*` masked (`SEC-01`, mode `<= 0600`) and pre/post `scenarios/` SHA-256 Zero-Footprint verification.
- Dual-UX CLI (`--json`, `-q/--quiet`, `--tail`, `--log-dir`, exit codes `0=PASS | 1=FAIL | 2=CLI/Rule-Zero`).
- BATS harness contract suite (`tests/harness.bats`), FINOS CALM 1.2 model (`architecture/hostgrid-lab.calm.json`), and `Makefile` Rule Zero targets (`qa-lint`, `qa-bats`, `qa-ci`, `qa-all`).
