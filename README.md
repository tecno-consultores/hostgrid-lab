# `hostgrid-lab` — QA-11X Ground-Truth Laboratory

Independent Zero-Footprint laboratory for `HostGrid` (`../HostGrid`).

```bash
./harness/run-lab.sh --json all
./harness/run-lab.sh clean
```

## Scenarios (7)
1. `01-virgin-bootstrap-and-rbac` — Production OSHP headers, 401 enforcement, disabled OpenAPI docs.
2. `02-nominal-agent-enrollment-and-worm` — Acyclic CVE ecosystem leaf + HMAC-SHA256 WORM chain verification (`SEG-11`).
3. `03-degraded-xff-proto-and-multiworker-trap` — Rightmost untrusted XFF hop + multi-worker/memory fail-fast (`SEG-10`/`ARQ-03`).
4. `04-degraded-worm-hmac-tamper-trap` — Direct DB WORM tamper detection + `NOSUPERUSER NOBYPASSRLS` role bootstrap (`SEG-11`).
5. `05-degraded-ed25519-gzipbomb-and-ssrf-trap` — Ed25519 fail-closed without PUBKEY, gzip-bomb decompression cap, CGNAT/IMDS SSRF (`SEG-12`/`SEG-13`).
6. `06-degraded-session-ttl-and-mcp-poisoning` — Absolute session `sat` TTL, Mode 1 (`$0`) MCP Tool-Poisoning, zero `docker.sock` (`SEG-02`/`SEG-03`/`SEG-14`/`SEG-18`).
7. `07-socketless-chaos-proxy-and-ha-contracts` — Socketless chaos-proxy (`0 docker.sock`), non-blocking `SyslogSiemSink`, `180s` upload timeout parity (`ARQ-01`/`ARQ-08`/`ARQ-12`).
