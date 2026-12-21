# RB-008: ACM certificate did not renew

- Service: AWS Certificate Manager certificates with DNS validation
- Severity: SEV-2, or SEV-1 if it expires in less than 48 hours
- Escalate to: Network team, for DNS changes

## Symptoms

- ACM or AWS Health warns that a certificate is about to expire
- The renewal status is `Pending validation` or `Failed`

## Diagnose

1. In ACM, check the renewal status and the status of each domain.
2. Check that the certificate is in use by an AWS service, such as a load balancer. Unused certificates aren't renewed automatically.
3. Compare the required CNAME record with public DNS: `dig +short CNAME <record-name>`
4. Check that CAA records allow Amazon to issue: `dig +short CAA <domain>`
5. Check the certificate type. ACM never renews imported certificates.

## Fix

1. Restore the validation CNAME record if it is missing or wrong.
2. Wait for ACM to validate and renew. No other action is needed.
3. If less than 72 hours remain, request a new certificate, validate it and attach it to the resource.
4. Confirm the new expiry date in the browser or with `openssl s_client`.

## Prevent

- Manage validation records in Terraform, and never remove them during DNS cleanups.
- Alarm on the `DaysToExpiry` metric at 30 days.
