# Graph Report - app  (2026-12-31)

## Corpus Check
- cluster-only mode — file stats not available

## Summary
- 104 nodes · 144 edges · 9 communities (5 shown, 4 thin omitted)
- Extraction: 93% EXTRACTED · 7% INFERRED · 0% AMBIGUOUS · INFERRED: 10 edges (avg confidence: 0.76)
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `7c6a0050`
- Run `git rev-parse HEAD` and compare to check if the graph is stale.
- Run `graphify update .` after code changes (no API cost).

## Community Hubs (Navigation)
- dual-ux-bounded-json
- run-lab.sh
- secrets
- _sandbox-path-guard.sh
- hostgrid-lab.calm.json
- scenario_07_chaos_proxy_and_ha
- scenario_01_virgin

## God Nodes (most connected - your core abstractions)
1. `dispatch()` - 8 edges
2. `scenario_07_chaos_proxy_and_ha()` - 7 edges
3. `run-lab.sh script` - 7 edges
4. `scenario_05_ed25519_gzipbomb_ssrf()` - 6 edges
5. `dual-ux-bounded-json` - 6 edges
6. `rule-zero-isolation` - 6 edges
7. `zero-footprint-ro` - 6 edges
8. `run_verifier()` - 6 edges
9. `scenario_01_virgin()` - 5 edges
10. `resolve_sandbox()` - 5 edges

## Surprising Connections (you probably didn't know these)
- `dispatch()` --calls--> `clean-sandbox.sh script`  [EXTRACTED]
  harness/run-lab.sh → harness/clean-sandbox.sh
- `dispatch()` --calls--> `spawn-sandbox.sh script`  [EXTRACTED]
  harness/run-lab.sh → harness/spawn-sandbox.sh
- `resolve_sandbox()` --calls--> `resolve_and_validate_sandbox_dest()`  [EXTRACTED]
  harness/run-lab.sh → harness/_sandbox-path-guard.sh
- `clean-sandbox.sh script` --calls--> `resolve_and_validate_sandbox_dest()`  [EXTRACTED]
  harness/clean-sandbox.sh → harness/_sandbox-path-guard.sh
- `spawn-sandbox.sh script` --calls--> `resolve_and_validate_sandbox_dest()`  [EXTRACTED]
  harness/spawn-sandbox.sh → harness/_sandbox-path-guard.sh

## Import Cycles
- None detected.

## Communities (9 total, 4 thin omitted)

### Community 1 - "dual-ux-bounded-json"
Cohesion: 0.11
Nodes (19): controls, dual-ux-bounded-json, rule-zero-isolation, zero-footprint-ro, description, enabled, nodes, relationships (+11 more)

### Community 2 - "run-lab.sh"
Cohesion: 0.36
Nodes (12): assert_rule_zero(), dispatch(), emit_error_json(), json_escape(), LC_ALL, resolve_sandbox(), run_verifier(), scenarios_fingerprint() (+4 more)

### Community 3 - "secrets"
Cohesion: 0.17
Nodes (6): _fake_request(), scenario_02_nominal_worm(), scenario_03_xff_proto_multiworker(), scenario_04_worm_tamper_and_role(), scenario_05_ed25519_gzipbomb_ssrf(), scenario_06_session_ttl_and_mcp_poisoning()

### Community 4 - "_sandbox-path-guard.sh"
Cohesion: 0.33
Nodes (6): clean-sandbox.sh script, resolve_and_validate_sandbox_dest(), _sandbox-path-guard.sh script, spawn-sandbox.sh script, spawn_one(), validate_scenario_name()

### Community 5 - "hostgrid-lab.calm.json"
Cohesion: 0.25
Nodes (7): description, metadata, name, nodes, relationships, $schema, unique-id

## Knowledge Gaps
- **1 isolated node(s):** `LC_ALL`
  These have ≤1 connection - possible missing edges. (Counts symbols only; 57 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **4 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `controls` connect `dual-ux-bounded-json` to `hostgrid-lab.calm.json`?**
  _High betweenness centrality (0.048) - this node is a cross-community bridge._
- **What connects `LC_ALL` to the rest of the system?**
  _1 weakly-connected nodes found - possible missing edges._
- **Should `verify-lab.py` be split into smaller, more focused modules?**
  _Cohesion score 0.07142857142857142 - nodes in this community are weakly interconnected._
- **Should `dual-ux-bounded-json` be split into smaller, more focused modules?**
  _Cohesion score 0.10526315789473684 - nodes in this community are weakly interconnected._