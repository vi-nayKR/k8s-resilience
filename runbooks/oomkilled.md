# Runbook: OOMKilled Container

## Trigger

Container status shows a previous termination reason of `OOMKilled`, often followed by CrashLoopBackOff.

## Diagnose

```bash
kubectl -n reliability-lab get pod POD_NAME -o json
kubectl -n reliability-lab describe pod POD_NAME
kubectl -n reliability-lab top pod POD_NAME --containers
kubectl -n reliability-lab get deployment reliability-demo -o yaml
```

Compare termination time, exit code, configured memory limit, requests, node pressure, workload change and application allocation behavior. `kubectl top` is not available in the base kind lab unless metrics-server is installed; container status remains the causal evidence used here.

## Mitigate

Rollback a bad revision when old replicas are healthy. Raising the limit without understanding working set, leak behavior and node capacity can only move the failure.

```bash
kubectl -n reliability-lab rollout undo deployment/reliability-demo
kubectl -n reliability-lab rollout status deployment/reliability-demo --timeout=180s
```

## Verify

- new restart counts remain stable;
- no new `OOMKilled` termination appears;
- three replicas are Ready and serving;
- a corrective test covers the allocation/configuration path.
