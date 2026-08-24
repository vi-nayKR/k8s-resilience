# Runbook: Rollout Stalled on Readiness

## Trigger

Deployment progress is incomplete, updated pods are Running but not Ready, and the previous ReplicaSet still owns serving replicas.

## User-facing risk

Current traffic may still work, but the release is not progressing and there may be no remaining surge capacity for another failure.

## Diagnose

```bash
kubectl -n reliability-lab get deployment,replicaset,pods -o wide
kubectl -n reliability-lab describe deployment reliability-demo
kubectl -n reliability-lab describe pod POD_NAME
kubectl -n reliability-lab get events --sort-by=.lastTimestamp
```

Confirm the readiness probe path/port, application readiness response, environment/config change and Deployment counts. Distinguish readiness from liveness; restart count should not rise solely because readiness is false.

## Mitigate

If the new revision is known bad and the old revision remains healthy:

```bash
kubectl -n reliability-lab rollout undo deployment/reliability-demo
kubectl -n reliability-lab rollout status deployment/reliability-demo --timeout=180s
```

Do not delete all unready and old pods together. Preserve the known-good ReplicaSet until recovery is verified.

## Verify

- desired, ready and available replicas are all three;
- `/readyz` succeeds through the Service/NodePort;
- no new unready pod remains from the failed revision;
- events show rollout recovery rather than repeated restarts.

## Escalate

Escalate if the old ReplicaSet is also unhealthy, the probe depends on a failing shared dependency, or rollback cannot recreate its image/config.

