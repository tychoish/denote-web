import { test, expect } from "bun:test";
import { initialState } from "../../assets/dist/denote-app.mjs";
test("starts in read-only tree browsing state", () => {
  expect(initialState()).toEqual({tab: "tree", query: "", notes: []});
});
