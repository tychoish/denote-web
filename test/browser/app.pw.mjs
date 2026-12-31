import {test, expect} from '@playwright/test';
import {mkdtempSync,readFileSync,existsSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {spawn} from 'node:child_process';
let proc, directory, ready, base;
test.beforeAll(async()=>{
 directory=mkdtempSync(join(tmpdir(),'denote-web-browser-'));ready=directory+'-ready';
 const daemonName=`dw-pw-${process.pid}-${Date.now()}`;
 proc=spawn('emacs',['-Q',`--fg-daemon=${daemonName}`,'-l','scripts/browser-fixture.el'],{cwd:process.cwd(),env:{...process.env,DENOTE_WEB_TEST_DIRECTORY:directory,DENOTE_WEB_TEST_READY:ready,XDG_RUNTIME_DIR:directory},stdio:['ignore','ignore','pipe']});
 let log='';proc.stderr.on('data',s=>log+=s);
 for(let i=0;i<100&&!existsSync(ready);i++){if(proc.exitCode!==null)throw new Error(log);await new Promise(r=>setTimeout(r,100));}
 if(!existsSync(ready))throw new Error(log);
 base=`http://127.0.0.1:${readFileSync(ready,'utf8')}/denote`;
});
test.afterAll(async()=>{if(proc&&proc.exitCode===null&&proc.signalCode===null){const stopped=new Promise(r=>proc.once('exit',r));const timer=setTimeout(()=>proc.kill('SIGKILL'),2000);proc.kill('SIGTERM');await stopped;clearTimeout(timer);}if(directory)rmSync(directory,{recursive:true,force:true});if(ready)rmSync(ready,{force:true});});
test('desktop tree, filtering, table, reader, history and live websocket',async({page})=>{
 const errors=[];page.on('pageerror',e=>errors.push(e.message));
 await page.goto(base+'/');
 await expect(page.locator('#denote-tree .denote-tree-item')).toHaveCount(6);
 await expect(page.locator('#denote-tree details.denote-tree-branch')).toHaveCount(2);
 await expect(page.locator('#denote-tree .denote-tree-leaf')).toHaveCount(4);
 await expect(page.locator('#denote-tree details.denote-tree-branch[open]')).toHaveCount(0);
 await expect(page.locator('#denote-tree-cycle')).toHaveAttribute('data-cycle-state','collapsed');
 await expect(page.locator('details[data-webx-collapse-id="20261226T100000"] .denote-tree-count')).toHaveText('3');
 await expect(page.locator('#denote-tree .denote-tree-leaf button')).toHaveCount(0);
 await page.locator('#denote-tree-cycle').click();
 await expect(page.locator('#denote-tree details.denote-tree-branch[open]')).toHaveCount(1);
 await expect(page.locator('#denote-tree-cycle')).toHaveAttribute('data-cycle-state','expanded');
 await page.locator('#denote-tree-cycle').click();
 await expect(page.locator('#denote-tree details.denote-tree-branch[open]')).toHaveCount(0);
 await page.locator('#denote-toggle-library').click();
 await page.locator('#denote-filter').fill('chld');await expect(page.locator('#denote-status')).toContainText('1 matching');await page.locator('#denote-filter').fill('');
 await page.locator('#denote-toggle-library').click();
 const root=page.locator('details[data-webx-collapse-id="20261226T100000"]');
 await root.locator(':scope > summary').focus();
 await root.locator(':scope > summary').press('Space');
 await expect(root).toHaveAttribute('open');
 await page.reload();await expect(root).toHaveAttribute('open');
 await root.locator(':scope > summary').press('Space');
 await expect(root).not.toHaveAttribute('open');
 await page.locator('#denote-toggle-library').click();
 await page.locator('#denote-filter').fill('(and +work (not +done))');await expect(page.locator('#denote-status')).toContainText('3 matching');
 await page.locator('#denote-toggle-library').click();
 await expect(page.locator('#denote-tree .dimmed')).toHaveCount(1);
 await expect(root).toHaveAttribute('open');
 await page.locator('#denote-toggle-library').click();
 await page.locator('#denote-filter').fill('');
 await page.locator('#denote-toggle-library').click();
 await expect(root).not.toHaveAttribute('open');
 await root.locator('button.denote-narrow-btn').click();
 await expect(page).toHaveURL(/\?prefix=7a$/);
 await expect(page.locator('#denote-tree .denote-tree-breadcrumbs')).toContainText('7a');
 await expect(root).toHaveAttribute('open');
 await page.locator('#denote-tree .denote-tree-breadcrumbs button',{hasText:'All'}).click();
 await expect(page).toHaveURL(/\?prefix=$/);
 await expect(page.locator('#denote-tree .denote-tree-breadcrumbs')).toHaveCount(0);
 await page.locator('#denote-toggle-library').click();
 await page.locator('#denote-filter').fill('(and +work (not +done))');
 await page.locator('#denote-toggle-library').click();
 await page.getByRole('button',{name:'Table',exact:true}).click();await expect(page.locator('#denote-table tbody tr')).toHaveCount(3);
 await page.locator('#denote-table .denote-table-search input').fill('');await expect(page.locator('#denote-table tbody tr')).toHaveCount(5);
 // Default columns omit canonical ID and include trailing copy-link action column.
 await expect(page.locator('#denote-table th')).toHaveCount(4);
 await expect(page.locator('#denote-table th.denote-col-id')).toHaveCount(0);
 await page.getByRole('group',{name:'Toggle columns'}).getByRole('button',{name:'id',exact:true}).click();await expect(page.locator('#denote-table th')).toHaveCount(5);
 await page.getByRole('group',{name:'Toggle columns'}).getByRole('button',{name:'id',exact:true}).click();await expect(page.locator('#denote-table th')).toHaveCount(4);
 // Copy-link icon copies canonical note URL to clipboard and shows copied state.
 await page.evaluate(()=>{window.__copied='';Object.defineProperty(navigator,'clipboard',{configurable:true,value:{writeText:async t=>{window.__copied=t;}}});});
 const copyBtn=page.locator('#denote-table tbody tr').filter({hasText:'child'}).locator('.denote-copy-link');
 await expect(copyBtn).toHaveAttribute('aria-label',/Copy link/);
 await copyBtn.click();
 await expect(copyBtn).toHaveAttribute('data-copied','true');
 await expect(copyBtn).toHaveAttribute('aria-label',/Copied link/);
 expect(await page.evaluate(()=>window.__copied)).toBe(base+'/n/20261226T100001');
 await page.locator('#denote-table a').filter({hasText:'child'}).click();await expect(page.locator('#denote-reader')).toContainText('Child body');
 await page.getByRole('link',{name:'Root anchor',exact:true}).click();await expect(page).toHaveURL(/100000#anchor$/);await expect(page.locator('#anchor')).toBeVisible();await expect(page.locator('#denote-reader .denote-backlinks')).toContainText(/child/i);
 await page.goBack();await expect(page.locator('#denote-reader')).toContainText('Child body');
 // Live index update and stable reader URL through the official mutation API.
 const response=await page.request.post(base+'/api/notes/20261226T100001/rename',{data:{title:'Renamed child',sequence:'7a3'},headers:{Origin:new URL(base).origin}});expect(response.ok()).toBeTruthy();
 await expect(page.locator('#denote-reader > h1')).toContainText('Renamed child');
 const status=await page.request.get(base+'/api/repo/status');expect((await status.json()).available).toBe(true);
 await page.locator('#denote-toggle-library').click();
 await page.getByRole('button',{name:'Sync repository',exact:true}).click();
 await page.locator('#denote-toggle-library').click();
 await expect.poll(async()=>{const r=await page.request.get(base+'/api/repo/status');return (await r.json()).status;}).toBe('skipped');
 expect(errors).toEqual([]);
});
test('mobile tabs, content search, subset, capture and origin rejection',async({page})=>{
 await page.setViewportSize({width:390,height:844});await page.goto(base+'/tree/7a');
 await expect(page.locator('#denote-tree .denote-tree-item')).toHaveCount(4);
 await expect(page.locator('#denote-tree details.denote-tree-branch')).toHaveCount(1);
 await page.locator('#denote-toggle-library').click();
 await expect(page.locator('#denote-content-search')).toBeVisible();
 await page.locator('#denote-content-query').fill('needle');await page.locator('#denote-content-search button').click();await expect(page.locator('#denote-results a')).toHaveCount(1);
 await page.locator('#denote-results a').click();await expect(page.locator('#denote-reader')).toBeVisible();await expect(page.locator('#denote-reader h1')).toContainText('Root');
 await expect(page.locator('#denote-library')).not.toBeVisible();
 await page.locator('#denote-toggle-library').click();
 const captureResponse=page.waitForResponse(r=>r.url()===base+'/api/notes'&&r.request().method()==='POST');page.once('dialog',dialog=>dialog.accept('Browser capture'));await page.getByRole('button',{name:'Capture',exact:true}).click();const captured=await captureResponse;expect(captured.ok()).toBe(true);await expect(page.locator('#denote-reader > h1')).toContainText('Browser capture');
 const rejected=await page.request.post(base+'/api/notes',{data:{title:'bad'},headers:{Origin:'https://untrusted.example'}});expect(rejected.status()).toBe(403);
});

test('subset back and forward preserve history',async({page})=>{
 await page.goto(base+'/tree/7a');await expect(page.locator('#denote-tree .denote-tree-item')).toHaveCount(4);
 await page.locator('#denote-toggle-library').click();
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
 await expect(library).toHaveAttribute('aria-expanded','false');await expect(list).toHaveAttribute('aria-expanded','true');
 await library.click();await expect(library).toHaveAttribute('aria-expanded','true');
 await library.click();await expect(library).toHaveAttribute('aria-expanded','false');
 await list.click();await expect(list).toHaveAttribute('aria-expanded','false');
 await page.reload();await expect(library).toHaveAttribute('aria-expanded','false');await expect(list).toHaveAttribute('aria-expanded','false');
 await list.click();
 await page.locator('#denote-command-trigger').focus();await page.keyboard.press('Control+k');
 await expect(page.locator('#denote-palette')).toBeVisible();await page.locator('#denote-palette-query').fill('Child');
 await page.keyboard.press('Enter');await expect(page.locator('#denote-palette')).not.toBeVisible();
 await expect(page).toHaveURL(/\/n\/20261226T100001$/);await expect(page.locator('#denote-reader h1')).toContainText(/child/i);
 await expect(page.locator('.denote-metadata')).toBeVisible();
 await page.locator('#denote-command-trigger').focus();await page.keyboard.press('Control+k');await page.keyboard.press('Escape');await expect(page.locator('#denote-command-trigger')).toBeFocused();
 const fields=await page.evaluate(async()=>{
  const {metadataFields}=await import('/denote/static/reader.mjs');
  const body=document.createElement('div');body.innerHTML='<p>:STARTED: :FINISHED:</p>';
  return metadataFields({id:'fixture',sequence:'',tags:[],filename:'fixture.org'},body);
 });
 expect(fields).toContainEqual(['started','—']);expect(fields).toContainEqual(['finished','—']);
 await page.route('**/api/index.json',route=>route.abort());await page.reload();
 await expect(page.locator('#denote-cache-status')).toContainText('Offline');await expect(page.locator('#denote-tree details')).not.toHaveCount(0);
 await page.unroute('**/api/index.json');await library.click();await page.locator('#denote-refresh').click();await expect(page.locator('#denote-cache-status')).toContainText('synced locally');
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

test('phone navigation is collapsible and has no keyboard hints',async({page})=>{
 await page.setViewportSize({width:320,height:740});await page.goto(base+'/');
 await expect(page.locator('#denote-cache-status')).toContainText('synced locally');
 const library=page.locator('#denote-toggle-library'),notes=page.locator('#denote-toggle-list');
 await expect(library).toHaveAttribute('aria-expanded','false');await expect(notes).toHaveAttribute('aria-expanded','false');
 await expect(page.locator('#denote-library')).not.toBeVisible();await expect(page.locator('#denote-list-sidebar')).not.toBeVisible();
 await expect(page.locator('body')).not.toContainText('Text view');
 expect(await page.locator('body').innerText()).not.toMatch(/Ctrl|⌘|Esc|Enter Open/);
 await library.click();await expect(page.locator('#denote-library')).toBeVisible();
 await library.click();await notes.click();await expect(page.locator('#denote-list-sidebar')).toBeVisible();
 await page.locator('#denote-tree a').filter({hasText:'Root'}).first().click();
 await expect(page.locator('.denote-reader-heading')).toBeFocused();await expect(notes).toHaveAttribute('aria-expanded','false');
 await notes.click();await library.click();
 const refreshed=page.waitForResponse(r=>r.url().includes('/api/notes/20261226T100000'));
 await page.locator('#denote-refresh').click();await refreshed;
 await expect(library).toHaveAttribute('aria-expanded','true');await expect(notes).toHaveAttribute('aria-expanded','true');
 await page.locator('#denote-command-trigger').click();await expect(page.locator('#denote-palette')).toBeVisible();
 expect(await page.locator('#denote-palette').innerText()).not.toMatch(/Ctrl|⌘|Esc|Enter/);
 await page.getByRole('button',{name:'Close',exact:true}).click();
 expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
});

test('plain fallback reads like a manual without JavaScript',async({browser})=>{
 const context=await browser.newContext({javaScriptEnabled:false});const page=await context.newPage();
 try{
  await page.goto(base+'/');await expect(page.getByRole('link',{name:'Browse the plain note index'})).toBeVisible();expect((await page.getByRole('link',{name:'Browse the plain note index'}).boundingBox()).y).toBeLessThan(200);
  await page.getByRole('link',{name:'Browse the plain note index'}).click();
  await expect(page.getByRole('navigation',{name:'Manual navigation'})).toContainText('File: Denote');
  await expect(page.locator('.webx-header')).toHaveCount(0);await expect(page.locator('script')).toHaveCount(0);
  await page.getByLabel('Search',{exact:true}).fill('Root');await page.getByRole('button',{name:'Search',exact:true}).click();
  await page.getByRole('link',{name:'Root',exact:true}).click();await expect(page.locator('main')).toContainText('Root body needle');
 }finally{await context.close();}
});

test('mobile menu defaults follow resizing until explicitly chosen',async({page})=>{
 await page.goto(base+'/');await expect(page.locator('#denote-cache-status')).toContainText('synced locally');
 const menu=page.locator('#denote-toggle-list');await expect(menu).toHaveAttribute('aria-expanded','true');
 await page.setViewportSize({width:390,height:844});await expect(menu).toHaveAttribute('aria-expanded','false');
 await menu.click();await expect(menu).toHaveAttribute('aria-expanded','true');
 await page.setViewportSize({width:1280,height:800});await page.setViewportSize({width:390,height:844});
 await expect(menu).toHaveAttribute('aria-expanded','true');
});

test('wide touch screens retain compact mobile navigation',async({browser})=>{
 const context=await browser.newContext({viewport:{width:1024,height:768},hasTouch:true,isMobile:true});
 try{const page=await context.newPage();await page.goto(base+'/');
  await expect(page.locator('#denote-cache-status')).toContainText('synced locally');
  await expect(page.locator('#denote-toggle-library')).toHaveAttribute('aria-expanded','false');
  await expect(page.locator('#denote-toggle-list')).toHaveAttribute('aria-expanded','false');
  expect(await page.locator('body').innerText()).not.toMatch(/Ctrl|⌘|Esc/);
  expect(await page.locator('.denote-layout').evaluate(el=>getComputedStyle(el).display)).toBe('flex');
 }finally{await context.close();}
});


test('nested semantic workspace closure remains scoped to its owner',async({page})=>{
 await page.goto(base+'/component-workspaces');
 await page.evaluate(async()=>{
  const {createWorkspace}=await import('/_webx/assets/workspace.mjs');
  window.outerWorkspace=createWorkspace({root:document.getElementById('outer')});
  window.innerWorkspace=createWorkspace({root:document.getElementById('inner')});
 });
 await expect(page.locator('#outer-navigation')).toBeVisible();await expect(page.locator('#inner-navigation')).toBeVisible();
 await page.locator('#outer-toggle-navigation').click();await expect(page.locator('#outer-navigation')).not.toBeVisible();await expect(page.locator('#inner-navigation')).toBeVisible();
 await page.locator('#inner-toggle-navigation').click();await expect(page.locator('#inner-navigation')).not.toBeVisible();
 await page.locator('#outer-toggle-navigation').click();await expect(page.locator('#outer-navigation')).toBeVisible();await expect(page.locator('#inner-navigation')).not.toBeVisible();
});


test('native Markdown works in enhanced and plain readers across note formats',async({page,browser})=>{
 const fixture=await page.request.post(base+'/component-markdown');expect(fixture.ok()).toBe(true);
 const yaml=await page.request.get(base+'/api/notes/20261226T110000');const data=await yaml.json();expect(data.note.title).toBe('Native YAML note');expect(data.frontmatter.format).toBe('yaml');expect(data.frontmatter.source).toContain('custom: metadata-value');
 await page.goto(base+'/n/20261226T110000');await expect(page.locator('#denote-reader h1.denote-reader-heading')).toHaveText('Native YAML note');await expect(page.locator('.denote-prose strong')).toHaveText('Native bold');await expect(page.locator('.denote-metadata')).toContainText('custom: metadata-value');expect(await page.locator('.denote-prose').innerText()).not.toContain('custom: metadata-value');await expect(page.locator('.denote-prose ul li')).toHaveCount(2);
 await page.getByRole('link',{name:'Org anchor',exact:true}).click();await expect(page.locator('#anchor')).toBeVisible();
 await page.goto(base+'/n/20261226T110001');await expect(page.locator('.denote-prose blockquote')).toContainText('Native quotation');await expect(page.locator('.denote-prose pre code')).toContainText('(message "not executed")');await expect(page.locator('.denote-metadata')).toContainText('title = "Native TOML note"');await page.getByRole('link',{name:'YAML heading',exact:true}).click();await expect(page.locator('#markdown-heading')).toBeVisible();
 const context=await browser.newContext({javaScriptEnabled:false,viewport:{width:390,height:844}});
 try{const plain=await context.newPage();await plain.goto(base+'/read/20261226T110000');await expect(plain.locator('strong')).toHaveText('Native bold');await expect(plain.locator('details pre')).toContainText('custom: metadata-value');await expect(plain.locator('a[href^="javascript:"]')).toHaveCount(0);await plain.getByRole('link',{name:'Org anchor',exact:true}).click();await expect(plain).toHaveURL(/read\/20261226T100000#anchor$/);await expect(plain.locator('#anchor')).toBeVisible();}finally{await context.close();}
});

test('Source font stacks preserve serif nested prose and mono code without network fonts',async({browser})=>{
 for(const width of [1280,320]){
  const context=await browser.newContext({viewport:{width,height:850}});const page=await context.newPage();
  await page.route('https://fonts.googleapis.com/**',route=>route.abort());await page.route('https://fonts.gstatic.com/**',route=>route.abort());
  try{
   await page.goto(base+'/n/20261226T100000');await expect(page.locator('.denote-prose')).toContainText('Root body');
   const sheet=page.locator('link[rel=stylesheet][href*="fonts.googleapis.com/css2"]');await expect(sheet).toHaveCount(1);expect(await sheet.getAttribute('href')).toContain('display=swap');
   await expect(page.locator('.denote-prose p').first()).toHaveCSS('font-family',/Source Serif 4.*serif$/);
   await page.locator('#denote-app').evaluate(body=>{const probe=document.createElement('div');probe.id='font-probes';probe.className='denote-prose';probe.innerHTML='<p>Paragraph <a href="#">nested link</a></p><h2>Heading</h2><table><tbody><tr><td>Table cell</td></tr></tbody></table><p><code>inline code</code></p><pre><code>block code</code></pre>';body.append(probe);});
   for(const selector of ['#font-probes p','#font-probes a','#font-probes h2','#font-probes td','.denote-reader-heading']){
    await expect(page.locator(selector).first()).toHaveCSS('font-family',/Source Serif 4.*serif$/);
   }
   for(const selector of ['#font-probes code','#font-probes pre','.denote-metadata dd','.denote-sequence'])await expect(page.locator(selector).first()).toHaveCSS('font-family',/Source Code Pro.*monospace$/);
   await expect(page.locator('#denote-filter')).toHaveCSS('font-family',/Source Serif 4.*serif$/);
   await page.locator('#denote-theme-trigger').click();
   await page.locator('[data-webx-font-choice="sans"]').click();
   await expect(page.locator('#denote-filter')).toHaveCSS('font-family',/Source Sans 3.*sans-serif$/);
   await page.locator('[data-webx-font-choice="serif"]').click();
   await page.locator('#denote-theme-trigger').click();
   // CSS family names can look correct while inheritance renders another face.
   const session=await context.newCDPSession(page);await session.send('DOM.enable');await session.send('CSS.enable');
   const {root}=await session.send('DOM.getDocument');const {nodeId}=await session.send('DOM.querySelector',{nodeId:root.nodeId,selector:'#font-probes p'});
   const {fonts}=await session.send('CSS.getPlatformFontsForNode',{nodeId});expect(fonts.some(font=>/serif|times|georgia|roman/i.test(font.familyName)&&font.glyphCount>0)).toBe(true);
   await page.goto(base+'/read/20261226T100000');await expect(page.locator('body')).toHaveCSS('font-family',/Source Code Pro.*monospace$/);await expect(page.locator('main p').first()).toHaveCSS('font-family',/Source Code Pro.*monospace$/);
  }finally{await context.close();}
 }
});

test('new UI: empty reader, backlinks, series, src link, display mode, and launcher',async({page})=>{
 const origin=new URL(base).origin;
 // Empty reader on /denote/ and desktop tabs hidden
 await page.setViewportSize({width:1280,height:800});
 await page.goto(base+'/');
 await expect(page.locator('#denote-reader')).toBeHidden();
 await expect(page.locator('.denote-tabs')).toBeHidden();
 await expect(page.locator('#denote-toggle-library')).toContainText('Filter');
 await expect(page.locator('#denote-toggle-table')).toContainText('Table');
 // Display mode Icons / Labels / Both persists via cookie (verified with localStorage cleared)
 await page.locator('#denote-theme-trigger').click();
 await page.locator('[data-webx-controls-choice="icons"]').click();
 await expect(page.locator('#denote-app')).toHaveAttribute('data-controls-display','icons');
 await page.evaluate(()=>localStorage.removeItem('denote-controls-display'));
 await page.reload();
 await expect(page.locator('#denote-app')).toHaveAttribute('data-controls-display','icons');
 await page.locator('#denote-theme-trigger').click();
 await page.locator('[data-webx-controls-choice="both"]').click();
 // Note with zero backlinks hides .denote-backlinks; series hidden when tree visible, shown when collapsed; reader Text/Raw + metadata src links
 await page.goto(base+'/n/20261226T100002');
 await expect(page.locator('#denote-reader h1')).toContainText('Second');
 await expect(page.locator('.denote-backlinks')).toHaveCount(0);
 await expect(page.locator('.denote-reader-links a')).toHaveCount(2);
 await expect(page.locator('.denote-series')).toBeHidden();
 await page.locator('#denote-toggle-list').click();
 await expect(page.locator('.denote-series')).toBeVisible();
 await expect(page.locator('.denote-series [aria-current=page]')).toContainText('Second');
 await page.locator('#denote-toggle-list').click();
 await expect(page.locator('#denote-toggle-table')).toBeEnabled();
 await page.locator('#denote-toggle-table').click();
 await expect(page.locator('#denote-toggle-list')).toBeDisabled();
 await page.locator('#denote-toggle-table').click();
 await expect(page.locator('#denote-toggle-list')).toBeEnabled();
 const srcHref=await page.locator('.denote-metadata a', {hasText:'src'}).getAttribute('href');
 expect(decodeURIComponent(srcHref)).toMatch(/\/src\/20261226T100002==7a2--second__work\.org$/);
 const srcResp=await page.request.get(origin+srcHref);
 expect(srcResp.status()).toBe(200);
 expect(srcResp.headers()['content-type']).toContain('text/plain');
 expect(srcResp.headers()['x-content-type-options']).toBe('nosniff');
 // C-k commander full-text search
 await page.locator('#denote-command-trigger').click();
 await page.locator('#denote-palette-query').fill('needle');
 await page.locator('#denote-palette-content-search').click();
 await expect(page.locator('#denote-palette-results button')).toContainText('Root');
 await page.locator('#denote-palette-close').click();
 // webx launcher card layout at desktop & 320px mobile
 for(const width of [1280,320]){
  await page.setViewportSize({width,height:740});
  await page.goto(origin+'/');
  await expect(page.locator('.webx-card .webx-btn')).toContainText('Open Denote');
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
 }
});
