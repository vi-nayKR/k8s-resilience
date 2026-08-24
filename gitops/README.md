# GitOps Desired-State Example

`argocd-application.yaml` shows how the base Kustomize path could be reconciled by Argo CD. It intentionally omits automated sync, pruning, credentials and environment promotion policy. It is not installed by the kind game day and is not evidence of a live Argo CD control plane.

Before using it in a real environment:

1. pin `targetRevision` to a reviewed tag or commit rather than `main`;
2. define an AppProject with narrow source/destination permissions;
3. decide promotion, sync windows, prune and self-heal behavior;
4. integrate an external secret mechanism rather than committing credentials;
5. test rollback semantics for stateful changes and CRDs;
6. validate the Application against the exact installed Argo CD CRD.
