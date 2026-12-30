import assert from "node:assert/strict";
import { test } from "node:test";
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
  assert.strictEqual(matchesFilter(child, parseFilter("+work -done seq:7a")), true);
  assert.strictEqual(matchesFilter(parent, parseFilter("+work")), false);
  assert.strictEqual(withinPrefix("7a1", "7a10"), false);
  assert.strictEqual(withinPrefix("1=2", "1=20"), false);
});
test("filtered hierarchy retains dimmed parent", () => {
  const tree = retainAncestors([parent, child], [child], "7a");
  assert.deepStrictEqual(tree.map(n=>[n.id,n.dimmed]), [["a",true],["b",false]]);
});
test("sequence table sorting is natural and does not mutate", () => {
  const notes = [{sequence:"7a10"},{sequence:"7a2"}];
  assert.deepStrictEqual(sortNotes(notes,"sequence",false).map(n=>n.sequence), ["7a2","7a10"]);
  assert.strictEqual(notes[0].sequence, "7a10");
});
test("mobile tab validation and stable mounted links", () => {
  assert.strictEqual(selectTab("reader"), "reader");
  assert.strictEqual(selectTab("search"), "tree");
  assert.strictEqual(selectTab("invalid"), "tree");
  assert.strictEqual(noteURL("/denote","20261226T090000"), "/denote/n/20261226T090000");
  assert.strictEqual(textURL("/denote","20261226T090000"), "/denote/read/20261226T090000");
  assert.strictEqual(srcURL("/denote","20261226T090000--a.org"), "/denote/src/20261226T090000--a.org");
});
test("citation drawer parses lowercase and hyphenated keys with URLs", () => {
  const source = ":author: Slavoj Zizek\n:cite-key: zizek2001\n:link: http://lacan.com/replenin.htm";
  assert.deepStrictEqual(parseDrawerPairs(source), [
    ["author", "Slavoj Zizek"],
    ["cite-key", "zizek2001"],
    ["link", "http://lacan.com/replenin.htm"],
  ]);
  assert.strictEqual(parseDrawerPairs("Not a drawer\nPlain prose"), null);
});
test("retainAncestors isolates separator sequence boundaries", () => {
  const s1 = {id:"1",title:"1=2",sequence:"1=2",tags:[]};
  const s2 = {id:"2",title:"1=20",sequence:"1=20",tags:[]};
  const s3 = {id:"3",title:"12",sequence:"12",tags:[]};
  assert.deepStrictEqual(retainAncestors([s1,s2,s3],[s2],"").map(n=>n.id), ["2"]);
});
test('nested boolean filters reject malformed forms',()=>{
 assert.strictEqual(matchesFilter(child,parseFilter('(and +work (not +done))')),true);
 assert.strictEqual(matchesFilter(child,parseFilter('(tags +other +work)')),true);
 assert.throws(()=>parseFilter('(not +a +b)'));
 assert.throws(()=>parseFilter('(and +a'));
});
test('unsequenced notes are not retained as false ancestors',()=>{
 const unsequenced={id:'u',sequence:'',tags:[],title:'Unsequenced'};
 assert.deepStrictEqual(retainAncestors([unsequenced,parent,child],[child],'').map(n=>n.id),['a','b']);
});
test('buildTreeData separates branches, counts descendants, and computes depths',()=>{
 const grand={id:'c',title:'Grandchild',sequence:'7a10a',tags:[]};
 const leaf={id:'u',title:'Solo',sequence:'',tags:[]};
 const data=buildTreeData([grand,leaf,child,parent],'',0);
 assert.deepStrictEqual(data.roots.map(e=>e.note.id),['a','u']);
 assert.strictEqual(data.roots[0].descendants,2);
 assert.strictEqual(data.roots[1].descendants,0);
 assert.deepStrictEqual(data.branchIds,['a','b']);
 assert.deepStrictEqual(data.branchEntries,[{id:'a',depth:0},{id:'b',depth:1}]);
 assert.strictEqual(data.maxBranchDepth,1);
 assert.deepStrictEqual([...ancestorIdsFor(data.nodes,'c')],['b','a']);
 assert.deepStrictEqual([...ancestorIdsFor(data.nodes,'u')],[]);
});
test('cycleNextState mirrors outline-cycle-buffer and skips redundant level for flat trees',()=>{
 assert.strictEqual(cycleNextState('collapsed',0),'expanded');
 assert.strictEqual(cycleNextState('expanded',0),'collapsed');
 assert.strictEqual(cycleNextState('collapsed',1),'children');
 assert.strictEqual(cycleNextState('children',1),'expanded');
 assert.strictEqual(cycleNextState('expanded',1),'collapsed');
 assert.strictEqual(cycleNextState('mixed',1),'expanded');
 const entries=[{id:'a',depth:0},{id:'b',depth:1}];
 assert.strictEqual(effectiveCycleState(entries,()=>false),'collapsed');
 assert.strictEqual(effectiveCycleState(entries,id=>id==='a'),'children');
 assert.strictEqual(effectiveCycleState(entries,()=>true),'expanded');
 assert.strictEqual(effectiveCycleState(entries,id=>id==='b'),'mixed');
});
test('copyLinkURL resolves absolute note URL when document location exists',()=>{
 const doc={defaultView:{location:{href:'https://notes.example/denote/'}}};
 assert.strictEqual(copyLinkURL(doc,'/denote','20261226T090000'),'https://notes.example/denote/n/20261226T090000');
 assert.strictEqual(copyLinkURL({},'/denote','20261226T090000'),'/denote/n/20261226T090000');
});
test('scopeBreadcrumbs orders ancestors and synthesizes missing target scope',()=>{
 const grand={id:'c',title:'Grandchild',sequence:'7a10a',tags:[]};
 assert.deepStrictEqual(scopeBreadcrumbs([grand,child,parent],'7a10'),[
   {sequence:'7a',title:'Parent'},
   {sequence:'7a10',title:'Child'},
 ]);
 assert.deepStrictEqual(scopeBreadcrumbs([parent],'7a99'),[
   {sequence:'7a',title:'Parent'},
   {sequence:'7a99',title:''},
 ]);
 assert.deepStrictEqual(scopeBreadcrumbs([parent],''),[]);
});
