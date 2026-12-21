# RB-001: Load balancer returns 502 after a deploy

- Service: patient portal (`portal-web`), behind an Application Load Balancer
- Severity: SEV-1 if users are affected
- Escalate to: Platform on-call, after 15 minutes

## Symptoms

- Users see `502 Bad Gateway`
- The `HTTPCode_ELB_5XX_Count` metric rises soon after a deploy

## Diagnose

1. Check the target group health and the reason code of unhealthy targets.
2. Read the `portal-web` logs since the deploy. Look for crashes and startup errors.
3. Confirm that the app listens on port 8080, the port used by the target group.
4. Confirm that the app security group allows port 8080 from the load balancer security group.
5. Compare the release with the previous one: image, configuration, environment variables.
6. If the 502s are intermittent, check that the app keep-alive timeout (75 s) is longer than the load balancer idle timeout (60 s).

## Fix

- Users affected and the deploy is the likely cause: roll back first, investigate afterwards. If the release included a database migration, read RB-009 before rolling back.
- Otherwise, correct the port, security group or configuration, then redeploy.
- Confirm that all targets are healthy and the 502 count returns to zero.

## Prevent

- Test the health check path `/healthz` in staging before each release.
- Enable automatic rollback when targets fail their health checks.
