import {test,expect} from 'bun:test';
import {modifiedClick,metadataValue} from '../../assets/dist/reader.mjs';
import {validateIndex,htmlExcerpt,buildPaletteItems} from '../../assets/dist/ux.mjs';
test('all native modifier clicks remain native',()=>{
 for(const key of ['altKey','ctrlKey','metaKey','shiftKey'])expect(modifiedClick({[key]:true})).toBe(true);
 expect(modifiedClick({})).toBeFalsy();
});

test('empty metadata fields use a visible placeholder',()=>{
 for(const value of [null,undefined,''])expect(metadataValue(value)).toBe('—');
 expect(metadataValue('2026-12-26')).toBe('2026-12-26');
});

test('cached index domain shape is validated before use',()=>{
 expect(validateIndex({notes:[{id:'one',title:'One',sequence:'',tags:[]}],views:[]})).toBe(true);
 for(const value of [null,{}, {notes:[],views:null}, {notes:[{id:'one'}],views:[]}])expect(validateIndex(value)).toBeFalsy();
});

test('htmlExcerpt strips tags and truncates long text',()=>{
 expect(htmlExcerpt('<p>Hello <b>world</b></p>\n<p>Next</p>', 50)).toBe('Hello world Next');
 expect(htmlExcerpt('<p>abcdefghij</p>', 5)).toBe('abcde…');
});

test('buildPaletteItems includes views, settings, and notes',()=>{
 const noop = () => {};
 const items = buildPaletteItems(
   {views:[{name:'Work',filter:'+work'}],notes:[{id:'n1',title:'Alpha',sequence:'1a',tags:['dev']}]},
   {activate:noop,applyView:noop,isMetadataShown:()=>true,toggleMetadata:noop,openFilter:noop,refresh:noop,setTheme:noop,setFont:noop,openNote:noop}
 );
 expect(items.some((i)=>i.kind==='view' && i.label==='View: Tree')).toBe(true);
 expect(items.some((i)=>i.kind==='view' && i.label==='Saved view: Work')).toBe(true);
 expect(items.some((i)=>i.kind==='setting' && i.label==='Hide note metadata box')).toBe(true);
 expect(items.some((i)=>i.kind==='note' && i.label==='Alpha')).toBe(true);
});
