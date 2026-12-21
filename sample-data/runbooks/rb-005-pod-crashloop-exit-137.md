# RB-005: Pod in CrashLoopBackOff with exit code 137

- Service: workloads on the Kubernetes cluster
- Severity: SEV-2
- Escalate to: the team that owns the workload

## Symptoms

- The pod restarts repeatedly and shows `CrashLoopBackOff`
- The last state shows exit code 137

## Cause

The container was killed with SIGKILL, most often because it ran out of memory.

## Diagnose

1. Run `kubectl describe pod <pod>`. Check whether the last state reason is `OOMKilled`, and read the events.
2. Run `kubectl logs <pod> --previous` to see the output before the crash.
3. Compare memory usage with the limit: `kubectl top pod <pod>`.
4. If the reason isn't `OOMKilled`, check for a failing liveness probe, a shutdown longer than the grace period, or memory pressure on the node.

## Fix

- `OOMKilled`: raise the memory limit to a realistic value, or fix the leak or the runtime heap setting. Limits above 2 GiB need approval from the Platform team.
- Liveness probe: correct the probe path, delay or timeout.
- Slow shutdown: handle SIGTERM, or increase the grace period.
- Node pressure: set correct memory requests so the pod is scheduled on a node with room.

## Prevent

- Set memory requests and limits on every workload.
- Alert when memory usage stays above 80% of the limit.
