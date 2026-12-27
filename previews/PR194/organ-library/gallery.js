// Orthographic previews with a depth buffer for folded blades and overlapping petals.
(() => {
  "use strict";
  const tones = new Map([
    ["leaf",[50,143,84]], ["leaflet",[64,141,72]], ["needle",[33,113,89]],
    ["flower",[204,90,74]], ["inflorescence",[211,134,56]], ["fruit",[181,57,51]],
    ["stem",[149,106,65]], ["branch",[134,100,66]], ["bark",[127,95,71]],
    ["seed",[181,139,61]], ["cone",[139,95,49]], ["bud",[140,156,56]],
  ]);
  const defaults = row => [row.organ==="flower" ? 1.32 : .38, .52];
  const fmt = n => n.toLocaleString("en-US");
  const label = s => s.replaceAll("_"," ").replace(/^./, c=>c.toUpperCase());
  const guides={compound:"Estimated compound",blade:"Estimated blade",traced:"Traced",
                procedural:"Procedural",none:"No guide"};
  const fold = s => s.normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase();
  const get = selector => document.querySelector(selector);
  const embedded = window.self !== window.top;
  document.documentElement.classList.toggle("embedded",embedded);

  function draw(canvas, model, pitch, yaw, lines=false, axes=false, ribs=false, editor=null) {
    const ratio = canvas.tabIndex===0 ? 2 : 1.5;
    const w = canvas.width = Math.round(canvas.clientWidth * ratio);
    const h = canvas.height = Math.round(canvas.clientHeight * ratio);
    if (!w || !h) return;
    const ctx = canvas.getContext("2d");
    const image = ctx.createImageData(w,h);
    const depth = new Float32Array(w*h).fill(-Infinity);
    const {points,faces} = model;
    const screen = new Float64Array(points.length);
    const ca = Math.cos(pitch), sa = Math.sin(pitch), cb = Math.cos(yaw), sb = Math.sin(yaw);
    const tilt = .88, ct = Math.cos(tilt), st = Math.sin(tilt);
    let left=Infinity, right=-Infinity, top=Infinity, bottom=-Infinity;
    for (let i=0;i<points.length;i+=3) {
      const x=points[i], y=points[i+1]*cb-points[i+2]*sb, z=points[i+1]*sb+points[i+2]*cb;
      const u=x*ca-z*sa;
      const a=screen[i]=u*ct-y*st, b=screen[i+1]=-u*st-y*ct;
      screen[i+2]=x*sa+z*ca;
      left=Math.min(left,a); right=Math.max(right,a);
      top=Math.min(top,b); bottom=Math.max(bottom,b);
    }
    if (axes || editor) {
      // Keep (0,0,0) visible, including for offset historical drawings.
      left=Math.min(0,left); right=Math.max(0,right);
      top=Math.min(0,top); bottom=Math.max(0,bottom);
    }
    const pad=axes ? 50*ratio : 0;
    const scale=.85*Math.min(Math.max(1,w-2*pad)/Math.max(1e-8,right-left),
                             Math.max(1,h-2*pad)/Math.max(1e-8,bottom-top));
    for(let i=0;i<screen.length;i+=3) {
      screen[i]=(screen[i]-(left+right)*.5)*scale+w*.5;
      screen[i+1]=(screen[i+1]-(top+bottom)*.5)*scale+h*.5;
      screen[i+2]*=scale;
    }
    const rgb=tones.get(model.organ) || [64,135,125];
    for(let i=0;i<faces.length;i+=3) {
      const a=3*faces[i], b=3*faces[i+1], c=3*faces[i+2];
      const x=screen[a], y=screen[a+1], z=screen[a+2];
      const dx=screen[b]-x, dy=screen[b+1]-y, dz=screen[b+2]-z;
      const ex=screen[c]-x, ey=screen[c+1]-y, ez=screen[c+2]-z;
      const area=dx*ey-dy*ex;
      if(Math.abs(area)<1e-7) continue;
      const nx=dy*ez-dz*ey, ny=dz*ex-dx*ez;
      const diffuse=Math.sign(area)*(.7*area-.36*nx-.61*ny)/Math.hypot(nx,ny,area);
      const shade=.64+.52*Math.max(0,diffuse), highlight=32*Math.max(0,diffuse)**6;
      const x0=Math.max(0,Math.floor(x+Math.min(0,dx,ex))), x1=Math.min(w-1,Math.ceil(x+Math.max(0,dx,ex)));
      const y0=Math.max(0,Math.floor(y+Math.min(0,dy,ey))), y1=Math.min(h-1,Math.ceil(y+Math.max(0,dy,ey)));
      const d0=Math.hypot(ex,ey), d1=Math.hypot(dx,dy), d2=Math.hypot(dx-ex,dy-ey);
      for(let py=y0;py<=y1;py++) for(let px=x0;px<=x1;px++) {
        const u=((px-x)*ey-(py-y)*ex)/area, v=(dx*(py-y)-dy*(px-x))/area;
        if(u<0 || v<0 || u+v>1) continue;
        const id=py*w+px, distance=z+u*dz+v*ez;
        if(distance<depth[id]) continue;
        depth[id]=distance;
        const edge=lines && Math.min(u/d0,v/d1,(1-u-v)/d2)*Math.abs(area)<.65*ratio;
        const light=shade*(1.09-.19*py/h);
        for(let l=0;l<3;l++) image.data[4*id+l]=edge ? rgb[l]*.33 : rgb[l]*light+highlight;
        image.data[4*id+3]=255;
      }
    }
    ctx.putImageData(image,0,0);
    if (!axes && !ribs && !editor) return;
    const ox=(w*.5-(left+right)*.5*scale)/ratio, oy=(h*.5-(top+bottom)*.5*scale)/ratio;
    const paths=[];
    ctx.save();
    ctx.scale(ratio,ratio);
    if(ribs || editor) {
      const project=([x,y,z])=>{
        const u=x*ca-(y*sb+z*cb)*sa, v=y*cb-z*sb;
        return [ox+(u*ct-v*st)*scale/ratio,oy+(-u*st-v*ct)*scale/ratio];
      };
      if(editor) {
        // Invert the orthographic projection at the frontmost triangle.
        // Over gaps keep the depth of the station being dragged or extended.
        const pick=(px,py,previous)=>{
          const a=(px-ox)*ratio/scale, b=(py-oy)*ratio/scale;
          const i=Math.round(px*ratio), j=Math.round(py*ratio);
          const z=i>=0 && i<w && j>=0 && j<h ? depth[j*w+i] : -Infinity;
          const d=Number.isFinite(z) ? z/scale :
            previous[0]*sa+(previous[1]*sb+previous[2]*cb)*ca;
          const u=a*ct-b*st, v=-a*st-b*ct, r=d*ca-u*sa;
          return [u*ca+d*sa,v*cb+r*sb,r*cb-v*sb];
        };
        editor.overlay(ctx,project,pick);
      }
      if(ribs) for(const [index,path] of model.skeleton.entries()) {
        const id=model.axes?.[index].id ?? index;
        const selected=id===model.selected, dense=id>0 && model.skeleton.length>24;
        const points=path.map(project), start=points[0];
        if(id) paths.push({id,points});
        ctx.beginPath();
        ctx.moveTo(...start);
        for(let i=1;i<points.length;i++) ctx.lineTo(...points[i]);
        ctx.lineWidth=selected || !id ? 5 : dense ? 2.4 : 3.5;
        ctx.strokeStyle="#263629";
        ctx.stroke();
        ctx.lineWidth=selected || !id ? 2.8 : dense ? 1.2 : 1.7;
        ctx.strokeStyle=selected ? "#ff8840" : id<0 ? "#70e2ff" : id ? "#ffed92" : "#fcfaff";
        ctx.stroke();
        ctx.beginPath();
        ctx.arc(...start,dense && !selected ? 1.8 : 3.8,0,Math.PI*2);
        ctx.fillStyle=selected ? "#ff8840" : "#263629";
        ctx.fill();
        ctx.strokeStyle="#fff";
        ctx.lineWidth=1;
        ctx.stroke();
      }
    }
    if(!axes) {ctx.restore();return paths;}
    ctx.translate(ox,oy);
    ctx.lineWidth=2;
    ctx.font="bold 12px system-ui";
    ctx.textAlign="center";
    ctx.textBaseline="middle";
    function axis(label,x,y,color) {
      ctx.strokeStyle=color;
      ctx.beginPath();
      ctx.moveTo(0,0);ctx.lineTo(34*x,34*y);ctx.stroke();
      ctx.lineWidth=3;ctx.strokeStyle="white";ctx.strokeText(label,42*x,42*y);
      ctx.lineWidth=2;ctx.fillStyle=color;ctx.fillText(label,42*x,42*y);
    }
    axis("X",ca*ct,-ca*st,"#ac3834");
    axis("Y",-sb*sa*ct-cb*st,sb*sa*st-cb*ct,"#166447");
    axis("Z",-cb*sa*ct+sb*st,cb*sa*st+sb*ct,"#225eb3");
    ctx.beginPath();ctx.arc(0,0,3,0,2*Math.PI);
    ctx.fillStyle="white";ctx.fill();
    ctx.strokeStyle="#35463b";ctx.stroke();
    ctx.restore();
    return paths;
  }

  // Test in CSS pixels, in the same projection as the visible skeleton.
  function nearestAxis(paths,x,y,tolerance) {
    let best=tolerance*tolerance, hit;
    for(const {id,points} of paths) {
      for(let i=1;i<points.length;i++) {
        const [a,b]=points[i-1], dx=points[i][0]-a, dy=points[i][1]-b;
        const u=((x-a)*dx+(y-b)*dy)/(dx*dx+dy*dy || 1);
        const t=Math.max(0,Math.min(1,u));
        const d=(x-a-dx*t)**2+(y-b-dy*t)**2;
        if(d<best) {best=d;hit=id;}
      }
    }
    return hit;
  }

  // Classic scripts also work in a locally opened gallery with no HTTP server.
  // Only entries from the generated index may name a data file, never URL input.
  const chunks=new Map();
  window.plantShapes=Object.create(null);
  // A filtered page can span many files. Limit simultaneous requests to the
  // local server and share a single retry across every card in the same file.
  const waiting=[];
  let loading=0;
  function request(chunk) {
    return new Promise((resolve,reject)=>{
      const script=document.createElement("script");
      script.src=chunk;
      script.onload=resolve;
      script.onerror=()=>{script.remove(); reject(Error("Missing data file"));};
      document.head.append(script);
    });
  }
  async function fetchChunk(chunk) {
    if(loading>=3) await new Promise(resolve=>waiting.push(resolve));
    else loading++;
    try {
      try {
        await request(chunk);
      } catch {
        await new Promise(resolve=>setTimeout(resolve,150));
        await request(chunk);
      }
    } finally {
      if(waiting.length) waiting.shift()();
      else loading--;
    }
  }
  async function load(row) {
    const {chunk,name}=row;
    if(!/^(?:\.\/)?(?:[\w-]+\/)*[\w-]+\.js$/.test(chunk)) throw Error("Invalid chunk");
    if(!chunks.has(chunk)) {
      chunks.set(chunk,fetchChunk(chunk).catch(error=>{
        chunks.delete(chunk);
        throw error;
      }));
    }
    await chunks.get(chunk);
    const shape=window.plantShapes[name];
    if(shape.tree && !shape.bindings) shape.bindings=window.plantSkeleton.bind(shape,shape.tree);
    const posed=shape.bindings && !shape.points ? window.compoundPose(name,shape.options,shape) : shape;
    const {points,faces}=posed;
    if(!points.length || points.length%3 || !faces.length || faces.length%3 ||
       !points.every(Number.isFinite) ||
       !faces.every(i=>Number.isSafeInteger(i) && i>=0 && i<points.length/3))
      throw Error("Invalid geometry");
    return {...shape,points,faces,organ:row.organ};
  }

  const project="https://github.com/VEZY/PlantGeom.jl";
  const generated={credit:"PlantGeom.jl",license:"MIT",url:project+"/blob/main/LICENSE"};
  const symbols={credit:"AMAPSim symbol library · AMAP (CIRAD)",license:"CC BY 4.0",
                 url:"https://creativecommons.org/licenses/by/4.0/"};
  const attribution=row=>row.source==="builtin" ? generated : symbols;
  function saveOBJ(row,{points,faces}) {
    const id=row.name.replace(/[^\w.-]/g,"_");
    const {credit,license,url}=attribution(row);
    const obj=["o "+id,"# "+credit,"# "+license+" "+url,"# "+project];
    if(row.source!=="builtin") obj.push("# Converted from SMB to triangulated OBJ in the selected pose.");
    obj.push("# "+get("[data-snippet]").textContent.replaceAll("\n"," "));
    for(let i=0;i<points.length;i+=3) obj.push("v "+points.slice(i,i+3).join(" "));
    for(let i=0;i<faces.length;i+=3) obj.push("f "+faces.slice(i,i+3).map(n=>n+1).join(" "));
    download(id+".obj",obj.join("\n")+"\n","text/plain");
  }
  function download(filename,data,type) {
    const a=document.createElement("a");
    a.download=filename;
    a.href=URL.createObjectURL(new Blob([data],{type}));
    a.click();
    setTimeout(()=>URL.revokeObjectURL(a.href),1000);
  }

  function library(rows) {
    const search=get("input"), detail=get(".mesh-detail"), view=get(".mesh-stage canvas");
    const wire=get("[data-wire]"), axes=get("[data-axes]"), copy=get("[data-copy]");
    const glb=get("[data-glb]");
    const save=get("[data-export]"), status=get("[data-status]"), message=get("[data-message]");
    const results=get(".mesh-results"), previous=get("[data-prev]"), next=get("[data-next]");
    const pages=get(".mesh-pages select"), open=get("[data-open]"), example=get("[data-example]");
    const estimate=get("[data-estimate]");
    const facets=Array.from(document.querySelectorAll(".filters select"));
    const perPage=16, previews=new Map();
    const index=new Map(), terms=new Map();
    function values(row,id) {
      const data=row[id];
      return !data.length ? [""] : Array.isArray(data) ? data : [data];
    }
    for(const row of rows) {
      index.set(row.name,row);
      for(const alias of row.aliases) if(!index.has(alias)) index.set(alias,row);
      terms.set(row,fold([row.title,row.name,row.organ,row.source,row.evidence,guides[row.skeleton],...row.group,...row.species,
                          ...row.aliases,...row.uses,...row.modes].join(" ")));
    }
    const featured=index.get("feujaca")?.skeleton==="compound" ? index.get("feujaca")
      : rows.find(row=>row.skeleton==="compound");
    if(featured) estimate.href="?mesh="+encodeURIComponent(featured.name)+"&overlay=skeleton";
    const params=new URLSearchParams(location.search);
    for(const facet of facets) {
      const keys=new Set(rows.flatMap(r=>values(r,facet.id)));
      if(facet.id==="skeleton") {
        for(const [key,name] of Object.entries(guides)) if(keys.has(key)) facet.add(new Option(name,key));
      } else {
        for(const key of [...keys].sort((a,b)=>a.localeCompare(b,"en")))
          facet.add(new Option(key ? label(key) : "Unspecified",key || "-"));
      }
      facet.disabled=keys.size<2;
      if(facet.disabled && facet.id==="species") facet.options[0].textContent="No species data";
      const requested=params.get(facet.id);
      if(requested && !facet.disabled && (keys.has(requested) || (requested==="-" && keys.has(""))))
        facet.value=requested;
    }
    let active, model, filtered, page=0, pitch, yaw, drag, pending=false, selection=0, paths, selectAxis;
    const pressed=button=>button.getAttribute("aria-pressed")==="true";
    const panel=get(".pose"), sliders=get(".sliders"), mode=get("[data-behavior]");
    const wind=get("[data-wind]"), gpu=get("[data-gpu]"), ribs=get("[data-ribs]");
    const windNote=get("[data-wind-note]");
    let renderer, running=false, visible=true, strength=.55, frame=0;
    function animate(now) {
      frame=0;
      if(!running || !visible || document.hidden) return;
      if(!renderer.draw(model.preview || model,pitch,yaw,now/1000,strength)) {
        stopWind();
        windNote.textContent="3D context lost. Try Wind again after recovery.";
        return;
      }
      frame=requestAnimationFrame(animate);
    }
    function resume() {
      if(running && !frame && !document.hidden && visible) frame=requestAnimationFrame(animate);
    }
    new IntersectionObserver(([entry])=>{visible=entry.isIntersecting;resume();}).observe(view);
    document.addEventListener("visibilitychange",resume);
    function stopWind() {
      running=false;
      cancelAnimationFrame(frame);
      frame=0;
      gpu.hidden=true;
      view.style.opacity="";
      wind.setAttribute("aria-pressed","false");
      windNote.textContent="";
      get("[data-strength]")?.remove();
      paint();
    }
    function enableAngles() {
      if(mode.value==="fixed" && active.source!=="builtin") {
        mode.value="parametric";
        mode.onchange();
      }
    }
    wind.onclick=()=>{
      if(running) return stopWind();
      renderer ||= window.plantWind(gpu);
      if(!renderer) {
        windNote.textContent="Wind requires WebGL 2. Static poses are still available.";
        return;
      }
      enableAngles();
      for(const button of [wire,axes,ribs]) button.setAttribute("aria-pressed","false");
      share(active);
      wind.setAttribute("aria-pressed","true");
      windNote.textContent="Visual wind · Julia and OBJ keep the static pose.";
      running=true;
      view.style.opacity="0";
      gpu.hidden=false;
      addStrength();
      resume();
    };
    function slider(title,value,min,max,step,unit,update) {
      const label=document.createElement("label"), output=document.createElement("output");
      const field=document.createElement("input");
      field.type="range";
      Object.assign(field,{min,max,step,value});
      field.setAttribute("aria-label",title);
      label.append(title,output,field);
      sliders.append(label);
      function display(){output.textContent=field.value+unit;}
      display();
      field.oninput=()=>{display();update(field.valueAsNumber);};
      return label;
    }
    function addStrength() {
      slider("Wind",Math.round(strength*100),1,100,1,"%",v=>{strength=v/100;}).dataset.strength="";
    }
    const editor=window.skeletonEditor({
      view,paint,
      enter(){
        clearTimeout(timer);
        stopWind();
        drag=null;
        paint();
      },
      exit(shape){
        ribs.setAttribute("aria-pressed",!!(shape.file || shape.guide || shape.tree));
        display(shape);
        share(active);
      }
    });
    function display(shape) {
      model=shape;
      selectAxis=null;
      detail.classList.remove("branched");
      get("[data-snippet]").textContent=active.code;
      const modes=shape.file ? ["fixed","parametric"] : active.modes;
      const tags=modes.map(mode=>{
        const tag=document.createElement("span");
        tag.textContent=label(mode);
        return tag;
      });
      const state=document.createElement("small");
      const guide=guides[active.skeleton];
      state.textContent=shape.file ? "Skeleton · Local" : active.skeleton==="none" ? guide : "Skeleton · "+guide;
      if(active.state==="rest") state.textContent+=" · Rest template";
      else if(active.source!=="builtin" && !shape.file && active.skeleton==="none")
        state.textContent+=" · "+label(active.state)+" reference state";
      get("[data-modes]").replaceChildren(...tags,state);
      edit(active,shape,modes);
      paint();
    }
    function edit(row,shape,modes) {
      const compound=!!shape.bindings, mechanical=row.modes.includes("mechanical");
      panel.hidden=ribs.hidden=wind.hidden=!modes.includes("parametric");
      if(panel.hidden) return;
      const opts=shape.options || {};
      const dims=mechanical ? {length:opts.length,width:opts.width} : {};
      const skeleton=shape.bindings?.axes || [];
      const branches=skeleton.filter(axis=>axis.id<0), leaflets=skeleton.filter(axis=>axis.id>0);
      const historical=row.source!=="builtin";
      const support=historical ? "Branch" : "Pinna", side=historical ? "Axis" : "Leaflet";
      detail.classList.toggle("branched",branches.length>0 || leaflets.length>12);
      let target=branches.length ? "branches" : "leaflets";
      const params={bend:opts.bend ?? opts.rest_bend ?? 0,twist:opts.twist || 0,
                    branch_bend:opts.branch_bend || 0,branch_twist:opts.branch_twist || 0,
                    leaflet_bend:opts.leaflet_bend || 0,leaflet_twist:opts.leaflet_twist || 0,
                    load:opts.load ?? .1,rigidity:opts.rigidity ?? (opts.length===.5 ? .02 : .002)};
      mode.replaceChildren(...modes.map(m=>new Option(label(m),m)));
      if(historical) mode.value=pressed(ribs) ? "parametric" : "fixed";
      else mode.value=opts.load ? "mechanical" : compound || opts.bend ? "parametric" : "fixed";
      function update() {
        const p={...dims};
        if(mode.value==="mechanical") {
          Object.assign(p,{rest_bend:params.bend,twist:params.twist,load:params.load,rigidity:params.rigidity});
        } else if(mode.value==="parametric") {
          Object.assign(p,{bend:params.bend,twist:params.twist});
          if(branches.length) Object.assign(p,{branch_bend:params.branch_bend,branch_twist:params.branch_twist});
          if(leaflets.length) Object.assign(p,{leaflet_bend:params.leaflet_bend,leaflet_twist:params.leaflet_twist});
        }
        const pose=compound ? window.compoundPose(row.name,p,shape) : window.bladePose(shape,p);
        if(mode.value==="mechanical") {
          const rest=window.bladePose(shape,{...p,load:0});
          const drop=rest.skeleton[0].at(-1)[2]-pose.skeleton[0].at(-1)[2];
          get("[data-note]").textContent="Tip drop under gravity · "+(1000*drop).toFixed(1)+
            " mm from the unloaded position. Small-deflection model.";
        }
        if(historical && mode.value==="fixed") pose.points=shape.points;
        model={...pose,organ:row.organ,selected:mode.value==="fixed" ? null : Number(target) || null};
        const preview=leaflets.length && shape.bindings?.segments && mode.value==="parametric"
          ? window.supportPreview(pose) : pose;
        if(preview!==pose) model.preview={...preview,organ:row.organ};
        get("[data-bridges]").hidden=!model.preview;
        if(shape.file && mode.value!=="fixed") {
          for(const k of Object.keys(p)) if(p[k]===0) delete p[k];
          p.skeleton=shape.file;
        }
        const args=Object.entries(p).map(([k,v])=>k+"="+JSON.stringify(v)).join(", ");
        get("[data-snippet]").textContent='reference_mesh("'+row.name+'"'+(args?"; "+args:"")+")";
        copy.textContent="Copy Julia";
        paint();
      }
      function controls() {
        sliders.replaceChildren();
        selectAxis=leaflets.length ? id=>{
          target=id;
          mode.value="parametric";
          if(Number(id) && !running && !pressed(ribs)) {
            ribs.setAttribute("aria-pressed","true");
            share(row);
          }
          controls();
        } : null;
        const gravity=mode.value==="mechanical";
        const main=compound ? historical ? "Main" : row.name==="palmate" ? "Petiole" : "Rachis" : "";
        const branch=target==="branches" || Number(target)<0;
        function adjust(key,title,max,min=-max,step=1,unit="°") {
          const local=key.startsWith("leaflet_") || key.startsWith("branch_");
          const value=params[key], single=local && Math.abs(Number(target));
          const start=Array.isArray(value) ? value[(single || 1)-1] : value;
          const field=slider(title,start,min,max,step,unit,v=>{
            if(single) {
              if(!Array.isArray(params[key])) params[key]=Array((branch ? branches : leaflets).length).fill(start);
              params[key][single-1]=v;
            } else params[key]=v;
            update();
          });
          if(!single && Array.isArray(value)) field.querySelector("output").textContent="Mixed";
        }
        if(mode.value!=="fixed") {
          adjust("bend",gravity?"Rest bend":main?main+" bend":shape.guide?"Added bend":"Bend",75);
          adjust("twist",main?main+" twist":"Twist",90);
          if(leaflets.length) {
            const label=document.createElement("label"), pick=document.createElement("select");
            label.className="behavior leaflet-select";
            label.append("Edit",pick);
            if(branches.length) pick.add(new Option(historical ? "All branches" : "All pinnae","branches"));
            pick.add(new Option(historical ? "All side axes" : "All leaflets","leaflets"));
            for(const {id,parent} of [...branches,...leaflets]) {
              const parentId=skeleton[parent].id;
              const name=(id<0 ? support : side)+" "+Math.abs(id);
              pick.add(new Option(name+(parentId<0 ? " · "+support+" "+(-parentId) : ""),id));
            }
            pick.value=String(target);
            pick.onchange=()=>{
              selectAxis(pick.value);
              sliders.querySelector("select").focus({preventScroll:true});
            };
            sliders.append(label);
            const key=branch ? "branch_" : "leaflet_", name=branch ? support : side;
            adjust(key+"bend",name+" bend",75);
            adjust(key+"twist",name+" twist",90);
          }
          if(gravity) {
            const min=opts.length===.5 ? .01 : .001;
            adjust("load","Weight",.16,0,.005," N/m");
            adjust("rigidity","Rigidity",min*10,min,min/10," N·m²");
          }
        }
        if(running) addStrength();
        get("[data-note]").textContent=historical
          ? shape.file ? "Angles add to the local drawing. Its original load is unknown."
          : compound ? "Estimated axes can follow lobes or leaflets. Original load unknown. Click a side axis in Skeleton to edit it."
            : "Bend adds to the drawing’s curvature. The original load is unknown."
          : compound && mode.value!=="fixed" ? branches.length
            ? "In Skeleton, click a blue pinna or a yellow leaflet. The selection turns orange."
            : "In Skeleton, click a yellow leaflet to edit it. The selection turns orange." : "";
        update();
      }
      mode.onchange=controls;
      controls();
    }
    function paint() {
      if(!model || pending || running) return;
      pending=true;
      requestAnimationFrame(()=>{
        pending=false;
        if(!model || running) return;
        if(editor.active) {
          draw(view,editor.model,pitch,yaw,pressed(wire),pressed(axes),!editor.drawing,
               editor.drawing ? editor : null);
          return;
        }
        const shaded=model.preview && !pressed(wire) && !pressed(ribs);
        paths=draw(view,shaded ? model.preview : model,pitch,yaw,pressed(wire),pressed(axes),pressed(ribs));
      });
    }
    function reset() { [pitch,yaw]=defaults(active); paint(); }
    function share(row) {
      const url=new URL(location.href);
      estimate.hidden=!featured || (row===featured && pressed(ribs));
      if(pressed(ribs)) url.searchParams.set("overlay","skeleton");
      else url.searchParams.delete("overlay");
      if(row) url.searchParams.set("mesh",row.name);
      else url.searchParams.delete("mesh");
      for(const field of facets) {
        if(field.value) url.searchParams.set(field.id,field.value);
        else url.searchParams.delete(field.id);
      }
      if(search.value.trim()) url.searchParams.set("q",search.value.trim());
      else url.searchParams.delete("q");
      open.href=url.href;
      open.hidden=!embedded;
      try {history.replaceState(null,"",url);} catch { /* local file or sandboxed frame */ }
    }
    async function show(row) {
      const token=++selection;
      editor.reset();
      active=row;
      model=drag=paths=selectAxis=null;
      example.hidden=!index.has("bipinnate") || row?.name==="bipinnate";
      detail.classList.remove("branched");
      stopWind();
      panel.hidden=ribs.hidden=wind.hidden=true;
      const overlay=token===1 ? params.get("overlay")==="skeleton" : pressed(ribs);
      ribs.setAttribute("aria-pressed",!!(overlay && row?.modes.includes("parametric")));
      detail.hidden=!row;
      share(row);
      if(!row) return;
      view.width=1;
      reset();
      glb.disabled=save.disabled=true;
      status.textContent="Loading shape…";
      get("[data-size]").textContent="";
      const source={smb:"AMAPSim SMB",builtin:"Built in",amapsim:"AMAPSim"}[row.source] || label(row.source);
      get("[data-origin]").textContent=label(row.organ)+" · "+source;
      const {credit,license,url}=attribution(row), link=document.createElement("a");
      Object.assign(link,{href:url,textContent:license,target:"_blank",rel:"noopener"});
      get("[data-license]").replaceChildren(credit+" · ",link);
      get("[data-title]").textContent=row.title;
      get("[data-name]").textContent=row.name;
      get("[data-taxa]").textContent=[...new Set([...row.species,...row.group])].join(" · ");
      get("[data-evidence]").textContent=[label(row.confidence),row.evidence].filter(Boolean).join(" · ");
      const record=get("[data-record]");
      record.open=false;
      const links=row.uses.length, aliases=row.aliases.length;
      record.querySelector("summary").textContent=[
        links && (links===1 ? "1 model link" : links+" model links"),
        aliases && (aliases===1 ? "1 alias" : aliases+" aliases"),
      ].filter(Boolean).join(" · ");
      record.hidden=!row.uses.length && !row.aliases.length;
      get("[data-uses]").textContent=row.uses.join(" · ");
      get("[data-aliases]").textContent=row.aliases.length ? "Aliases · "+row.aliases.join(", ") : "";
      get("[data-snippet]").textContent=row.code;
      copy.textContent="Copy Julia";
      for(const [canvas,item] of previews) {
        canvas.parentElement.setAttribute("aria-pressed",item.row===row);
        // Selecting a failed card also repairs its siblings in the same file.
        if(item.error && item.row.chunk===row.chunk) thumbnail(canvas,item);
      }
      try {
        const shape=await load(row);
        if(token!==selection) return;
        const current=editor.restore(row,shape);
        if(current.file) {
          ribs.setAttribute("aria-pressed","true");
          share(row);
        }
        display(current);
        glb.disabled=save.disabled=false;
        status.textContent="";
        get("[data-size]").textContent=fmt(shape.points.length/3)+" vertices · "+
          fmt(shape.faces.length/3)+(shape.faces.length===3 ? " triangle" : " triangles");
        paint();
      } catch {
        if(token===selection) status.textContent="Shape unavailable. Select it again to retry.";
      }
    }

    async function thumbnail(canvas,item) {
      item.error?.remove();
      item.error=null;
      canvas.hidden=false;
      try {
        const model=await load(item.row);
        if(!canvas.isConnected) return;
        item.model=model;
        draw(canvas,model,...defaults(item.row));
      } catch {
        if(!canvas.isConnected) return;
        canvas.hidden=true;
        item.error=document.createElement("span");
        item.error.className="unavailable";
        item.error.textContent="Select to retry";
        canvas.after(item.error);
      }
    }
    function list(chosen) {
      results.replaceChildren();
      previews.clear();
      const last=Math.max(1,Math.ceil(filtered.length/perPage));
      page=Math.min(last-1,Math.max(0,page));
      previous.disabled=page===0;
      next.disabled=page===last-1;
      get(".mesh-pages").hidden=last===1;
      get(".mesh-pages span").textContent="of "+last;
      pages.replaceChildren();
      for(let i=0;i<last;i++) pages.add(new Option(i+1,i));
      pages.value=String(page);
      const slice=filtered.slice(page*perPage,(page+1)*perPage);
      show(chosen || slice[0]);
      for(const row of slice) {
        const button=document.createElement("button"), canvas=document.createElement("canvas");
        const title=document.createElement("span"), id=document.createElement("code");
        title.textContent=row.title;
        id.textContent=row.name;
        canvas.setAttribute("aria-hidden","true");
        button.append(canvas,title,id);
        if(row.skeleton!=="none") {
          const hint=document.createElement("small");
          hint.textContent=guides[row.skeleton];
          button.append(hint);
        }
        button.setAttribute("aria-pressed",active===row);
        button.onclick=()=>{
          show(row);
          if(detail.getBoundingClientRect().top<0 || embedded) detail.scrollIntoView({block:"start"});
        };
        const item={row};
        previews.set(canvas,item);
        results.append(button);
        thumbnail(canvas,item);
      }
    }
    function filter(initial) {
      clearTimeout(timer);
      const query=fold(search.value.trim()).split(/\s+/);
      filtered=rows.filter(r=>facets.every(f=>!f.value ||
        values(r,f.id).includes(f.value==="-"?"":f.value)) && query.every(t=>terms.get(r).includes(t)));
      const chosen=index.get(initial || search.value.trim());
      page=Math.max(0,Math.floor(filtered.indexOf(chosen)/perPage));
      get("output").textContent=fmt(filtered.length)+" of "+fmt(rows.length)+(rows.length===1 ? " shape":" shapes");
      message.textContent=!filtered.length ? "No matching shapes. Clear filters or change your search."
        : initial && !chosen ? "This drawing is unavailable in this collection." : "";
      message.hidden=!message.textContent;
      list(filtered.includes(chosen) ? chosen : null);
    }
    let timer;
    search.oninput=()=>{clearTimeout(timer);timer=setTimeout(filter,120);};
    for(const facet of facets) facet.onchange=()=>filter();
    get("[data-clear]").onclick=()=>{
      search.value="";
      facets.forEach(f=>f.value="");
      filter();
    };
    previous.onclick=()=>{page--;list();};
    next.onclick=()=>{page++;list();};
    pages.onchange=()=>{page=Number(pages.value);list();};
    get("[data-reset]").onclick=reset;
    for(const toggle of [wire,axes,ribs]) toggle.onclick=()=>{
      if(running) stopWind();
      toggle.setAttribute("aria-pressed",!pressed(toggle));
      if(toggle===ribs) {
        if(pressed(ribs)) enableAngles();
        share(active);
      }
      paint();
    };
    view.onpointerdown=e=>{
      if(!model || !e.isPrimary) return;
      view.setPointerCapture(e.pointerId);
      if(editor.down(e)) return;
      drag=[e.clientX,e.clientY,pitch,yaw];
    };
    view.onpointermove=e=>{
      if(e.isPrimary) editor.motion(e);
      if(!drag || !e.isPrimary) return;
      pitch=drag[2]+(e.clientX-drag[0])*.012;
      yaw=drag[3]-(e.clientY-drag[1])*.012;
      paint();
    };
    view.onpointerup=e=>{
      if(editor.active) {if(e.isPrimary) editor.up(e);return;}
      if(!drag || !e.isPrimary || running || !selectAxis || !pressed(ribs) || !paths) return;
      if(Math.hypot(e.clientX-drag[0],e.clientY-drag[1])>4) return;
      const rect=view.getBoundingClientRect();
      const hit=nearestAxis(paths,e.clientX-rect.left,e.clientY-rect.top,e.pointerType==="touch"?10:6);
      if(hit) selectAxis(hit);
    };
    view.onlostpointercapture=e=>{drag=null;editor.up(e,true);};
    view.onkeydown=e=>{
      if(!["ArrowUp","ArrowDown","ArrowLeft","ArrowRight","Home"].includes(e.key)) return;
      e.preventDefault();
      if(e.key==="Home") return reset();
      pitch+=e.key==="ArrowLeft" ? -.15 : e.key==="ArrowRight" ? .15 : 0;
      yaw+=e.key==="ArrowDown" ? -.15 : e.key==="ArrowUp" ? .15 : 0;
      paint();
    };
    copy.onclick=async()=>{
      const code=get("[data-snippet]"), token=selection;
      try {
        await navigator.clipboard.writeText(code.textContent);
        if(token===selection) copy.textContent="Copied";
      } catch {
        if(token!==selection) return;
        window.getSelection().selectAllChildren(code);
        copy.textContent="Select & copy";
      }
    };
    save.onclick=()=>{if(model) saveOBJ(active,model);};
    glb.onclick=()=>{
      if(!model) return;
      const {credit,license,url}=attribution(active);
      const source=credit+" · "+license+" "+url+" · Triangulated pose exported to glTF by "+project;
      try {
        const color=tones.get(active.organ) || [64,135,125];
        const bytes=window.plantGLB(active.name,model,source,color);
        download(active.name.replace(/[^\w.-]/g,"_")+".glb",bytes,"model/gltf-binary");
      } catch(error) {
        status.textContent="GLB export failed. "+error.message;
      }
    };
    search.value=params.get("q") || "";
    filter(params.get("mesh"));
    new ResizeObserver(()=>{
      paint();
      for(const [canvas,item] of previews)
        if(item.model) draw(canvas,item.model,...defaults(item.row));
    }).observe(get(".mesh-stage"));
  }

  if(window.plantCatalogue?.length) library(window.plantCatalogue);
  else get("output").textContent="No shapes available. Check the catalogue build.";
})();
