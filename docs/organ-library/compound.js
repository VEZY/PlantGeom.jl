// Mirror _compound_points using the vertex bindings authored in Julia.
// The parent frame transports each petiolule and its blade together.
(() => {
  "use strict";
  const {sin, cos, hypot, atan2, PI} = Math;
  const rad = PI / 180;
  function section(s, bend, twist, w, h) {
    const half = bend / 2;
    const r = s * (half ? sin(half) / half : 1);
    const normal = w * sin(twist) + h * cos(twist);
    return [r * cos(half) + normal * sin(bend), w * cos(twist) - h * sin(twist),
            -r * sin(half) + normal * cos(bend)];
  }
  window.compoundPose = (name, options, {bindings, faces}) => {
    const pinnate = name === "pinnate";
    const {length=1, width=length * (pinnate ? .62 : 1.05), bend=0, twist=0,
           leaflet_bend=0, leaflet_twist=0} = options;
    const carrier = length * (pinnate ? .72 : .40);
    const points = [], wind = [], paths = new Map();
    const perLeaf=(value,id)=>Array.isArray(value)?value[id-1]:value;
    function at(u,v,id,dx,dy,w,h) {
      const angle = rad * bend * u;
      let a = 0, b = width * w, c = length * h;
      if (id) {
        const x = length * dx, y = width * dy, azimuth = atan2(y, x);
        const [l, m, n] = section(hypot(x,y) * v, rad * perLeaf(leaflet_bend,id) * v,
                                  rad * perLeaf(leaflet_twist,id) * v, b, c);
        a = l * cos(azimuth) - m * sin(azimuth);
        b = l * sin(azimuth) + m * cos(azimuth);
        c = n;
      }
      const [x, y, z] = section(carrier * u, angle, rad * twist * u, b, c);
      return [x + a * cos(angle), y, z - a * sin(angle)];
    }
    for (const [u, v, id, dx, dy, w, h] of bindings) {
      points.push(...at(u,v,id,dx,dy,w,h));
      wind.push(u, v, id);
      if(!paths.has(id)) paths.set(id,new Map());
      const path=paths.get(id), station=id ? v : u;
      if(!path.has(station)) path.set(station,at(u,v,id,dx,dy,0,0));
    }
    const skeleton=Array.from(paths.values(),path=>Array.from(path.values()));
    return {points, faces, wind, skeleton};
  };
})();
