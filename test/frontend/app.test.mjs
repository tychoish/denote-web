import { test, expect } from "bun:test";
import { initialState, shouldRefreshMessage } from "../../assets/dist/denote-app.mjs";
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
