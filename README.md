# Cloud-Native Kubernetes Resilience Suite

[![ci](https://github.com/vi-nayKR/k8s-resilience/actions/workflows/ci.yml/badge.svg)](https://github.com/vi-nayKR/k8s-resilience/actions/workflows/ci.yml)

A Kubernetes reliability and policy-as-code suite in Go and Bash. It runs a hardened, probe-aware Go service (`FROM scratch`) on a 3-node `kind` cluster (`kindest/node:v1.36.1`), enforces **19 Conftest/Rego `deny` rules offline in CI** on rendered Kustomize manifests (alongside in-cluster `restricted` Pod Security Admission on `Namespace/reliability-lab`, with no live OPA Gatekeeper or Kyverno webhook), and verifies recovery across **7 automated failure-injection game days**.

## Standout Engineering Story: Fixing the Worker-Drain `503` Race

In CI run [`32758837121`](https://github.com/vi-nayKR/k8s-resilience/actions/runs/32758837121) (`2026-08-24`), `kubectl drain` evicted pods while `PodDisruptionBudget` (`minAvailable: 2`) preserved `3` Ready replicas, yet the bounded `250 ms` `/readyz` probe recorded **`1` `503` failure (`17:54:02 UTC`)** because `SIGTERM` immediately set `draining=true` before `kube-proxy` withdrew the terminating pod's endpoint. Commit `732febf` added `/reliability-demo prestop` (`PRESTOP_DELAY_SECONDS=5`s before `SIGTERM`—required because `FROM scratch` has no shell/`sleep`), followed by `SHUTDOWN_DELAY_SECONDS=3`s drain and `10s` `http.Server.Shutdown` within `terminationGracePeriodSeconds: 20` (`5s + 3s + 10s = 18s`). In accepted CI run [`32759520522`](https://github.com/vi-nayKR/k8s-resilience/actions/runs/32759520522), all 7 game days passed with **`0` failed probes across the bounded `250 ms` drain probe window** (and `20/20` green requests in blue/green cutover). See [the postmortem](postmortems/2026-08-24-worker-drain-endpoint-race.md) and [evidence summary](evidence/README.md).

## Architecture & Graceful Drain

```mermaid
flowchart LR
  subgraph RequestPath["Request Path"]
    C["curl 127.0.0.1:18080"] --> NP["kind NodePort :30080"]
    NP --> SVC["Service reliability-demo :80"]
    SVC --> P["Pods :8080<br/>/ | /startupz | /readyz | /livez"]
  end

  subgraph GracefulDrain["Graceful Drain Flow (terminationGracePeriodSeconds: 20)"]
    DR["kubectl drain + PDB minAvailable: 2"] --> TERM["Pod Terminating"]
    TERM --> EP["Parallel: EndpointSlice / kube-proxy removal"]
    TERM --> PS["Parallel: preStop /reliability-demo prestop (5s)"]
    PS --> SIG["SIGTERM"]
    SIG --> RDY["/readyz 503 ('draining') + 3s SHUTDOWN_DELAY_SECONDS"]
    RDY --> SD["http.Server.Shutdown (10s timeout)"]
  end
```

- **Probe-aware Go service ([`cmd/reliability-demo`](cmd/reliability-demo))**: Static `CGO_ENABLED=0` binary (`FROM scratch`, UID/GID `65532`) serving `/`, `/startupz`, `/readyz` (with optional `750ms` dependency check), `/livez`, `prestop` mode, and `SIGTERM` draining.
- **Hardened Kustomize manifests ([`k8s/base`](k8s/base), [`k8s/overlays/kind`](k8s/overlays/kind))**: `3` replicas, `RollingUpdate` (`maxUnavailable: 0`, `maxSurge: 1`), `PodDisruptionBudget` (`minAvailable: 2`), `restricted` Pod Security Admission (`runAsNonRoot`, `readOnlyRootFilesystem`, `RuntimeDefault` seccomp, `drop: ALL`), and default-deny `NetworkPolicy` manifests.
- **Offline CI policy-as-code ([`policy/reliability.rego`](policy/reliability.rego))**: `19` Conftest/Rego `deny` rules executed offline in CI (`conftest test`) against rendered manifests and verified against [`scenarios/unsafe-deployment`](scenarios/unsafe-deployment).

## Game Days (7 Automated Scenarios)

Each script in [`gamedays/`](gamedays) injects a fault, asserts that active replicas continue serving, executes recovery, and writes evidence.

| Script | Injected Fault | Kubernetes Mechanisms Verified | Expected Outcome |
| --- | --- | --- | --- |
| [`blue-green-cutover.sh`](gamedays/blue-green-cutover.sh) | Deploy green track with zero traffic | Explicit `reliability.track` Service selector | `20/20` green responses on cutover; clean rollback to `blue` |
| [`readiness-rollout.sh`](gamedays/readiness-rollout.sh) | `FORCE_NOT_READY=true` (`/readyz` `503`, `/livez` `200`) | Readiness probe + `maxUnavailable: 0`, `maxSurge: 1` | Rollout halts; `3` Ready blue pods serve; `rollout undo` recovers |
| [`bad-image-rollout.sh`](gamedays/bad-image-rollout.sh) | Unavailable image (`reliability-demo:missing`) | `ErrImageNeverPull` + immutable active ReplicaSet | Surge pod blocked; `3` Ready pods serve; `rollout undo` recovers |
| [`bad-config-rollout.sh`](gamedays/bad-config-rollout.sh) | Invalid `STARTUP_DELAY_SECONDS=invalid` | Startup config validation + `maxUnavailable: 0` | Bad pod restarts; `3` Ready pods serve; `rollout undo` recovers |
| [`dns-dependency-rollout.sh`](gamedays/dns-dependency-rollout.sh) | Unresolvable `READINESS_DEPENDENCY_URL` | `750ms` dependency check (`503 dependency_unavailable`) | Rollout halts; `3` Ready pods serve; `rollout undo` recovers |
| [`oom-rollout.sh`](gamedays/oom-rollout.sh) | `ALLOCATE_MIB=256` above `64Mi` limit | Container memory limit (`OOMKilled`) + `maxUnavailable: 0` | Surge pod `OOMKilled`; `3` Ready pods serve; `rollout undo` recovers |
| [`node-drain.sh`](gamedays/node-drain.sh) | Voluntary `kubectl drain` on worker node | PDB `minAvailable: 2`, `5s preStop` + `3s` drain, topology spread | `0` failed `250 ms` probes during drain; `3` Ready pods & uncordoned |

## Quick Start & Requirements

Versions match [`go.mod`](go.mod), [`.github/workflows/ci.yml`](.github/workflows/ci.yml), and [`scripts/install-ci-tools.sh`](scripts/install-ci-tools.sh):

- **Static validation (`./scripts/validate.sh`)**: `Go 1.27.0`, `kubectl 1.36.4`, `kubeconform 0.8.0` (validating Kubernetes `1.36.0` schemas), `conftest 0.69.0`, `gitleaks 8.30.1`, plus optional `shellcheck` and `yamllint`.
- **`kind` runtime (`./scripts/cluster-up.sh` or `./scripts/ci-gameday.sh`)**: `Docker`, `kind 0.32.0` (`kindest/node:v1.36.1`), `kubectl 1.36.4`, `curl`, and `jq`.

```bash
# 1. Run unit/race tests, vet, schema, Conftest/Rego, and secret checks
./scripts/validate.sh

# 2. Choose ONE cluster workflow (ci-gameday.sh refuses to overwrite an existing cluster):
# Option A: Provision cluster for manual inspection or individual ./gamedays/*.sh scripts
./scripts/cluster-up.sh
# Option B: Create a fresh cluster, build/load image, and run all 7 game days end-to-end
KEEP_CLUSTER=1 ./scripts/ci-gameday.sh

# 3. Tear down the local kind cluster when done
kind delete cluster --name reliability-gamedays
```

`Makefile` targets wrap these independently (`make validate`, `make cluster` or `make gameday`—do not run both sequentially—and `make clean`).

## Repository Structure

```text
cmd/         Go service with /startupz, /readyz, /livez, prestop mode, and graceful drain
k8s/         Base Deployment, Service, PDB, NetworkPolicy, blue/green, and kind overlay
policy/      19 Conftest/Rego CI reliability and security deny rules
gamedays/    7 automated failure-injection and recovery scripts
scenarios/   Broken-readiness overlay and intentionally unsafe deployment fixture
scripts/     CI tool setup, static validation, cluster lifecycle, and game-day runner
runbooks/    6 incident diagnosis and mitigation runbooks
postmortems/ Template and completed worker-drain postmortem
gitops/      Argo CD Application reference manifest
docs/        Architecture, objectives, security, limitations, and interview walkthrough
```

## Documentation & Scope

See [Architecture](docs/ARCHITECTURE.md), [Objectives](docs/OBJECTIVES.md), [Security](docs/SECURITY.md), [Limitations](docs/LIMITATIONS.md), and [Interview Walkthrough](docs/INTERVIEW_WALKTHROUGH.md).

> **Lab Scope Note**: All runtime tests run on an ephemeral 3-node `kind` cluster (`kindest/node:v1.36.1`) on a single AMD64 Docker host using bounded synthetic checks rather than production SLA/uptime claims. `kind`'s default `kindnet` CNI does **not** enforce `NetworkPolicy`; the checked-in `NetworkPolicy` manifests express policy intent and pass static schema validation only.
