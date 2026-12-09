"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const { groqChat, GroqError } = require("../groq_client");

const options = { apiKey: "test-key", systemPrompt: "test", prompt: "question" };
const response = (status, payload, headers = {}) => ({
  status,
  ok: status >= 200 && status < 300,
  headers: new Headers(headers),
  text: async () => JSON.stringify(payload)
});

test("returns the actual model and answer without exposing the key", async () => {
  let called = 0;
  const result = await groqChat({
    ...options,
    fetchImpl: async (url, request) => {
      called++;
      assert.equal(url, "https://api.groq.com/openai/v1/chat/completions");
      assert.equal(request.headers.Authorization, "Bearer test-key");
      return response(200, { model: "test-model", choices: [{ message: { content: "  answer  " } }] });
    }
  });
  assert.equal(called, 1);
  assert.deepEqual(result, { text: "answer", model: "test-model" });
});

test("retries a short provider-specified 429 delay once", async () => {
  let called = 0;
  const sleeps = [];
  const result = await groqChat({
    ...options,
    sleep: async ms => sleeps.push(ms),
    fetchImpl: async () => ++called === 1
      ? response(429, {}, { "retry-after": "2" })
      : response(200, { choices: [{ message: { content: "ready" } }] })
  });
  assert.equal(result.text, "ready");
  assert.equal(called, 2);
  assert.deepEqual(sleeps, [2000]);
});

test("does not wait or loop on long or missing retry delays", async () => {
  for (const headers of [{ "retry-after": "60" }, {}]) {
    let called = 0;
    await assert.rejects(groqChat({
      ...options,
      sleep: async () => assert.fail("should not sleep"),
      fetchImpl: async () => { called++; return response(429, {}, headers); }
    }), error => error instanceof GroqError && error.status === 429);
    assert.equal(called, 1);
  }
});

test("rejects malformed provider output without leaking its body", async () => {
  await assert.rejects(groqChat({ ...options, fetchImpl: async () => response(200, { error: "private" }) }),
    error => error instanceof GroqError && !error.message.includes("private"));
});
