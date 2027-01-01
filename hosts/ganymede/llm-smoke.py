"""Run after an upgrade on an idle server. Supply one key via LLAMA_API_KEY."""

import http.client
import json
import os
import sys
from urllib.parse import urlsplit


def require(condition: bool, message: str) -> None:
    if not condition:
        raise SystemExit(message)


def request(key: str, payload: dict | None = None) -> dict:
    url = urlsplit(os.environ.get("LLAMA_URL", "http://10.10.1.15:8080"))
    require(url.scheme in ("http", "https") and bool(url.hostname), "Invalid LLAMA_URL")
    client = http.client.HTTPSConnection if url.scheme == "https" else http.client.HTTPConnection
    conn = client(url.hostname, url.port, timeout=300)
    headers = {"Content-Type": "application/json"}
    if key:
        headers["Authorization"] = "Bearer " + key
    try:
        if payload is None:
            conn.request("GET", "/v1/models", headers=headers)
        else:
            conn.request("POST", "/v1/chat/completions", json.dumps(payload), headers)
        response = conn.getresponse()
        if not key:
            require(response.status == 401, f"Expected 401 without a key, got {response.status}")
            return {}
        require(response.status == 200, f"API returned HTTP {response.status}")
        return json.load(response)
    finally:
        conn.close()


def chat(key: str, prompt: str, **extra) -> dict:
    return request(key, {
        "model": "qwen4",
        "messages": [{"role": "user", "content": prompt}],
        "temperature": 0,
        "reasoning_effort": "off",
        "max_tokens": 128,
        "cache_prompt": False,
        **extra,
    })


def main() -> None:
    key = os.environ.get("LLAMA_API_KEY", "").strip()
    require(bool(key), "Set LLAMA_API_KEY to one valid API key")
    request("")
    models = request(key)["data"]
    windows = {m["id"]: m.get("context_length") for m in models}
    require(windows.get("qwen4") == 262144 and windows.get("inkling") == 131072,
            f"Unexpected router context limits: {windows}")

    schema = {
        "type": "object",
        "properties": {"city": {"type": "string"}},
        "required": ["city"],
        "additionalProperties": False,
    }
    weather = {"name": "get_weather", "description": "Get current weather", "parameters": schema}
    reply = chat(key, "Use get_weather for Oslo.", tools=[{"type": "function", "function": weather}])
    calls = reply["choices"][0]["message"].get("tool_calls") or []
    require(len(calls) == 1, "Expected exactly one tool call")
    call = calls[0]["function"]
    require(call["name"] == "get_weather" and json.loads(call["arguments"]) == {"city": "Oslo"},
            "Wrong tool or arguments")
    response_format = {"type": "json_schema", "json_schema": {"name": "address", "strict": True, "schema": schema}}
    reply = chat(key, "Extract the city from: 123 Main St, Ottawa, Canada.", response_format=response_format)
    require(json.loads(reply["choices"][0]["message"]["content"]) == {"city": "Ottawa"}, "Wrong JSON extraction")
    print("Authentication, context limits, tool call and schema passed.", flush=True)

    # A short answer is too noisy for a decode measurement. Time a separate coding request.
    reply = chat(key, "Write a Python function that parses nginx access logs, with type hints and three pytest tests.")
    timing = reply["timings"]
    decode = timing["predicted_per_second"]
    require(timing["predicted_n"] >= 100 and 30 <= decode, f"Short or slow decode: {timing}")

    # Exceed the Pascal row-list threshold and require the server to actually read the prefix.
    journal = "".join(f"entry {i}: node {i % 13} recorded {i % 101} queued jobs.\n" for i in range(2500))
    reply = chat(key, "Raven's inventory code is JQ-5912. Archive follows:\n" + journal +
                 "\nWhat is Raven's inventory code? Reply with the code only.")
    require(reply["choices"][0]["message"]["content"].strip() == "JQ-5912", "Long-context retrieval failed")
    timing = reply["timings"]
    read = timing["prompt_per_second"]
    require(timing["prompt_n"] >= 32768 and read >= 300, f"Short or slow prefill: {timing}")
    print(f"Retrieved the code after {timing['prompt_n']} tokens; read {read:.0f}, decoded {decode:.1f} tokens/s.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, http.client.HTTPException, KeyError, IndexError, ValueError) as error:
        sys.exit(f"Smoke check failed: {error}")
