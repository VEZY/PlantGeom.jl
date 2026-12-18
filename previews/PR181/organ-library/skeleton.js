// Editable drawing coordinates. A child shares a station with the main axis.
// The file stores one-based vertex owners, the browser uses zero-based indices.
(() => {
  "use strict";
  const sub=(a,b)=>a.map((v,i)=>v-b[i]);
  const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2];
  const unit=a=>a.map(v=>v/Math.hypot(...a));
  const cross=([x,y,z],[a,b,c])=>[y*c-z*b,z*a-x*c,x*b-y*a];
  const same=(a,b)=>a.every((v,i)=>v===b[i]);
  const joint=(paths,path)=>paths[0].findIndex(p=>same(p,path[0]));

  function initial(shape) {
    return structuredClone(shape.tree || {
      paths:[shape.guide || [[0,0,0]]], owners:Array(shape.points.length/3).fill(0)
    });
  }
  function validate({paths,owners},shape) {
    if(!paths.length || !same(paths[0][0],[0,0,0])) throw Error("The base must be at the origin.");
    if(owners.length!==shape.points.length/3 ||
       !owners.every(i=>Number.isInteger(i) && i>=0 && i<paths.length))
      throw Error("Invalid vertex assignments.");
    const span=shape.points.reduce((m,x)=>Math.max(m,Math.abs(x)),0);
    for(const path of paths) {
      if(path.length<2) throw Error("Place a tip for each axis.");
      if(path.some(p=>p.length!==3 || !p.every(v=>Number.isFinite(v) && Math.abs(v)<=10*span)))
        throw Error("Check the station coordinates.");
      if(joint(paths,path)<0) throw Error("Attach each side axis to the main axis.");
      if(path.some((p,i)=>i && Math.hypot(...sub(p,path[i-1]))<=1e-10*span))
        throw Error("Separate coincident stations.");
    }
    if(new Set(paths[0].map(p=>p.join())).size!==paths[0].length)
      throw Error("Main stations must be distinct.");
  }
  // Only the parent stores the shared point. A child references its station
  // by index so that editing a coordinate in JSON cannot detach a leaflet.
  function encode(name,shape,tree) {
    validate(tree,shape);
    const {paths,owners}=tree;
    const axes=paths.map((path,i)=>({
      id:i+1, role:i ? "side" : "main",
      parent:i ? 1 : null, parent_station:i ? joint(paths,path)+1 : null,
      points:i ? path.slice(1) : path
    }));
    return JSON.stringify({
      format:"PlantGeom.skeleton", version:1, mesh:name,
      source:{
        credit:"AMAPSim symbol library · AMAP (CIRAD)",
        license:"CC BY 4.0", url:"https://creativecommons.org/licenses/by/4.0/",
        changes:"Guide and vertex assignments for the triangulated drawing, edited with PlantGeom.jl"
      },
      vertex_count:shape.points.length/3, triangle_count:shape.faces.length/3,
      axes, vertex_axes:owners.map(i=>i+1)
    },null,2)+"\n";
  }
  function decode(name,shape,text) {
    const data=JSON.parse(text);
    if(data?.format!=="PlantGeom.skeleton" || data.version!==1)
      throw Error("Expected a PlantGeom skeleton (version 1).");
    if(data.mesh!==name || data.vertex_count!==shape.points.length/3 ||
       data.triangle_count!==shape.faces.length/3)
      throw Error("Select a PlantGeom skeleton for "+name+".");
    if(!Array.isArray(data.axes) || !Array.isArray(data.vertex_axes) ||
       !data.vertex_axes.every(Number.isSafeInteger)) throw Error("Invalid axes or vertex assignments.");
    const paths=[];
    for(const axis of data.axes) {
      const i=paths.length;
      if(axis?.id!==i+1 || axis.role!==(i ? "side" : "main") || axis.parent!==(i ? 1 : null) ||
         !Array.isArray(axis.points) || !axis.points.length || !axis.points.every(Array.isArray))
        throw Error("Invalid axis "+(i+1)+".");
      const station=axis.parent_station;
      if(i ? !Number.isSafeInteger(station) || !paths[0][station-1] : station!==null)
        throw Error("Invalid insertion for axis "+(i+1)+".");
      paths.push(i ? [paths[0][station-1],...axis.points] : axis.points);
    }
    const tree={paths,owners:data.vertex_axes.map(i=>i-1)};
    validate(tree,shape);
    return tree;
  }

  // Match _drawing_bindings in Julia. Retain the original patch assignment
  // when moving stations. New layouts can instead use the closest segment.
  function bind(shape,tree,assign=false) {
    const {paths,owners}=tree;
    validate(tree,shape);
    const axes=[],segments=[],frames=[],edges=[];
    paths.forEach((path,axis)=>{
      axes.push({id:axis,parent:axis ? 0 : -1});
      let parent=joint(paths,path)-1;
      const deltas=path.slice(1).map((p,i)=>sub(p,path[i]));
      const lengths=deltas.map(d=>Math.hypot(...d)), total=lengths.reduce((a,b)=>a+b,0);
      let distance=0;
      deltas.forEach((d,i)=>{
        const x=unit(d);
        const y=unit(Math.abs(x[2])>1-1e-10 ? cross(x,[1,0,0]) : [-x[1],x[0],0]);
        const basis=[x,y,cross(x,y)], length=lengths[i];
        const frame=parent<0 ? basis.flat() : basis.flatMap(v=>frames[parent].map(a=>dot(a,v)));
        const u0=distance/total;
        distance+=length;
        segments.push({parent,axis,length,u0,u1:distance/total,frame});
        edges.push({start:path[i],d});
        frames.push(basis);
        parent=segments.length-1;
      });
    });
    const vertices=owners.map((owner,j)=>{
      const p=shape.points.slice(3*j,3*j+3);
      let best=Infinity, vertex;
      edges.forEach(({start,d},k)=>{
        if(!assign && segments[k].axis!==owner) return;
        const delta=sub(p,start), t=Math.min(1,Math.max(0,dot(delta,d)/dot(d,d)));
        const offset=p.map((v,i)=>v-(start[i]+t*d[i])), distance=dot(offset,offset);
        if(distance>=best) return;
        best=distance;
        vertex=[k,t,...frames[k].map(a=>dot(a,offset))];
      });
      return vertex;
    });
    return {axes,segments,vertices};
  }
  function reassign(shape,tree) {
    const {segments,vertices}=bind(shape,tree,true);
    tree.owners=vertices.map(([k])=>segments[k].axis);
  }
  window.plantSkeleton={initial,joint,encode,decode,bind,reassign,validate};
})();
