# RB-002: Lambda in private subnets can't reach DynamoDB

- Service: any Lambda function attached to the VPC
- Severity: SEV-2
- Escalate to: Network team

## Symptoms

- DynamoDB calls time out after the function moves into private subnets
- The function reports a timeout, not `AccessDenied`

## Cause

Our private subnets have no NAT gateway, so there is no route to the public DynamoDB endpoint.

## Diagnose

1. List the function's subnets and their route tables.
2. Check whether those route tables have a route to the DynamoDB gateway endpoint.
3. Check that the function's security group allows outbound HTTPS (443).

## Fix

1. Create a gateway VPC endpoint for DynamoDB, if the VPC has none.
2. Associate it with every route table used by the function's subnets.
3. Check that the endpoint policy and the function's IAM role both allow the DynamoDB actions.
4. Invoke the function again and confirm that the call succeeds.

Don't add a NAT gateway for this. It costs more and opens internet egress, which needs Security team approval.

## Prevent

- Manage the endpoint and its route table associations in Terraform.
- Check the required endpoints before moving a function into the VPC.
