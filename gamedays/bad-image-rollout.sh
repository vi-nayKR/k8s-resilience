#!/usr/bin/env bash
set -euo pipefail

namespace="${NAMESPACE:-reliability-lab}"
deployment="reliability-demo"
service_url="${SERVICE_URL:-http://127.0.0.1:18080}"
evidence_dir="${EVIDENCE_DIR:-/tmp/reliability-gameday-evidence}"
mkdir -p "$evidence_dir"

printf 'injecting an unavailable image into a rolling update\n'
kubectl -n "$namespace" set image deployment/"$deployment" app=reliability-demo:missing

if kubectl -n "$namespace" rollout status deployment/"$deployment" --timeout=20s; then
  printf 'bad-image rollout unexpectedly completed\n' >&2
  exit 1
fi

ready_replicas="$(kubectl -n "$namespace" get deployment "$deployment" -o jsonpath='{.status.readyReplicas}')"
if [[ "$ready_replicas" != "3" ]]; then
  printf 'existing capacity was not preserved: ready replicas=%s\n' "$ready_replicas" >&2
  exit 1
fi

waiting_reasons="$(kubectl -n "$namespace" get pods -l app.kubernetes.io/name=reliability-demo -o json | jq -r '[.items[].status.containerStatuses[]?.state.waiting.reason // empty] | unique | join(",")')"
if [[ "$waiting_reasons" != *"ErrImagePull"* && "$waiting_reasons" != *"ImagePullBackOff"* && "$waiting_reasons" != *"ErrImageNeverPull"* ]]; then
  printf 'expected image-pull failure was not observed: %s\n' "$waiting_reasons" >&2
  exit 1
fi

curl --fail --silent --show-error --max-time 3 "$service_url/readyz" >/dev/null
kubectl -n "$namespace" get deployment,pods -o wide > "$evidence_dir/bad-image-failure.txt"
kubectl -n "$namespace" describe deployment "$deployment" >> "$evidence_dir/bad-image-failure.txt"

printf 'rolling back unavailable image\n'
kubectl -n "$namespace" rollout undo deployment/"$deployment"
kubectl -n "$namespace" rollout status deployment/"$deployment" --timeout=180s
ready_replicas="$(kubectl -n "$namespace" get deployment "$deployment" -o jsonpath='{.status.readyReplicas}')"
[[ "$ready_replicas" == "3" ]]
curl --fail --silent --show-error --max-time 3 "$service_url/readyz" >/dev/null

printf 'bad-image rollout protection and recovery passed\n'
