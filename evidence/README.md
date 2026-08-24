# Evidence Boundary

`evidence/runtime/` is generated and ignored. The CI workflow uploads its contents as a short-lived workflow artifact so node state, events, stalled rollout symptoms and final recovery can be inspected without committing volatile output.

Public claims must point to a successful workflow run and name the environment precisely: an ephemeral three-node kind cluster on the GitHub-hosted AMD64 Linux runner. This is Kubernetes failure-operation evidence, not proof of a long-running production cluster, managed-cloud ownership or real customer availability.

## Accepted run

- commit: `732febf40f31366faadd653e89fe7bc873854d43`
- workflow: [run 32759520522](https://github.com/vi-nayKR/kubernetes-reliability-gamedays/actions/runs/32759520522)
- executed: 2026-08-24 17:56–18:01 UTC
- environment: GitHub-hosted `ubuntu-latest` AMD64 runner; kind `v0.32.0`; Kubernetes node `v1.36.1`; one control-plane and two worker containers on one Docker host
- result: static validation passed; blue/green plus five failed-rollout recoveries passed; one bounded worker drain completed with no recorded failed 250 ms readiness probe; final recovery returned the Deployment to three Ready replicas
- retained raw evidence: workflow artifact for seven days, containing cluster/node state, events, rollout symptoms, drain state, and final state

The preceding failed run recorded one 503 during endpoint termination and led to the lifecycle correction documented in [the completed postmortem](../postmortems/2026-08-24-worker-drain-endpoint-race.md). The accepted run is evidence for the bounded objectives only.
