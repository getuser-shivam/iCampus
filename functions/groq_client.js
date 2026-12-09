"use strict";

const DEFAULT_MODEL = "openai/gpt-oss-120b";

class GroqError extends Error {
  constructor(message, { status = 0, retryAfterSeconds = 0 } = {}) {
    super(message);
    this.name = "GroqError";
    this.status = status;
    this.retryAfterSeconds = retryAfterSeconds;
  }
}

async function groqChat({ apiKey, systemPrompt, prompt, jsonResponse = false, model = DEFAULT_MODEL, fetchImpl = fetch, sleep = ms => new Promise(resolve => setTimeout(resolve, ms)) }) {
  if (!apiKey) throw new GroqError("Learning AI is not configured.");
  const body = {
    model,
    temperature: 0.35,
    max_tokens: jsonResponse ? 1200 : 900,
    messages: [
      { role: "system", content: systemPrompt },
      { role: "user", content: prompt }
    ]
  };
  if (jsonResponse) body.response_format = { type: "json_object" };

  for (let attempt = 0; attempt < 2; attempt++) {
    const result = await fetchImpl("https://api.groq.com/openai/v1/chat/completions", {
      method: "POST",
      headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(25000)
    });
    const responseText = await result.text();
    if (!result.ok) {
      const retryValue = Number(result.headers.get("retry-after"));
      const retryAfterSeconds = Number.isFinite(retryValue) && retryValue > 0 ? retryValue : 0;
      if (result.status === 429 && attempt === 0 && retryAfterSeconds > 0 && retryAfterSeconds <= 3) {
        await sleep(retryAfterSeconds * 1000);
        continue;
      }
      throw new GroqError("Learning AI is temporarily unavailable.", { status: result.status, retryAfterSeconds });
    }
    let decoded;
    try {
      decoded = JSON.parse(responseText);
    } catch (_) {
      throw new GroqError("Learning AI returned an invalid response.");
    }
    const text = decoded?.choices?.[0]?.message?.content;
    if (typeof text !== "string" || !text.trim() || text.length > 16000) {
      throw new GroqError("Learning AI returned no usable answer.");
    }
    return { text: text.trim(), model: decoded.model || model };
  }
  throw new GroqError("Learning AI is temporarily unavailable.");
}

module.exports = { DEFAULT_MODEL, GroqError, groqChat };
