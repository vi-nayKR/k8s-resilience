#!/usr/bin/env bash
set -euo pipefail

namespace="${NAMESPACE:-reliability-lab}"
deployment="reliability-demo"
service_url="${SERVICE_URL:-http://127.0.0.1:18080}"
evidence_dir="${EVIDENCE_DIR:-/tmp/reliability-gameday-evidence}"
missing_url="http://does-not-exist.reliability-lab.svc.cluster.local"
mkdir -p "$evidence_dir"

printf 'injecting an unresolvable readiness dependency\n'
kubectl -n "$namespace" set env deployment/"$deployment" READINESS_DEPENDENCY_URL="$missing_url"

if kubectl -n "$namespace" rollout status deployment/"$deployment" --timeout=25s; then
  printf 'DNS-failure rollout unexpectedly completed\n' >&2
  exit 1
fi

ready_replicas="$(kubectl -n "$namespace" get deployment "$deployment" -o jsonpath='{.status.readyReplicas}')"
if [[ "$ready_replicas" != "3" ]]; then
  printf 'existing capacity was not preserved: ready replicas=%s\n' "$ready_replicas" >&2
  exit 1
fi

dns_pod="$(kubectl -n "$namespace" get pods -l app.kubernetes.io/name=reliability-demo -o json | jq -r --arg url "$missing_url" '.items[] | select(any(.spec.containers[0].env[]?; .name == "READINESS_DEPENDENCY_URL" and .value == $url)) | .metadata.name' | head -n 1)"
if [[ -z "$dns_pod" ]]; then
  printf 'could not identify the DNS-failure pod\n' >&2
  exit 1
fi

proxy_output=""
if proxy_output="$(kubectl get --raw "/api/v1/namespaces/${namespace}/pods/${dns_pod}:8080/proxy/readyz" 2>&1)"; then
  printf 'unresolvable dependency unexpectedly reported ready\n' >&2
  exit 1
fi
if [[ "$proxy_output" != *"dependency_unavailable"* ]]; then
  printf 'readiness body did not identify dependency failure: %s\n' "$proxy_output" >&2
  exit 1
fi

curl --fail --silent --show-error --max-time 3 "$service_url/readyz" >/dev/null
printf '%s\n' "$proxy_output" > "$evidence_dir/dns-dependency-failure.txt"
kubectl -n "$namespace" describe pod "$dns_pod" >> "$evidence_dir/dns-dependency-failure.txt"

printf 'rolling back unresolvable readiness dependency\n'
kubectl -n "$namespace" rollout undo deployment/"$deployment"
kubectl -n "$namespace" rollout status deployment/"$deployment" --timeout=180s
ready_replicas="$(kubectl -n "$namespace" get deployment "$deployment" -o jsonpath='{.status.readyReplicas}')"
[[ "$ready_replicas" == "3" ]]
curl --fail --silent --show-error --max-time 3 "$service_url/readyz" >/dev/null

printf 'DNS dependency diagnosis and recovery passed\n'
