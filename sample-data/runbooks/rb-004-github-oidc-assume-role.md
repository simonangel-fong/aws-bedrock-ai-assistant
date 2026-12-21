# RB-004: GitHub Actions can't assume an AWS role

- Service: GitHub Actions deployments through OIDC
- Severity: SEV-3
- Escalate to: Platform on-call

## Symptoms

- The job fails with `Not authorized to perform sts:AssumeRoleWithWebIdentity`

## Diagnose

1. Check that the workflow or job has the permission `id-token: write`.
2. Check that the role ARN is correct.
3. Check that the account has an IAM OIDC provider for `token.actions.githubusercontent.com`.
4. In the role's trust policy, check that the `aud` condition is `sts.amazonaws.com`.
5. Find the `AssumeRoleWithWebIdentity` event in CloudTrail and compare its subject with the `sub` condition.

The subject changes with the trigger. A job that uses a GitHub environment has a subject ending in `environment:<name>`, not the branch reference.

## Fix

- Correct the `sub` condition so it matches the actual subject, through a pull request.
- Re-run the job.

Don't use a wildcard that allows every repository or environment.

## Prevent

- Use one role per GitHub environment.
- Update the trust policy when a repository or environment is renamed.
