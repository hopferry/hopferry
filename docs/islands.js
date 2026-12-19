// Miniature archipelago. Distances, transfer times and routes are illustrative.
import * as T from './vendor/three.module.min.js';

const panel = document.querySelector('.model');
const canvas = panel.querySelector('canvas');
const pause = document.querySelector('#pause');
const renderer = new T.WebGLRenderer({canvas, alpha:true, antialias:true, powerPreference:'low-power'});
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 1.7));
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = T.PCFSoftShadowMap;
const world = new T.Scene();
const camera = new T.OrthographicCamera(-9,9,7,-7,.1,90);
const V = (x,y,z)=>new T.Vector3(x,y,z);
const mint=0x58ffe1,cream=0xfff6e4,blue=0x294cb5,ink=0x16264e,orange=0xff6135, gold=0xffcf65;
const group=(parent,x=0,y=0,z=0)=>{
  const g=new T.Group(); parent.add(g);g.position.set(x,y,z);return g;
};
const materials=new Map();
function mesh(parent,geometry,color,x,y,z,lit=false) {
  const key=color+':'+lit;
  if(!materials.has(key))materials.set(key,lit?new T.MeshBasicMaterial({color}):new T.MeshStandardMaterial({color,roughness:.78,flatShading:true}));
  const m=new T.Mesh(geometry,materials.get(key));
  m.position.set(x,y,z);m.castShadow=!lit;m.receiveShadow=!lit;parent.add(m);
  return m;
}
const cube=new T.BoxGeometry(),sphere=new T.SphereGeometry(1,16,10);
function box(g,x,y,z,w,h,d,c,lit){
  const m=mesh(g,cube,c,x,y,z,lit);m.scale.set(w,h,d);return m;
}
function ball(g,x,y,z,r,c,lit){
  const m=mesh(g,sphere,c,x,y,z,lit);m.scale.setScalar(r);return m;
}
function cone(g,x,y,z,a,b,h,c,n=16){
  return mesh(g,new T.CylinderGeometry(a,b,h,n),c,x,y,z);
}
world.add(new T.HemisphereLight(0xfff5ee,0x989dff,2.05));
const sun=new T.DirectionalLight(0xffdfba,2.4);
sun.position.set(-7,13,6);sun.castShadow=true;
sun.shadow.mapSize.set(1024,1024);
Object.assign(sun.shadow.camera,{left:-11,right:11,bottom:-11,top:11});
sun.shadow.normalBias=.03;world.add(sun);
const rim=new T.DirectionalLight(0x73eaff,2.3);
rim.position.set(5,5,-6);world.add(rim);
const sea=group(world);
sea.scale.z=.78;
cone(sea,0,-.68,0,7.66,7.43,.45,0x12308c,64);
cone(sea,0,-.38,0,7.7,7.66,.18,0x40d6fc,64);
cone(sea,0,-.15,0,7.7,7.7,.31,0x137fce,64);
let seed=37;
const rand=()=>((seed=seed*16807%2147483647)/2147483647);
const ripples=group(sea);
for(let i=0;i<70;i++){
  const angle=rand()*Math.PI*2,r=Math.sqrt(rand())*7.4;
  box(ripples,r*Math.cos(angle),.025,r*Math.sin(angle),.1+rand()*.44,.018,.048,i%3?0x67dffc:cream,true);
}
function island(x,z,r,h){
  const g=group(world,x,0,z);
  cone(g,0,.065,0,r+.32,r+.39,.09,0x8ef9eb,24);
  cone(g,0,h*.5,0,r-.06,r+.18,h,0x8277a1,12);
  cone(g,0,h-.08,0,r,r+.05,.2,0x278d83,12);
  cone(g,0,h+.05,0,r-.08,r,.13,0x50cb90,12);
  for(let j=0;j<8;j++){
    const a=j*.785;
    mesh(g,new T.DodecahedronGeometry(.16+rand()*.23),0x7f83a8,Math.cos(a)*(r+.16),.16,Math.sin(a)*(r+.16));
  }
  return group(g,0,h+.1,0);
}
const west=island(-4.45,0,2.52,1.12),east=island(4.46,-.16,2.52,1.12);
const rock=island(-2.9,3.8,1.02,.52);
function pine(g,x,z,s){
  const tree=group(g,x,0,z);tree.scale.setScalar(s);
  cone(tree,0,.28,0,.09,.11,.52,0x82533f,7);
  cone(tree,0,.78,0,.04,.55,1.16,0x12686b,8);
  cone(tree,0,1.18,0,0,.45,1.08,0x17987a,8);
  cone(tree,0,1.55,0,0,.34,.94,0x43bf87,8);
}
for(const shore of [west,east]){
  for(const [x,z,s] of [[-1.6,-1,.88],[-.9,-1.65,1.17],[.3,-1.86,1],[1.38,-1.22,.72],[-1.85,.42,.63],[.32,1.75,.55]])pine(shore,x,z,s);
}
function house(g,x,z,scale,color,rot){
  const home=group(g,x,0,z);
  home.scale.setScalar(scale);home.rotation.y=rot;
  box(home,0,.74,0,1.78,1.48,1.64,color);
  box(home,0,.07,0,1.92,.14,1.76,cream);
  const attic=box(home,0,1.46,0,1.24,1.24,1.63,color);
  attic.rotation.z=Math.PI/4;
  for(const side of [-1,1]){
    box(home,side*.52,1.86,0,1.56,.16,2.03,ink).rotation.z=-side*Math.PI/4;
    box(home,side*.54,.93,.84,.43,.55,.06,cream);
    box(home,side*.54,.93,.88,.34,.44,.04,gold,true);
    box(home,side*.54,.93,.91,.035,.44,.02,orange);
    box(home,side*.908,.9,.02,.06,.55,.58,gold,true);
  }
  box(home,-.55,2.08,-.5,.28,.75,.35,cream);
  box(home,0,.51,.84,.39,.92,.06,blue);
  ball(home,.11,.55,.9,.042,gold);
  box(home,0,1.62,.84,.3,.27,.05,gold,true);
}
house(west,-.43,.15,1.08,0xf65c49,.45);
house(east,.14,-.45,1.06,0xffaf48,-.46);
house(east,1.17,.9,.63,0xef6258,-.37);
pine(rock,-.47,.37,.38);
for(let i=0;i<5;i++)cone(rock,.14,.25+i*.46,0,.44-i*.041,.48-i*.041,.47,i%2?orange:cream);
cone(rock,.14,2.32,0,.5,.45,.13,ink);
cone(rock,.14,2.64,0,.28,.28,.52,gold);
ball(rock,.14,2.65,0,.33,0xffea8b,true);
cone(rock,.14,3,0,0,.52,.45,orange);
const bridge=group(world,0,1.23,.52);
box(bridge,0,-.15,0,6.7,.33,1.28,0xb5add1);
box(bridge,0,.038,0,6.7,.1,1.16,0x495380);
for(let i=-6;i<=6;i++)box(bridge,i*.5,.094,0,.23,.018,.04,cream);
for(const side of [-1,1]){
  for(const x of [-1.65,1.65])box(bridge,x,-.79,side*.42,.4,1.54,.27,0x8277a1);
  for(let i=-4;i<=4;i++)box(bridge,i*.72,.18,side*.63,.065,.36,.065,cream);
  box(bridge,0,.36,side*.63,5.86,.06,.065,cream);
}
const car=group(bridge);
box(car,0,.38,0,1.26,.34,.66,orange);
box(car,-.07,.68,0,.74,.35,.58,ink);
box(car,-.07,.86,0,.8,.09,.66,orange);
box(car,-.07,.68,0,.065,.35,.61,orange);
for(const side of [-1,1]){
  for(const x of [-.39,.39]){
    cone(car,x,.25,side*.33,.18,.18,.12,ink).rotation.x=Math.PI/2;
    cone(car,x,.25,side*.4,.08,.08,.02,cream).rotation.x=Math.PI/2;
  }
  box(car,.637,.41,side*.2,.06,.13,.16,0xfff6a0,true);
}
const ferry=group(world,1,.1,3.64);
ferry.rotation.y=-.21;
box(ferry,0,.23,0,2.1,.45,.94,ink);
box(ferry,0,.46,0,2.24,.095,1,orange);
box(ferry,0,.72,0,1.74,.52,.84,cream);
box(ferry,.2,1.1,0,.95,.42,.7,cream);
box(ferry,.2,1.32,0,1.07,.09,.8,blue);
for(let i=-2;i<=2;i++)box(ferry,i*.325,.76,0,.19,.22,.87,blue);
for(let i=-1;i<=1;i++)box(ferry,.2+i*.28,1.14,0,.2,.2,.73,ink);
cone(ferry,-.52,1.24,0,.14,.17,.56,orange);
cone(ferry,.1,1.66,0,.027,.027,.68,cream);
box(ferry,.33,1.9,0,.46,.23,.045,orange);
for(let i=0;i<6;i++)ball(ferry,-1.2-i*.2,.06,rand()*.7-.35,.09,cream,true);
const sender=V(-4.8,4.02,.1),drop=V(-2.4,2.57,.52),pickup=V(2.4,2.57,.52),friend=V(4.64,3.94,-.6);
const routes=[
 new T.QuadraticBezierCurve3(sender,V(-3.3,5,.5),drop),
 new T.LineCurve3(drop,pickup),
 new T.QuadraticBezierCurve3(pickup,V(3.5,5,.18),friend),
 new T.QuadraticBezierCurve3(friend,V(.2,8,-1.4),sender)
];
const dots=routes.map((path,i)=>path.getPoints(i===3?28:11).map(p=>ball(world,p.x,p.y,p.z,.055,mint,true)));
const mail=group(world);
box(mail,0,0,0,.88,.6,.12,cream,true);
for(const side of [-1,1])box(mail,side*.2,.08,.069,.51,.047,.02,blue,true).rotation.z=side*.6;
const glow=new T.PointLight(0x64fff5,2.2,3);
mail.add(glow);
let spin=.36,tilt=.49,grab=null,visible=true;
const reduced=matchMedia('(prefers-reduced-motion: reduce)').matches;
let paused=reduced,progress=.06,last=0,draw=true;
function resize(){
  const w=panel.clientWidth,h=panel.clientHeight;
  renderer.setSize(w,h,false);
  const width=Math.max(16.9,12.4*w/h);
  camera.left=-width/2;camera.right=width/2;camera.top=width*h/w/2;camera.bottom=-camera.top;
  camera.updateProjectionMatrix();draw=true;
}
new ResizeObserver(resize).observe(panel);
new IntersectionObserver(([e])=>{visible=e.isIntersecting;}).observe(panel);
canvas.onpointerdown=e=>{grab=[e.clientX,e.clientY,spin,tilt];canvas.setPointerCapture(e.pointerId);};
canvas.onpointermove=e=>{
  if(!grab)return;
  spin=grab[2]-(e.clientX-grab[0])*.009;
  tilt=Math.max(.22,Math.min(.92,grab[3]+(e.clientY-grab[1])*.004));draw=true;
};
canvas.onlostpointercapture=()=>{grab=null;};
canvas.onkeydown=e=>{
  if(e.key==='ArrowLeft'||e.key==='ArrowRight'){spin+=e.key==='ArrowLeft'?-.22:.22;draw=true;e.preventDefault();}
};
function controls(){
  pause.textContent=paused?'▶ Play':'Ⅱ Pause';
  pause.setAttribute('aria-label',paused?'Play the journey':'Pause the journey');
}
pause.onclick=()=>{paused=!paused;controls();};
document.querySelector('#reset').onclick=()=>{spin=.36;tilt=.49;progress=.06;draw=true;};
window.addEventListener('route-step',e=>{progress=e.detail+.48;paused=true;controls();draw=true;});
const readout=document.querySelector('#readout');
const labels=['Phone → car','Car carries message','Car → friend','Receipt travels back'];
function render(time){
  requestAnimationFrame(render);
  if(!visible||document.hidden||(!draw&&(paused||time-last<33)))return;
  if(!paused)progress=(progress+Math.min((time-last)/4000,.025))%4;
  draw=false;last=time;
  const i=Math.floor(progress),t=progress-i;
  const smooth=t*t*(3-2*t),phase=progress*Math.PI*2;
  car.position.x=[-2.4,-2.4+4.8*smooth,2.4,2.4-4.8*smooth][i];
  car.rotation.y=i===3?Math.PI:0;
  ferry.position.y=.12+Math.sin(phase)*.07;ferry.rotation.z=Math.sin(phase)*.038;
  ferry.position.x=.94+Math.sin(phase/4)*.73;
  ripples.position.x=Math.cos(phase)*.09;
  camera.position.set(24*Math.sin(spin)*Math.cos(tilt),2+24*Math.sin(tilt),24*Math.cos(spin)*Math.cos(tilt));
  camera.lookAt(0,1.77,0);
  mail.position.copy(routes[i].getPoint(smooth));mail.quaternion.copy(camera.quaternion);
  dots.forEach((line,j)=>line.forEach(dot=>{dot.visible=i===j&&j!==1;}));
  if(readout.textContent!==labels[i])readout.textContent=labels[i];
  renderer.render(world,camera);
  if(!panel.classList.contains('live'))panel.classList.add('live');
}
canvas.addEventListener('webglcontextlost',()=>panel.classList.remove('live'));
resize();controls();render(0);
