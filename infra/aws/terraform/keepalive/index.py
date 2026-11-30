"""Supabase keep-alive.

Runs on a schedule and makes a genuine database read via PostgREST so the free
tier does not pause the project for inactivity. Pinging /healthz or the JWKS
file does not count as database activity, so this issues a real table SELECT.

Any failure raises, which surfaces as a Lambda error metric for the alarm.
"""

import os
import urllib.error
import urllib.request

import boto3

_secrets = boto3.client("secretsmanager")


def _supabase_key() -> str:
    secret = _secrets.get_secret_value(SecretId=os.environ["SUPABASE_KEY_SECRET_NAME"])
    return secret["SecretString"]


def handler(event, context):
    base_url = os.environ["SUPABASE_URL"].rstrip("/")
    table = os.environ["SUPABASE_TABLE"]
    key = _supabase_key()

    url = f"{base_url}/rest/v1/{table}?select=user_id&limit=1"
    request = urllib.request.Request(
        url,
        headers={
            "apikey": key,
            "Authorization": f"Bearer {key}",
            "Accept": "application/json",
        },
        method="GET",
    )

    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            status = response.status
            body = response.read(500).decode("utf-8", "replace")
    except urllib.error.HTTPError as exc:
        body = exc.read(500).decode("utf-8", "replace")
        raise RuntimeError(f"Supabase keep-alive query returned HTTP {exc.code}: {body}") from exc

    if status != 200:
        raise RuntimeError(f"Supabase keep-alive query returned HTTP {status}: {body}")

    print(f"Supabase keep-alive OK: HTTP {status} from {table}")
    return {"status": status}
