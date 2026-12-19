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
     if(width===1440){
       // Sample both lanes and the two turns using the actual scene objects.
       const gap=await page.evaluate(async()=>{
         const {world,drive}=await import('/islands.js');
         const {Box3}=await import('/vendor/three.module.min.js');
         const obstacles=world.getObjectsByProperty('name','roadside').map(o=>new Box3().setFromObject(o));
         const car=world.getObjectByName('car');
         if(obstacles.length<20||!car)throw Error('Missing roadside geometry');
         const bounds=new Box3();
         let min=Infinity;
         for(let k=0;k<=800;k++){
           drive(k/200);
           bounds.setFromObject(car);
           for(const o of obstacles){
             const dx=Math.max(0,bounds.min.x-o.max.x,o.min.x-bounds.max.x);
             const dz=Math.max(0,bounds.min.z-o.max.z,o.min.z-bounds.max.z);
             min=Math.min(min,Math.hypot(dx,dz));
           }
         }
         return min;
       });
       console.log('Minimum road clearance:',gap);
       assert.ok(gap>.04,'Car too close to a tree, house or railing');
       for(const [step,angle] of [[1,'crossing'],[2,'arrival'],[3,'return']]){
         await page.evaluate(i=>window.dispatchEvent(new CustomEvent('route-step',{detail:i})),step);
         if(step===3)for(let n=0;n<11;n++)await page.locator('canvas').press('ArrowLeft');
         await page.waitForTimeout(400);
         await model.screenshot({path:'screenshots/'+angle+'.jpg',quality:92});
       }
     }
     await page.locator('#next').click();
     assert.equal(await page.locator('#step').textContent(),'02 / 04');
     await page.locator('#reset').click();
     await page.locator('#questions summary').first().click();
     assert.equal(await page.locator('details[open]').count(),1);
     await page.close();
   }
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>server.kill());
