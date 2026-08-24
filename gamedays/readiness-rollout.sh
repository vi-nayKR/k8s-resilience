#!/usr/bin/env bash
set -euo pipefail

namespace="${NAMESPACE:-reliability-lab}"
deployment="reliability-demo"
service_url="${SERVICE_URL:-http://127.0.0.1:18080}"
evidence_dir="${EVIDENCE_DIR:-/tmp/reliability-gameday-evidence}"
mkdir -p "$evidence_dir"

printf 'injecting readiness failure into a rolling update\n'
kubectl -n "$namespace" set env deployment/"$deployment" FORCE_NOT_READY=true

if kubectl -n "$namespace" rollout status deployment/"$deployment" --timeout=20s; then
  printf 'unsafe rollout unexpectedly completed\n' >&2
  exit 1
fi

ready_replicas="$(kubectl -n "$namespace" get deployment "$deployment" -o jsonpath='{.status.readyReplicas}')"
if [[ "$ready_replicas" != "3" ]]; then
  printf 'existing capacity was not preserved: ready replicas=%s\n' "$ready_replicas" >&2
  exit 1
fi

unready_pods="$(kubectl -n "$namespace" get pods -l app.kubernetes.io/name=reliability-demo -o json | jq '[.items[] | select(any(.status.containerStatuses[]?; .ready == false))] | length')"
if (( unready_pods < 1 )); then
  printf 'readiness failure was not observed in pod status\n' >&2
  exit 1
fi

curl --fail --silent --show-error --max-time 3 "$service_url/readyz" >/dev/null
kubectl -n "$namespace" get deployment,pods -o wide > "$evidence_dir/readiness-failure.txt"

printf 'rolling back readiness failure\n'
kubectl -n "$namespace" rollout undo deployment/"$deployment"
kubectl -n "$namespace" rollout status deployment/"$deployment" --timeout=180s
ready_replicas="$(kubectl -n "$namespace" get deployment "$deployment" -o jsonpath='{.status.readyReplicas}')"
[[ "$ready_replicas" == "3" ]]
curl --fail --silent --show-error --max-time 3 "$service_url/readyz" >/dev/null

printf 'readiness rollout protection and recovery passed\n'
