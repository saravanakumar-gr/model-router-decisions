# Apigee AI Model Router using Gemini Decisions API

This repository demonstrates a lightweight AI Model Router in Apigee X using the [Gemini Decisions API](https://blog.google/innovation-and-ai/technology/developers-tools/gemini-decisions-api/).

It uses the Gemini Decisions API (`gemini-decision-1`) as a fast, zero output token classifier, resolves allowed models and tier mappings directly from configurable **API Product LLM Operations**, and dynamically rewrites a single **Gemini Platform (formerly Vertex AI)** TargetEndpoint URL that supports both REST and SSE streaming.

| Complexity Tier (`tier` attribute) | Tier Role | Allowed Target Model |
| :--- | :--- | :--- |
| **`simple`** | Lightweight & Fast Responder | **Gemini 3.5 Flash-Lite** (`gemini-3.5-flash-lite`) |
| **`medium`** | Mid-Tier Workhorse | **Gemini 3.8 Flash** (`gemini-3.8-flash`) |
| **`complex`** | High-Reasoning & Flagship Tier | **Gemini 4 Argon** (`gemini-4-argon`) |

### Key Highlights
* **Zero output token classification**: Uses `gemini-decision-1` (`https://generativelanguage.googleapis.com/v1beta/decisions`) to classify prompt complexity into `simple`, `medium`, or `complex` with calibrated confidence scores.
* **API Product LLM Operations Governance**: Allowed models, token quotas, and `tier` (`simple` / `medium` / `complex`) mappings live directly in [`api-product.json`](./api-product.json), along with an API Product level `default_model` custom attribute used as the fallback if a classified tier is not configured for that product. Different API Products can expose different model tiers and defaults without modifying the proxy.
* **Single TargetEndpoint for REST & SSE**: Dynamically rewrites `https://<VERTEX_ENDPOINT>/v1/projects/<YOUR_GCP_PROJECT_ID>/locations/<VERTEX_REGION>/publishers/google/models/` to either `<model>:generateContent` (REST) or `<model>:streamGenerateContent?alt=sse` (SSE).
* **Keyless Google Cloud Authentication**: Uses Apigee's native `<GoogleAccessToken>` for both the Gemini Decisions API and Vertex AI.
* **Out of the box Policies Only**: Built entirely with native Apigee policies (`VerifyAPIKey`, `ExtractVariables`, `AssignMessage`, `ServiceCallout`) for easy maintenance.

---

## How It Works

1. **Authenticate & Load Allowed Models**: Apigee validates `x-api-key` against the API Product and loads the caller's authorized **LLM Operations** (along with each model's `tier` custom attribute).
2. **Classify Prompt**: Apigee extracts the prompt (supporting both shorthand `{"prompt": "..."}` and standard Vertex Gemini `{"contents": [...]}` payloads) and calls `gemini-decision-1` via the Gemini Decisions API to classify it as `simple`, `medium`, or `complex`.
3. **Resolve Model & Rewrite Target URL**: Apigee matches the classified tier against the API Product's allowed LLM Operations (falling back to the API Product's `default_model` custom attribute if that tier is not enabled for the product) and rewrites the single Vertex AI target URL for either **REST** (`:generateContent`) or **SSE** (`:streamGenerateContent?alt=sse`).
4. **Return Response with Routing Metadata**: The Vertex AI response (JSON or `text/event-stream`) is returned to the caller with `X-Classifier-Model`, `X-Model-Classification`, `X-Decision-Confidence`, `X-Decision-Probabilities`, `X-Routed-Model`, `X-Target-Mode`, and `X-API-Product` headers.

---

## Quickstart

### Prerequisites
* Enable `aiplatform.googleapis.com` and `generativelanguage.googleapis.com` in your GCP project.
* Configure Application Default Credentials (`gcloud auth application-default login`).

### 1. Deploy to Apigee X

Set your GCP Project / Apigee Organization, Environment, Environment Group Hostname, and optional Vertex AI Region (defaults to `global`), then run [`./deploy.sh`](./deploy.sh):

```bash
export PROJECT_ID="<YOUR_GCP_PROJECT_ID>"
export APIGEE_ENV="<YOUR_APIGEE_ENV>"
export APIGEE_HOST="<YOUR_APIGEE_HOSTNAME>"
export VERTEX_REGION="global" # Optional (defaults to global)

./deploy.sh
```

`./deploy.sh` automatically:
1. Creates the `llm-proxy@${PROJECT_ID}.iam.gserviceaccount.com` Service Account and grants `roles/aiplatform.user` (if not already present).
2. Substitutes `${PROJECT_ID}`, `${VERTEX_REGION}`, and `${VERTEX_ENDPOINT}` in a temporary build copy (keeping your git working tree clean), packages, imports, and deploys `model-router-decisions`.
3. Configures the API Product (`model-router-decisions-product`) with LLM Operations from [`api-product.json`](./api-product.json).
4. Creates the Developer and Developer App (`model-router-decisions-app`) and prints your **Consumer API Key**.

---

### 2. Verify REST & SSE Routing (`./test-router.sh`)

```bash
export ROUTER_URL="https://${APIGEE_HOST}/model-router-decisions"
export ROUTER_API_KEY="<YOUR_APIGEE_CONSUMER_KEY>"

./test-router.sh
```

---

### 3. Example Requests

#### Example A: `simple` Prompt (REST → `gemini-3.5-flash-lite`)

```bash
curl -i -X POST "https://<YOUR_APIGEE_HOSTNAME>/model-router-decisions" \
  -H "x-api-key: <YOUR_APIGEE_CONSUMER_KEY>" \
  -H "Content-Type: application/json" \
  -d '{"prompt": "What is the capital of France?"}'
```

Response headers include:
```http
HTTP/2 200
content-type: application/json; charset=UTF-8
x-classifier-model: gemini-decision-1
x-model-classification: simple
x-routed-model: gemini-3.5-flash-lite
x-target-mode: REST
x-routing-source: apiproduct-llm-operations
```

#### Example B: `medium` Prompt (REST → `gemini-3.8-flash`)

```bash
curl -i -X POST "https://<YOUR_APIGEE_HOSTNAME>/model-router-decisions" \
  -H "x-api-key: <YOUR_APIGEE_CONSUMER_KEY>" \
  -H "Content-Type: application/json" \
  -d '{
    "prompt": "Write a Python function to group transactions by category and include two pytest unit tests."
  }'
```

#### Example C: `complex` Prompt (SSE → `gemini-4-argon`)

Append `?alt=sse` (or call `/streamGenerateContent?alt=sse`, or pass `Accept: text/event-stream`) to stream chunks via SSE from the same target endpoint:

```bash
curl -i -N -X POST "https://<YOUR_APIGEE_HOSTNAME>/model-router-decisions?alt=sse" \
  -H "x-api-key: <YOUR_APIGEE_CONSUMER_KEY>" \
  -H "Content-Type: application/json" \
  -d '{
    "prompt": "Design a multi-region active-active BFT distributed ledger and analyze safety and liveness under partial synchrony."
  }'
```

Response headers include:
```http
HTTP/2 200
content-type: text/event-stream
x-classifier-model: gemini-decision-1
x-model-classification: complex
x-routed-model: gemini-4-argon
x-target-mode: SSE
x-routing-source: apiproduct-llm-operations
```

#### Example D: Standard Vertex Gemini `contents` Payload (SSE)

```bash
curl -i -N -X POST "https://<YOUR_APIGEE_HOSTNAME>/model-router-decisions/streamGenerateContent?alt=sse" \
  -H "x-api-key: <YOUR_APIGEE_CONSUMER_KEY>" \
  -H "Content-Type: application/json" \
  -d '{
    "contents": [
      {
        "role": "user",
        "parts": [
          { "text": "Write a SQL window function query to find the top 3 customers by revenue per region." }
        ]
      }
    ],
    "generationConfig": { "temperature": 0.2, "maxOutputTokens": 512 }
  }'
```
