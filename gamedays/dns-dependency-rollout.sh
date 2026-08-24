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

port_forward_log="$evidence_dir/dns-port-forward.log"
readiness_body="$evidence_dir/dns-readiness-body.json"
kubectl -n "$namespace" port-forward pod/"$dns_pod" 18081:8080 > "$port_forward_log" 2>&1 &
port_forward_pid=$!

stop_port_forward() {
  kill "$port_forward_pid" 2>/dev/null || true
  wait "$port_forward_pid" 2>/dev/null || true
}
trap stop_port_forward EXIT

readiness_status=""
for _ in $(seq 1 30); do
  readiness_status="$(curl --silent --show-error --max-time 2 --output "$readiness_body" --write-out '%{http_code}' http://127.0.0.1:18081/readyz 2>/dev/null || true)"
  if [[ "$readiness_status" == "503" ]]; then
    break
  fi
  sleep 1
done
if [[ "$readiness_status" != "503" ]] || ! jq -e '.status == "dependency_unavailable"' "$readiness_body" >/dev/null; then
  printf 'readiness probe did not expose the expected dependency failure\n' >&2
  exit 1
fi

stop_port_forward
trap - EXIT

curl --fail --silent --show-error --max-time 3 "$service_url/readyz" >/dev/null
kubectl -n "$namespace" describe pod "$dns_pod" > "$evidence_dir/dns-dependency-failure.txt"

printf 'rolling back unresolvable readiness dependency\n'
kubectl -n "$namespace" rollout undo deployment/"$deployment"
kubectl -n "$namespace" rollout status deployment/"$deployment" --timeout=180s
ready_replicas="$(kubectl -n "$namespace" get deployment "$deployment" -o jsonpath='{.status.readyReplicas}')"
[[ "$ready_replicas" == "3" ]]
curl --fail --silent --show-error --max-time 3 "$service_url/readyz" >/dev/null

printf 'DNS dependency diagnosis and recovery passed\n'
