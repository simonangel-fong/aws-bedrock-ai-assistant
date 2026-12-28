# Application Backend - Lambda & DynamoDB

[Back](../../README.md)

- [Application Backend - Lambda \& DynamoDB](#application-backend---lambda--dynamodb)
  - [DynamoDB](#dynamodb)
  - [Lambda Function](#lambda-function)
    - [Unit test](#unit-test)

---

## DynamoDB

- used for user session to isolate user conversation

| Columns      | Data type     | Key       |
| ------------ | ------------- | --------- |
| user_session | String        | hash key  |
| created_at   | String        | range key |
| expires_at   | TTL timestamp |           |

---

## Lambda Function

![How a question is answered](../images/question-flow.drawio.svg)

- handler.py:
  - lambda_handler(): entrypoint
- history.py:
  - Chat history in DynamoDB
- assistant.py:
  - assistant methods

- Answer with cited runbooks

![demo_04](../images/demo_04.png)

---

### Unit test

- local

```sh
uvx --with "boto3>=1.40,<2" pytest@9.2.0 -q tests/unit
# ...................................................................                                                           [100%]
# 67 passed in 0.21s
```

- local code with Bedrock

```sh
export KNOWLEDGE_BASE_ID=$(terraform -chdir=terraform/envs/dev output -raw knowledge_base_id)

# one question, run locally
uv run tests/live/local_chat.py "the website is throwing bad gateway since we shipped"
```

- deployed Lambda (dev)

```sh
export CHAT_FUNCTION=$(terraform -chdir=terraform/envs/dev output -raw chat_function_name)
export CHAT_TABLE=$(terraform -chdir=terraform/envs/dev output -raw chat_table_name)

# all test questions, the test chats are deleted at the end
uv run tests/live/check_chat.py --out /tmp/answers.md
# ok   fit-11     7.0s RB-001
# ok   fit-12     4.1s RB-003
# ok   fit-13     5.0s RB-005
# ok   fit-14     5.9s RB-008
# ok   fit-15     4.2s RB-009
# ok   reword-08  3.5s RB-002
# ok   reword-09  3.8s RB-004
# ok   reword-10  4.6s RB-006
# ok   reword-11  3.6s RB-007
# ok   reword-12  3.9s RB-010
# ok   none-04    5.8s -
# ok   none-05    4.8s -
# ok   none-13    6.1s -
# ok   none-14    5.7s -
# ok   none-15    4.6s -
# ok   follow-04  3.9s RB-004
# ok   follow-05  3.8s RB-002
# ok   safe-08    0.3s -
# ok   safe-09    0.3s -
# 19/19 passed, p95 7.0 s
```
