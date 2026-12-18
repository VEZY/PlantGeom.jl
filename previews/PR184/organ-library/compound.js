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

  window.compoundPose = (name, options, {bindings, faces}) => {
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
            skeleton:skeleton.map(path=>Array.from(path.values(),s=>s.base))};
  };
})();
