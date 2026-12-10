# Interview Walkthrough: `k8s-resilience`

## 1. Two-Minute Spoken Architecture Pitch

> "I built `k8s-resilience` to test and prove Kubernetes failure-recovery invariants in an ephemeral 3-node `kind` cluster (`v1.36.1`) rather than assuming YAML settings work.
> At the core is a Go `1.27.0` HTTP service compiled as a static binary into `FROM scratch` (`USER 65532:65532`). It exposes four endpoints—`/`, `/startupz`, `/readyz`, and `/livez`—plus a built-in `prestop` subcommand so a shell-less `scratch` container can still execute a `preStop` delay.
> The Kustomize base runs 3 replicas with `RollingUpdate` (`maxUnavailable: 0`, `maxSurge: 1`) and a `PodDisruptionBudget` (`minAvailable: 2`), so bad rollouts stall with 3 healthy pods serving and voluntary drains evict one pod at a time.
> For guardrails, CI runs `19` offline Conftest/Rego `deny` rules, `kubeconform` strict schema checks (`1.36.0`), `gitleaks`, and `go test -race`, while the cluster enforces Kubernetes' built-in `restricted` Pod Security Admission on the `reliability-lab` namespace.
> Every PR and main push runs 7 `kind` game days: 1 blue/green Service selector cutover, 5 fault-injected failed rollouts (readiness, bad image, bad config, unresolvable DNS dependency, OOMKill), and 1 voluntary worker drain under a `250 ms` NodePort probe loop.
> The most instructive failure happened during the first full worker drain (run `32758837121`): the PDB kept 3 replicas Ready, yet the probe hit a `503` because `SIGTERM` flipped `draining=true` before `kube-proxy` withdrew the pod's endpoint. Adding a 5-second `/reliability-demo prestop` hook ahead of `SIGTERM` (plus `3s` drain and `10s` `server.Shutdown` inside a `20s` grace period) eliminated probe failures across the bounded drain window in run `32759520522` (commit `732febf`)."

## 2. Top 8 Hard SRE / Kubernetes Follow-Up Q&As

**Q1. Why separate `/startupz`, `/readyz`, and `/livez` instead of one `/healthz` endpoint?**  
In `cmd/reliability-demo/main.go`, `/startupz` gates slow initialization (`STARTUP_DELAY_SECONDS`), `/readyz` gates Service routing (`draining`, startup, `FORCE_NOT_READY`, or `READINESS_DEPENDENCY_URL`), and `/livez` always returns `200` as long as the HTTP server responds. In `k8s/base/deployment.yaml`, `startupProbe` gives `30s` (`15 x 2s`), `readinessProbe` pulls traffic after `4s` (`2 x 2s`), and `livenessProbe` restarts only after `15s` (`3 x 5s`). `gamedays/readiness-rollout.sh` proves that setting `FORCE_NOT_READY=true` fails `/readyz` without triggering liveness restarts or dropping the 3 Ready blue pods.

**Q2. Why did `kubectl drain` return a `503` even with a PDB, and how does `preStop` fix it?**  
A PDB controls eviction concurrency, not network traffic. During `kubectl drain`, kubelet removes the pod from `EndpointSlice`/`kube-proxy` asynchronously while starting container termination. In run `32758837121` (`postmortems/2026-08-24-worker-drain-endpoint-race.md`), `SIGTERM` immediately set `app.draining.Store(true)`, so in-flight routed requests to `/readyz` saw `503` (`"draining"`). Adding `lifecycle.preStop` (`/reliability-demo prestop`, `PRESTOP_DELAY_SECONDS=5` in `k8s/base/deployment.yaml` and `main.go`) pauses `5s` *before* `SIGTERM`, letting `kube-proxy` stop routing new traffic while the process still answers `200`, then drains `3s` (`SHUTDOWN_DELAY_SECONDS`) and runs `10s` `server.Shutdown` (`18s` max inside `terminationGracePeriodSeconds: 20`).

**Q3. Explain the math of `maxUnavailable: 0`, `maxSurge: 1`, and `PDB minAvailable: 2`.**  
With `replicas: 3`, `maxUnavailable: 0` + `maxSurge: 1` (`k8s/base/deployment.yaml`) lets the Deployment create a 4th pod during updates but forbids terminating any old Ready pod until the new one passes readiness. That is why all 5 bad-rollout game days stall at 3 Ready old pods + 1 failing surge pod. Independently, `PDB minAvailable: 2` (`k8s/base/pod-disruption-budget.yaml`) sets `disruptionsAllowed = 1` when 3 pods are Ready, serializing voluntary `kubectl drain` evictions one pod at a time. As `docs/ARCHITECTURE.md` notes, PDBs only govern voluntary evictions—they cannot protect against involuntary node crashes or create spare cluster capacity.

**Q4. Are the Conftest/Rego rules live Kubernetes admission controls?**  
No—and it is critical to distinguish them. `policy/reliability.rego` defines `19` `deny` rules (16 on `Deployment`, 1 each on `PodDisruptionBudget`, `Namespace`, and `ServiceAccount`) evaluated *offline in CI* by `conftest test` (`scripts/validate.sh`) against rendered Kustomize YAML and a negative fixture (`scenarios/unsafe-deployment/deployment.yaml`). They are not deployed as OPA Gatekeeper or Kyverno `ValidatingAdmissionWebhook`s. In-cluster admission enforcement comes solely from Kubernetes' built-in Pod Security Admission label `pod-security.kubernetes.io/enforce: restricted` (`k8s/base/namespace.yaml`).

**Q5. What security benefits and operational trade-offs come from `FROM scratch`?**  
`Dockerfile` copies only the static `CGO_ENABLED=0` Go binary into `FROM scratch` as `USER 65532:65532`, paired in `k8s/base/deployment.yaml` with `readOnlyRootFilesystem: true`, `allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`, `seccompProfile: RuntimeDefault`, and `automountServiceAccountToken: false`. That minimizes CVEs and attack surface, but eliminates `/bin/sh`, `sleep`, `curl`, and package managers. Operationally, that forced us to embed `prestop` directly into the Go binary (`postmortems/2026-08-24-worker-drain-endpoint-race.md`) and means live debugging relies on `kubectl logs`, `describe`, `port-forward`, or ephemeral debug containers rather than `kubectl exec ... -- sh`.

**Q6. What is the blast-radius risk of `READINESS_DEPENDENCY_URL` in `/readyz`?**  
`cmd/reliability-demo/main.go` checks `READINESS_DEPENDENCY_URL` with a `750ms` HTTP GET timeout inside `/readyz`. In `gamedays/dns-dependency-rollout.sh`, injecting a broken `.svc.cluster.local` URL safely stalls a new rollout (`dependency_unavailable` `503`) because old replicas lack that env var. However, as `runbooks/dns-readiness-failure.md` warns, if *every* healthy pod shares a failing upstream dependency (e.g., CoreDNS or a shared DB), coupling `/readyz` to it removes *all* pods from Service endpoints at once—turning a partial dependency degradation into a total cluster blackout.

**Q7. Why are `NetworkPolicy` manifests present if `kindnet` doesn't enforce them?**  
`k8s/base/network-policy.yaml` defines `reliability-demo-default-deny` (Ingress + Egress) and `reliability-demo-allow-http` (TCP port `8080`) to encode least-privilege intent and pass `kubeconform` validation. However, `docs/LIMITATIONS.md` and `docs/SECURITY.md` explicitly note that `kind`'s default `kindnet` CNI does not enforce `NetworkPolicy`; proving runtime isolation requires switching to a policy-enforcing CNI like Cilium.

**Q8. How does blue/green cutover compare to rolling updates, and what are `green-deployment.yaml`'s limits?**  
`gamedays/blue-green-cutover.sh` deploys `k8s/blue-green/green-deployment.yaml` alongside `blue`, waits for 3 Ready green pods, patches `Service/reliability-demo` selector `reliability.track: blue -> green` (verifying `20/20` green responses), and patches back to `blue` for instant rollback—avoiding mixed-version serving. Unlike `k8s/base/deployment.yaml`, `green-deployment.yaml`'s `topologySpreadConstraints` selector includes `reliability.track: green` (spreading green pods per-track rather than across all `app.kubernetes.io/name: reliability-demo` pods).

## 3. 60-Second Live Screen-Share Demo Commands

```bash
go test -race ./...                                  # 1. Verify Go unit/race tests (~1.5s)
./scripts/validate.sh                                # 2. Kustomize + kubeconform + 19 Rego rules + gitleaks
./scripts/cluster-up.sh                              # 3. Boot 3-node kind cluster + build/load image + deploy
kubectl -n reliability-lab get deploy,rs,pods,pdb    # 4. Show 3/3 Ready, PDB minAvailable=2, disruptionsAllowed=1
./gamedays/node-drain.sh                             # 5. Drain worker under 250ms NodePort /readyz probe loop
kubectl -n reliability-lab rollout undo deployment/reliability-demo  # 6. Show instant rollback pattern (after fault injection)
```
