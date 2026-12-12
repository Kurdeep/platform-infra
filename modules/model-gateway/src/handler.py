import json
import os
from datetime import datetime, timezone

import boto3
from botocore.exceptions import ClientError

brt = boto3.client("bedrock-runtime")
ddb = boto3.client("dynamodb")

TABLE = os.environ["USAGE_TABLE"]
GR_ID = os.environ["GUARDRAIL_ID"]
GR_VER = os.environ["GUARDRAIL_VERSION"]
MODELS = json.loads(os.environ["APPROVED_MODELS"])   # alias -> inference profile id
QUOTAS = json.loads(os.environ["TEAM_QUOTAS"])       # team -> monthly token quota
MAX_OUT = int(os.environ.get("MAX_OUTPUT_TOKENS", "512"))


def reply(code, body):
    return {"statusCode": code,
            "headers": {"Content-Type": "application/json"},
            "body": json.dumps(body)}


def guard(text, source):
    """Returns (blocked, safe_text). Masks PII or blocks per platform guardrail."""
    r = brt.apply_guardrail(guardrailIdentifier=GR_ID, guardrailVersion=GR_VER,
                            source=source, content=[{"text": {"text": text}}])
    if r["action"] != "GUARDRAIL_INTERVENED":
        return False, text
    out = r["outputs"][0]["text"] if r.get("outputs") else ""
    blocked = '"BLOCKED"' in json.dumps(r.get("assessments", []))
    return blocked, out


def handler(event, _ctx):
    team = (event.get("pathParameters") or {}).get("team")
    if not team and event.get("path", "").startswith("/teams/"):
        team = event["path"].split("/")[2]
    if team not in QUOTAS:
        return reply(403, {"error": "unknown team"}
)
    try:
        body = json.loads(event.get("body") or "{}")
    except json.JSONDecodeError:
        return reply(400, {"error": "body must be JSON"})

    alias = body.get("model", "nova-micro")
    if alias not in MODELS:
        return reply(400, {"error": "model not approved", "approved": list(MODELS)})

    prompt = body.get("prompt")
    if not isinstance(prompt, str) or not prompt.strip():
        return reply(400, {"error": "prompt is required"})

    period = datetime.now(timezone.utc).strftime("%Y-%m")
    key = {"team": {"S": team}, "period": {"S": period}}
    item = ddb.get_item(TableName=TABLE, Key=key, ConsistentRead=True).get("Item", {})
    used = int(item.get("tokens", {}).get("N", "0"))
    quota = int(QUOTAS[team])
    if used >= quota:
        print(json.dumps({"team": team, "event": "quota_exceeded", "used": used, "quota": quota}))
        return reply(429, {"error": "monthly token quota exceeded",
                           "team": team, "used": used, "quota": quota})

    try:
        blocked, safe_prompt = guard(prompt, "INPUT")
        if blocked:
            print(json.dumps({"team": team, "event": "guardrail_blocked_input"}))
            return reply(400, {"error": "blocked_by_guardrail", "message": safe_prompt})

        messages = [{"role": "user", "content": [{"text": safe_prompt}]}]
        kwargs = {"modelId": MODELS[alias], "messages": messages,
                  "inferenceConfig": {"maxTokens": min(int(body.get("max_tokens", MAX_OUT)), MAX_OUT)}}
        if isinstance(body.get("system"), str):
            kwargs["system"] = [{"text": body["system"]}]
        r = brt.converse(**kwargs)
    except ClientError as e:
        print(json.dumps({"team": team, "event": "bedrock_error", "code": e.response["Error"]["Code"],
                          "msg": e.response["Error"]["Message"]}))
        return reply(502, {"error": "upstream model error", "detail": e.response["Error"]["Message"]})

    answer = r["output"]["message"]["content"][0]["text"]
    tokens = int(r["usage"]["totalTokens"])
    ddb.update_item(TableName=TABLE, Key=key,
                    UpdateExpression="ADD tokens :t, requests :one",
                    ExpressionAttributeValues={":t": {"N": str(tokens)}, ":one": {"N": "1"}})

    blocked_out, safe_answer = guard(answer, "OUTPUT")
    print(json.dumps({"team": team, "event": "ok", "model": alias, "tokens": tokens,
                      "month_to_date": used + tokens, "output_blocked": blocked_out}))
    return reply(200, {"team": team, "model": alias, "answer": safe_answer,
                       "usage": {"tokens": tokens, "month_to_date": used + tokens, "quota": quota}})
