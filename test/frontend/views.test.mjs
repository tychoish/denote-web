import { test, expect } from "bun:test";
import { parseFilter, matchesFilter } from "../../assets/dist/filter.mjs";
import { withinPrefix, retainAncestors } from "../../assets/dist/tree.mjs";
import { sortNotes } from "../../assets/dist/table.mjs";
import { noteURL, textURL, srcURL, selectTab, parseDrawerPairs } from "../../assets/dist/reader.mjs";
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
  expect(textURL("/denote","20261226T090000")).toBe("/denote/read/20261226T090000");
  expect(srcURL("/denote","20261226T090000--a.org")).toBe("/denote/src/20261226T090000--a.org");
});
test("citation drawer parses lowercase and hyphenated keys with URLs", () => {
  const source = ":author: Slavoj Zizek\n:cite-key: zizek2001\n:link: http://lacan.com/replenin.htm";
  expect(parseDrawerPairs(source)).toEqual([
    ["author", "Slavoj Zizek"],
    ["cite-key", "zizek2001"],
    ["link", "http://lacan.com/replenin.htm"],
  ]);
  expect(parseDrawerPairs("Not a drawer\nPlain prose")).toBe(null);
});
test("retainAncestors isolates separator sequence boundaries", () => {
  const s1 = {id:"1",title:"1=2",sequence:"1=2",tags:[]};
  const s2 = {id:"2",title:"1=20",sequence:"1=20",tags:[]};
  const s3 = {id:"3",title:"12",sequence:"12",tags:[]};
  expect(retainAncestors([s1,s2,s3],[s2],"").map(n=>n.id)).toEqual(["2"]);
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
