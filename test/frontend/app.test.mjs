import { test, expect } from "bun:test";
import { initialState, shouldRefreshMessage, boot } from "../../assets/dist/denote-app.mjs";
test("starts in read-only tree browsing state", () => {
  expect(initialState()).toEqual({tab: "tree", query: "", notes: []});
});
test("ignores websocket control acks and refreshes on data updates", () => {
  expect(shouldRefreshMessage('{"type":"subscribed","topic":"index-updated"}')).toBe(false);
  expect(shouldRefreshMessage('{"type":"unsubscribed","topic":"sync-status"}')).toBe(false);
  expect(shouldRefreshMessage('{"type":"pong"}')).toBe(false);
  expect(shouldRefreshMessage('{"count":5}')).toBe(true);
  expect(shouldRefreshMessage('{"status":"idle","inFlight":false}')).toBe(true);
  expect(shouldRefreshMessage('not-json')).toBe(true);
});
test("handles pre-parsed objects in shouldRefreshMessage", () => {
  expect(shouldRefreshMessage({type: "subscribed", topic: "index-updated"})).toBe(false);
  expect(shouldRefreshMessage({type: "unsubscribed", topic: "sync-status"})).toBe(false);
  expect(shouldRefreshMessage({type: "pong"})).toBe(false);
  expect(shouldRefreshMessage({count: 5})).toBe(true);
  expect(shouldRefreshMessage({status: "idle", inFlight: false})).toBe(true);
  expect(shouldRefreshMessage(null)).toBe(true);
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
  expect(status.textContent).toBe("Failed to load application: boom");
  expect(cacheStatus.textContent).toBe("Load failed · retry refresh");

  status.textContent = "";
  cacheStatus.textContent = "";
  await boot(doc, "/denote", () => Promise.reject("raw failure"));
  expect(status.textContent).toBe("Failed to load application: raw failure");
  expect(cacheStatus.textContent).toBe("Load failed · retry refresh");
});
