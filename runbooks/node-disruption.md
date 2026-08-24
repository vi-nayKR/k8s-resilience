# Runbook: Planned Node Disruption

## Preconditions

- identify workloads and local/persistent data on the node;
- confirm replacement capacity and scheduling constraints;
- inspect each workload's PDB and `disruptionsAllowed`;
- confirm a tested request/health signal;
- define abort and uncordon steps.

## Execute in the dedicated lab

```bash
kubectl drain NODE_NAME --ignore-daemonsets --delete-emptydir-data --timeout=150s
kubectl -n reliability-lab get pods -o wide
kubectl uncordon NODE_NAME
```

`--delete-emptydir-data` is safe here only because the application has no state. Do not copy that flag into a stateful or unfamiliar environment without evaluating data loss.

## Diagnose a blocked drain

Inspect PDB constraints, unmanaged pods, local storage, finalizers, scheduling capacity and topology rules. A blocked eviction can be a safety control doing its job.

## Verify

- service probes stayed within the stated exercise objective;
- replacements became Ready;
- the drained node is uncordoned at the end;
- no pod remains unexpectedly Pending;
- events and PDB status are saved with the timeline.

If a request fails even though the PDB preserved ready capacity, inspect endpoint-withdrawal timing separately from pod graceful shutdown. A PDB controls voluntary eviction concurrency; it does not by itself drain network traffic from a terminating endpoint.

## Abort

If ready capacity falls below two or requests fail, stop further disruption, uncordon the node and restore the last known-good Deployment revision.
