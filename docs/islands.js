// Miniature archipelago. Distances, transfer times and routes are illustrative.
import * as T from './vendor/three.module.min.js';

import {RoundedBoxGeometry} from './vendor/RoundedBoxGeometry.js';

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
function rounded(g,x,y,z,w,h,d,r,c){
  return mesh(g,new RoundedBoxGeometry(w,h,d,2,r),c,x,y,z);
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
// Paint depth, shallows and narrow bands of foam onto one shared sea surface.
cone(sea,0,-.15,0,7.7,7.7,.31,0x116ebe,96);
const top=new T.CircleGeometry(7.69,96);
const lagoon=document.createElement('canvas');
lagoon.width=lagoon.height=768;
const ctx=lagoon.getContext('2d');
const deep=ctx.createLinearGradient(0,0,150,768);
deep.addColorStop(0,'#1247ad');deep.addColorStop(.45,'#078ad8');deep.addColorStop(1,'#154ed1');
ctx.fillStyle=deep;ctx.fillRect(0,0,768,768);
ctx.translate(384,384);ctx.scale(768/15.38,768/(15.38*.78));
for(const [x,z,r] of [[-4.45,0,2.52],[4.46,-.16,2.52],[-2.9,3.8,1.02]]){
  const edge=ctx.createRadialGradient(x,z,r,x,z,r+1.57);
  edge.addColorStop(0,'#baffef');edge.addColorStop(.25,'#27decf');edge.addColorStop(1,'#03c5de00');
  ctx.fillStyle=edge;ctx.beginPath();ctx.arc(x,z,r+1.57,0,Math.PI*2);ctx.fill();
  ctx.strokeStyle='#d0fff7';ctx.lineWidth=.032;ctx.setLineDash([.26,.09,.6,.31]);
  ctx.beginPath();ctx.arc(x,z,r+.55,0,Math.PI*2);ctx.stroke();
}
const texture=new T.CanvasTexture(lagoon);texture.colorSpace=T.SRGBColorSpace;
const surface=new T.Mesh(top,new T.MeshStandardMaterial({map:texture,roughness:.44}));
surface.rotation.x=-Math.PI/2;surface.position.y=.009;surface.receiveShadow=true;sea.add(surface);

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
  const tree=group(g,x,0,z);tree.name="roadside";tree.scale.setScalar(s);
  cone(tree,0,.28,0,.09,.11,.52,0x82533f,7);
  cone(tree,0,.78,0,.04,.55,1.16,0x12686b,8);
  cone(tree,0,1.18,0,0,.45,1.08,0x17987a,8);
  cone(tree,0,1.55,0,0,.34,.94,0x43bf87,8);
}
// The islands have different landing areas. Keep the inner shores open.
for(const [x,z,s] of [[-1.76,-.95,.76],[-.7,-1.83,1.12],[.51,-1.88,.95],[1.48,-1.37,.59],[-1.88,.85,.61],[.66,1.89,.48]])pine(west,x,z,s);
for(const [x,z,s] of [[-1.4,-1.34,.63],[-.55,-1.96,1.14],[.66,-1.94,.8],[1.9,-.62,.84],[1.76,.69,.62],[-1.32,1.64,.48]])pine(east,x,z,s);
function house(g,x,z,scale,color,rot){
  const home=group(g,x,0,z);
  home.name="roadside";home.scale.setScalar(scale);home.rotation.y=rot;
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
house(west,-.48,.18,1.04,0xf65c49,.28);
house(east,.43,-.37,1,0xffaf48,-.23);
house(east,.49,1.45,.55,0xef6258,-.19);
pine(rock,-.47,.37,.38);
// Stepping stones run from each front door to the kerb, with planting beside them.
function path(g,points){
  const curve=new T.CatmullRomCurve3(points.map(([x,z])=>V(x,.05,z)));
  const count=Math.round(curve.getLength()/.235);
  for(let i=0;i<=count;i++){
    const p=curve.getPointAt(i/count);
    const stone=cone(g,p.x,p.y,p.z,.095,.105,.05,i%2?0xfbe6c4:0xe6d3cf,7);
    stone.rotation.y=i*1.3;stone.scale.z=.82;
  }
}
path(west,[[-.2,1.13],[.1,1.34],[.55,1.2],[.94,.86]]);
path(east,[[.2,.62],[-.2,.68],[-.72,.56],[-1,.45]]);
function shrub(g,x,z,size,bloom){
  const bush=group(g,x,.04,z);bush.name='roadside';bush.scale.setScalar(size);
  for(const [dx,dy,dz,r] of [[0,.15,0,.2],[.17,.1,.05,.14],[-.16,.11,.04,.15]]){
    mesh(bush,new T.IcosahedronGeometry(r,1),0x1f9c78,dx,dy,dz);
  }
  for(const [dx,dy,dz] of [[.02,.33,.07],[.19,.2,.14],[-.17,.23,.13],[.06,.18,.2]])ball(bush,dx,dy,dz,.038,bloom);
}
for(const [x,z,size,bloom] of [[-1.15,1.26,1,0xffa6c9],[-.62,1.62,.8,gold],[.22,1.79,.75,cream],[-1.97,.12,.8,gold],[1.12,-1.64,.8,0xffa6c9]])shrub(west,x,z,size,bloom);
for(const [x,z,size,bloom] of [[-.62,1.12,.85,0xffa6c9],[-.62,1.99,.8,gold],[1.5,1.36,.8,cream],[1.98,.16,.85,0xffa6c9],[-.96,-1.75,.75,gold]])shrub(east,x,z,size,bloom);
for(let i=0;i<5;i++)cone(rock,.14,.25+i*.46,0,.44-i*.041,.48-i*.041,.47,i%2?orange:cream);
cone(rock,.14,2.32,0,.5,.45,.13,ink);
cone(rock,.14,2.64,0,.28,.28,.52,gold);
ball(rock,.14,2.65,0,.33,0xffea8b,true);
cone(rock,.14,3,0,0,.52,.45,orange);
// A small rotating harbour light and a ring of railings around its lantern.
for(let i=0;i<8;i++){
  const a=i*Math.PI/4;
  box(rock,.14+.39*Math.cos(a),2.54,.39*Math.sin(a),.034,.39,.034,ink);
}
const balcony=mesh(rock,new T.TorusGeometry(.4,.028,6,24),ink,.14,2.72,0);
balcony.rotation.x=Math.PI/2;
const beacon=group(rock,.14,2.65,0);
const beamGeo=new T.ConeGeometry(.54,2.55,24,1,true);
const beamMaterial=new T.ShaderMaterial({
  transparent:true,depthWrite:false,side:T.DoubleSide,blending:T.AdditiveBlending,
  vertexShader:'varying float f;void main(){f=uv.y;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}',
  fragmentShader:'varying float f;void main(){gl_FragColor=vec4(1.,.78,.38,.62*f*f);}'
});
const beam=new T.Mesh(beamGeo,beamMaterial);beam.rotation.z=Math.PI/2;beam.position.x=1.27;beacon.add(beam);
const gulls=group(world,-.55,4.33,-3.6);
for(const [x,y,size] of [[-1,0,.73],[0,.44,1],[.95,-.04,.64]]){
  const bird=group(gulls,x,y,0);bird.scale.setScalar(size);
  for(const side of [-1,1]){
    const wing=new T.QuadraticBezierCurve3(V(0,0,0),V(.18*side,.26,0),V(.44*side,.15,-.03));
    mesh(bird,new T.TubeGeometry(wing,8,.033,5,false),cream,0,0,0,true);
  }
}
// The bridge, turnarounds and delivery positions share the same centreline.
const lane=.47, stop=2.34, roadZ=.13, roadY=1.32;
const bridge=group(world,0,roadY,roadZ);
const asphalt=0x38416a;
box(bridge,0,-.18,0,stop*2,.28,2.22,0xb4b5dd);
box(bridge,0,-.037,0,stop*2,.074,2.06,asphalt);
for(let i=-4;i<=4;i++)box(bridge,i*.45,.005,0,.22,.012,.042,0xffde88);
for(const side of [-1,1]){
  // Round paved ends give the car room to follow an arc instead of pivoting.
  cone(bridge,side*stop,-.104,0,1.16,1.18,.18,cream,48);
  cone(bridge,side*stop,-.046,0,1.09,1.09,.09,asphalt,48);
  cone(bridge,side*stop,.006,0,.085,.085,.012,gold);
  box(bridge,0,-.12,side*1.09,4.5,.16,.08,blue);
  for(const x of [-1.54,1.54]){
    box(bridge,x,-.81,side*.81,.36,1.28,.34,0x8387ad);
    box(bridge,x,-1.19,side*.81,.56,.23,.55,0xb9bcdf);
  }
  const arch=new T.QuadraticBezierCurve3(V(-1.54,-1.05,side*.84),V(0,.33,side*.84),V(1.54,-1.05,side*.84));
  mesh(bridge,new T.TubeGeometry(arch,24,.12,8,false),cream,0,0,0);
  // End the railings before the turning circles, where the car's tail swings wide.
  for(let j=-3;j<=3;j++){
    const x=j*.53;
    box(bridge,x,.16,side*1.06,.077,.38,.077,ink).name='roadside';
    if(Math.abs(j)===3){
      box(bridge,x,.49,side*1.06,.076,.58,.076,ink).name='roadside';
      ball(bridge,x,.82,side*1.06,.115,0xffdd95,true);
    }
  }
  box(bridge,0,.32,side*1.06,3.26,.07,.07,cream).name='roadside';
}
const car=group(bridge);
car.name='car';
rounded(car,0,.33,0,1.18,.35,.63,.105,0xff570d);
rounded(car,-.07,.58,0,.84,.41,.565,.105,0x13294c);
rounded(car,-.07,.78,0,.81,.1,.61,.05,orange);
box(car,-.12,.61,0,.061,.32,.58,orange);
const wheels=[];
for(const side of [-1,1]){
  for(const x of [-.365,.365]){
    const hub=group(car,x,.16,side*.305);
    cone(hub,0,0,0,.16,.16,.105,0x10182f).rotation.x=Math.PI/2;
    cone(hub,0,0,side*.061,.087,.087,.023,cream).rotation.x=Math.PI/2;
    box(hub,0,.042,side*.074,.025,.05,.01,ink);
    wheels.push(hub);
  }
  box(car,.58,.36,side*.18,.032,.105,.135,0xfff6a0,true);
  box(car,-.58,.36,side*.18,.032,.1,.12,0xe71826,true);
  box(car,side*.58,.236,0,.055,.067,.51,cream);
}
const ease=t=>t*t*(3-2*t);
const clamp=t=>Math.max(0,Math.min(t,1));
const turnLength=lane*Math.PI;
function drive(progress){
  // Stop to exchange packets, then follow a continuous closed loop.
  const out=ease(clamp(progress-1));
  const turnEast=ease(clamp((progress-2.5)*2));
  const back=ease(clamp((progress-3)/.63));
  const turnWest=ease(clamp((progress-3.63)/.37));
  const yaw=(turnEast+turnWest)*Math.PI;
  car.position.set(stop*(2*(out-back)-1)+lane*Math.sin(yaw),0,lane*Math.cos(yaw));
  car.rotation.y=yaw;
  const distance=2*stop*(out+back)+turnLength*(turnEast+turnWest);
  for(const wheel of wheels)wheel.rotation.z=-distance/.16;
}
export {world,drive};
const ferry=group(world,1,.1,3.64);
ferry.rotation.y=-.21;
rounded(ferry,0,.2,0,2.18,.53,.94,.18,ink);
rounded(ferry,0,.46,0,2.24,.095,1,.04,orange);
box(ferry,0,.72,0,1.74,.52,.84,cream);
box(ferry,.2,1.1,0,.95,.42,.7,cream);
box(ferry,.2,1.32,0,1.07,.09,.8,blue);
for(let i=-2;i<=2;i++)box(ferry,i*.325,.76,0,.19,.22,.87,blue);
for(let i=-1;i<=1;i++)box(ferry,.2+i*.28,1.14,0,.2,.2,.73,ink);
cone(ferry,-.52,1.24,0,.14,.17,.56,orange);
cone(ferry,.1,1.66,0,.027,.027,.68,cream);
box(ferry,.33,1.9,0,.46,.23,.045,orange);
for(let i=0;i<6;i++)ball(ferry,-1.2-i*.2,.06,rand()*.7-.35,.09,cream,true);
const sender=V(-4.96,4.44,.1),friend=V(4.88,4.36,-.6);
const drop=V(-stop,roadY+1.35,roadZ+lane),pickup=V(stop,drop.y,drop.z);
const routes=[
 new T.QuadraticBezierCurve3(sender,V(-3.3,5,.5),drop),
 new T.LineCurve3(drop,pickup),
 new T.QuadraticBezierCurve3(pickup,V(3.5,5,.18),friend),
 new T.QuadraticBezierCurve3(friend,V(.2,8,-1.4),sender)
];
const dots=routes.map((path,i)=>path.getPoints(i===3?28:11).map(p=>ball(world,p.x,p.y,p.z,.055,mint,true)));
const mail=group(world);
box(mail,0,0,0,.95,.68,.12,ink,true);
box(mail,0,0,.023,.88,.6,.12,cream,true);
for(const side of [-1,1])box(mail,side*.2,.08,.092,.51,.047,.02,blue,true).rotation.z=side*.6;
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
  const smooth=ease(i===2?clamp(t*2):t),phase=progress*Math.PI*2;
  drive(progress);
  gulls.position.y=4.3+.09*Math.sin(phase);
  gulls.position.x=-.6+.55*Math.sin(phase*.25);
  beacon.rotation.y=-.6+phase*.5;
  ferry.position.y=.12+Math.sin(phase)*.07;ferry.rotation.z=Math.sin(phase)*.038;
  ferry.position.x=.94+Math.sin(phase/4)*.73;
  ripples.position.x=Math.cos(phase)*.09;
  camera.position.set(24*Math.sin(spin)*Math.cos(tilt),2+24*Math.sin(tilt),24*Math.cos(spin)*Math.cos(tilt));
  camera.lookAt(0,1.77,0);
  mail.position.copy(routes[i].getPoint(smooth));mail.quaternion.copy(camera.quaternion);
  dots.forEach((line,j)=>line.forEach(dot=>{dot.visible=i===j&&j!==1&&!(i===2&&t>.5);}));
  if(readout.textContent!==labels[i])readout.textContent=labels[i];
  renderer.render(world,camera);
  if(!panel.classList.contains('live'))panel.classList.add('live');
}
canvas.addEventListener('webglcontextlost',()=>panel.classList.remove('live'));
resize();controls();render(0);
