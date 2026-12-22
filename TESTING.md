# Testing — `hostgrid-lab`

Rule Zero (`QA_MAX_CONCURRENT_CONTAINERS=1`), `:ro` upstream mount, non-root `--read-only --cap-drop=ALL`, zero `/var/run/docker.sock`, Dual-UX `--json`.
