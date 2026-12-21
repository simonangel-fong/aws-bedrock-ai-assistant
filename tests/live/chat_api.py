# /// script
# requires-python = ">=3.12"
# dependencies = ["boto3>=1.40,<2"]
# ///
"""Sign in and chat with the deployed API from the terminal. Uses your AWS credentials to sign in.

API=... POOL=... CLIENT=... uv run tests/live/chat_api.py demo-devops

The user must have signed in once on the login page, to link an authenticator app.
"""

import argparse
import getpass
import json
import os
import sys
import urllib.error
import urllib.request

import boto3
from botocore.exceptions import ClientError


def sign_in(username):
    """Return an ID token, valid for 15 minutes."""
    cognito = boto3.client("cognito-idp", region_name="ca-central-1")
    app = {"UserPoolId": os.environ["POOL"], "ClientId": os.environ["CLIENT"]}
    response = cognito.admin_initiate_auth(
        **app,
        AuthFlow="ADMIN_USER_PASSWORD_AUTH",
        AuthParameters={"USERNAME": username, "PASSWORD": getpass.getpass("Password: ")},
    )
    if response.get("ChallengeName") != "SOFTWARE_TOKEN_MFA":
        raise RuntimeError(
            f"{username} hasn't finished the first sign-in ({response.get('ChallengeName')}). "
            "Open the login page and link an authenticator app first."
        )
    response = cognito.admin_respond_to_auth_challenge(
        **app,
        ChallengeName="SOFTWARE_TOKEN_MFA",
        Session=response["Session"],
        ChallengeResponses={
            "USERNAME": username,
            "SOFTWARE_TOKEN_MFA_CODE": input("Authenticator code: ").strip(),
        },
    )
    return response["AuthenticationResult"]["IdToken"]


def post(token, body):
    request = urllib.request.Request(
        f"{os.environ['API']}/chat",
        data=json.dumps(body).encode(),
        headers={"Authorization": token, "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(request, timeout=35) as response:
            return response.status, json.load(response)
    except urllib.error.HTTPError as error:
        return error.code, json.load(error)


def chat(token):
    session_id = None
    print("Ask a question. Empty line to quit.")
    while question := input("\n> ").strip():
        status, body = post(token, {"message": question, "session_id": session_id})
        if status != 200:
            print(f"[{status}] {body['error']}")
            continue
        session_id = body["session_id"]
        sources = [f"{c['id']} {c['title']}" for c in body["citations"]]
        print(f"[{status}]\n{body['answer']}\n\nSources: {', '.join(sources) or body['notice']}")


def main():
    parser = argparse.ArgumentParser(description="Chat with the deployed API.")
    parser.add_argument("username")
    args = parser.parse_args()
    try:
        chat(sign_in(args.username))
    except (ClientError, RuntimeError) as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1
    except (EOFError, KeyboardInterrupt):
        print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
