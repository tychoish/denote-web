import assert from 'node:assert/strict';
import {test} from 'node:test';
import {modifiedClick,metadataValue} from '../../assets/dist/reader.mjs';
import {validateIndex,htmlExcerpt,buildPaletteItems} from '../../assets/dist/ux.mjs';
test('all native modifier clicks remain native',()=>{
 for(const key of ['altKey','ctrlKey','metaKey','shiftKey'])assert.strictEqual(modifiedClick({[key]:true}),true);
 assert.ok(!modifiedClick({}));
});

test('empty metadata fields use a visible placeholder',()=>{
 for(const value of [null,undefined,''])assert.strictEqual(metadataValue(value),'—');
 assert.strictEqual(metadataValue('2026-12-26'),'2026-12-26');
});

test('cached index domain shape is validated before use',()=>{
 assert.strictEqual(validateIndex({notes:[{id:'one',title:'One',sequence:'',tags:[]}],views:[]}),true);
 for(const value of [null,{}, {notes:[],views:null}, {notes:[{id:'one'}],views:[]}])assert.ok(!validateIndex(value));
});

test('htmlExcerpt strips tags and truncates long text',()=>{
 assert.strictEqual(htmlExcerpt('<p>Hello <b>world</b></p>\n<p>Next</p>', 50),'Hello world Next');
 assert.strictEqual(htmlExcerpt('<p>abcdefghij</p>', 5),'abcde…');
});

test('buildPaletteItems includes views, settings, and notes',()=>{
 const noop = () => {};
 const items = buildPaletteItems(
   {views:[{name:'Work',filter:'+work'}],notes:[{id:'n1',title:'Alpha',sequence:'1a',tags:['dev']}]},
   {activate:noop,applyView:noop,isMetadataShown:()=>true,toggleMetadata:noop,openFilter:noop,refresh:noop,setTheme:noop,setFont:noop,openNote:noop}
 );
 assert.strictEqual(items.some((i)=>i.kind==='view' && i.label==='View: Tree'),true);
 assert.strictEqual(items.some((i)=>i.kind==='view' && i.label==='Saved view: Work'),true);
 assert.strictEqual(items.some((i)=>i.kind==='setting' && i.label==='Hide note metadata box'),true);
 assert.strictEqual(items.some((i)=>i.kind==='note' && i.label==='Alpha'),true);
});
