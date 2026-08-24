# Limitations and Not-Yet-Proven Claims

## Proven only in public CI after a green run

- schema and policy validation for the rendered manifests;
- safe behavior of five failed rolling updates and one blue/green selector cutover in the tested kind version;
- bounded request continuity during one voluntary worker drain;
- successful rollback/recovery to three Ready replicas.

## Not proven

- production uptime, traffic scale, latency or error-budget performance;
- involuntary node failure or simultaneous failure domains;
- managed Kubernetes, cloud IAM, load balancers, storage classes or autoscaling;
- NetworkPolicy enforcement;
- multi-architecture application runtime (the node image supports both, but CI is AMD64);
- upgrade behavior across Kubernetes versions;
- stateful workload disruption and recovery;
- real incident command, professional on-call or reduced MTTR.

## Next experiments

1. Add a Cilium-enabled kind variant and prove default-deny behavior.
2. Add controlled CPU saturation and observe throttling plus probe interactions.
3. Add a stateful disposable dependency with backup/restore evidence.
4. Run the same suite on ARM64 and retain the workflow evidence.
5. Test a minor-version Kubernetes upgrade in a separate ephemeral cluster.
