<!-- SPDX-License-Identifier: MIT -->
<!-- Copyright (C) 2026 Tecno Consultores -->

# Security — `hostgrid-lab`

- **Zero Secrets (`SEC-06`):** All fixtures use synthetic `FAKE_TEST_ONLY_*` placeholders; zero production credentials, private keys, or internal IPs exist in this repository.
- **Secret Hygiene Gate (`SEC-01`):** `harness/run-lab.sh` fails closed before launching Docker if any non-template `.env*` file in `../HostGrid` is a symlink, directory, or has permissions wider than `0600`, and masks secret files with `/dev/null:ro`.
- **Hardened Containment:** Ephemeral containers run non-root (`-u "$(id -u):$(id -g)"`) with `--read-only`, `--cap-drop=ALL`, `--security-opt=no-new-privileges:true`, `--network none`, and zero `/var/run/docker.sock` mounts.
- **Vulnerability Disclosure:** Report security issues via GitHub Security Advisories on `tecno-consultores/hostgrid-lab`.
