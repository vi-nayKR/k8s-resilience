package main

import rego.v1

deny contains "Deployment must run at least two replicas" if {
    input.kind == "Deployment"
    object.get(input.spec, "replicas", 1) < 2
}

deny contains "Deployment must use RollingUpdate with maxUnavailable zero" if {
    input.kind == "Deployment"
    not max_unavailable_is_zero(input.spec.strategy.rollingUpdate.maxUnavailable)
}

max_unavailable_is_zero(value) if {
    value == 0
}

max_unavailable_is_zero(value) if {
    value == "0"
}

deny contains "Pod must disable service-account token automount" if {
    input.kind == "Deployment"
    input.spec.template.spec.automountServiceAccountToken != false
}

deny contains "Pod must run as a non-root user" if {
    input.kind == "Deployment"
    input.spec.template.spec.securityContext.runAsNonRoot != true
}

deny contains "Pod must use RuntimeDefault seccomp" if {
    input.kind == "Deployment"
    input.spec.template.spec.securityContext.seccompProfile.type != "RuntimeDefault"
}

deny contains msg if {
    input.kind == "Deployment"
    some container in input.spec.template.spec.containers
    not container.startupProbe
    msg := sprintf("container %q must define a startup probe", [container.name])
}

deny contains msg if {
    input.kind == "Deployment"
    some container in input.spec.template.spec.containers
    not container.readinessProbe
    msg := sprintf("container %q must define a readiness probe", [container.name])
}

deny contains msg if {
    input.kind == "Deployment"
    some container in input.spec.template.spec.containers
    not container.livenessProbe
    msg := sprintf("container %q must define a liveness probe", [container.name])
}

deny contains msg if {
    input.kind == "Deployment"
    some container in input.spec.template.spec.containers
    not container.resources.requests.cpu
    msg := sprintf("container %q must request CPU", [container.name])
}

deny contains msg if {
    input.kind == "Deployment"
    some container in input.spec.template.spec.containers
    not container.resources.requests.memory
    msg := sprintf("container %q must request memory", [container.name])
}

deny contains msg if {
    input.kind == "Deployment"
    some container in input.spec.template.spec.containers
    not container.resources.limits.cpu
    msg := sprintf("container %q must limit CPU", [container.name])
}

deny contains msg if {
    input.kind == "Deployment"
    some container in input.spec.template.spec.containers
    not container.resources.limits.memory
    msg := sprintf("container %q must limit memory", [container.name])
}

deny contains msg if {
    input.kind == "Deployment"
    some container in input.spec.template.spec.containers
    container.securityContext.allowPrivilegeEscalation != false
    msg := sprintf("container %q must disable privilege escalation", [container.name])
}

deny contains msg if {
    input.kind == "Deployment"
    some container in input.spec.template.spec.containers
    container.securityContext.readOnlyRootFilesystem != true
    msg := sprintf("container %q must use a read-only root filesystem", [container.name])
}

deny contains msg if {
    input.kind == "Deployment"
    some container in input.spec.template.spec.containers
    not "ALL" in container.securityContext.capabilities.drop
    msg := sprintf("container %q must drop all Linux capabilities", [container.name])
}

deny contains msg if {
    input.kind == "Deployment"
    some container in input.spec.template.spec.containers
    endswith(container.image, ":latest")
    msg := sprintf("container %q must not use the latest tag", [container.name])
}

deny contains "PodDisruptionBudget must preserve at least two replicas" if {
    input.kind == "PodDisruptionBudget"
    object.get(input.spec, "minAvailable", 0) < 2
}

deny contains "Namespace must enforce the restricted Pod Security Standard" if {
    input.kind == "Namespace"
    input.metadata.labels["pod-security.kubernetes.io/enforce"] != "restricted"
}

deny contains "ServiceAccount must disable token automount" if {
    input.kind == "ServiceAccount"
    input.automountServiceAccountToken != false
}

