# Runbook: DNS-Dependent Readiness Failure

## Trigger

New pods are Running but not Ready, their readiness body reports `dependency_unavailable`, and the configured dependency uses a service name that does not resolve or answer.

## Diagnose

```bash
kubectl -n reliability-lab get pods -o wide
kubectl -n reliability-lab describe pod POD_NAME
kubectl -n reliability-lab get deployment reliability-demo -o yaml
kubectl -n kube-system get pods -l k8s-app=kube-dns
kubectl -n kube-system logs deployment/coredns
```

Check the exact namespace-qualified name, search suffix, Service/EndpointSlice existence, CoreDNS health, NetworkPolicy egress and upstream timeout. Do not assume every `dependency_unavailable` response is DNS; connection refused and HTTP failure need different evidence.

In this lab, the injected hostname ends in `.svc.cluster.local` but has no Service. The unready pod's proxied `/readyz` body is retained before recovery.

## Mitigate

Rollback the new revision when it introduced the bad dependency name and old replicas are healthy. If the shared DNS service is unhealthy, restore that dependency instead of restarting every application pod.

## Verify

- the intended name resolves to the expected Service address;
- EndpointSlices contain ready backends;
- readiness succeeds on the affected pod and through the Service;
- rollout reaches desired/updated/ready parity.
