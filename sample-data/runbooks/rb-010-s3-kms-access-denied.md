# RB-010: S3 AccessDenied on a KMS-encrypted object

- Service: S3 buckets encrypted with a customer managed KMS key
- Severity: SEV-3
- Escalate to: Security team, for key policy changes

## Symptoms

- Reading an object returns `AccessDenied`
- The role already has `s3:GetObject` on the bucket

## Cause

Most often, the role can't use the KMS key that encrypts the object.

## Diagnose

1. Read the full error message, and the CloudTrail event, to see which action was denied.
2. Check that the role's policy allows `kms:Decrypt` on the key.
3. Check that the key policy allows the role, directly or by delegating to IAM.
4. For a cross-account role, check that both the key policy and the role's policy allow it.
5. If KMS is correct, check:
   - the `s3:GetObject` resource is the object ARN (`arn:aws:s3:::<bucket>/*`), not only the bucket
   - an explicit deny in the bucket policy
   - the VPC endpoint policy, permissions boundary and SCPs
   - that the object exists. Without `s3:ListBucket`, a missing object also returns `AccessDenied`

## Fix

- Add `kms:Decrypt` on that key only, through a pull request.
- Read the object again with the same role.

Don't grant `kms:*`, and don't turn off encryption.

## Prevent

- Grant S3 and KMS permissions together in the same Terraform module.
