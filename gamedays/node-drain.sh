#!/usr/bin/env bash
set -euo pipefail

namespace="${NAMESPACE:-reliability-lab}"
service_url="${SERVICE_URL:-http://127.0.0.1:18080}"
evidence_dir="${EVIDENCE_DIR:-/tmp/reliability-gameday-evidence}"
mkdir -p "$evidence_dir"

node_name="$(kubectl -n "$namespace" get pods -l app.kubernetes.io/name=reliability-demo -o json | jq -r '.items[0].spec.nodeName')"
if [[ -z "$node_name" || "$node_name" == "null" ]]; then
  printf 'could not identify a worker hosting the application\n' >&2
  exit 1
fi

allowed_disruptions="$(kubectl -n "$namespace" get poddisruptionbudget reliability-demo -o jsonpath='{.status.disruptionsAllowed}')"
if (( allowed_disruptions < 1 )); then
  printf 'PodDisruptionBudget does not currently allow a safe eviction\n' >&2
  exit 1
fi

probe_failures="$evidence_dir/node-drain-probe-failures.txt"
: > "$probe_failures"

probe_service() {
  for _ in $(seq 1 240); do
    if ! curl --fail --silent --show-error --max-time 2 "$service_url/readyz" >/dev/null 2>&1; then
      date -u +'%Y-%m-%dT%H:%M:%SZ' >> "$probe_failures"
    fi
    sleep 0.25
  done
}

printf 'draining worker %s while probing the NodePort\n' "$node_name"
probe_service &
probe_pid=$!

kubectl drain "$node_name" --ignore-daemonsets --delete-emptydir-data --timeout=150s
kubectl -n "$namespace" rollout status deployment/reliability-demo --timeout=180s
ready_replicas="$(kubectl -n "$namespace" get deployment reliability-demo -o jsonpath='{.status.readyReplicas}')"
[[ "$ready_replicas" == "3" ]]

kill "$probe_pid" 2>/dev/null || true
wait "$probe_pid" 2>/dev/null || true
kubectl uncordon "$node_name"

if [[ -s "$probe_failures" ]]; then
  printf 'service probe failed during voluntary disruption:\n' >&2
  cat "$probe_failures" >&2
  exit 1
fi

kubectl get nodes -o wide > "$evidence_dir/node-drain.txt"
kubectl -n "$namespace" get pods -o wide >> "$evidence_dir/node-drain.txt"
kubectl -n "$namespace" get poddisruptionbudget -o wide >> "$evidence_dir/node-drain.txt"

printf 'node drain completed without an observed failed request\n'
