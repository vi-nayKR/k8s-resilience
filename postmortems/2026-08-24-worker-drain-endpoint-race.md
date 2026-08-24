# Exercise Postmortem: Worker-Drain Endpoint Race

Date/time (UTC): 2026-08-24 17:54–18:01  
Environment: GitHub-hosted AMD64 Linux runner; three-node kind `v1.36.1` cluster  
Facilitator: Vinay KR  
Status: final

## Summary

The first complete worker-drain exercise preserved three ready replicas but one of the bounded readiness requests returned 503. The application marked itself draining immediately on SIGTERM, allowing a request already routed to the terminating pod to observe `draining` before kube-proxy had fully withdrawn the endpoint. The node was uncordoned by the exercise, and the ephemeral cluster was removed. A five-second pre-stop hook now lets endpoint removal propagate before SIGTERM; the unchanged zero-failure bounded probe passed in the next public run.

## Stated objective and result

Objective O2 required a worker drain to complete, the Deployment to return to three Ready replicas, the node to be uncordoned, and the 250 ms bounded probe to record no failure.

- run `32758837121`: failed O2 because one request at 17:54:02 UTC returned non-2xx;
- run `32759520522`: passed O2 and the full seven-scenario suite after the lifecycle correction.

## Timeline

| UTC time | Observation or action | Evidence |
| --- | --- | --- |
| 17:54:01 | Worker `reliability-gamedays-worker2` cordoned; two application pods selected for eviction across current/old ReplicaSets | failed-run job log and events artifact |
| 17:54:02 | Bounded NodePort probe recorded one failure | `node-drain-probe-failures.txt` / failed-run log |
| 17:54:05 | Drain completed after PDB-controlled evictions | failed-run job log |
| 17:54:07 | Deployment returned to three Ready replicas and node was uncordoned; verifier rejected the run because its probe file was non-empty | failed-run job log |
| 17:56:27 | Commit `732febf` started a new public workflow with the pre-stop endpoint-withdrawal delay | successful-run metadata |
| 18:01:00 | All seven scenarios, including the worker drain, passed | [successful run 32759520522](https://github.com/vi-nayKR/kubernetes-reliability-gamedays/actions/runs/32759520522) |

## Impact

Observed lab impact was one failed readiness request in a finite synthetic probe window; no real users or persistent data were present. In a production analogue, already-routed requests could receive avoidable 503 responses during voluntary termination even when a PDB preserves aggregate ready capacity.

## Detection and diagnosis

The drain itself, replacement scheduling, PDB behavior, and final Ready count were healthy. The exact one-line probe-failure timestamp narrowed the defect to traffic termination rather than capacity. Source inspection then showed that SIGTERM immediately set the application's `draining` flag. The PDB had been misleading as a possible explanation: it controls voluntary eviction concurrency, not endpoint withdrawal or connection draining.

## Contributing conditions

- graceful application shutdown and endpoint withdrawal were treated as one event;
- the scratch image contained no shell `sleep` command for a conventional exec pre-stop hook;
- the zero-failure request verifier correctly exposed a race not visible in replica counts;
- one worker hosted pods from both the active and recently rolled-back ReplicaSets when drained.

## Recovery

The failed exercise uncordoned the worker before returning failure and then destroyed the ephemeral cluster. The code correction added a `prestop` mode to the existing static binary. Kubernetes invokes it for five seconds before SIGTERM, creating an endpoint-withdrawal window; the main process then performs its existing three-second graceful drain. Static policy/schema tests and the full public runtime suite verified recovery.

## What went well

- the verifier checked the request signal instead of accepting healthy replica counts alone;
- cleanup uncordoned the node and removed the dedicated cluster after failure;
- raw events and timestamps survived as a short-lived workflow artifact;
- the correction retained a scratch image and required no shell or sidecar.

## What made diagnosis/recovery harder

- local Docker/kind runtime was unavailable on the development Mac, so the public runner was the reproduction environment;
- Kubernetes readiness, endpoint propagation, process signals, and PDB behavior had to be separated explicitly;
- multiple earlier scenarios left old failed pods visible, requiring recovery checks based on Deployment readiness rather than every historical pod.

## Corrective actions

| Action | Owner | Due | Verification | Status |
| --- | --- | --- | --- | --- |
| Add endpoint-withdrawal delay before SIGTERM | Vinay KR | 2026-08-24 | successful O2 request log in run `32759520522` | complete |
| Document that PDBs do not drain network traffic | Vinay KR | 2026-08-24 | architecture and node-disruption runbook review | complete |
| Keep zero-failure bounded probe as a CI gate | Vinay KR | ongoing | every main-branch workflow runs `node-drain.sh` | complete |
| Exercise the same lifecycle on ARM64 | Vinay KR | future | successful equivalent workflow with hardware recorded | open |

## Evidence boundary

The accepted evidence is [workflow run 32759520522](https://github.com/vi-nayKR/kubernetes-reliability-gamedays/actions/runs/32759520522), bound to commit `732febf`. It proves the finite test on one ephemeral kind cluster and one GitHub-hosted AMD64 runner. It does not establish an uptime percentage, physical fault-domain resilience, managed-Kubernetes experience, arbitrary traffic continuity, or professional production incident response.
