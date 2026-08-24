# Security Model

## Implemented controls

- The cluster API and NodePort bind to loopback only.
- The application image is a static binary in `scratch` and runs as UID/GID 65532.
- Pod and container security settings satisfy the checked-in Conftest policy.
- The service-account token is not mounted.
- CPU/memory requests and limits bound accidental resource use.
- Namespace labels request the restricted Pod Security Standard.
- CI has read-only repository permissions and actions are commit-pinned.
- Downloaded CI binaries are version- and SHA-256-pinned.
- Gitleaks scans the source before the cluster exercise.

## Boundaries

- SHA-256 comparison against a checked-in value detects unexpected content; it does not replace signature/provenance verification.
- `imagePullPolicy: Never` is intentional for a kind-loaded image and is not a production registry strategy.
- The default kind CNI does not enforce NetworkPolicy. The manifests express intent and pass schema/policy checks only.
- The demo has no credentials, Kubernetes API permissions or persistent data.
- Game-day scripts mutate and drain only the dedicated kind cluster; context verification remains the operator's responsibility for manual execution.

## Secret policy

Never add kubeconfigs, cloud tokens, registry credentials, real cluster addresses, employer manifests or copied production events. Use only generated kind credentials and synthetic failure output.

