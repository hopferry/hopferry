const {chromium}=require('playwright-core');
const {spawn}=require('node:child_process');
const assert=require('node:assert/strict');
const server=spawn('python3',['-m','http.server','8787','--bind','127.0.0.1','--directory','docs']);
(async()=>{
 const browser=await chromium.launch({channel:'chrome',args:['--enable-unsafe-swiftshader','--use-angle=swiftshader']});
 try {
   for (const [width,height] of [[1440,960],[390,844],[320,720]]){
     const page=await browser.newPage({viewport:{width,height},reducedMotion:'reduce'});
     page.on('pageerror',error=>console.error(error.message));
     await page.goto('http://127.0.0.1:8787/');
     await page.evaluate(()=>document.fonts.ready);
     const model=page.locator('.model.live');
     await model.waitFor({timeout:15000}).catch(()=>{});
     await page.screenshot({path:'screenshots/home-'+width+'.jpg',quality:85});
     assert.equal(await model.count(),1,'3D model did not render');
     assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),'Page overflows at '+width);
     await page.locator('#next').click();
     assert.equal(await page.locator('#step').textContent(),'02 / 04');
     await page.locator('#reset').click();
     await page.locator('#questions summary').first().click();
     assert.equal(await page.locator('details[open]').count(),1);
     await page.close();
   }
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>server.kill());
