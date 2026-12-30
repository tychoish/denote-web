import assert from "node:assert/strict";
import { test } from "node:test";
import { initialState, shouldRefreshMessage, boot } from "../../assets/dist/denote-app.mjs";
test("starts in read-only tree browsing state", () => {
  assert.deepStrictEqual(initialState(), {tab: "tree", query: "", notes: []});
});
test("ignores websocket control acks and refreshes on data updates", () => {
  assert.strictEqual(shouldRefreshMessage('{"type":"subscribed","topic":"index-updated"}'), false);
  assert.strictEqual(shouldRefreshMessage('{"type":"unsubscribed","topic":"sync-status"}'), false);
  assert.strictEqual(shouldRefreshMessage('{"type":"pong"}'), false);
  assert.strictEqual(shouldRefreshMessage('{"count":5}'), true);
  assert.strictEqual(shouldRefreshMessage('{"status":"idle","inFlight":false}'), true);
  assert.strictEqual(shouldRefreshMessage('not-json'), true);
});
test("handles pre-parsed objects in shouldRefreshMessage", () => {
  assert.strictEqual(shouldRefreshMessage({type: "subscribed", topic: "index-updated"}), false);
  assert.strictEqual(shouldRefreshMessage({type: "unsubscribed", topic: "sync-status"}), false);
  assert.strictEqual(shouldRefreshMessage({type: "pong"}), false);
  assert.strictEqual(shouldRefreshMessage({count: 5}), true);
  assert.strictEqual(shouldRefreshMessage({status: "idle", inFlight: false}), true);
  assert.strictEqual(shouldRefreshMessage(null), true);
});
test("surfaces module load failures through boot catch path", async () => {
  const status = {textContent: ""};
  const cacheStatus = {textContent: ""};
  const doc = {
    getElementById(id) {
      if (id === "denote-status") return status;
      if (id === "denote-cache-status") return cacheStatus;
      return null;
    }
  };
  await boot(doc, "/denote", () => Promise.reject(new Error("boom")));
  assert.strictEqual(status.textContent, "Failed to load application: boom");
  assert.strictEqual(cacheStatus.textContent, "Load failed · retry refresh");

  status.textContent = "";
  cacheStatus.textContent = "";
  await boot(doc, "/denote", () => Promise.reject("raw failure"));
  assert.strictEqual(status.textContent, "Failed to load application: raw failure");
  assert.strictEqual(cacheStatus.textContent, "Load failed · retry refresh");
});
