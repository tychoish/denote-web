import {test, expect} from '@playwright/test';
import {mkdtempSync,readFileSync,existsSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {spawn} from 'node:child_process';
let proc, directory, ready, base;
test.beforeAll(async()=>{
 directory=mkdtempSync(join(tmpdir(),'denote-web-browser-'));ready=join(tmpdir(),`denote-web-ready-${process.pid}`);
 proc=spawn('emacs',['-Q','--batch','-l','scripts/browser-fixture.el'],{cwd:process.cwd(),env:{...process.env,DENOTE_WEB_TEST_DIRECTORY:directory,DENOTE_WEB_TEST_READY:ready},stdio:['ignore','ignore','pipe']});
 let log='';proc.stderr.on('data',s=>log+=s);
 for(let i=0;i<100&&!existsSync(ready);i++){if(proc.exitCode!==null)throw new Error(log);await new Promise(r=>setTimeout(r,100));}
 if(!existsSync(ready))throw new Error(log);
 base=`http://127.0.0.1:${readFileSync(ready,'utf8')}/denote`;
});
test.afterAll(async()=>{if(proc&&proc.exitCode===null){proc.kill('SIGTERM');await new Promise(r=>proc.once('exit',r));}if(directory)rmSync(directory,{recursive:true,force:true});if(ready)rmSync(ready,{force:true});});
test('desktop tree, filtering, table, reader, history and live websocket',async({page})=>{
 const errors=[];page.on('pageerror',e=>errors.push(e.message));
 await page.goto(base+'/');await expect(page.locator('#denote-tree details')).toHaveCount(5);await expect(page.locator('details[data-webx-collapse-id="20261226T100004"] summary button')).toHaveCount(0);
 await page.locator('#denote-filter').fill('chld');await expect(page.locator('#denote-status')).toContainText('1 matching');await page.locator('#denote-filter').fill('');
 const root=page.locator('details[data-webx-collapse-id="20261226T100000"]');await root.locator(':scope > summary').focus();await root.locator(':scope > summary').press('Space');await expect(root).not.toHaveAttribute('open');
 await page.reload();await expect(root).not.toHaveAttribute('open');await root.locator(':scope > summary').press('Space');
 await page.locator('#denote-filter').fill('(and +work (not +done))');await expect(page.locator('#denote-status')).toContainText('3 matching');
 await expect(page.locator('#denote-tree .dimmed')).toHaveCount(1);
 await page.getByRole('button',{name:'Table',exact:true}).click();await expect(page.locator('#denote-table tbody tr')).toHaveCount(3);
 await page.locator('#denote-filter').fill('');await expect(page.locator('#denote-table tbody tr')).toHaveCount(5);
 await page.getByLabel('id',{exact:true}).uncheck();await expect(page.locator('#denote-table th')).toHaveCount(3);
 await page.locator('#denote-table a').filter({hasText:'child'}).click();await expect(page.locator('#denote-reader')).toContainText('Child body');
 await page.getByRole('link',{name:'Root anchor',exact:true}).click();await expect(page).toHaveURL(/100000#anchor$/);await expect(page.locator('#anchor')).toBeVisible();await expect(page.locator('#denote-reader section')).toContainText(/child/i);
 await page.goBack();await expect(page.locator('#denote-reader')).toContainText('Child body');
 // Live index update and stable reader URL through the official mutation API.
 const response=await page.request.post(base+'/api/notes/20261226T100001/rename',{data:{title:'Renamed child',sequence:'7a3'},headers:{Origin:new URL(base).origin}});expect(response.ok()).toBeTruthy();
 await expect(page.locator('#denote-reader > h1')).toContainText('Renamed child');
 const status=await page.request.get(base+'/api/repo/status');expect((await status.json()).available).toBe(true);
 await page.getByRole('button',{name:'Sync repository',exact:true}).click();
 await expect.poll(async()=>{const r=await page.request.get(base+'/api/repo/status');return (await r.json()).status;}).toBe('skipped');
 expect(errors).toEqual([]);
});
test('mobile tabs, content search, subset, capture and origin rejection',async({page})=>{
 await page.setViewportSize({width:390,height:844});await page.goto(base+'/tree/7a');
 await expect(page.locator('#denote-tree details')).toHaveCount(4);
 await page.getByRole('button',{name:'Search',exact:true}).first().click();await expect(page.locator('#denote-search')).toBeVisible();await expect(page.locator('#denote-tree')).not.toBeVisible();
 await page.locator('#denote-content-query').fill('needle');await page.locator('#denote-content-search button').click();await expect(page.locator('#denote-results a')).toHaveCount(1);
 await page.locator('#denote-results a').click();await expect(page.locator('#denote-reader')).toBeVisible();await expect(page.locator('#denote-search')).not.toBeVisible();
 const captureResponse=page.waitForResponse(r=>r.url()===base+'/api/notes'&&r.request().method()==='POST');page.once('dialog',dialog=>dialog.accept('Browser capture'));await page.getByRole('button',{name:'Capture',exact:true}).click();const captured=await captureResponse;expect(captured.ok()).toBe(true);await expect(page.locator('#denote-reader > h1')).toContainText('Browser capture');
 const rejected=await page.request.post(base+'/api/notes',{data:{title:'bad'},headers:{Origin:'https://untrusted.example'}});expect(rejected.status()).toBe(403);
});

test('subset back and forward preserve history',async({page})=>{
 await page.goto(base+'/tree/7a');await expect(page.locator('#denote-tree details')).toHaveCount(4);
 const scope=page.locator('#denote-scope');await scope.fill('7a2');await scope.press('Tab');await expect(page).toHaveURL(/prefix=7a2$/);
 await scope.fill('7a');await scope.press('Tab');await expect(page).toHaveURL(/prefix=7a$/);
 const length=await page.evaluate(()=>history.length);
 await page.goBack();await expect(scope).toHaveValue('7a2');expect(await page.evaluate(()=>history.length)).toBe(length);
 await page.goForward();await expect(scope).toHaveValue('7a');
});

test('hybrid sidebars, universal search, structured metadata and offline cache',async({page})=>{
 const errors=[];page.on('pageerror',e=>errors.push(e.message));
 await page.goto(base+'/');await expect(page.locator('#denote-cache-status')).toContainText('synced locally');
 const library=page.locator('#denote-toggle-library'), list=page.locator('#denote-toggle-list');
 await library.click();await expect(library).toHaveAttribute('aria-expanded','false');await expect(list).toHaveAttribute('aria-expanded','true');
 await list.click();await expect(list).toHaveAttribute('aria-expanded','false');
 await page.reload();await expect(library).toHaveAttribute('aria-expanded','false');await expect(list).toHaveAttribute('aria-expanded','false');
 await library.click();await list.click();
 await page.locator('#denote-command-trigger').focus();await page.keyboard.press('Control+k');
 await expect(page.locator('#denote-palette')).toBeVisible();await page.locator('#denote-palette-query').fill('Child');
 await page.keyboard.press('Enter');await expect(page.locator('#denote-palette')).not.toBeVisible();
 await expect(page).toHaveURL(/\/n\/20261226T100001$/);await expect(page.locator('#denote-reader h1')).toContainText(/child/i);
 await expect(page.locator('.denote-metadata')).toBeVisible();
 await page.keyboard.press('Control+k');await page.keyboard.press('Escape');await expect(page.locator('#denote-command-trigger')).toBeFocused();
 const fields=await page.evaluate(async()=>{
  const {metadataView}=await import('/denote/static/reader.mjs');
  const body=document.createElement('div');body.innerHTML='<p>:STARTED: :FINISHED:</p>';
  const view=metadataView(document,{id:'fixture',sequence:'',tags:[],filename:'fixture.org'},body);
  return [...view.querySelectorAll('dt')].map(dt=>[dt.textContent,dt.nextElementSibling.textContent]);
 });
 expect(fields).toContainEqual(['started','—']);expect(fields).toContainEqual(['finished','—']);
 await page.route('**/api/index.json',route=>route.abort());await page.reload();
 await expect(page.locator('#denote-cache-status')).toContainText('Offline');await expect(page.locator('#denote-tree details')).not.toHaveCount(0);
 await page.unroute('**/api/index.json');await page.locator('#denote-refresh').click();await expect(page.locator('#denote-cache-status')).toContainText('synced locally');
 expect(errors).toEqual([]);
});

test('reader strips executable markup and keeps safe links',async({page})=>{
 await page.goto(base+'/');
 const result=await page.evaluate(async()=>{
  const {sanitiseBody}=await import('/denote/static/reader.mjs');
  const body=document.createElement('div');
  body.innerHTML='<a id="unsafe" href="java&#x09;script:alert(1)">unsafe</a><a id="safe" href="/denote/browse">safe</a><svg><a href="javascript:alert(1)">svg</a></svg><math></math><base href="https://example.invalid"><p style="color:red" onclick="alert(1)">text</p>';
  sanitiseBody(body);
  return {unsafe:body.querySelector('#unsafe').getAttribute('href'),safe:body.querySelector('#safe').getAttribute('href'),removed:body.querySelectorAll('svg,math,base,[onclick],[style]').length};
 });
 expect(result).toEqual({unsafe:null,safe:'/denote/browse',removed:0});
});
