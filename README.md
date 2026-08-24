# Kubernetes Reliability Game Days

[![ci](https://github.com/vi-nayKR/kubernetes-reliability-gamedays/actions/workflows/ci.yml/badge.svg)](https://github.com/vi-nayKR/kubernetes-reliability-gamedays/actions/workflows/ci.yml)

A reproducible Kubernetes operations lab for diagnosing unsafe change and disruption. It builds a small Go service, deploys three restricted pods to a three-node kind cluster, runs a blue/green cutover, injects readiness, image, configuration, DNS-dependency and memory failures, drains a worker while probing the service, rolls back, and uploads the resulting evidence.

This repository is deliberately narrow: it tests whether Kubernetes controls behave as described. It does not call an ephemeral local cluster “production,” “highly available,” or equivalent to EKS/GKE ownership.

## What the pipeline proves

On a successful public AMD64 Linux CI run, the workflow proves that:

- Go race tests and vet pass;
- Kustomize output conforms to Kubernetes 1.36 schemas;
- policy-as-code requires probes, resources, restricted security settings, safe rolling updates and a meaningful PodDisruptionBudget;
- an intentionally unsafe fixture is rejected by policy;
- a green Deployment can be verified before traffic, selected explicitly, sampled, and rolled back to blue;
- a bad-readiness rollout stalls while three existing replicas keep serving, then recovers through rollback;
- a nonexistent image produces an observed `ErrImageNeverPull` failure under the lab's `Never` policy while existing replicas keep serving, then recovers through rollback;
- invalid configuration produces a restart with a causal previous log while existing replicas keep serving;
- an unresolvable dependency produces an observed `dependency_unavailable` readiness body while existing replicas keep serving;
- allocation above the container memory limit produces an observed `OOMKilled` termination while existing replicas keep serving;
- one worker can be drained under the PDB without a failed bounded NodePort probe in that exercise;
- final pod, event, PDB and node state is retained as a short-lived CI artifact.

Reference evidence: [successful run `32759520522`](https://github.com/vi-nayKR/kubernetes-reliability-gamedays/actions/runs/32759520522), commit `732febf`, executed 2026-08-24. The [worker-drain postmortem](postmortems/2026-08-24-worker-drain-endpoint-race.md) records the failed predecessor, diagnosis, correction, and bounded evidence limits.

## Request and control flow

```text
curl 127.0.0.1:18080
          │
          ▼
kind control-plane :30080 (NodePort / kube-proxy)
          │
          ▼
Service reliability-demo :80
          │
          ├── Pod app :8080 ── worker 1
          ├── Pod app :8080 ── worker 2
          └── Pod app :8080 ── worker 1 or 2

Deployment controller ── rolling update, maxUnavailable=0, maxSurge=1
PDB                  ── minAvailable=2 during voluntary disruption
startup/readiness/liveness probes have distinct application semantics
```

See [architecture](docs/ARCHITECTURE.md) for the controller and failure paths.

## Quick start

Requirements: Docker, kind, kubectl, curl, jq, Go 1.27, kubeconform and Conftest. CI installs checksum-verified Linux/AMD64 versions. The kind node image is pinned to its digest and supports both AMD64 and ARM64 hosts.

```bash
./scripts/validate.sh
./scripts/cluster-up.sh
KEEP_CLUSTER=1 ./scripts/ci-gameday.sh
kind delete cluster --name reliability-gamedays
```

`cluster-up.sh` refuses to replace an existing cluster. Port `18080` binds only to loopback.

## Failure exercises

| Exercise | Injected symptom | Safety control | Recovery |
| --- | --- | --- | --- |
| Blue/green cutover | Green reaches Ready but initially receives no Service traffic | explicit track selector and pre-cutover verification | selector switch back to blue |
| Readiness rollout | New replica returns 503 from `/readyz` while `/livez` remains healthy | readiness probe plus `maxUnavailable: 0` | `kubectl rollout undo` |
| Bad image | New replica enters `ErrImageNeverPull` (`Never` policy) | immutable existing ReplicaSet plus safe rolling strategy | `kubectl rollout undo` |
| Bad config | New replica exits with a bounded configuration error and restarts | startup behavior plus safe rolling strategy | `kubectl rollout undo` |
| DNS dependency | New replica cannot resolve its readiness dependency | distinct readiness semantics plus safe rolling strategy | `kubectl rollout undo` |
| Memory limit | New replica is terminated as `OOMKilled` | memory limit plus safe rolling strategy | `kubectl rollout undo` |
| Worker drain | Voluntary eviction of a worker hosting an app pod | three replicas, PDB `minAvailable: 2`, topology spreading | reschedule, health verification, uncordon |

Each script validates an observable symptom before applying recovery; a command merely returning zero is not treated as enough evidence.

## Versions and supply-chain boundary

- kind `v0.32.0`, checksum pinned;
- kind node Kubernetes `v1.36.1`, digest pinned;
- kubectl `v1.36.4`, checksum pinned;
- kubeconform `v0.8.0`, checksum pinned;
- Conftest `v0.69.0`, checksum pinned;
- Gitleaks `v8.30.1`, checksum pinned;
- Go builder `1.27.0-alpine3.23`, digest pinned;
- GitHub Actions referenced by commit SHA.

Version pinning improves reproducibility but does not establish artifact provenance by itself. See [security](docs/SECURITY.md).

## Repository map

```text
cmd/                 probe-aware Go service
kind/                three-node cluster and loopback NodePort mapping
k8s/base/            Deployment, Service, PDB, Namespace and NetworkPolicies
k8s/overlays/kind/   kind-only NodePort exposure
gitops/              Argo CD desired-state example; not installed in CI
policy/              Conftest reliability/security controls
gamedays/            symptom validation, failure injection and recovery
runbooks/            six operator diagnosis and mitigation guides
postmortems/         template and completed exercise reviews
evidence/            evidence boundary; runtime output stays out of Git
scripts/             tool install, validation, cluster and CI orchestration
scenarios/           broken readiness overlay and unsafe policy fixture
```

## Honest limitations

- kind shares one Docker host and cannot prove physical-node, zone or control-plane resilience.
- The default kind CNI does not enforce the checked-in NetworkPolicies; enforcement needs a supporting CNI exercise.
- The NodePort probe is bounded to a single game-day window and is not an availability measurement.
- No ingress controller, persistent workload, autoscaler, service mesh, managed load balancer or cloud IAM is exercised.
- The policy bundle is a project guardrail, not a complete admission-control program.

Read all boundaries in [limitations](docs/LIMITATIONS.md), and never turn a single green workflow into an uptime percentage.
