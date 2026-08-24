# Evidence Boundary

`evidence/runtime/` is generated and ignored. The CI workflow uploads its contents as a short-lived workflow artifact so node state, events, stalled rollout symptoms and final recovery can be inspected without committing volatile output.

Public claims must point to a successful workflow run and name the environment precisely: an ephemeral three-node kind cluster on the GitHub-hosted AMD64 Linux runner. This is Kubernetes failure-operation evidence, not proof of a long-running production cluster, managed-cloud ownership or real customer availability.

