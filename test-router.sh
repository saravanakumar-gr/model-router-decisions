#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Automated Verification Suite for Model Router Decisions (REST & SSE)
# ==============================================================================
# Usage:
#   export ROUTER_URL="https://<YOUR_APIGEE_HOSTNAME>/model-router-decisions"
#   export ROUTER_API_KEY="<YOUR_APIGEE_CONSUMER_KEY>"
#   ./test-router.sh
# ==============================================================================

ROUTER_URL="${ROUTER_URL:-https://<YOUR_APIGEE_HOSTNAME>/model-router-decisions}"
API_KEY="${ROUTER_API_KEY:-}"

if [ -z "${API_KEY}" ]; then
  echo "Error: Please export ROUTER_URL and ROUTER_API_KEY before running ./test-router.sh"
  exit 1
fi

echo "=============================================================================="
echo "Testing Apigee Model Router Decisions (REST & SSE): ${ROUTER_URL}"
echo "=============================================================================="

echo ""
echo "==> Test 1: Unauthenticated Request (Expect HTTP 401)"
CODE_1=$(curl -s -o /dev/null -w "%{http_code}" -X POST "${ROUTER_URL}" \
  -H "Content-Type: application/json" \
  -d '{"prompt":"What is 2 + 2?"}')
echo "    HTTP Status: ${CODE_1}"
if [ "${CODE_1}" = "401" ]; then
  echo "    [PASS] Unauthenticated request rejected with 401."
else
  echo "    [FAIL] Expected 401, got ${CODE_1}."
  exit 1
fi

HEADERS_TMP="$(mktemp)"
BODY_TMP="$(mktemp)"
trap 'rm -f "${HEADERS_TMP}" "${BODY_TMP}"' EXIT

echo ""
echo "==> Test 2: SIMPLE Prompt (REST -> gemini-3.5-flash-lite)"
curl -s -D "${HEADERS_TMP}" -o "${BODY_TMP}" -X POST "${ROUTER_URL}" \
  -H "x-api-key: ${API_KEY}" \
  -H "Content-Type: application/json" \
  -d '{"prompt":"What is the capital of France?"}'

if grep -iq "x-routed-model: gemini-3.5-flash-lite" "${HEADERS_TMP}" && grep -iq "Paris" "${BODY_TMP}"; then
  echo "    [PASS] SIMPLE prompt routed to gemini-3.5-flash-lite (REST)."
else
  echo "    [FAIL] Expected gemini-3.5-flash-lite response with Paris:"
  cat "${HEADERS_TMP}"
  cat "${BODY_TMP}"
  exit 1
fi

echo ""
echo "==> Test 3: MEDIUM Prompt (REST -> gemini-3.8-flash)"
curl -s -D "${HEADERS_TMP}" -o "${BODY_TMP}" -X POST "${ROUTER_URL}" \
  -H "x-api-key: ${API_KEY}" \
  -H "Content-Type: application/json" \
  -d '{"prompt":"Write a Python function to group transactions by category and include two brief pytest unit tests."}'

if grep -iq "x-routed-model: gemini-3.8-flash" "${HEADERS_TMP}" && grep -iq '"modelVersion".*"gemini-3.8-flash"' "${BODY_TMP}"; then
  echo "    [PASS] MEDIUM prompt routed to gemini-3.8-flash (REST)."
else
  echo "    [FAIL] Expected gemini-3.8-flash response:"
  cat "${HEADERS_TMP}"
  cat "${BODY_TMP}"
  exit 1
fi

echo ""
echo "==> Test 4: COMPLEX Prompt (REST -> gemini-4-argon)"
curl -s -D "${HEADERS_TMP}" -o "${BODY_TMP}" -X POST "${ROUTER_URL}" \
  -H "x-api-key: ${API_KEY}" \
  -H "Content-Type: application/json" \
  -d '{"prompt":"In 3 concise bullet points, compare PBFT vs HotStuff consensus complexity and explain why partial synchrony circumvents FLP impossibility.","generationConfig":{"temperature":0.2,"maxOutputTokens":512,"thinkingConfig":{"thinkingLevel":"LOW"}}}'

if grep -iq "x-routed-model: gemini-4-argon" "${HEADERS_TMP}" && grep -iq '"modelVersion".*"gemini-4-argon"' "${BODY_TMP}"; then
  echo "    [PASS] COMPLEX prompt routed to gemini-4-argon (REST)."
else
  echo "    [FAIL] Expected gemini-4-argon response:"
  cat "${HEADERS_TMP}"
  cat "${BODY_TMP}"
  exit 1
fi

echo ""
echo "==> Test 5: SIMPLE Prompt (SSE via ?alt=sse -> gemini-3.5-flash-lite)"
curl -s -N --http1.1 -D "${HEADERS_TMP}" -o "${BODY_TMP}" -X POST "${ROUTER_URL}?alt=sse" \
  -H "x-api-key: ${API_KEY}" \
  -H "Content-Type: application/json" \
  -d '{"prompt":"Count from 1 to 5 in English words."}'

if grep -iq "content-type: text/event-stream" "${HEADERS_TMP}" && grep -iq "x-routed-model: gemini-3.5-flash-lite" "${HEADERS_TMP}" && grep -q "^data:" "${BODY_TMP}"; then
  echo "    [PASS] SIMPLE SSE streamed text/event-stream from gemini-3.5-flash-lite."
else
  echo "    [FAIL] Expected SSE stream from gemini-3.5-flash-lite:"
  cat "${HEADERS_TMP}"
  head -n 20 "${BODY_TMP}"
  exit 1
fi

echo ""
echo "==> Test 6: COMPLEX Prompt (SSE via ?alt=sse -> gemini-4-argon)"
curl -s -N --http1.1 -D "${HEADERS_TMP}" -o "${BODY_TMP}" -X POST "${ROUTER_URL}?alt=sse" \
  -H "x-api-key: ${API_KEY}" \
  -H "Content-Type: application/json" \
  -d '{"prompt":"Design a multi-region active-active distributed ledger with Byzantine fault tolerance and summarize safety and liveness properties in 4 concise bullets.","generationConfig":{"temperature":0.2,"maxOutputTokens":512,"thinkingConfig":{"thinkingLevel":"LOW"}}}'

if grep -iq "content-type: text/event-stream" "${HEADERS_TMP}" && grep -iq "x-routed-model: gemini-4-argon" "${HEADERS_TMP}" && grep -q "^data:" "${BODY_TMP}"; then
  echo "    [PASS] COMPLEX SSE streamed text/event-stream from gemini-4-argon."
else
  echo "    [FAIL] Expected SSE stream from gemini-4-argon:"
  cat "${HEADERS_TMP}"
  head -n 20 "${BODY_TMP}"
  exit 1
fi

echo ""
echo "=============================================================================="
echo "ALL 6 MODEL ROUTER DECISIONS TESTS PASSED!"
echo "=============================================================================="
