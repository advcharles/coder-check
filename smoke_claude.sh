#!/usr/bin/env bash
set -u

BASE_URL="${BASE_URL:-http://127.0.0.1:8080}"
API_KEY="${API_KEY:-sk-123456}"
MODEL="${MODEL:-claude-sonnet-4.6}"

usage() {
  cat <<'EOF'
Usage:
  BASE_URL=<url> API_KEY=<key> MODEL=<model> ./smoke_claude.sh

Environment variables:
  BASE_URL  Claude-compatible base URL
            Default: http://127.0.0.1:8080
  API_KEY   Token sent as both x-api-key and Bearer auth
            Default: sk-123456
  MODEL     Model name used for message tests
            Default: claude-sonnet-4.6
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

echo "== Claude Smoke Test =="
echo "BASE_URL=$BASE_URL MODEL=$MODEL"
echo

# 1) /v1/models is optional in some routers; validate if present
MODELS_RAW="$(
  curl -sS -w '\n%{http_code}' "$BASE_URL/v1/models" \
    -H "x-api-key: $API_KEY" \
    -H "authorization: Bearer $API_KEY" 2>/dev/null || true
)"
MODELS_CODE="$(printf '%s\n' "$MODELS_RAW" | tail -n1)"
MODELS_BODY="$(printf '%s\n' "$MODELS_RAW" | sed '$d')"

if [ "$MODELS_CODE" = "404" ]; then
  info "/v1/models not implemented by this provider (HTTP 404)"
elif [ "$MODELS_CODE" = "200" ]; then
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
else
  fail "/v1/models returns HTTP $MODELS_CODE"
fi

# 2) /v1/messages non-stream
MSG_RAW="$(
  curl -sS -w '\n%{http_code}' -X POST "$BASE_URL/v1/messages" \
    -H "content-type: application/json" \
    -H "x-api-key: $API_KEY" \
    -H "authorization: Bearer $API_KEY" \
    -H "anthropic-version: 2023-06-01" \
    -d "{\"model\":\"$MODEL\",\"max_tokens\":64,\"messages\":[{\"role\":\"user\",\"content\":\"Reply with exactly OK\"}]}" 2>/dev/null || true
)"
MSG_CODE="$(printf '%s\n' "$MSG_RAW" | tail -n1)"
MSG_BODY="$(printf '%s\n' "$MSG_RAW" | sed '$d')"
if [ "$MSG_CODE" = "200" ]; then
  pass "/v1/messages returns HTTP 200"
else
  fail "/v1/messages returns HTTP $MSG_CODE"
  if has_jq; then
    MSG_ERR="$(echo "$MSG_BODY" | jq -r '.error.message // .message // empty' 2>/dev/null || true)"
    if [ -n "$MSG_ERR" ]; then
      info "/v1/messages error: $MSG_ERR"
    fi
  fi
fi

if has_jq; then
  MSG_TEXT="$(echo "$MSG_BODY" | jq -r '[.content[]? | select(.type == "text") | .text] | join("")' 2>/dev/null || true)"
else
  MSG_TEXT=""
fi

if [ -n "$MSG_TEXT" ] && [ "$MSG_TEXT" != "null" ]; then
  pass "/v1/messages returns non-empty text content"
else
  fail "/v1/messages content is empty or missing"
fi

# 3) /v1/messages/count_tokens
COUNT_RAW="$(
  curl -sS -w '\n%{http_code}' -X POST "$BASE_URL/v1/messages/count_tokens" \
    -H "content-type: application/json" \
    -H "x-api-key: $API_KEY" \
    -H "authorization: Bearer $API_KEY" \
    -H "anthropic-version: 2023-06-01" \
    -d "{\"model\":\"$MODEL\",\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}]}" 2>/dev/null || true
)"
COUNT_CODE="$(printf '%s\n' "$COUNT_RAW" | tail -n1)"
if [ "$COUNT_CODE" = "200" ]; then
  pass "/v1/messages/count_tokens returns HTTP 200"
else
  fail "/v1/messages/count_tokens returns HTTP $COUNT_CODE"
fi

# 4) /v1/messages stream
STREAM_OUT="$(
  curl -sS -N -X POST "$BASE_URL/v1/messages" \
    -H "content-type: application/json" \
    -H "x-api-key: $API_KEY" \
    -H "authorization: Bearer $API_KEY" \
    -H "anthropic-version: 2023-06-01" \
    -d "{\"model\":\"$MODEL\",\"max_tokens\":64,\"stream\":true,\"messages\":[{\"role\":\"user\",\"content\":\"Reply with exactly OK\"}]}" 2>/dev/null | head -n 120
)"
if printf '%s\n' "$STREAM_OUT" | grep -q 'content_block_delta\|text_delta\|message_stop\|data: \[DONE\]'; then
  pass "/v1/messages stream emits expected events"
else
  fail "/v1/messages stream missing expected events"
fi

echo
echo "Summary: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
