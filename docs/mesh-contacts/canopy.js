// Orthographic overview of the same Rubi meshes used for the contact tests.
// The quantized coordinates are for drawing. Flags come from full meshes.
window.createCanopy = function createCanopy(data) {
 'use strict';
 function decode(encoded) {
  const raw=atob(encoded), pts=new Float32Array(raw.length/2);
  for(let i=0;i<pts.length;i++){
   const word=raw.charCodeAt(2*i) | (raw.charCodeAt(2*i+1)<<8);
   pts[i]=(word>=32768?word-65536:word)*data.scale;
  }
  return pts;
 }
 const points=decode(data.leaves), berries=decode(data.fruit), stride=3*data.samples;
 const triangles=Uint16Array.from(data.faces.flat(),i=>3*i);
 const extent=[];
 for(let i=0;i<points.length;i+=3)extent.push([points[i],points[i+1],points[i+2]]);
 const bounds=[{v:[extent]}];
 const camera={az:28,el:17,zoom:1,profile:[-52,0]};
 const runs=new Map(data.runs.map(r=>[r[0].join(','),r]));
 const shapes=[Uint16Array.from(data.base),Uint16Array.from(data.base)];
 const flags=shapes.map(a=>new Uint8Array(a.length));
 for(const [a,b] of data.initial)flags[0][a]=flags[0][b]=1;
 function setRun(params){
  const run=runs.get(params.join(','));
  if(!run)throw Error('Missing Rubi canopy result for '+params);
  shapes[1].set(shapes[0]);flags[1].fill(0);
  for(const hit of run[1]){
   const [a,b]=data.initial[hit];flags[1][a]=flags[1][b]=1;
  }
  for(const [leaf,pose] of run[2]){
   flags[1][leaf]|=2;shapes[1][leaf]=pose;
  }
 }
 const colors=[[139,171,106],[100,143,96],[84,122,85]];
 const alert=[219,67,37],moved=[9,110,187];
 const scratch=[{},{}];
 const projected=new Float32Array(stride);
 function render(canvas,k,quick,frame) {
  const ctx=canvas.getContext('2d'), {right,up,eye,center,baseScale,zoom,panX,panY}=frame;
  const ss=quick?1:Math.min(2,Math.max(1.6,window.devicePixelRatio||1));
  const w=Math.round(canvas.clientWidth*ss),h=Math.round(canvas.clientHeight*ss);
  if(w<1||h<1)return;
  if(canvas.width!==w||canvas.height!==h){canvas.width=w;canvas.height=h}
  const cache=scratch[k];
  if(cache.w!==w||cache.h!==h){
   Object.assign(cache,{w,h,image:ctx.createImageData(w,h),
     depth:new Float32Array(w*h), marks:new Uint8Array(w*h),overlay:new Float32Array(w*h)});
  }
  const {image,depth,marks,overlay}=cache,rgba=image.data;
  depth.fill(-Infinity);overlay.fill(-Infinity);marks.fill(0);rgba.fill(0);
  const scale=baseScale*zoom*ss,ox=w*.5+panX*ss,oy=h*.5+panY*ss;
  const selected=flags[k], poses=shapes[k], p=projected;
  const rx=right[0]*scale,ry=right[1]*scale,rz=right[2]*scale;
  const ux=-up[0]*scale,uy=-up[1]*scale,uz=-up[2]*scale;
  const ex=eye[0],ey=eye[1],ez=eye[2],cx=center[0],cy=center[1],cz=center[2];
  function blade(index,kind){
   const start=poses[index]*stride;
   const col=kind?(kind===2?moved:alert):colors[data.ages[index]];
   for(let j=0;j<stride;j+=3){
    const x=points[start+j]-cx,y=points[start+j+1]-cy,z=points[start+j+2]-cz;
    p[j]=ox+x*rx+y*ry+z*rz;
    p[j+1]=oy+x*ux+y*uy+z*uz;
    p[j+2]=x*ex+y*ey+z*ez;
   }
   for(let t=0;t<triangles.length;t+=3){
    const a=triangles[t],b=triangles[t+1],c=triangles[t+2];
    const ax=p[a],ay=p[a+1],az=p[a+2],bx=p[b],by=p[b+1],bz=p[b+2],dx=p[c],dy=p[c+1],dz=p[c+2];
    const x0=Math.max(0,Math.ceil(Math.min(ax,bx,dx))),x1=Math.min(w-1,Math.floor(Math.max(ax,bx,dx)));
    if(x1<x0)continue;
    const y0=Math.max(0,Math.ceil(Math.min(ay,by,dy))),y1=Math.min(h-1,Math.floor(Math.max(ay,by,dy)));
    if(y1<y0)continue;
    const det=(by-dy)*(ax-dx)+(dx-bx)*(ay-dy);
    if(Math.abs(det)<1e-8)continue;
    const du=(by-dy)/det,dv=(dy-ay)/det,su=(dx-bx)/det,sv=(ax-dx)/det;
    const za=az-dz,zb=bz-dz;
    const nx=-(du*za+dv*zb)*scale,ny=-(su*za+sv*zb)*scale;
    const light=Math.max(0,(.72-.43*nx-.55*ny)/Math.sqrt(nx*nx+ny*ny+1));
    const tone=kind?.83+.31*light:.73+.39*light+.0027*dz;
    const red=col[0]*tone,green=col[1]*tone,blue=col[2]*tone;
    for(let y=y0;y<=y1;y++){
     let u=du*(x0-dx)+su*(y-dy),v=dv*(x0-dx)+sv*(y-dy),j=y*w+x0;
     for(let x=x0;x<=x1;x++,j++,u+=du,v+=dv){
      if(u<0||v<0||u+v>1)continue;
      const z=dz+za*u+zb*v,o=j*4;
      if(!kind){
       if(depth[j]>=z)continue;
       depth[j]=z;
      }else{
       // Selected leaves are visible through ordinary foliage, but still
       // occlude each other in depth order. Fade the hidden portions.
       if(overlay[j]>=z)continue;
       overlay[j]=z;marks[j]=kind;
       if(depth[j]>z+.3){
        const fade=Math.min(.39,.14+.003*(depth[j]-z));
        rgba[o]=red+(246-red)*fade;rgba[o+1]=green+(246-green)*fade;
        rgba[o+2]=blue+(246-blue)*fade;rgba[o+3]=255;continue;
       }
      }
      rgba[o]=red;rgba[o+1]=green;rgba[o+2]=blue;rgba[o+3]=255;
     }
    }
   }
  }
  for(let i=0;i<poses.length;i++)if(!selected[i])blade(i,0);
  // Spherical proxies use each cherry's measured centroid and mean radius.
  for(let j=0;j<berries.length;j+=4){
   const x=berries[j]-cx,y=berries[j+1]-cy,z=berries[j+2]-cz;
   const sx=ox+x*rx+y*ry+z*rz,sy=oy+x*ux+y*uy+z*uz,sz=x*ex+y*ey+z*ez;
   const radius=berries[j+3],r=Math.abs(radius)*scale;
   const x0=Math.max(0,Math.ceil(sx-r)),x1=Math.min(w-1,Math.floor(sx+r)),
         y0=Math.max(0,Math.ceil(sy-r)),y1=Math.min(h-1,Math.floor(sy+r));
   for(let py=y0;py<=y1;py++)for(let px=x0;px<=x1;px++){
    const u=(px-sx)/r,v=(py-sy)/r,rr=1-u*u-v*v;
    if(rr<0)continue;
    const n=Math.sqrt(rr),d=sz+n*Math.abs(radius),a=py*w+px;
    if(depth[a]>=d)continue;
    depth[a]=d;
    const shade=.64+.52*Math.max(0,.71*n-.43*u-.55*v);
    rgba[4*a]=(radius>0?144:159)*shade;rgba[4*a+1]=(radius>0?50:165)*shade;
    rgba[4*a+2]=(radius>0?70:60)*shade;rgba[4*a+3]=255;
   }
  }
  for(let i=0;i<poses.length;i++)if(selected[i])blade(i,selected[i]);
  if(!quick)for(let y=1;y<h-1;y++)for(let i=y*w+1;i<(y+1)*w-1;i++){
   // A narrow contour separates the marked surfaces from the background.
   if(marks[i])continue;
   const tag=marks[i-1]||marks[i+1]||marks[i-w]||marks[i+w];
   if(!tag)continue;
   const rgb=tag===3?moved:[255,252,239];
   rgba[i*4]=rgb[0];rgba[i*4+1]=rgb[1];rgba[i*4+2]=rgb[2];rgba[i*4+3]=255;
  }
  ctx.putImageData(image,0,0);
 }
 return {bounds,camera,setRun,render};
};
