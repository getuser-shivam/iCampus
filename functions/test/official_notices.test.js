"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const { getOfficialNotices } = require("../official_notices");

test("a failed refresh preserves the last successful retrieval date", async () => {
  const originalFetch = global.fetch;
  const originalNow = Date.now;
  let now = Date.parse("2026-12-09T10:00:00Z");
  try {
    Date.now = () => now;
    global.fetch = async () => ({
      ok: true,
      text: async () => '<a href="/notices/123">Official notice</a><span>2026-12-09</span>'
    });
    const first = await getOfficialNotices();
    assert.equal(first.notices.length, 2);
    assert.equal(first.checkedAt, "2026-12-09T10:00:00.000Z");
    now += 11 * 60 * 1000;
    global.fetch = async () => { throw new Error("offline"); };
    const stale = await getOfficialNotices();
    assert.equal(stale.stale, true);
    assert.equal(stale.checkedAt, first.checkedAt);
    assert.deepEqual(stale.notices, first.notices);
    const cached = await getOfficialNotices();
    assert.equal(cached.stale, true);
    assert.equal(cached.checkedAt, first.checkedAt);
  } finally {
    global.fetch = originalFetch;
    Date.now = originalNow;
  }
});
