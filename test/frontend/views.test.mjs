import { test, expect } from "bun:test";
import { parseFilter, matchesFilter } from "../../assets/dist/filter.mjs";
import {
  withinPrefix,
  retainAncestors,
  buildTreeData,
  cycleNextState,
  effectiveCycleState,
  scopeBreadcrumbs,
  ancestorIdsFor,
} from "../../assets/dist/tree.mjs";
import { sortNotes, copyLinkURL } from "../../assets/dist/table.mjs";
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
test('buildTreeData separates branches, counts descendants, and computes depths',()=>{
 const grand={id:'c',title:'Grandchild',sequence:'7a10a',tags:[]};
 const leaf={id:'u',title:'Solo',sequence:'',tags:[]};
 const data=buildTreeData([grand,leaf,child,parent],'',0);
 expect(data.roots.map(e=>e.note.id)).toEqual(['a','u']);
 expect(data.roots[0].descendants).toBe(2);
 expect(data.roots[1].descendants).toBe(0);
 expect(data.branchIds).toEqual(['a','b']);
 expect(data.branchEntries).toEqual([{id:'a',depth:0},{id:'b',depth:1}]);
 expect(data.maxBranchDepth).toBe(1);
 expect([...ancestorIdsFor(data.nodes,'c')]).toEqual(['b','a']);
 expect([...ancestorIdsFor(data.nodes,'u')]).toEqual([]);
});
test('cycleNextState mirrors outline-cycle-buffer and skips redundant level for flat trees',()=>{
 expect(cycleNextState('collapsed',0)).toBe('expanded');
 expect(cycleNextState('expanded',0)).toBe('collapsed');
 expect(cycleNextState('collapsed',1)).toBe('children');
 expect(cycleNextState('children',1)).toBe('expanded');
 expect(cycleNextState('expanded',1)).toBe('collapsed');
 expect(cycleNextState('mixed',1)).toBe('expanded');
 const entries=[{id:'a',depth:0},{id:'b',depth:1}];
 expect(effectiveCycleState(entries,()=>false)).toBe('collapsed');
 expect(effectiveCycleState(entries,id=>id==='a')).toBe('children');
 expect(effectiveCycleState(entries,()=>true)).toBe('expanded');
 expect(effectiveCycleState(entries,id=>id==='b')).toBe('mixed');
});
test('copyLinkURL resolves absolute note URL when document location exists',()=>{
 const doc={defaultView:{location:{href:'https://notes.example/denote/'}}};
 expect(copyLinkURL(doc,'/denote','20261226T090000')).toBe('https://notes.example/denote/n/20261226T090000');
 expect(copyLinkURL({},'/denote','20261226T090000')).toBe('/denote/n/20261226T090000');
});
test('scopeBreadcrumbs orders ancestors and synthesizes missing target scope',()=>{
 const grand={id:'c',title:'Grandchild',sequence:'7a10a',tags:[]};
 expect(scopeBreadcrumbs([grand,child,parent],'7a10')).toEqual([
   {sequence:'7a',title:'Parent'},
   {sequence:'7a10',title:'Child'},
 ]);
 expect(scopeBreadcrumbs([parent],'7a99')).toEqual([
   {sequence:'7a',title:'Parent'},
   {sequence:'7a99',title:''},
 ]);
 expect(scopeBreadcrumbs([parent],'')).toEqual([]);
});
