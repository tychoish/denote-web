import {test,expect} from 'bun:test';
import {modifiedClick,metadataValue} from '../../assets/dist/reader.mjs';
import {validateIndex} from '../../assets/dist/ux.mjs';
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
