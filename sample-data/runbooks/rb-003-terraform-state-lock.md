# RB-003: Terraform state lock is stuck

- Service: Terraform with an S3 backend
- Severity: SEV-3
- Escalate to: Platform on-call

## Symptoms

- Terraform fails with `Error acquiring the state lock`
- A CI job was cancelled or lost its runner shortly before

## Diagnose

1. Read the lock details in the error: ID, who, operation, created.
2. Confirm that no other plan or apply is running, in GitHub Actions or on a laptop.
3. If the lock is less than 30 minutes old, contact its owner before continuing.

## Fix

1. From the same root and backend, run `terraform force-unlock <LOCK_ID>`.
2. Run `terraform plan` to check for a partially applied change.
3. Review the plan, then apply it through the pipeline.

Don't delete the state file. Don't use `-lock=false`: concurrent writes can corrupt the state.

## Prevent

- Use one concurrency group per environment, with `cancel-in-progress: false`.
- Don't cancel a running apply.
