# Architecture and Reconciliation Model

## Why three nodes

The cluster has one control-plane node and two schedulable workers. That is the smallest kind topology that lets a voluntary worker drain exercise placement, eviction, the Deployment controller and the PodDisruptionBudget together. All nodes remain Docker containers on one host, so this is logical rather than physical fault-domain separation.

## Workload contract

The application has four endpoints:

| Endpoint | Meaning | Kubernetes consumer |
| --- | --- | --- |
| `/` | normal request path and serving pod hostname | human/test request |
| `/startupz` | initialization delay has completed | startup probe |
| `/readyz` | pod may receive new traffic; false during forced failure or drain | readiness probe |
| `/livez` | process event loop can answer HTTP | liveness probe |

A readiness failure must not trigger a restart. A liveness failure is reserved for a process that cannot make progress. Startup protects a deliberately slow initialization from premature liveness restarts.

## Safe rollout invariant

With three desired replicas, `maxUnavailable: 0` and `maxSurge: 1`, a rollout may create one extra pod but cannot deliberately remove a currently available old replica until a new one becomes ready. Both rollout exercises exploit that invariant: the new pod fails, the rollout stalls, and the existing ReplicaSet remains the serving path.

This does not guarantee zero failed real-user requests. Application behavior, endpoint propagation, node/network faults, in-flight requests and external load balancers still matter.

## Voluntary disruption invariant

The PDB sets `minAvailable: 2`. During `kubectl drain`, eviction should proceed one pod at a time while the Deployment replaces capacity. A five-second pre-stop hook runs the existing scratch-image binary in delay mode so endpoint withdrawal can propagate before SIGTERM; the application then performs its own graceful drain. The test checks `disruptionsAllowed` before starting, probes through the control-plane NodePort, waits for ready replicas, and uncordons the worker after the bounded exercise.

PDBs do not protect against involuntary failures such as a powered-off node, kernel panic or host loss. They also do not create capacity; requests, schedulable nodes and placement rules must leave room for replacements.

## Security boundary

The pod uses the restricted Pod Security Standard, a non-root UID, RuntimeDefault seccomp, no service-account token, no privilege escalation, a read-only root filesystem and no Linux capabilities. NetworkPolicies express default-deny intent plus HTTP ingress, but kind's default networking does not enforce them; that limitation is explicit rather than hidden.
