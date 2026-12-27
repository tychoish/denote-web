import {test,expect} from 'bun:test';
import {cacheKey,readCache,writeCache} from '../../assets/dist/ux.mjs';
import {modifiedClick,metadataValue} from '../../assets/dist/reader.mjs';
test('metadata cache isolates mounts and survives storage errors',()=>{
 const values=new Map();const win={localStorage:{getItem:k=>values.get(k)||null,setItem:(k,v)=>values.set(k,v)}};
 const index={notes:[{id:'one'}],views:[]};expect(writeCache(win,'/notes',index)).toBe(true);
 expect(readCache(win,'/notes').index).toEqual(index);expect(readCache(win,'/elsewhere')).toBeFalsy();
 values.set(cacheKey('/bad'),'not-json');expect(readCache(win,'/bad')).toBeFalsy();
 const blocked={localStorage:{getItem(){throw Error('blocked')},setItem(){throw Error('blocked')}}};
 expect(readCache(blocked,'/notes')).toBeFalsy();expect(writeCache(blocked,'/notes',index)).toBe(false);
});
test('all native modifier clicks remain native',()=>{
 for(const key of ['altKey','ctrlKey','metaKey','shiftKey'])expect(modifiedClick({[key]:true})).toBe(true);
 expect(modifiedClick({})).toBeFalsy();
});

test('empty metadata fields use a visible placeholder',()=>{
 for(const value of [null,undefined,''])expect(metadataValue(value)).toBe('—');
 expect(metadataValue('2026-12-26')).toBe('2026-12-26');
});
