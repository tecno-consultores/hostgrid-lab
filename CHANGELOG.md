# Changelog — `hostgrid-lab`

All notable changes to **hostgrid-lab** are documented in this file (Keep a Changelog / SemVer).

## [Unreleased]

## [1.1.0] - 2026-12-31

### Added
- Upgraded `.qa-11x.json` to QA-11X v3.30 Enterprise (`schemaVersion: 3`, `tierConfirmedByUser: true`, `roadmapPolicy: "living"`), added Thin-Repo `AGENTS.md` connector, `ROADMAP.md`, and offline Rule Zero BATS harness self-test suite (`tests/harness.bats`) with serialized `Makefile` targets (`qa-lint`, `qa-bats`, `qa-ci`, `qa-all`).
- Added HostGrid `v0.3.3` Launchpad-only Linux packaging regression verification in Scenario 06 (`harness/verify-lab.py`), asserting absence of local `.deb`/`.rpm` builders (`tools-packaging/build_linux_packages.sh`, `deploy/Dockerfile.packager`, `package-linux:` Makefile target).
- Added runtime pre/post Zero-Footprint SHA-256 verification on `scenarios/`, host `UID != 0` guard, UID-scoped `flock` serialization, strict `--tail` / `--log-dir` validation, `umask 077` `0600` logs, and `LC_ALL=C` bounded JSON output in `harness/run-lab.sh`.

### Fixed
- Fixed FINOS CALM 1.2 control bindings (`enabled`, `nodes`, `relationships`) and added `dual-ux-bounded-json` control in `architecture/hostgrid-lab.calm.json` (`4` nodes / `3` relationships / `3` controls).
- Updated pinned `QA_PYTHON_IMAGE` digest in `harness/run-lab.sh` and `Makefile`, guarded empty `env_masks` array expansion under `set -u`, and hardened JSON manifest parsing in `harness/verify-lab.py`.

## [1.0.0] - 2026-12-22
- Initial Ground-Truth laboratory with 7 scenarios (`01..07`), socketless chaos proxy, FINOS CALM 1.2 model, and Dual-UX `--json` runner.
