# Exercise Objectives

These are bounded acceptance criteria, not production SLOs.

## O1 — Failed rollout preserves service

During each injected bad release:

- at least one new pod must display the intended failure;
- the rollout must not complete;
- the Deployment must retain three ready replicas from the previous ReplicaSet;
- the NodePort readiness request must succeed before rollback;
- rollback must return all desired pods to Ready.

## O2 — Planned worker drain preserves the bounded probe

During one `kubectl drain` of a worker hosting an application pod:

- the PDB must report at least one allowed disruption before the action;
- the drain and replacement scheduling must complete;
- the scripted request issued every 250 ms must record no failure;
- the Deployment must return to three Ready replicas;
- the node must be uncordoned at exercise end.

This criterion has a zero-failure budget only for that finite scripted window. It must not be restated as 100% availability, a latency SLO, or evidence about simultaneous/involuntary failures.

## O3 — Diagnosis precedes recovery

The scripts must observe the exact intended symptom—`Ready=false`, `ErrImageNeverPull`/`ErrImagePull`/`ImagePullBackOff`, a causal invalid-config log, `dependency_unavailable`, `OOMKilled`, or the intended eviction state—before rollback/uncordon. If the symptom is not present, the exercise fails rather than performing an unexplained repair.

## O4 — Blue/green traffic changes only by explicit selection

Green must reach three Ready replicas while the Service continues returning blue. After the selector change, twenty bounded samples must all identify green. Rollback must return the Service to blue before the green Deployment is removed. This proves selector behavior in the lab, not canary analysis or real load-balancer propagation.
