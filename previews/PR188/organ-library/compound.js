// Mirror PlantGeom's parent-first axis frames. Children inherit both the
// position and orientation at their exact attachment on the posed parent.
(() => {
  "use strict";
  const {sin, cos, hypot, atan2, PI} = Math, rad = PI / 180;
  const perAxis = (value, id) => Array.isArray(value) ? value[Math.abs(id) - 1] : value;

  // Frame columns are tangent, transverse and upper directions.
  function turn(x, y, angle) {
    const s = sin(angle), c = cos(angle);
    return [x.map((a,i)=>c*a+s*y[i]), y.map((b,i)=>c*b-s*x[i])];
  }
  function section(axis, t) {
    const angle = axis.bend * t, half = angle / 2;
    const distance = axis.length * t * (half ? sin(half) / half : 1);
    const base = axis.base.map((a,i)=>a + distance*(cos(half)*axis.x[i]-sin(half)*axis.z[i]));
    const [x, normal] = turn(axis.x, axis.z, -angle);
    const [y, z] = turn(axis.y, normal, axis.twist * t);
    return {base, x, y, z};
  }

  // An imported mesh retains its measured relief. Every segment is expressed
  // in its parent's end frame. Only the two angles are new at each pose.
  function drawingPose(p, {bindings, points:rest, faces}) {
    const poses=[], tips=[], points=[], vertices=[];
    const axes=bindings.axes.map(a=>({...a})), skeleton=axes.map(()=>[]);
    // The overlay samples arcs for smooth lines. Export only real stations.
    const jointPaths=axes.map(()=>[]), stations=axes.map(()=>[0]);
    const root={base:[0,0,0],x:[1,0,0],y:[0,1,0],z:[0,0,1]};
    const vector=({x,y,z},a,b,c)=>x.map((v,i)=>a*v+b*y[i]+c*z[i]);
    for (const {parent,axis,length,u0,u1,frame:f} of bindings.segments) {
      const joint=parent<0 ? root : tips[parent];
      const col=i=>vector(joint,f[i],f[i+1],f[i+2]);
      const bend=axis ? perAxis(p.leaflet_bend ?? 0,axis) : p.bend ?? 0;
      const twist=axis ? perAxis(p.leaflet_twist ?? 0,axis) : p.twist ?? 0;
      const factor=rad*(u1-u0);
      const pose={base:joint.base,x:col(0),y:col(3),z:col(6),length,
                  bend:bend*factor,twist:twist*factor};
      const path=skeleton[axis];
      if(!path.length) {
        axes[axis].base=joint.base;
        axes[axis].u=parent<0 ? 0 : bindings.segments[parent].u1;
        path.push(joint.base);
        jointPaths[axis].push(joint.base);
      }
      const steps=Math.ceil(12*(u1-u0));
      for(let j=1;j<steps;j++) path.push(section(pose,j/steps).base);
      stations[axis].push(u1);
      const end=section(pose,1);
      path.push(end.base);
      jointPaths[axis].push(end.base);
      poses.push(pose);
      tips.push(end);
    }
    for(const [k,t,x,y,z] of bindings.vertices) {
      const {axis,u0,u1}=bindings.segments[k];
      const frame=section(poses[k],t), offset=vector(frame,x,y,z);
      for(let i=0;i<3;i++) points.push(frame.base[i]+offset[i]);
      vertices.push([axis,u0+t*(u1-u0)]);
    }
    const unchanged=poses.every(s=>!s.bend && !s.twist);
    return {points:unchanged ? rest : points,faces,axes,vertices,skeleton,jointPaths,stations};
  }

  // Some SMB drawings omit all or part of the rachis and the short stalks
  // of individual blades. Bridge gaps only in the shaded parametric preview.
  // Each end of a bridge inherits the same wind binding as its attachment.
  window.supportPreview = pose => {
    const {axes}=pose, points=pose.points.slice(), faces=pose.faces.slice();
    const vertices=pose.vertices.slice();
    const span=Math.max(...points.map(Math.abs));
    function bridge(a,b,start,end,r) {
      const d=b.map((x,j)=>x-a[j]), length=hypot(...d);
      if(length<r) return;
      const [x,y,z]=d.map(v=>v/length), h=hypot(x,y);
      const u=h ? [-y/h,x/h,0] : [1,0,0];
      const v=h ? [-z*x/h,-z*y/h,h] : [0,1,0];
      const first=vertices.length;
      for(const [centre,binding] of [[a,start],[b,end]]) {
        for(const sign of [-1,1]) for(const dir of [u,v]) {
          points.push(...centre.map((p,j)=>p+sign*r*dir[j]));
          vertices.push(binding);
        }
      }
      for(let j=0;j<4;j++) {
        const k=first+j, next=first+(j+1)%4;
        faces.push(k,next,k+4,next,next+4,k+4);
      }
    }
    const root=axes[0], stations=new Map([[0,root.base]]);
    for(const {u,base} of axes.slice(1)) stations.set(u,base);
    const carrier=pose.vertices.filter(([axis])=>!axis);
    if(!carrier.some(([,u])=>u>.96)) {
      let prev=root.base, t=0;
      for(const [u,base] of [...stations].sort(([a],[b])=>a-b)) {
        bridge(prev,base,[0,t],[0,u],.0035*span);
        prev=base; t=u;
      }
    }
    for(let i=1;i<axes.length;i++) {
      const {base,u}=axes[i];
      // A shared vertex follows the parent already. Only span small gaps.
      let nearest=-1, distance=.09*span;
      pose.vertices.forEach(([axis],j)=>{
        if(axis && axis!==i) return;
        const d=hypot(...base.map((v,k)=>points[3*j+k]-v));
        if(!axis && d>.002*span) return;
        if(d<distance) {distance=d; nearest=j;}
      });
      if(nearest>=0 && vertices[nearest][0]===i)
        bridge(base,points.slice(3*nearest,3*nearest+3),[0,u],vertices[nearest],.0023*span);
    }
    return faces.length===pose.faces.length ? pose : {...pose,points,faces,vertices};
  };

  window.compoundPose = (name, options={}, shape) => {
    const {bindings, faces}=shape;
    if(bindings.segments) return drawingPose(options,shape);
    const ratio = name === "pinnate" ? .62 : name === "bipinnate" ? .68 : 1.05;
    const {length=1, width=length*ratio, bend=0, twist=0, branch_bend=0,
           branch_twist=0, leaflet_bend=0, leaflet_twist=0} = options;
    const axes = [], points = [], skeleton = [];
    for (const spec of bindings.axes) {
      const {id, parent, u, dx, dy} = spec;
      let pose, b = bend, r = twist;
      if (id === 0) {
        pose = {base:[0,0,0], x:[1,0,0], y:[0,1,0], z:[0,0,1]};
      } else {
        pose = section(axes[parent], u);
        [pose.x,pose.y] = turn(pose.x,pose.y,atan2(width*dy,length*dx));
        b = perAxis(id < 0 ? branch_bend : leaflet_bend,id);
        r = perAxis(id < 0 ? branch_twist : leaflet_twist,id);
      }
      axes.push({...spec,...pose,length:hypot(length*dx,width*dy),bend:b*rad,twist:r*rad});
      skeleton.push(new Map());
    }
    const {vertices} = bindings;
    for (const [index,t,w,h] of vertices) {
      const path = skeleton[index];
      if (!path.has(t)) path.set(t,section(axes[index],t));
      const {base,y,z} = path.get(t);
      for (let i=0;i<3;i++) points.push(base[i]+width*w*y[i]+length*h*z[i]);
    }
    return {points,faces,axes,vertices,
            stations:skeleton.map(path=>Array.from(path.keys())),
            skeleton:skeleton.map(path=>Array.from(path.values(),s=>s.base))};
  };
})();
