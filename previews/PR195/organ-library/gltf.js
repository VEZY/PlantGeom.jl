// glTF 2.0 binary export. The current static pose becomes the bind pose.
// Convert PlantGeom's Z-up coordinates to Y-up with a proper rotation.
(() => {
  "use strict";
  const yUp=([x,y,z])=>[x,z,-y];
  const align=n=>Math.ceil(n/4)*4;

  function rig(doc,model,accessor) {
    const {axes,stations,vertices,wind}=model;
    const skeleton=model.jointPaths || model.skeleton;
    const offsets=[], joints=[], inverse=[], positions=[];
    for(const [a,path] of skeleton.entries()) {
      // Keep a separate pivot for each leaflet, even in a fan where many
      // blades meet at the same parent station.
      let parent=-1;
      if(a) {
        const {parent:carrier,u}=axes[a];
        const at=stations[carrier].indexOf(u);
        if(at<0) throw Error("Missing attachment on axis "+carrier);
        parent=offsets[carrier]+at;
      }
      offsets.push(joints.length);
      const role=!a ? "Main" : axes[a].id<0 ? "Branch" : "Side";
      for(const [i,p] of path.entries()) {
        const base=yUp(p);
        const translation=parent<0 ? base : base.map((v,k)=>v-positions[parent][k]);
        const node=doc.nodes.length;
        doc.nodes.push({name:role+"_"+a+"_"+i,translation});
        if(parent>=0) (doc.nodes[joints[parent]].children ??= []).push(node);
        // All joint frames initially share world orientation.
        inverse.push(1,0,0,0, 0,1,0,0, 0,0,1,0, -base[0],-base[1],-base[2],1);
        parent=joints.length;
        positions.push(base);
        joints.push(node);
      }
    }
    if(joints.length>65536) throw Error("Too many joints for a GLB skin.");
    const ids=[], weights=[];
    for(let i=0;i<model.points.length/3;i++) {
      const [axis,u]=vertices ? vertices[i] : [0,wind[3*i]];
      const knots=stations[axis];
      let j=0;
      while(j+2<knots.length && u>knots[j+1]) j++;
      const t=Math.max(0,Math.min(1,(u-knots[j])/(knots[j+1]-knots[j])));
      const left=offsets[axis]+j;
      ids.push(t===1 ? 0 : left,t===0 ? 0 : left+1,0,0);
      weights.push(1-t,t,0,0);
    }
    doc.scenes[0].nodes.push(joints[0]);
    doc.nodes[0].skin=0;
    doc.skins=[{joints,skeleton:joints[0],
      inverseBindMatrices:accessor(new Float32Array(inverse),"MAT4",16)}];
    return {
      JOINTS_0:accessor(new Uint16Array(ids),"VEC4",4,34962),
      WEIGHTS_0:accessor(new Float32Array(weights),"VEC4",4,34962)
    };
  }

  window.plantGLB=(name,model,credit,color)=>{
    const doc={
      asset:{version:"2.0",generator:"PlantGeom.jl organ library",copyright:credit},
      scene:0,scenes:[{nodes:[0]}],nodes:[{name,mesh:0}],
      materials:[{doubleSided:true,pbrMetallicRoughness:{
        baseColorFactor:[...color.map(x=>Math.pow(x/255,2.2)),1],metallicFactor:0,roughnessFactor:1
      }}],
      buffers:[],bufferViews:[],accessors:[]
    };
    const arrays=[];
    let size=0;
    function accessor(array,type,width,target) {
      const bufferView=arrays.length;
      doc.bufferViews.push({buffer:0,byteOffset:size,byteLength:array.byteLength,target});
      const componentType=array instanceof Float32Array ? 5126 : array instanceof Uint16Array ? 5123 : 5125;
      doc.accessors.push({bufferView,type,componentType,count:array.length/width});
      arrays.push(array);
      size+=align(array.byteLength);
      return bufferView;
    }
    const coords=new Float32Array(model.points.length);
    const min=[Infinity,Infinity,Infinity], max=min.map(x=>-x);
    for(let i=0;i<coords.length;i+=3) {
      coords.set(yUp(model.points.slice(i,i+3)),i);
      for(let k=0;k<3;k++) {
        min[k]=Math.min(min[k],coords[i+k]);
        max[k]=Math.max(max[k],coords[i+k]);
      }
    }
    const POSITION=accessor(coords,"VEC3",3,34962);
    Object.assign(doc.accessors[POSITION],{min,max});
    const indices=accessor(new Uint32Array(model.faces),"SCALAR",1,34963);
    const attributes={POSITION};
    if(model.skeleton) Object.assign(attributes,rig(doc,model,accessor));
    doc.meshes=[{name,primitives:[{attributes,indices,material:0}]}];
    doc.buffers.push({byteLength:size});

    // GLB has a 12-byte header followed by aligned JSON and BIN chunks.
    const json=new TextEncoder().encode(JSON.stringify(doc));
    const binary=20+align(json.length)+8;
    const bytes=new Uint8Array(binary+size), view=new DataView(bytes.buffer);
    const put=(offset,n)=>view.setUint32(offset,n,true);
    put(0,0x46546c67); put(4,2); put(8,bytes.length);
    put(12,align(json.length)); put(16,0x4e4f534a);
    bytes.set(json,20);
    bytes.fill(32,20+json.length,binary-8);
    put(binary-8,size); put(binary-4,0x004e4942);
    arrays.forEach((array,i)=>bytes.set(new Uint8Array(array.buffer),binary+doc.bufferViews[i].byteOffset));
    return bytes;
  };
})();
