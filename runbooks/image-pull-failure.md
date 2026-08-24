# Runbook: ImagePullBackOff

## Trigger

New pods remain Pending with `ErrImageNeverPull`, `ErrImagePull` or `ImagePullBackOff` during a rollout.

## Diagnose

```bash
kubectl -n reliability-lab get pods -o wide
kubectl -n reliability-lab describe pod POD_NAME
kubectl -n reliability-lab get deployment reliability-demo -o jsonpath='{.spec.template.spec.containers[*].image}'
kubectl -n reliability-lab get events --sort-by=.lastTimestamp
```

Classify the cause: nonexistent tag/digest, registry DNS/network failure, authorization, rate limit, architecture mismatch, or `imagePullPolicy` behavior. In this lab, `reliability-demo:missing` plus `Never` deliberately produces `ErrImageNeverPull` without contacting a registry.

## Mitigate

Rollback when the last revision is identified and healthy:

```bash
kubectl -n reliability-lab rollout undo deployment/reliability-demo
kubectl -n reliability-lab rollout status deployment/reliability-demo --timeout=180s
```

For a real registry incident, avoid changing credentials or pull policy blindly. Validate the exact image digest and least-privilege registry access first.

## Verify

- no waiting reason remains;
- three pods are Ready;
- service readiness succeeds;
- the Deployment image matches the intended known-good value.
