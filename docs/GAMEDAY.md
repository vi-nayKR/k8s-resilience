# Game-Day Procedure

## Preconditions

1. Use the dedicated cluster name `reliability-gamedays`; never point `KUBECONFIG` at a shared or production cluster.
2. Confirm `kubectl config current-context` is `kind-reliability-gamedays`.
3. Confirm the service answers `http://127.0.0.1:18080/readyz`.
4. Confirm three desired and ready replicas and PDB `disruptionsAllowed >= 1`.
5. Create a fresh evidence directory and record UTC start time.

## Automated sequence

```bash
KEEP_CLUSTER=1 ./scripts/ci-gameday.sh
```

The sequence is blue/green cutover and rollback, readiness failure, bad image, bad configuration, DNS-dependent readiness, OOM, then worker drain. Each fault is recovered before the next begins. Stop if any invariant fails; later exercises depend on a known-good baseline.

## Manual diagnosis prompts

Before reading a script, answer:

1. Which controller owns the failing pod?
2. Is the container waiting, running but unready, restarting or terminated?
3. Did desired, updated, available and ready replica counts diverge?
4. Is the failure application health, image acquisition, configuration, DNS/dependency, memory, scheduling, or eviction?
5. What evidence proves the old ReplicaSet is still serving?
6. What is the safest reversible mitigation?

Use `kubectl get deployment,replicaset,pods -o wide`, `kubectl describe`, container status JSON, events and application probes. Do not begin with pod deletion as a reflex.

## Abort and cleanup

If the service loses all ready capacity, immediately undo the active Deployment revision and wait for Ready. If cluster state remains ambiguous, retain evidence and delete only the dedicated kind cluster:

```bash
kind delete cluster --name reliability-gamedays
```
