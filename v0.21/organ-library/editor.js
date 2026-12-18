"use strict";
// Edit the unposed drawing. A test pose never changes its stations or triangles.
window.skeletonEditor=({view,paint,enter,exit})=>{
  const {initial,joint,encode,decode,bind,reassign,validate}=window.plantSkeleton;
  const get=id=>document.querySelector("[data-"+id+"]");
  const panel=document.querySelector(".trace"), actions=document.querySelector(".trace-actions");
  const detail=document.querySelector(".mesh-detail");
  const xyz=Array.from(panel.querySelectorAll(".coordinates input"));
  const memory=new Map(), undo=[], redo=[];
  const navigation=document.querySelectorAll(".toolbar,.summary,.mesh-pages,.mesh-results");
  function lockNavigation(locked) {
    for(const section of navigation) section.inert=locked;
  }
  let row, shape, saved, state, camera, drag, preview, token=0;
  const key=()=>"PlantGeom.skeleton.json.1."+row.name;
  const filename=()=>row.name+".skeleton.json";
  const path=()=>state.tree.paths[state.axis];
  const point=()=>path()[state.index];
  const counts=tree=>tree.owners.filter(a=>a===state.axis).length;
  function message(text,error=false) {
    get("feedback").textContent=text;
    get("feedback").toggleAttribute("data-error",error);
  }
  function close() {
    token++;
    state=camera=drag=preview=null;
    panel.hidden=true;
    lockNavigation(false);
    detail.classList.remove("tracing");
    get("hint").textContent="Drag to rotate";
    undo.length=redo.length=0;
  }
  function reset() {
    close();
    actions.hidden=true;
    row=shape=saved=null;
  }
  function restore(item,original) {
    reset();
    if(item.source!=="amapsim" || !["leaf","leaflet"].includes(item.organ)) return original;
    row=item;
    shape=original;
    actions.hidden=false;
    let text=memory.get(key()), warning="";
    if(text===undefined) {
      try { text=localStorage.getItem(key()); } catch { /* downloads remain usable */ }
    }
    if(text) {
      try { saved=decode(row.name,shape,text); }
      catch { warning="The saved file no longer matches this drawing."; }
    }
    get("trace").textContent=saved || shape.guide || shape.tree ? "Edit skeleton" : "Create skeleton";
    get("download").hidden=get("revert").hidden=!saved;
    get("saved").textContent=warning || (saved ? "Local skeleton · Save JSON beside your Julia script." : "");
    if(!saved) return original;
    return {...shape,guide:null,tree:saved,bindings:bind(shape,saved),file:filename()};
  }
  function commit(tree) {
    const text=tree ? encode(row.name,shape,tree) : "";
    memory.set(key(),text);
    let persistent=true;
    try {
      if(tree) localStorage.setItem(key(),text);
      else localStorage.removeItem(key());
    } catch {persistent=false;}
    const result=restore(row,shape);
    if(!persistent) get("saved").textContent="Storage unavailable. Changes last only on this page. Save a JSON copy.";
    exit(result);
  }
  get("download").onclick=()=>{
    const link=document.createElement("a");
    link.download=filename();
    link.href=URL.createObjectURL(new Blob([encode(row.name,shape,saved)],{type:"application/json"}));
    link.click();
    setTimeout(()=>URL.revokeObjectURL(link.href),1000);
  };
  get("revert").onclick=()=>{
    if(confirm("Remove the local skeleton for "+row.name+" and return to the catalogue drawing?")) commit(null);
  };
  get("trace").onclick=()=>{
    enter();
    lockNavigation(true);
    const tree=saved ? structuredClone(saved) : initial(shape);
    state={tree,axis:0,index:tree.paths[0].length-1,automatic:!shape.tree && !saved};
    detail.classList.add("tracing");
    panel.hidden=false;
    get("hint").textContent="Click to trace · Drag background to rotate";
    refresh();
    detail.scrollIntoView({block:"nearest"});
  };
  get("cancel").onclick=()=>{
    close();
    paint();
  };
  get("apply").onclick=()=>commit(state.tree);
  function selectOptions(field,labels,value) {
    field.replaceChildren(...labels.map((text,i)=>new Option(text,i)));
    field.value=String(value);
  }
  function coordinates() {
    xyz.forEach((input,i)=>{
      // Round the label only. Focusing reveals the stored coordinates.
      input.value=Number(point()[i].toPrecision(6));
      input.disabled=!state.index || !!preview;
    });
  }
  function refresh(note="") {
    const {tree,axis,index,automatic}=state, {paths}=tree;
    const main=paths[0], base=!index;
    const stations=main.map((_,i)=>i ? "Station "+(i+1) : "Base");
    const shared=!axis && paths.slice(1).some(p=>joint(paths,p)===index);
    const testing=!!preview;
    let error="";
    try { validate(tree,shape); }
    catch(e) { error=e.message; }
    selectOptions(get("path"),paths.map((_,a)=>a ? "Side "+a : "Main"),axis);
    selectOptions(get("station"),path().map((_,i)=>i ? "Station "+(i+1) : axis ? "Insertion" : "Base"),index);
    get("hub").hidden=!axis;
    selectOptions(get("insertion"),stations,joint(paths,path()));
    get("side").hidden=!!axis;
    get("path").disabled=get("station").disabled=testing;
    for(const id of ["cut","prune","side","assign","empty","import","hub"]) {
      get(id).inert=testing;
    }
    get("prune").hidden=!axis;
    get("side").disabled=!!error;
    get("cut").disabled=base || shared;
    get("cut").title=shared ? "Move or delete attached side axes first" : "";
    get("assign").hidden=paths.length===1;
    get("assign").disabled=!!error || automatic;
    get("apply").disabled=get("test").disabled=!!error;
    get("test").setAttribute("aria-pressed",testing);
    get("test").textContent=testing ? "Back to drawing" : "Test bend";
    get("undo").disabled=!undo.length;
    get("redo").disabled=!redo.length;
    get("instruction").textContent=testing ? "Preview · Main bend 30°, side bend 20°. Return to the drawing to edit." :
      path().length===1 ? "Click the surface from base to tip. The first point is fixed. Drag empty space to rotate." :
      "Click to extend the selected axis. Click a line to insert a point. Drag a dot to move it.";
    coordinates();
    const summary=counts(tree)+" vertices on this axis · "+(automatic ? "Nearest segment" : "Saved assignments");
    message(note || error || summary);
    paint();
  }
  function checkpoint(previous) {
    undo.push(previous);
    if(undo.length>80) undo.shift();
    redo.length=0;
  }
  function update(fn) {
    preview=null;
    const previous=structuredClone(state);
    fn();
    if(state.automatic && state.tree.paths.every(p=>p.length>1)) {
      try {reassign(shape,state.tree);} catch { /* refresh explains invalid edits */ }
    }
    checkpoint(previous);
    refresh();
  }
  function travel(from,to) {
    if(!from.length) return;
    preview=null;
    to.push(state);
    state=from.pop();
    refresh();
  }
  get("undo").onclick=()=>travel(undo,redo);
  get("redo").onclick=()=>travel(redo,undo);
  get("empty").onclick=()=>update(()=>{
    state={tree:initial({points:shape.points}),axis:0,index:0,automatic:true};
  });
  get("import").onclick=()=>get("file").click();
  get("file").onchange=async e=>{
    const file=e.target.files[0], start=token;
    e.target.value="";
    if(!file) return;
    try {
      if(file.size>2e6) throw Error("Choose a skeleton file under 2 MB.");
      const text=await file.text();
      if(token!==start) return;
      const tree=decode(row.name,shape,text);
      update(()=>{state={tree,axis:0,index:0,automatic:false};});
    } catch(err) { if(token===start) message(err.message,true); }
  };
  get("test").onclick=()=>{
    preview=preview ? null : window.compoundPose(row.name,{bend:30,leaflet_bend:20},
      {...shape,bindings:bind(shape,state.tree)});
    refresh();
  };
  get("assign").onclick=()=>update(()=>{state.automatic=true;});
  function select(axis,index) {
    preview=null;
    state.axis=axis;
    state.index=index;
    refresh();
  }
  get("path").onchange=e=>select(+e.target.value,state.tree.paths[+e.target.value].length-1);
  get("station").onchange=e=>select(state.axis,+e.target.value);
  get("insertion").onchange=e=>update(()=>{path()[0]=state.tree.paths[0][+e.target.value];});
  get("side").onclick=()=>update(()=>{
    state.tree.paths.push([point()]);
    state.axis=state.tree.paths.length-1;
    state.index=0;
    state.automatic=true;
  });
  get("prune").onclick=()=>update(()=>{
    const index=joint(state.tree.paths,path());
    state.tree.paths.splice(state.axis,1);
    state.tree.owners.fill(0);
    Object.assign(state,{axis:0,index,automatic:true});
  });
  get("cut").onclick=()=>update(()=>{
    path().splice(state.index,1);
    state.index--;
  });
  function move(p) {
    const {paths}=state.tree;
    if(!state.axis) {
      for(const side of paths.slice(1)) if(joint(paths,side)===state.index) side[0]=p;
    }
    path()[state.index]=p;
  }
  xyz.forEach((input,i)=>{
    input.onfocus=()=>{
      input.value=point()[i];
      input.select();
    };
    input.onblur=()=>{if(state) input.value=Number(point()[i].toPrecision(6));};
    input.onchange=()=>{
      if(!Number.isFinite(input.valueAsNumber)) return coordinates();
      const p=point().slice();
      p[i]=input.valueAsNumber;
      update(()=>move(p));
    };
  });

  function overlay(ctx,project,pick) {
    if(preview) return;
    const projected=state.tree.paths.map(p=>p.map(project));
    camera={projected,pick};
    projected.forEach((path,a)=>{
      ctx.beginPath();
      path.forEach(([x,y])=>ctx.lineTo(x,y));
      ctx.lineWidth=5; ctx.strokeStyle="#173a31"; ctx.stroke();
      ctx.lineWidth=2.5; ctx.strokeStyle=a===state.axis ? "#ff974d" : a ? "#ffed92" : "white";
      ctx.stroke();
    });
    function dot([x,y],size,fill) {
      ctx.beginPath(); ctx.arc(x,y,size,0,Math.PI*2);
      ctx.fillStyle=fill; ctx.fill(); ctx.strokeStyle="#14382e"; ctx.lineWidth=1.5; ctx.stroke();
    }
    projected.forEach((path,a)=>path.forEach((p,i)=>{
      if(!a || i) dot(p,4,!a && !i ? "#78dceb" : "#fff");
    }));
    dot(projected[state.axis][state.index],6,"#ff974d");
  }
  function hit(x,y,tolerance) {
    let best=tolerance, target;
    camera.projected.forEach((path,axis)=>path.forEach(([u,v],index)=>{
      if(axis && !index) return;
      const d=Math.hypot(u-x,v-y);
      if(d<best) {best=d; target={axis,index};}
    }));
    if(target) return target;
    best=5;
    camera.projected.forEach((path,axis)=>path.forEach(([u,v],index)=>{
      if(!index) return;
      const [a,b]=path[index-1], dx=u-a, dy=v-b;
      const t=((x-a)*dx+(y-b)*dy)/(dx*dx+dy*dy);
      const d=Math.hypot(x-a-dx*t,y-b-dy*t);
      if(t>0 && t<1 && d<best) {best=d; target={axis,index,t};}
    }));
    return target;
  }
  function position(e) {
    const rect=view.getBoundingClientRect();
    return [e.clientX-rect.left,e.clientY-rect.top];
  }
  panel.addEventListener("keydown",event=>{
    if(event.key!=="z" || !(event.metaKey || event.ctrlKey) || event.target.matches("input")) return;
    event.preventDefault();
    get(event.shiftKey ? "redo" : "undo").click();
  });
  function down(e) {
    if(!state || preview || !camera) return false;
    const [x,y]=position(e), target=hit(x,y,e.pointerType==="touch"?13:7);
    drag={x,y,target};
    if(target && !target.t) {
      select(target.axis,target.index);
      drag.previous=structuredClone(state);
      return true;
    }
    return false;
  }
  function motion(e) {
    if(!drag) return;
    const [x,y]=position(e);
    if(Math.hypot(x-drag.x,y-drag.y)<4 && !drag.moved) return;
    drag.moved=true;
    if(!drag.previous || !state.index) return;
    move(camera.pick(x,y,point()));
    coordinates();
    paint();
  }
  function up(e,cancel=false) {
    if(!drag) return;
    const {target,previous,moved}=drag;
    drag=null;
    if(previous) {
      if(moved && state.index) {
        const p=point();
        state=previous;
        if(!cancel) update(()=>move(p));
        else refresh();
      }
      return;
    }
    if(cancel || moved) return;
    update(()=>{
      if(target) {
        const {axis,index,t}=target;
        Object.assign(state,{axis,index});
        const a=path()[index-1], b=path()[index];
        path().splice(index,0,a.map((v,i)=>v+(b[i]-v)*t));
      } else {
        const p=camera.pick(...position(e),path().at(-1));
        path().push(p);
        state.index=path().length-1;
      }
    });
  }
  return {reset,restore,overlay,down,motion,up,
    get active(){return !!state;},
    get drawing(){return state && !preview;},
    get model(){return {...(preview || shape),organ:row.organ};}
  };
};
