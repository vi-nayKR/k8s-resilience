# Cloud-Native Kubernetes Resilience Suite

[![ci](https://github.com/vi-nayKR/k8s-resilience/actions/workflows/ci.yml/badge.svg)](https://github.com/vi-nayKR/k8s-resilience/actions/workflows/ci.yml)

A Kubernetes reliability and policy-as-code suite in Go and Bash. It deploys a probe-aware Go service across a 3-node `kind` cluster, enforces Conftest/Rego admission guardrails on Kustomize manifests, and runs 7 automated failure-injection and recovery game days.

## Architecture & Guardrails

```text
curl 127.0.0.1:18080 ──▶ kind control-plane :30080 (NodePort) ──▶ Service reliability-demo :80
                                                                        ├── Pod :8080 (worker 1)
                                                                        ├── Pod :8080 (worker 2)
                                                                        └── Pod :8080 (worker 1/2)
```

- **Probe-aware Go service ([`cmd/reliability-demo`](cmd/reliability-demo))**: Exposes distinct `/`, `/startupz`, `/readyz`, and `/livez` handlers, a `prestop` endpoint-withdrawal delay, and graceful `SIGTERM` draining.
- **Hardened Kustomize manifests ([`k8s/base`](k8s/base), [`k8s/overlays/kind`](k8s/overlays/kind))**: 3 replicas, `RollingUpdate` (`maxUnavailable: 0`, `maxSurge: 1`), `PodDisruptionBudget` (`minAvailable: 2`), restricted Pod Security Standard (non-root, read-only rootfs, `RuntimeDefault` seccomp, `drop: ALL`), and default-deny `NetworkPolicy`.
- **Policy-as-code ([`policy/reliability.rego`](policy/reliability.rego))**: Conftest/Rego rules requiring probes, CPU/memory requests and limits, safe rollout strategy, PDB floor, and non-`:latest` images, verified against [`scenarios/unsafe-deployment`](scenarios/unsafe-deployment).

## Game Days (7 Automated Scenarios)

Each script in [`gamedays/`](gamedays) injects a fault, asserts the exact failure symptom while existing replicas continue serving, executes recovery, and records runtime evidence.

| Scenario | Injected Fault | Safety Control Verified | Recovery |
| --- | --- | --- | --- |
| Blue/green cutover | Green ready with no traffic | Explicit track selector & pre-cutover check | Switch selector back to blue |
| Readiness rollout | `/readyz` returns `503` (`/livez` stays `200`) | Readiness probe + `maxUnavailable: 0` | `kubectl rollout undo` |
| Bad image | Nonexistent image (`ErrImageNeverPull`) | Immutable active ReplicaSet + surge rollout | `kubectl rollout undo` |
| Bad config | Invalid env config crash on startup | Startup check + safe rollout strategy | `kubectl rollout undo` |
| DNS dependency | Unresolvable dependency (`dependency_unavailable`) | Dependency-aware readiness + `maxUnavailable: 0` | `kubectl rollout undo` |
| Memory limit | Allocation exceeds limit (`OOMKilled`) | Container memory limit + safe rollout strategy | `kubectl rollout undo` |
| Worker drain | Voluntary `kubectl drain` on worker node | 3 replicas, PDB `minAvailable: 2`, topology spread | Reschedule, probe, uncordon |

## Quick Start

Requirements: Go 1.27+, Docker, `kind`, `kubectl`, `kubeconform`, `conftest`, `gitleaks`, `curl`, and `jq`.

```bash
./scripts/validate.sh              # go test/vet, kubeconform (1.36), conftest, gitleaks
./scripts/cluster-up.sh            # create 3-node kind cluster (loopback :18080)
KEEP_CLUSTER=1 ./scripts/ci-gameday.sh   # build, deploy, and run all 7 game days
kind delete cluster --name reliability-gamedays
```

Or via `Makefile`: `make validate`, `make cluster`, `make gameday`, `make clean`.

## Repository Structure

```text
cmd/         Go service with startup/readiness/liveness probes and graceful drain
k8s/         Base Deployment, Service, PDB, NetworkPolicy, blue/green, and kind overlay
policy/      Conftest/Rego reliability and security guardrails
gamedays/    7 automated failure-injection and recovery scripts
scenarios/   Broken-readiness overlay and intentionally unsafe deployment fixture
scripts/     CI tool setup, static validation, cluster lifecycle, and game-day runner
runbooks/    6 incident diagnosis and mitigation runbooks
postmortems/ Template and completed worker-drain postmortem
gitops/      Argo CD Application reference manifest
docs/        Architecture, objectives, security, game-day design, and lab boundaries
```

## Documentation & Scope

See [Architecture](docs/ARCHITECTURE.md), [Objectives](docs/OBJECTIVES.md), [Security](docs/SECURITY.md), and [Limitations](docs/LIMITATIONS.md). All exercises run against an ephemeral 3-node local `kind` cluster (single Docker host; default CNI does not enforce `NetworkPolicy`) to verify Kubernetes control behavior rather than production cluster uptime.
