# Application Backend - API Gateway, Cognito, Cloudfront, Cloudflare

[Back](../../README.md)

- [Application Backend - API Gateway, Cognito, Cloudfront, Cloudflare](#application-backend---api-gateway-cognito-cloudfront-cloudflare)
  - [Cognito](#cognito)
  - [API Gateway](#api-gateway)
  - [CloudFront](#cloudfront)
  - [Deploy with domain - Cloudflare](#deploy-with-domain---cloudflare)

---

## Cognito

- user pools
- using password
- create demo users:
  - devops-admin
  - engineer-alice
  - engineer-bob

```sh
POOL=$(terraform -chdir=terraform/envs/dev output -raw cognito_user_pool_id)
read -rsp "Demo password: " DEMO_PASSWORD; echo

for NAME in devops-admin engineer-alice engineer-bob; do
    # create user
    aws cognito-idp admin-create-user --region ca-central-1 --user-pool-id "$POOL" \
        --username "$NAME" --message-action SUPPRESS
    # set pwd
    aws cognito-idp admin-set-user-password --region ca-central-1 --user-pool-id "$POOL" \
        --username "$NAME" --password "$DEMO_PASSWORD" --permanent
    # add user group
    aws cognito-idp admin-add-user-to-group --region ca-central-1 --user-pool-id "$POOL" \
        --username "$NAME" --group-name devops
done

```

- Sign-in page

![demo_02](../images/demo_02.png)

---

## API Gateway

- `POST /chat`
- integration:
  - aws proxy
- throttling:
  - rate: 5
  - burst: 10
- authorizer:
  - cognito

---

- Test

```sh
API=$(terraform -chdir=terraform/envs/dev output -raw api_url)
POOL=$(terraform -chdir=terraform/envs/dev output -raw cognito_user_pool_id)
CLIENT=$(terraform -chdir=terraform/envs/dev output -raw web_client_id)
NAME=engineer-alice
read -rsp "Password: " PASSWORD; echo

# without a token: 401
curl -s -w '\n%{http_code}\n' "$API/chat" -d '{"message": "hi"}'
# {"error": "Unauthorized"}
# 401

# Sign in and get a token (valid for 15 minutes)
TOKEN=$(aws cognito-idp admin-initiate-auth --region ca-central-1 \
  --user-pool-id "$POOL" --client-id "$CLIENT" \
  --auth-flow ADMIN_USER_PASSWORD_AUTH \
  --auth-parameters "$(jq -n --arg u "$NAME" --arg p "$PASSWORD" '{USERNAME: $u, PASSWORD: $p}')" \
  --query AuthenticationResult.IdToken --output text)

# Call the API
# with a token: 200 and an answer
curl -s "$API/chat" -H "Authorization: $TOKEN" -H "Content-Type: application/json" \
  -d '{"message": "The portal returns 502 after a deploy"}' | jq

# {
#   "session_id": "",
#   "answer": "",
#   "citations": [
#     {
#       "id": "",
#       "title": ""
#     }
#   ],
#   "notice": null,
#   "truncated": false
# }

# For a follow-up question, copy session_id
curl -s "$API/chat" -H "Authorization: $TOKEN" -H "Content-Type: application/json" \
  -d '{"message": "What next?", "session_id": "<session_id>"}' | jq

```

---

## CloudFront
- origin:
  - web
  - api

---

## Deploy with domain - Cloudflare

- domain: `assistant.arguswatcher.net`
- DNS only (not proxied): CloudFront is the CDN
- records:
  - CNAME to CloudFront
  - CNAME to validate the ACM certificate (us-east-1)
- API token: `arguswatcher.net` only, DNS edit

```sh
# set cloudflare_api_token and cloudflare_zone_id in terraform.tfvars (git-ignored)
terraform -chdir=terraform/envs/dev init
terraform -chdir=terraform/envs/dev plan
terraform -chdir=terraform/envs/dev apply

# confirm: deploy domain
curl -s -o /dev/null -w '%{http_code}\n' https://assistant.arguswatcher.net/
# 200

# API without a token: 401
curl -s -o /dev/null -w '%{http_code}\n' https://assistant.arguswatcher.net/api/chat -d '{}'
# 401
```

- Homepage

![demo_01](../images/demo_01.png)

- Test with domain

```sh
# set variables
POOL=$(terraform -chdir=terraform/envs/dev output -raw cognito_user_pool_id)
WEB_URL=$(terraform -chdir=terraform/envs/dev output -raw web_url)
CLIENT=$(terraform -chdir=terraform/envs/dev output -raw web_client_id)
USERNAME=engineer-alice
read -rsp "Password: " PASSWORD; echo

# get token
TOKEN=$(aws cognito-idp admin-initiate-auth --region ca-central-1   \
    --user-pool-id "$POOL" --client-id "$CLIENT"    \
    --auth-flow ADMIN_USER_PASSWORD_AUTH    \
    --auth-parameters "$(jq -n --arg u "$USERNAME" --arg p "$PASSWORD" '{USERNAME: $u, PASSWORD: $p}')" \
    --query AuthenticationResult.IdToken --output text)

# requestion API with question
curl -s -w '\n%{http_code}\n' "${WEB_URL}api/chat"  \
    -H "Authorization: $TOKEN" -H "Content-Type: application/json"  \
    -d '{"message": "The portal returns 502 after a deploy"}'

# {"session_id": "03fec4f4-5787-4268-ae6c-3af31091787f", "answer": "**Most likely cause:** the deploy broke the app's startup or its networking to the load balancer, such as a crash, a wrong port, or a security group change. Since users are seeing 502s, treat this as **SEV-1**.\n\n**Immediate action [RB-001]**\n1. If the release is the likely cause, **roll back first** and investigate afterwards.\n2. If the release included a database migration, read **RB-009** before rolling back. I don't have that runbook, so I can't tell you what it requires.\n3. Escalate to Platform on-call if the issue isn't resolved within 15 minutes.\n\n**Diagnose [RB-001]**\n1. Check the target group health and the reason codes for unhealthy targets.\n2. Read `portal-web` logs from since the deploy for crashes or startup errors.\n3. Confirm the app listens on port 8080, which the target group uses.\n4. Confirm the app security group allows 8080 from the load balancer security group.\n5. Compare the new release with the previous one: image, config, and environment variables.\n6. If the 502s are intermittent, check that the app keep-alive timeout (75 s) is longer than the load balancer idle timeout (60 s).\n\n**Fix [RB-001]**\n- If the release caused the failure and rollback is safe, roll back.\n- Otherwise, correct the port, security group, or configuration, then redeploy.\n- Confirm all targets are healthy and the `HTTPCode_ELB_5XX_Count` metric returns to zero.\n\nIf the targets are healthy but users still see 502s, or the logs show nothing obvious, tell me what the target health reason codes and the startup logs say and I can narrow it down.", "citations": [{"id": "RB-001", "title": "Load balancer returns 502 after a deploy"}], "notice": null, "truncated": false}
# 200
```

> response structure:
>   - session_id
>   - answer
>   - citations
>       - id
>       - title
>   - notice
>   - truncated

- Ask a question in the UI

![demo_03](../images/demo_03.png)
