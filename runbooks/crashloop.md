# Runbook: CrashLoopBackOff

## Trigger

A container repeatedly starts and exits, and restart count increases.

## Diagnose

```bash
kubectl -n reliability-lab get pods
kubectl -n reliability-lab describe pod POD_NAME
kubectl -n reliability-lab logs POD_NAME --container app
kubectl -n reliability-lab logs POD_NAME --container app --previous
kubectl -n reliability-lab get events --sort-by=.lastTimestamp
```

Use termination reason/exit code and previous logs. Check invalid configuration, missing file/secret, permission denial, OOM kill, architecture mismatch and liveness failures. A pod that is Running but not Ready is not a CrashLoopBackOff.

## Mitigate

Rollback a bad revision if a known-good ReplicaSet exists. If the crash is resource/config related, prepare a reviewed manifest correction and let the controller replace pods gradually. Avoid manual infinite restarts that erase evidence.

## Verify

- restart counts stop increasing;
- startup, readiness and liveness all reach their intended conditions;
- service requests succeed;
- the causal configuration or code change is recorded.

