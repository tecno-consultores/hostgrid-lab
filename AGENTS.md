# SPDX-License-Identifier: MIT
<!-- QA-11X Enterprise Governance -->

# 🤖 AI Agent Directives & Technical Governance — `hostgrid-lab`

<!-- QA_11X_MCP_CONNECTOR_START -->
## 🤖 QA 11X Thin-Repo Connector (`@sinfallas/mcp-qa-11x`)

Project `hostgrid-lab` enforces **Enterprise QA-11X** (`bash-scripts`, `python`). Do NOT duplicate global skills/rules in `.agents/`.

- **Language:** Reply in user's prompt language; commits/human docs match `README.md`/`CHANGELOG.md` (EN).
- **Tier & Routing (`qa-11x-architect` + MCP `qa-11x`):** Announce `[QA-11X | Tier: enterprise | Path: <DOCS_ONLY|MICRO_CHANGE|FULL_11X>]` (`.qa-11x.json` v3).
- **Gates:** (1) **Rule Zero** — serialized non-root ephemeral Docker (`QA_MAX_CONCURRENT_CONTAINERS=1`, `--rm --restart=no --network none`); (2) **Zero-Footprint** — `../HostGrid` strictly `:ro`, immutable `scenarios/` SHA-256 unchanged; (3) **`QA-GIT-GATE-01`** — `validate_calm_architecture`, `certify_11x_gate`, `clean_workspace_11x`, local commit only (NEVER auto-`git push`).
<!-- QA_11X_MCP_CONNECTOR_END -->

## Ground-Truth Lab Invariants (`hostgrid-lab` v1.1.0)

- **Target:** Sibling repository `../HostGrid` (`v0.3.3+`), mounted strictly `:ro` with `.env*` masked via `/dev/null` and `SEC-01` `<= 0600` permission check.
- **Dual-UX:** `./harness/run-lab.sh [--json|-q|--tail N|--log-dir dir] <all|scenario <name>|sandbox|clean|help>` emitting ANSI-free JSON (`<= 2 KB` PASS / `<= 8 KB` FAIL).
