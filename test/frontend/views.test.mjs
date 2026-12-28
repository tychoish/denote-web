import { test, expect } from "bun:test";
import { parseFilter, matchesFilter } from "../../assets/dist/filter.mjs";
import { withinPrefix, retainAncestors } from "../../assets/dist/tree.mjs";
import { sortNotes } from "../../assets/dist/table.mjs";
import { noteURL, srcURL, selectTab } from "../../assets/dist/reader.mjs";
const parent = {id:"a",title:"Parent",sequence:"7a",tags:["context"]};
const child = {id:"b",title:"Child",sequence:"7a10",tags:["work"]};
test("composable tag and component prefix filters", () => {
  expect(matchesFilter(child, parseFilter("+work -done seq:7a"))).toBe(true);
  expect(matchesFilter(parent, parseFilter("+work"))).toBe(false);
  expect(withinPrefix("7a1", "7a10")).toBe(false);
  expect(withinPrefix("1=2", "1=20")).toBe(false);
});
test("filtered hierarchy retains dimmed parent", () => {
  const tree = retainAncestors([parent, child], [child], "7a");
  expect(tree.map(n=>[n.id,n.dimmed])).toEqual([["a",true],["b",false]]);
});
test("sequence table sorting is natural and does not mutate", () => {
  const notes = [{sequence:"7a10"},{sequence:"7a2"}];
  expect(sortNotes(notes,"sequence",false).map(n=>n.sequence)).toEqual(["7a2","7a10"]);
  expect(notes[0].sequence).toBe("7a10");
});
test("mobile tab validation and stable mounted links", () => {
  expect(selectTab("reader")).toBe("reader");
  expect(selectTab("search")).toBe("tree");
  expect(selectTab("invalid")).toBe("tree");
  expect(noteURL("/denote","20261226T090000")).toBe("/denote/n/20261226T090000");
  expect(srcURL("/denote","20261226T090000--a.org")).toBe("/denote/src/20261226T090000--a.org");
});
test('nested boolean filters reject malformed forms',()=>{
 expect(matchesFilter(child,parseFilter('(and +work (not +done))'))).toBe(true);
 expect(matchesFilter(child,parseFilter('(tags +other +work)'))).toBe(true);
 expect(()=>parseFilter('(not +a +b)')).toThrow();
 expect(()=>parseFilter('(and +a')).toThrow();
});
test('unsequenced notes are not retained as false ancestors',()=>{
 const unsequenced={id:'u',sequence:'',tags:[],title:'Unsequenced'};
 expect(retainAncestors([unsequenced,parent,child],[child],'').map(n=>n.id)).toEqual(['a','b']);
});
