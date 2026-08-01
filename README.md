# Observability Practical Lab

[![Open in GitHub Codespaces](https://github.com/codespaces/badge.svg)](https://codespaces.new/Ali-Shaikh/observability-practical-lab?quickstart=1)

Practise observability on a system that is genuinely misbehaving. Prometheus, Grafana, Loki and Alloy run against a small purpose-built application you can break on demand, so you can find the fault, write the alert, and prove it fires.

The lab is free and open source under the [MIT licence](LICENSE). It runs on your own machine or in GitHub Codespaces, with no accounts, no session timers and no fees.

**This is an early alpha.** The wrapper, the safety contract and the workspace exist. The stack, the incidents and the exercises are still landing.

## Quick start

```bash
git clone https://github.com/Ali-Shaikh/observability-practical-lab.git
cd observability-practical-lab
./lab doctor
./lab up
./lab status
```

On Windows PowerShell, use `.\lab.ps1` in place of `./lab`:

```powershell
.\lab.ps1 doctor
.\lab.ps1 up
.\lab.ps1 status
```

## Safety model

This lab runs on your own Docker daemon, so it is careful about what it touches.

- Every resource the lab creates carries the label `cloudsprocket.lab=observability`.
- `./lab reset` removes resources **only** by that label. Nothing else on your daemon is touched.
- Shared upstream images and the BuildKit cache are treated as dependencies and left alone, so a reset does not cost you a re-pull.
- Published ports bind to `127.0.0.1` only, inside the reserved range **8300-8399**, so nothing is exposed to your network.
- The docs never ask you to run a bare `docker system prune`.

The `opl-` name prefix is a convenience, never the ownership test. If a resource is not labelled, the lab will not remove it.

## Commands

| Command | What it does |
|---|---|
| `up` | Prepare the labelled network for the lab |
| `down` | Stop and remove labelled lab containers only |
| `reset` | Recreate the clean baseline using label-only cleanup |
| `status` | Show lab containers and labelled image sizes |
| `doctor` | Check Docker, Compose, disk and ports |
| `version` | Print the lab version |
| `help` | Show the command list |

Reserved and arriving in later alphas: `check <exercise>`, `incident <name>`, `incidents`, `resolve`.

## Requirements and cost

Docker Engine or Docker Desktop with the Compose v2 plugin, plus a terminal. Nothing else needs installing; the stack runs in containers.

In the browser, a GitHub account is enough. Personal accounts include a free monthly Codespaces allowance of 120 core-hours and 15 GB of storage, which is roughly 60 hours on the default two-core machine. Stop the Codespace when you finish a session so it does not idle the allowance away.

## Affiliation

Prometheus is a project of the Cloud Native Computing Foundation. Grafana, Loki and Alloy are trademarks of Raintank, Inc. dba Grafana Labs. This project is not affiliated with or endorsed by any of them.

## Licence

MIT. See [LICENSE](LICENSE).
