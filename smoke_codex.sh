#!/usr/bin/env bash
set -u

BASE_URL="${BASE_URL:-http://127.0.0.1:8080}"
API_KEY="${API_KEY:-sk-123456}"
MODEL="${MODEL:-gpt-5.2-codex}"

usage() {
  cat <<'EOF'
Usage:
  BASE_URL=<url> API_KEY=<key> MODEL=<model> ./smoke_codex.sh

Environment variables:
  BASE_URL  OpenAI-compatible base URL (without /v1 suffix in most setups)
            Default: http://127.0.0.1:8080
  API_KEY   Bearer token used in Authorization header
            Default: sk-123456
  MODEL     Model name used for /v1/responses tests
            Default: gpt-5.2-codex

Examples:
  BASE_URL=http://127.0.0.1:11434 API_KEY=ollama MODEL=qwen2.5-coder:14b ./smoke_codex.sh
  BASE_URL=https://<resource>.openai.azure.com/openai API_KEY=<azure-key> MODEL=gpt-5.3-codex ./smoke_codex.sh
EOF
}

case "${1:-}" in
  -h|--help)
    usage
    exit 0
    ;;
esac

PASS=0
FAIL=0

pass() {
  echo "PASS - $1"
  PASS=$((PASS + 1))
}

fail() {
  echo "FAIL - $1"
  FAIL=$((FAIL + 1))
}

info() {
  echo "INFO - $1"
}

has_jq() {
  command -v jq >/dev/null 2>&1
}

echo "== Codex Smoke Test =="
echo "BASE_URL=$BASE_URL MODEL=$MODEL"
echo

# 1) /v1/models is reachable and (optionally) includes target model
MODELS_BODY="$(
  curl -sS "$BASE_URL/v1/models" \
    -H "authorization: Bearer $API_KEY" 2>/dev/null || true
)"
if has_jq; then
  if echo "$MODELS_BODY" | jq -e '.data | type == "array"' >/dev/null 2>&1; then
    pass "/v1/models returns a valid model list"
    if echo "$MODELS_BODY" | jq -e --arg M "$MODEL" '.data[]? | select(.id == $M)' >/dev/null 2>&1; then
      pass "/v1/models includes $MODEL"
    else
      info "/v1/models does not list $MODEL (provider-specific behavior is possible)"
    fi
  else
    fail "/v1/models returned invalid response"
  fi
else
  if echo "$MODELS_BODY" | grep -q '"data":\['; then
    pass "/v1/models returns a model list (grep fallback)"
    if echo "$MODELS_BODY" | grep -q "\"id\":\"$MODEL\""; then
      pass "/v1/models includes $MODEL (grep fallback)"
    else
      info "/v1/models does not list $MODEL (grep fallback)"
    fi
  else
    fail "/v1/models invalid response (grep fallback)"
  fi
fi

# 2) /v1/responses non-stream
RESP_RAW="$(
  curl -sS -w '\n%{http_code}' -X POST "$BASE_URL/v1/responses" \
    -H "content-type: application/json" \
    -H "authorization: Bearer $API_KEY" \
    -d "{\"model\":\"$MODEL\",\"input\":\"Reply with exactly OK\"}" 2>/dev/null || true
)"
RESP_CODE="$(printf '%s\n' "$RESP_RAW" | tail -n1)"
RESP_BODY="$(printf '%s\n' "$RESP_RAW" | sed '$d')"
if [ "$RESP_CODE" = "200" ]; then
  pass "/v1/responses returns HTTP 200"
else
  fail "/v1/responses returns HTTP $RESP_CODE"
fi

if has_jq; then
  RESP_TEXT="$(
    echo "$RESP_BODY" | jq -r '
      .output_text
      // ([.output[]?.content[]? | select(.type == "output_text") | .text] | join(""))
      // ""
    ' 2>/dev/null || true
  )"
else
  RESP_TEXT=""
fi

if [ -n "$RESP_TEXT" ] && [ "$RESP_TEXT" != "null" ]; then
  pass "/v1/responses returns non-empty assistant text"
else
  fail "/v1/responses assistant text is empty or missing"
fi

# 3) /v1/responses stream
STREAM_OUT="$(
  curl -sS -N -X POST "$BASE_URL/v1/responses" \
    -H "content-type: application/json" \
    -H "authorization: Bearer $API_KEY" \
    -d "{\"model\":\"$MODEL\",\"input\":\"Reply with exactly OK\",\"stream\":true}" 2>/dev/null | head -n 80
)"
if printf '%s\n' "$STREAM_OUT" | grep -q 'response\.output_text\.delta\|output_text\|data: \[DONE\]'; then
  pass "/v1/responses stream emits events"
else
  fail "/v1/responses stream missing expected events"
fi

echo
echo "Summary: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
