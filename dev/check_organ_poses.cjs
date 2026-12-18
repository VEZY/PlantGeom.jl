// Compare the browser's two geometry kernels with Julia in a local export.
const assert = require("node:assert/strict");
const folder = process.argv[2];
global.window = {plantShapes:Object.create(null)};
for(const file of ["catalogue.js", "blades.js", "compound.js", "skeleton.js", "gltf.js"]) require(folder+"/"+file);

// Verify the binary container, parent links, bind transforms and influences
// without adding a Node dependency to the documentation build.
function checkGLB(name,pose) {
  const bytes=window.plantGLB(name,pose,"Test",[50,143,84]);
  const view=new DataView(bytes.buffer);
  const uint=i=>view.getUint32(i,true);
  assert.equal(uint(0),0x46546c67);
  assert.equal(uint(4),2);
  assert.equal(uint(8),bytes.length);
  const end=20+uint(12);
  const doc=JSON.parse(new TextDecoder().decode(bytes.slice(20,end)));
  assert.equal(uint(end+4),0x004e4942);
  assert.equal(uint(end),bytes.length-end-8);
  function read(index,Type,width) {
    const a=doc.accessors[index], b=doc.bufferViews[a.bufferView];
    return new Type(bytes.buffer,end+8+b.byteOffset,width*a.count);
  }
  const {indices,attributes}=doc.meshes[0].primitives[0];
  assert.deepEqual([...read(indices,Uint32Array,1)],pose.faces);
  const p=read(attributes.POSITION,Float32Array,3);
  assert.equal(p.length,pose.points.length);
  for(let i=0;i<p.length;i+=3) {
    const [x,y,z]=pose.points.slice(i,i+3);
    assert.deepEqual([...p.slice(i,i+3)],[x,z,-y].map(Math.fround));
  }
  if(!pose.skeleton) return assert.equal(doc.skins,undefined);
  const skin=doc.skins[0], inverse=read(skin.inverseBindMatrices,Float32Array,16);
  assert.equal(skin.joints.length,pose.stations.reduce((n,axis)=>n+axis.length,0));
  const parents=new Map();
  for(const id of skin.joints) for(const child of doc.nodes[id].children || []) parents.set(child,id);
  const positions=new Map();
  skin.joints.forEach((id,j)=>{
    const origin=id===skin.skeleton ? [0,0,0] : positions.get(parents.get(id));
    const base=doc.nodes[id].translation.map((v,k)=>origin[k]+v);
    positions.set(id,base);
    base.forEach((v,k)=>assert.ok(Math.abs(v+inverse[16*j+12+k])<1e-6));
  });
  const ids=read(attributes.JOINTS_0,Uint16Array,4);
  const weights=read(attributes.WEIGHTS_0,Float32Array,4);
  assert.equal(ids.length,4*p.length/3);
  assert.ok(ids.every(id=>id<skin.joints.length));
  assert.ok(weights.every(w=>w>=0 && w<=1));
  for(let i=0;i<weights.length;i+=4)
    assert.ok(Math.abs(weights[i]+weights[i+1]-1)<1e-6);
}

const fixed=window.plantCatalogue.find(row=>row.name==="berry");
require(folder+"/"+fixed.chunk);
checkGLB(fixed.name,window.plantShapes[fixed.name]);
const cases = require(folder+"/poses.json");
for(const {name,params,points,faces} of cases) {
  const row = window.plantCatalogue.find(item=>item.name===name);
  require(folder+"/"+row.chunk);
  const shape = window.plantShapes[name];
  if(shape.tree) shape.bindings=window.plantSkeleton.bind(shape,shape.tree);
  const pose = shape.bindings ? window.compoundPose(name,params,shape) : window.bladePose(shape,params);
  checkGLB(name,pose);
  if(shape.bindings?.segments) {
    const preview=window.supportPreview(pose);
    assert.equal(preview.vertices.length*3,preview.points.length);
    assert.ok(preview.points.every(Number.isFinite));
    assert.ok(preview.faces.every(i=>i>=0 && i<preview.vertices.length));
    assert.deepEqual(preview.points.slice(0,points.length),pose.points);
    assert.deepEqual(preview.faces.slice(0,faces.length),faces);
    if(name==="feujaca") assert.ok(preview.faces.length>faces.length);
  }
  assert.deepEqual(pose.faces,faces);
  assert.equal(pose.points.length,points.length);
  if(pose.axes) assert.equal(pose.vertices.length*3,points.length);
  else assert.equal(pose.wind.length,points.length);
  for(let i=0;i<points.length;i++)
    assert.ok(Math.abs(pose.points[i]-points[i])<1e-7,name+" coordinate "+i);
  for(let i=1; i<pose.skeleton.length; i++) {
    const {parent}=pose.axes[i], base=pose.skeleton[i][0];
    assert.ok(parent>=0 && parent<i);
    assert.ok(pose.skeleton[parent].some(pt=>pt.every((v,k)=>Math.abs(v-base[k])<1e-10)),
              name+" detached axis "+i);
  }
}

// Exercise every drawing editable in the gallery, including those with no
// estimated guide. Save three representative files for Julia to reopen.
if(process.argv[3]==="edit") {
  const fs=require("node:fs");
  const {initial,encode,decode,bind,reassign}=window.plantSkeleton;
  const samples=[];
  for(const row of window.plantCatalogue) {
    if(row.source!=="amapsim" || !["leaf","leaflet"].includes(row.organ)) continue;
    const {name}=row;
    require(folder+"/"+row.chunk);
    const shape=window.plantShapes[name], tree=initial(shape);
    if(row.skeleton==="none") {
      const span=shape.points.reduce((m,x)=>Math.max(m,Math.abs(x)),0);
      tree.paths[0].push([.5*span,0,0],[span,0,0]);
      tree.paths.push([tree.paths[0][1],[.6*span,.3*span,.05*span]]);
      reassign(shape,tree);
    } else {
      const hub=tree.paths[0][1];
      for(const path of tree.paths.slice(1)) {
        if(path[0].every((v,i)=>v===hub[i])) path[0]=hub;
      }
      hub[1]+=0.01*hub[0];
    }
    const text=encode(name,shape,tree), restored=decode(name,shape,text);
    // JSON normalises signed zero.
    assert.deepEqual(restored,JSON.parse(JSON.stringify(tree)));
    const data=JSON.parse(text);
    assert.throws(()=>decode(name,shape,JSON.stringify({...data,version:2})));
    if(data.axes.length>1) {
      data.axes[1].parent_station=0;
      assert.throws(()=>decode(name,shape,JSON.stringify(data)));
    }
    assert.throws(()=>decode("wrong",shape,text));
    const bindings=bind(shape,restored), params={bend:25,twist:-12};
    if(tree.paths.length>1) params.leaflet_bend=16;
    const pose=window.compoundPose(name,params,{...shape,bindings});
    checkGLB(name,pose);
    assert.ok(pose.points.every(Number.isFinite));
    assert.deepEqual(pose.faces,shape.faces);
    if(["feujaca","feucafe","limbe_helianthus"].includes(name)) {
      fs.writeFileSync(folder+"/"+name+".skeleton.json",text);
      samples.push({name,params,points:pose.points});
    }
  }
  assert.equal(samples.length,3);
  fs.writeFileSync(folder+"/edited.json",JSON.stringify(samples));
}
