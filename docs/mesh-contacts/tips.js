'use strict';
(()=>{
const $=id=>document.getElementById(id);
const fr=document.documentElement.lang==='fr';
const l=(a,b)=>fr?a:b;
// The Julia solver supplies a complete grid. Each slider position selects
// exactly one result, sharing all unchanged rows with its starting blade.
const {grid,rubi}=JSON.parse($('data').textContent);
const tails=grid.tails.map(encoded=>{
 const bytes=Uint8Array.from(atob(encoded), c=>c.charCodeAt(0));
 const view=new DataView(bytes.buffer);
 return Array.from({length:bytes.length/24},(_,i)=>
  [0,8,16].map(k=>view.getFloat64(24*i+k,true)));
});
function explanation(run){
 if(run.hits)return l(
  'Les deux limbes restent en contact. Augmentez la limite de flexion pour essayer une autre forme.',
  'The blades still touch. Raise the bend limit to try another shape.');
 if(run.ratio===0.1&&run.angle===60&&run.mm[1]){
  const rows=Math.floor((grid.original[1].length-tails[run.shapes[1]].length)/grid.cols);
  if(rows>1)return l(
   'La pointe de la feuille dressée se recourbe. Ses '+rows+' premières sections restent fixes.',
   'The upright blade curls at its tip. Its first '+rows+' sections stay fixed.');
 }
 if(run.ratio===10&&run.angle===60&&run.mm[0]>run.mm[1])return l(
  'Avec une pointe plus rigide sur la feuille dressée, la feuille supérieure fléchit davantage.',
  'With a stiffer tip on the upright blade, the upper blade bends more.');
 if(!run.mm[1])return l(
  'Seule la feuille supérieure se soulève. Le curseur de rigidité agit sur la pointe de la feuille dressée.',
  'Only the upper blade lifts. The stiffness control affects the tip of the upright blade.');
 if(!run.mm[0])return l('Seule la feuille dressée fléchit.', 'Only the upright blade bends.');
 return l(
  'La rigidité varie à la pointe de la feuille dressée. La limite de flexion s’applique aux deux feuilles.',
  'The stiffness slider adjusts the upright tip. Both blades share the same bend limit.');
}
const scenes=grid.states.map(run=>({
 id:'r'+run.ratio+'a'+run.angle,
 run,caption:explanation(run),
 camera:{az:-31,el:17,zoom:1.04,profile:[-22,-5],group:'tips'},
 organs:grid.original.map((before,i)=>{
  const tail=tails[run.shapes[i]];
  return {id:i?'B':'A',role:'blade',cols:grid.cols,before,faces:grid.faces,
    label:i?l('Feuille dressée','Upright leaf'):l('Feuille supérieure','Upper leaf'),
    after:tail.length?before.slice(0,-tail.length).concat(tail):before};
 }),
 lines:[grid.lines,run.hits?(run.lines||grid.lines):[]]
}));
function runIndex(ratio,angle){
 return grid.states.findIndex(run=>run.ratio===ratio&&run.angle===angle);
}
const soft=runIndex(0.1,60), stiff=runIndex(10,60);
Object.assign(scenes[soft],{id:'support',label:l('Pointe souple','Flexible tip')});
Object.assign(scenes[stiff],{id:'stiff',label:l('Pointe raidie','Stiffer tip')});
scenes.push(rubi);
const shortcuts=[soft,stiff,scenes.length-1];
const txt={
 before:l('Avant','Before'), after:l('Après','After'), mobile:l('Limbe','Blade'),support:l('Appui','Support'),context:l('Voisinage','Surroundings'),
 trace:l('Intersection','Intersection'), free:l('Vue 3D','3D view'), side:l('Profil','Profile'),top:l('Dessus','Top'), mesh:l('Maillage','Mesh'),
 displacement:l('Déplacement','Displacement'),peak:l('Déplacement maximal','Max. displacement'),
 zoomIn:l('Agrandir','Zoom in'),zoomOut:l('Réduire','Zoom out'),reset:l('Réinitialiser la vue','Reset view'),
 rotate:l('Glisser pour tourner','Drag to rotate'), zoom:l('Molette ou pincement pour zoomer','Scroll or pinch to zoom'),
 pan:l('Maj + glisser pour déplacer','Shift + drag to pan'), help:l('Flèches pour tourner, + ou − pour zoomer, 0 pour réinitialiser','Arrow keys to rotate, + or − to zoom, 0 to reset'),
 scenes:l('Choix de la scène','Choose a scene')
};
const symbols={
 free:'M3 7l9-5 9 5v10l-9 5-9-5z M3 7l9 5 9-5 M12 12v10',
 top:'M4 5h16v14H4z M4 12h16 M12 5v14',
 side:'M3 7c7-5 11 10 18 5 M3 19h18',
 mesh:'M3 4h18v16H3z M3 4l18 16 M12 4v16 M3 12h18 M3 12l9-8 M12 20l9-8',
 displacement:'M4 17c4-8 9 0 16-4 M4 11c4-8 9 0 16-4 M4 21V3 M16 4l4 3-3 4',
 zoomIn:'M5 12h14M12 5v14',zoomOut:'M5 12h14',
 reset:'M4 11a8 8 0 1 1 2 6 M4 4v7h7',
 rotate:'M4 8c-5 5 1 10 8 10s13-5 8-10 M8 14l4 4-4 4 M12 2v10',
 zoom:'M7 8a5 5 0 0 1 10 0v8a5 5 0 0 1-10 0z M12 7v3',pan:'M3 12h18 M6 9l-3 3 3 3 M18 9l3 3-3 3 M12 3v18 M9 6l3-3 3 3 M9 18l3 3 3-3'
};
const svg=key=>'<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="'+symbols[key]+'"/></svg>';
function button(parent,label,fn,icon='',only=false){
 const b=document.createElement('button');b.type='button';b.title=label;b.setAttribute('aria-label',label);
 if(icon)b.innerHTML=svg(icon);if(!only)b.append(document.createTextNode(label));b.onclick=fn;$(parent).append(b);return b;
}
const press=(b,active)=>b.setAttribute('aria-pressed',String(active));
const canvas=[$('left'),$('right')], ctexts=canvas.map(c=>c.getContext('2d',{alpha:true}));
const iconTips=['rotate','zoom','pan'];
for(const name of iconTips){const s=document.createElement('span');s.innerHTML=svg(name);s.append(document.createTextNode(txt[name]));$('tips').append(s)}
$('scenes').setAttribute('aria-label',txt.scenes);
for(let k=0;k<2;k++){
 const name=k?'after':'before';$(name).textContent=txt[name];canvas[k].setAttribute('aria-label',txt[name]+'. '+txt.help);
}
const colors={blade:'#599238',support:'#217979',context:'#a7b6ac',fruit:'#b61b39',unripe:'#91962b'};
const palette=[[53,73,125],[39,123,159],[36,163,148],[151,200,94],[252,212,80]];
const ramps=Array.from({length:256},(_,i)=>{
 const f=i/255*(palette.length-1),k=Math.min(Math.floor(f),palette.length-2);return palette[k].map((x,j)=>Math.round(x+(palette[k+1][j]-x)*(f-k)));
});
const max=Math.max,min=Math.min,abs=Math.abs,sqrt=Math.sqrt,deg=Math.PI/180;
const sub=(a,b)=>[a[0]-b[0],a[1]-b[1],a[2]-b[2]];
const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2];
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]];
const norm=p=>{let n=Math.hypot(...p)||1;return p.map(x=>x/n)};
const num=x=>new Intl.NumberFormat(fr?'fr-FR':'en',{maximumFractionDigits:2}).format(x);
const constrain=(x,a,b)=>min(b,max(a,x));
function normals(points,faces){
 const out=points.map(()=>[0,0,0]);
 for(const [a,b,c] of faces){
  const n=cross(sub(points[b],points[a]),sub(points[c],points[a]));
  for(const k of [a,b,c]){let t=out[k];t[0]+=n[0];t[1]+=n[1];t[2]+=n[2]}
 }
 return out.map(norm);
}
function rgb(hex){return [1,3,5].map(k=>parseInt(hex.slice(k,k+2),16))}
function preprocess(s,bladeColors){
 if(s.ready)return;
 s.peak=0;s.ready=true;
 for(const o of s.organs){
  o.v=[o.before,o.after||o.before];o.n=o.v.map(v=>normals(v,o.faces));
  o.hex=colors[o.role]||colors.blade;
  if(o.role==='blade'){
   if(!bladeColors.has(o.id))bladeColors.set(o.id,['#55973a','#bd8b28','#70859f'][bladeColors.size%3]);
   o.hex=bladeColors.get(o.id);
  }
  if(o.role==='fruit'&&!o.ripe)o.hex=colors.unripe;
  o.color=rgb(o.hex);
  o.delta=o.v[0].map((p,i)=>sub(p,o.v[1][i]));
  o.peak=0;
  if(o.role!=='context'&&o.role!=='fruit')for(const d of o.delta)o.peak=max(o.peak,Math.hypot(...d));
  s.peak=max(s.peak,o.peak);
 }
}
// Preserve each blade's identity, framing and displacement scale across treatments.
for(const s of scenes){
 if(s.ready)continue;
 const group=s.camera.group?scenes.filter(t=>t.camera.group===s.camera.group):[s];
 const bladeColors=new Map();
 for(const t of group)preprocess(t,bladeColors);
 const domain=max(...group.map(t=>t.peak));
 const bounds=group.flatMap(t=>t.organs.filter(o=>o.role!=='context'));
 for(const t of group){
  t.domain=domain;t.bounds=bounds;t.group=group;
 }
}
let scene,sceneIdx,az,el,center,baseScale,span,zoom,panX=0,panY=0,view='free',wire=false,heat=false;
let right,up,eye;
function axes(){
 const a=az*deg,e=el*deg;
 eye=[Math.sin(a)*Math.cos(e),-Math.cos(a)*Math.cos(e),Math.sin(e)];
 right=[Math.cos(a),Math.sin(a),0];up=cross(eye,right);
}
function point(p){
 const d=sub(p,center);
 return [dot(d,right),-dot(d,up),dot(d,eye)];
}
function refit(){
 axes();let x0=Infinity,x1=-Infinity,y0=Infinity,y1=-Infinity,z0=Infinity,z1=-Infinity;
 center=[0,0,0];
 const focus=scene.bounds;
 for(const o of focus.length?focus:scene.organs)for(const vs of o.v)for(const p of vs){
  const [x,y,z]=point(p);
  x0=min(x0,x);y0=min(y0,y);z0=min(z0,z);x1=max(x1,x);y1=max(y1,y);z1=max(z1,z);
 }
 center=right.map((r,j)=>(r*(x0+x1)-up[j]*(y0+y1)+eye[j]*(z0+z1))/2);
 const w=canvas[0].clientWidth,h=canvas[0].clientHeight;
 const space=scene.run?min(104,.38*h):min(90,.24*h);
 baseScale=min((w-max(20,.10*w))/max(.00001,x1-x0),(h-space)/max(.00001,y1-y0));
 span=max(x1-x0,y1-y0,z1-z0,.001);
}
function setView(which){
 const cam=scene.camera;
 view=which;
 let d=[cam.az??30,cam.el??28];
 if(which==='side')d=cam.profile||[d[0]+90,0];
 if(which==='top')d=[0,90];
 az=d[0];el=d[1];zoom=which==='free'?(cam.zoom||1):1;
 panX=0;panY=which==='free'?(cam.offsetY||0)*canvas[0].clientHeight:0;refit();state();request();
}
const decimal=new Intl.NumberFormat(fr?'fr-FR':'en',{maximumFractionDigits:2});
const millimetres=new Intl.NumberFormat(fr?'fr-FR':'en',{minimumFractionDigits:2,maximumFractionDigits:2});
const mm=x=>millimetres.format(x)+' mm';
function slider(id,values,label,unit){
 const input=$(id), box=input.parentElement, ticks=box.querySelector('.ticks');
 const output=box.querySelector('output');
 box.querySelector('label').textContent=label;
 input.max=values.length-1;
 for(const v of values){
  const tick=document.createElement('span');
  tick.textContent=decimal.format(v);ticks.append(tick);
  tick.onclick=()=>{input.value=values.indexOf(v);input.oninput()};
 }
 input.oninput=()=>load(runIndex(grid.ratios[+$('ratio').value],grid.angles[+$('angle').value]));
 return run=>{
  const k=values.indexOf(run[id]);
  input.value=k;
  input.style.setProperty('--progress',100*k/(values.length-1)+'%');
  output.value=decimal.format(run[id])+unit;
  input.setAttribute('aria-valuetext',output.value);
  Array.from(ticks.children).forEach((el,i)=>el.classList.toggle('active',i===k));
 };
}
const setRatio=slider('ratio',grid.ratios,l('Rigidité en pointe','Tip stiffness'),'×');
const setAngle=slider('angle',grid.angles,l('Flexion max.','Bend limit'),'°');
function syncControls(){
 const run=scene.run;
 $('settings').hidden=!run;
 $('viewer').classList.toggle('tips-mode',!!run);
 $('after').classList.toggle('contact',!!run?.hits);
 $('after').textContent=txt.after+(run?' · '+(run.hits?'Contact':l('Libre','Clear')):'');
 $('right').setAttribute('aria-label',$('after').textContent+'. '+txt.help);
 if(run){setRatio(run);setAngle(run)}
 // Keep the text area stable during slider movement.
 const caption=$('caption');
 caption.replaceChildren();
 for(const value of new Set(scene.group.map(s=>s.caption))){
  if(!value)continue;
  const text=document.createElement('span');text.textContent=value;
  if(value!==scene.caption)text.style.visibility='hidden';
  caption.append(text);
 }
}
function load(index){
 const sameView=scene&&scene.group===scenes[index].group;
 sceneIdx=index;scene=scenes[index];
 syncControls();
 heat=heat&&scene.domain>1e-8;displacement.hidden=scene.domain<1e-8;
 legend();
 if(sameView){state();request()}else setView('free');
}
const picks=shortcuts.map(i=>button('scenes',scenes[i].label,()=>load(i)));
$('scenes').hidden=scenes.length===1;
const views=['free','side','top'].map(k=>button('views',txt[k],()=>setView(k),k));
const mesh=button('layers',txt.mesh,()=>{wire=!wire;state();request()},'mesh');
const displacement=button('layers',txt.displacement,()=>{heat=!heat;state();legend();request()},'displacement');
button('zoom',txt.zoomOut,()=>scale(1/1.26),'zoomOut',true);
button('zoom',txt.zoomIn,()=>scale(1.26),'zoomIn',true);
button('zoom',txt.reset,()=>setView('free'),'reset',true);
function state(){
 picks.forEach((b,i)=>press(b,shortcuts[i]===sceneIdx));
 views.forEach((b,i)=>press(b,view===['free','side','top'][i]));
 press(mesh,wire);press(displacement,heat);
}
function legend(){
 const bar=$('legend');bar.replaceChildren();
 function key(label,style,css=''){
  const t=document.createElement('span'),i=document.createElement('i');t.className='item';i.className=css;if(style)i.style.background=style;
  t.append(i,document.createTextNode(label));bar.append(t);return t;
 }
 const split=scene.group.length>1;
 if(heat){
  const line=document.createElement('span');line.className='item';const ramp=document.createElement('i');ramp.className='ramp';
  ramp.style.background='linear-gradient(to right,'+palette.map(p=>'rgb('+p+')').join(',')+')';
  line.append(document.createTextNode(txt.displacement+'   0'),ramp,document.createTextNode(num(10*scene.domain)+' mm'));bar.append(line);
 }
 if(!heat||split){
  if(split&&!heat){
   const label=document.createElement('span');label.className='by-leaf';label.textContent=txt.peak;bar.append(label);
  }
  const names=new Set();
  for(const o of scene.organs){
   if(o.role==='fruit')continue;
   const label=o.label||(o.role==='context'?txt.context:(o.role==='support'?txt.support:txt.mobile)+' '+o.id);
   if(names.has(label))continue;
   names.add(label);const item=key(label,o.hex);
   if(split&&o.role==='blade'){
    const n=document.createElement('strong');n.textContent=mm(scene.run.mm[scene.organs.indexOf(o)]);item.append(n);
   }
  }
 }
 for(const ripe of [false,true]){
  const fruits=scene.organs.filter(o=>o.role==='fruit'&&o.ripe===ripe);
  if(!fruits.length)continue;
  const many=fruits.length>1;
  const label=ripe
   ?(many?l('Cerises mûres','Ripe cherries'):l('Cerise mûre','Ripe cherry'))
   :(many?l('Cerises vertes','Unripe cherries'):l('Cerise verte','Unripe cherry'));
  key(label,fruits[0].hex).title=fruits.map(o=>o.label||o.id).join(', ');
 }
 if(scene.lines.some(x=>x.length))key(txt.trace,null,'trace');
 if(scene.domain>1e-8&&!split&&!heat){
  const t=document.createElement('span');t.className='metric';const n=document.createElement('strong');n.textContent=num(10*scene.peak)+' mm';
  t.append(document.createTextNode(txt.peak+'  '),n);bar.append(t);
 }
}
function scaleBar(){
 const px=baseScale*zoom,goal=min(70,canvas[0].clientWidth*.28)/px;
 const power=10**Math.floor(Math.log10(goal)),unit=[1,2,5,10].filter(x=>x*power<=goal).pop()||1;
 const cm=unit*power;
 document.querySelector('.scale i').style.width=(px*cm)+'px';
 document.querySelector('.scale span').textContent=cm<1?num(cm*10)+' mm':num(cm)+' cm';
}
// Orthographic rasterization. Screen-space z in pixels increases toward the eye.
const buffers=[{},{}];
// A second depth buffer follows a light near the upper left of the scene.
// Only other surfaces cast shadows, so sharply curved blades do not self-shadow.
function shadowMap(parts,W,H){
 const size=min(900,max(W,H)),scale=size/max(W,H);
 let shiftX=.43,shiftY=.62;
 let zbuf=new Float32Array(size*size),tags=new Uint16Array(size*size);
 zbuf.fill(-Infinity);
 const ox=(size-W*scale)/2,oy=(size-H*scale)/2;
 for(let id=0;id<parts.length;id++){
  const {o,vs}=parts[id];
  const pp=vs.map(([x,y,z])=>[(x+shiftX*z)*scale+ox,(y+shiftY*z)*scale+oy,z]);
  for(const [ia,ib,ic] of o.faces){
   const [ax,ay,az0]=pp[ia],[bx,by,bz]=pp[ib],[cx,cy,cz]=pp[ic];
   const loX=max(0,Math.ceil(min(ax,bx,cx))),loY=max(0,Math.ceil(min(ay,by,cy)));
   const hiX=min(size-1,Math.floor(max(ax,bx,cx))),hiY=min(size-1,Math.floor(max(ay,by,cy)));
   const det=(by-cy)*(ax-cx)+(cx-bx)*(ay-cy);
   if(abs(det)<1e-8)continue;
   const ux=(by-cy)/det,uy=(cx-bx)/det,vx=(cy-ay)/det,vy=(ax-cx)/det;
   for(let y=loY;y<=hiY;y++){
    let u=ux*(loX-cx)+uy*(y-cy),v=vx*(loX-cx)+vy*(y-cy);
    for(let x=loX;x<=hiX;x++,u+=ux,v+=vx){
     const t=1-u-v;
     if(u< -1e-8||v< -1e-8||t< -1e-8)continue;
     const pixel=y*size+x,d=u*az0+v*bz+t*cz;
     if(zbuf[pixel]>=d)continue;
     zbuf[pixel]=d;tags[pixel]=id+1;
    }
   }
  }
 }
 return (x,y,z,tag)=>{
  const X=Math.round((x+shiftX*z)*scale+ox),Y=Math.round((y+shiftY*z)*scale+oy);
  if(X<5||Y<5||X>=size-5||Y>=size-5)return 0;
  let val=0;
  for(let dy=-2;dy<=2;dy++){
   let start=(Y+dy)*size+X;
   for(let j=start-2;j<=start+2;j++)if(tags[j]!==tag&&zbuf[j]>z+.55)val++;
  }
  return val*.0103;
 };
}
function render(k,quick){
 const c=canvas[k],ctx=ctexts[k],dw=c.clientWidth,dh=c.clientHeight;
 const ss=quick?1:min(2.5,max(1.7,devicePixelRatio||1)),W=Math.round(dw*ss),H=Math.round(dh*ss);
 if(W<1||H<1)return;
 const cache=buffers[k];
 if(cache.w!==W||cache.h!==H){
  c.width=W;c.height=H;
  Object.assign(cache,{w:W,h:H,z:new Float32Array(W*H),img:ctx.createImageData(W,H)});
 }
 const {z,img}=cache,rgba=img.data;
 rgba.fill(0);z.fill(-Infinity);
 const fact=ss*baseScale*zoom,ox=W*.5+panX*ss,oy=H*.5+panY*ss;
 function screen(p){
  let [x,y,t]=point(p);
  return [ox+fact*x,oy+fact*y,t*fact];
 }
 const parts=scene.organs.map(o=>({o,vs:o.v[k].map(screen)}));
 const shadow=quick||heat?null:shadowMap(parts,W,H);
 for(let id=0;id<parts.length;id++){
  const {o,vs}=parts[id];
  const rgbBase=o.color,ns=o.n[k],cols=o.cols;
  const shade=ns.map(n=>{
   let x=dot(n,right),y=dot(n,up),w=dot(n,eye);
   if(w<0){x=-x;y=-y;w=-w}
   let key=max(0,-.415*x+.565*y+.713*w);
   let spec=max(0,-.25*x+.34*y+.906*w);
   if(o.role==='fruit')return [.36+.82*key+.05*y,2+116*spec**24+19*(1-w)**3];
   return [.545+.58*key+.07*y,6+41*spec**16+24*(1-w)**3];
  });
  const marked=o.role==='context'||o.role==='fruit',grid=cols>1,denom=max(1e-12,scene.domain);
  for(const [ia,ib,ic] of o.faces){
   const [ax,ay,az0]=vs[ia],[bx,by,bz]=vs[ib],[cx,cy,cz]=vs[ic];
   const loX=max(0,Math.ceil(min(ax,bx,cx))),loY=max(0,Math.ceil(min(ay,by,cy)));
   const hiX=min(W-1,Math.floor(max(ax,bx,cx))),hiY=min(H-1,Math.floor(max(ay,by,cy)));
   if(loX>hiX||loY>hiY)continue;
   const det=(by-cy)*(ax-cx)+(cx-bx)*(ay-cy);
   if(abs(det)<1e-8)continue;
   const ux=(by-cy)/det,uy=(cx-bx)/det,vx=(cy-ay)/det,vy=(ax-cx)/det;
   const du=1/sqrt(ux*ux+uy*uy),dv=1/sqrt(vx*vx+vy*vy),dt=1/sqrt((ux+vx)**2+(uy+vy)**2);
   const [a0,a1]=shade[ia],[b0,b1]=shade[ib],[c0,c1]=shade[ic];
   const ua=grid?ia%cols:0,ub=grid?ib%cols:0,uc=grid?ic%cols:0;
   const va=grid?Math.floor(ia/cols):0,vb=grid?Math.floor(ib/cols):0,vc=grid?Math.floor(ic/cols):0;
   const da=o.delta[ia],db=o.delta[ib],dc=o.delta[ic];
   for(let y=loY;y<=hiY;y++){
    let u=ux*(loX-cx)+uy*(y-cy),v=vx*(loX-cx)+vy*(y-cy);
    for(let x=loX;x<=hiX;x++,u+=ux,v+=vx){
     const t=1-u-v;
     if(u< -1e-8||v< -1e-8||t< -1e-8)continue;
     const pixel=y*W+x,depth=u*az0+v*bz+t*cz;
     if(z[pixel]>=depth)continue;
     z[pixel]=depth;
     let light=a0*u+b0*v+c0*t,gloss=a1*u+b1*v+c1*t;
     let base=rgbBase;
     if(heat&&!marked&&k===1){
      const xMove=u*da[0]+v*db[0]+t*dc[0],yMove=u*da[1]+v*db[1]+t*dc[1],zMove=u*da[2]+v*db[2]+t*dc[2];
      base=ramps[constrain(Math.round(255*sqrt(xMove*xMove+yMove*yMove+zMove*zMove)/denom),0,255)];
      light=.86+.14*light;gloss*=.12;
     }else if(heat&&!marked){
      base=ramps[0];light=.86+.14*light;gloss*=.12;
     }else if(grid&&!marked){
      // The centre column of each blade grid locates the midrib.
      let s=abs(2*(ua*u+ub*v+uc*t)/(cols-1)-1);
      const longitudinal=(va*u+vb*v+vc*t)/(vs.length/cols-1);
      const rib=constrain((.024-.012*longitudinal-s)*105+.38,0,1);
      gloss+=rib*74;
      light*=1-.14*s*s;
     }
     if(shadow){
      const darkness=1-shadow(x,y,depth,id+1);
      light*=darkness;gloss*=darkness;
     }
     if(wire){
      const frac=constrain(1.07-min(du*u,dv*v,dt*t)/ss,0,1);
      gloss*=1-frac*.86;light*=1-frac*.67;
     }
     const off=4*pixel;
     rgba[off]=base[0]*light+gloss;
     rgba[off+1]=base[1]*light+gloss;
     rgba[off+2]=base[2]*light+gloss*.87;
     rgba[off+3]=255;
    }
   }
  }
 }
 // Local ambient shadow. This affects light only; visibility uses the z buffer.
 if(!quick&&!heat){
  const steps=[2,5,11].map(v=>max(1,Math.round(v*ss)));
  const dmax=span*fact*.18;
  for(let y=0;y<H;y++)for(let x=0;x<W;x++){
   const j=y*W+x,d=z[j];if(d===-Infinity)continue;
   let occ=0;
   for(const step of steps){
    if(x<step||x>=W-step||y<step||y>=H-step)continue;
    const dx=z[j+step]-d,dy=z[j+step*W]-d;
    const ex=z[j-step]-d,ey=z[j-step*W]-d;
    let a=dx+ex,b=dy+ey;
    if(a>.16*step&&a<dmax)occ+=min(1,a/step)*(1-a/dmax);
    if(b>.16*step&&b<dmax)occ+=min(1,b/step)*(1-b/dmax);
   }
   if(occ>0){const f=1-.054*occ;rgba[j*4]*=f;rgba[j*4+1]*=f;rgba[j*4+2]*=f}
  }
 }
 // Trace actual triangle intersections, suppressing occluded fragments.
 const radius=ss*1.55;
 for(const [from,to] of scene.lines[k]){
  let [x0,y0,z0]=screen(from),[x1,y1,z1]=screen(to);
  let dx=x1-x0,dy=y1-y0,dz=z1-z0,d2=dx*dx+dy*dy||1;
  for(let y=max(0,Math.floor(min(y0,y1)-radius));y<=min(H-1,max(y0,y1)+radius);y++){
   for(let x=max(0,Math.floor(min(x0,x1)-radius));x<=min(W-1,max(x0,x1)+radius);x++){
    const t=constrain(((x-x0)*dx+(y-y0)*dy)/d2,0,1);
    const dist=sqrt((x-x0-t*dx)**2+(y-y0-t*dy)**2);
    if(dist>radius)continue;
    const j=y*W+x;
    if(z[j]-z0-t*dz>ss*4.5)continue;
    const p=j*4;
    if(dist<ss*1.03){rgba[p]=218;rgba[p+1]=61;rgba[p+2]=31;rgba[p+3]=255}
    else if(rgba[p]!==218){rgba[p]=255;rgba[p+1]=242;rgba[p+2]=210;rgba[p+3]=255}
   }
  }
 }
 ctx.putImageData(img,0,0);
}
function fitEmbed(){
 if(!document.body.classList.contains('embed'))return;
 const main=document.querySelector('main');
 const diff=main.getBoundingClientRect().height-canvas[0].clientHeight;
 document.body.style.setProperty('--stage',constrain(Math.floor(innerHeight-diff-6),176,520)+'px');
}
let pending=false,fast=false,fullTimer;
function request(live=false){
 fast=live;clearTimeout(fullTimer);
 if(live)fullTimer=setTimeout(()=>request(false),145);
 if(pending)return;
 pending=true;
 requestAnimationFrame(()=>{
  pending=false;axes();render(0,fast);render(1,fast);scaleBar();
 });
}
function scale(mult,x=0,y=0,live=false){
 const old=zoom;zoom=constrain(mult*old,.3,12);
 panX=x+(panX-x)*zoom/old;panY=y+(panY-y)*zoom/old;request(live);
}
function rotate(dx,dy){
 az=(az-dx)%360;el=(el+dy)%360;view='free';state();request(true);
}
for(const c of canvas){
 const active=new Map();
 function fingers(){
  const p=Array.from(active.values());
  if(!p.length)return;
  if(p.length===1)return [...p[0],0];
  return [(p[0][0]+p[1][0])/2,(p[0][1]+p[1][1])/2,Math.hypot(p[0][0]-p[1][0],p[0][1]-p[1][1])];
 }
 function relative(e){
  const box=c.getBoundingClientRect();return [e.clientX-box.left-box.width/2,e.clientY-box.top-box.height/2];
 }
 c.onpointerdown=e=>{
  if(e.button!==0&&e.button!==1)return;
  c.setPointerCapture(e.pointerId);active.set(e.pointerId,relative(e));c.classList.add('drag');
 };
 c.onpointermove=e=>{
  if(!active.has(e.pointerId))return;
  const [x,y,r]=fingers();active.set(e.pointerId,relative(e));
  const [X,Y,R]=fingers();
  if(active.size>1||e.shiftKey||e.buttons&4){
   panX+=X-x;panY+=Y-y;if(r&&R)scale(R/r,X,Y,true);else request(true);
  }else rotate((X-x)*180/c.clientWidth,(Y-y)*160/c.clientHeight);
 };
 c.onpointerup=c.onpointercancel=c.onlostpointercapture=e=>{
  active.delete(e.pointerId);if(!active.size){c.classList.remove('drag');request()}
 };
 c.addEventListener('wheel',e=>{
  e.preventDefault();scale(Math.exp(-constrain(e.deltaY*(e.deltaMode===1?.036:.002),-.7,.7)),...relative(e),true);
 },{passive:false});
 c.ondblclick=()=>setView('free');
 c.onkeydown=e=>{
  const action={ArrowLeft:()=>rotate(-8,0),ArrowRight:()=>rotate(8,0),ArrowUp:()=>rotate(0,-8),ArrowDown:()=>rotate(0,8),'+':()=>scale(1.18),'=':()=>scale(1.18),'-':()=>scale(1/1.18),'0':()=>setView('free'),Home:()=>setView('free')}[e.key];
  if(action){e.preventDefault();action()}
 };
}
const params=new URLSearchParams(location.search);
const requested=params.get('scene')||location.hash.slice(1);
const start=scenes.findIndex(s=>s.id===requested);
const target=start<0?soft:start;
const preset=scenes[target].run;
const selected=preset?runIndex(Number(params.get('ratio')??preset.ratio),Number(params.get('angle')??preset.angle)):-1;
load(selected<0?target:selected);
if(['side','top'].includes(params.get('view')))setView(params.get('view'));
if(params.has('mesh'))mesh.click();
if(params.has('heat')&&!displacement.hidden)displacement.click();
new ResizeObserver(()=>{refit();request()}).observe(canvas[0]);
if(document.body.classList.contains("embed")){
 const ro=new ResizeObserver(fitEmbed);
 for(const selector of ['nav','.controls','#settings','#legend','.foot'])ro.observe(document.querySelector(selector));
 window.addEventListener("resize",fitEmbed);fitEmbed();
}
})();
