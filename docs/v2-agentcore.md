# v2 - DevOps agent on AgentCore (debug apps in the VPC)

---

## Goal

- The engineer describes a symptom ("site returns 502 since 10:00").
- The agent collects metrics and logs, runs read-only checks on the instance, matches a runbook, and replies with the root cause, the evidence and a fix.
- If the root cause is a bug in the app, the agent opens a GitHub issue in the app's repo, after the engineer confirms.
- Show the AgentCore features: Runtime, Gateway, Identity, Policy, Memory, Observability, Evaluations.

**Done when:** a broken nginx app in the VPC is diagnosed end to end, an issue is created for an app bug, and the full trace can be seen in CloudWatch.

**Out of scope:** automatic fixes (the agent only suggests them), the target app's own infrastructure and cost.

---

## Architecture

```
Browser ──► Cognito (login)
   └──────► AgentCore Runtime (agent, VPC mode) ◄── Observability, Evaluations
               ├──► AgentCore Memory
               └──► AgentCore Gateway (MCP) ── Policy
                       ├──► metrics, logs     (CloudWatch)
                       ├──► run checks        (SSM on the EC2)
                       ├──► runbooks          (Knowledge Base)
                       └──► create issue      (GitHub, token in AgentCore Identity)

Target: nginx app on EC2 in a private subnet
```

The v1 chat keeps running. v2 adds a second path; it does not replace v1.

---

## Debug workflow

1. **Triage:** read the symptom; recall similar past incidents from Memory.
2. **Collect evidence:** metrics, error and access logs, read-only checks (`nginx -t`, service status, disk).
3. **Match a runbook:** search the Knowledge Base.
4. **Answer:** the root cause, the evidence, the fix, and the runbook it cites.
5. **Open an issue:** if the cause is an app bug (not an infrastructure or config problem), draft an issue with the evidence. Create it only after the engineer confirms.

---

## AgentCore features shown

| Feature           | What it does here                                                                       |
| ----------------- | --------------------------------------------------------------------------------------- |
| **Runtime**       | hosts the agent; VPC mode to reach the private app; isolated, streaming sessions        |
| **Gateway**       | exposes AWS tools (Lambda) and GitHub (OpenAPI target) as MCP tools for the agent       |
| **Identity**      | inbound: the Cognito login; outbound: keeps the GitHub token, so the agent code holds none |
| **Policy**        | Cedar rules: checks are read-only and from an allowlist; issues go to the app repo only |
| **Memory**        | short-term: the current incident; long-term: past incidents and their root causes       |
| **Observability** | traces of each model call, tool call and policy decision in CloudWatch                  |
| **Evaluations**   | scores each fault scenario: right root cause, right tools, issue only when it is a bug  |

---

## Fault scenarios (demo and evaluation set)

| Scenario             | Expected root cause                   | Issue?          |
| -------------------- | ------------------------------------- | --------------- |
| App crashes on a request | bug in the app (stack trace in the log) | yes         |
| Upstream down        | the app service is stopped            | no              |
| Bad nginx config     | invalid config after a deploy         | no              |
| Disk full            | logs filled the disk                  | no              |

Each scenario has a script that breaks the app, a runbook, and an expected answer.

---

## Milestones

| #   | Milestone          | Covers                                                     |
| --- | ------------------ | ---------------------------------------------------------- |
| M1  | Target app         | nginx app in the VPC, logs and metrics, fault scripts, runbooks |
| M2  | Agent locally      | tools and the debug workflow, tested against the target app |
| M3  | Agent on AgentCore | Runtime, Gateway, Identity                                  |
| M4  | GitHub issue       | GitHub target, Identity token, confirm step                 |
| M5  | Guardrails         | Policy                                                      |
| M6  | Quality            | Memory, Observability, Evaluations                          |
| M7  | Demo               | UI, CI/CD; break → diagnose → issue → trace                 |
