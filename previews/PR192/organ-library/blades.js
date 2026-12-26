// Local, horizontal preview of the same segment integration as organs/leaves.jl.
// The data file contains either regular section coordinates or a traced guide.
(() => {
  "use strict";
  const {sin,cos,hypot,atan2}=Math, rad=Math.PI/180;
  window.bladePose=(shape,p)=>{
    const {faces,guide,segments}=shape;
    const rib=guide || Array.from({length:segments+1},(_,i)=>[i/segments,0,0]);
    const n=rib.length-1, d=[0], slope=[], ds=[], angles=[], flex=Array(n).fill(0);
    for(let i=0;i<n;i++) {
      const dx=rib[i+1][0]-rib[i][0], dz=rib[i+1][2]-rib[i][2];
      d.push(d[i]+hypot(dx,dz));
      slope.push(atan2(dz,dx));
    }
    const scale=guide ? 1 : p.length;
    const bend=(p.bend ?? p.rest_bend ?? 0)*rad;
    for(let i=0;i<n;i++) {
      ds.push((d[i+1]-d[i])*scale);
      angles.push(slope[i]-bend*d[i]/d[n-1]);
    }
    if(p.load) {
      let arm=0, tail=0;
      for(let i=n-1;i>0;i--) {
        arm+=(tail+ds[i]/2)*ds[i]*cos(angles[i]);
        flex[i]=arm*(ds[i-1]+ds[i])/2*p.load/p.rigidity;
        tail+=ds[i];
      }
    }
    let rotation=0;
    const x=[0], z=[0];
    for(let i=0;i<n;i++) {
      rotation+=flex[i];
      angles[i]-=rotation;
      x.push(x[i]+ds[i]*cos(angles[i]));
      z.push(z[i]+ds[i]*sin(angles[i]));
    }
    const rest=shape.rest || shape.points, points=[], wind=[];
    for(let j=0;j<rest.length;j+=3) {
      const a=rest[j];
      let i=0;
      if(guide) {
        while(i<n-1 && a>rib[i+1][0]) i++;
      } else i=Math.min(n-1,Math.round(a*n));
      const t=(a-rib[i][0])/(rib[i+1][0]-rib[i][0]);
      const lerp=(l,r)=>l+(r-l)*t;
      const u=Math.max(0,lerp(d[i],d[i+1])/d[n]);
      const h=rest[j+2]-lerp(rib[i][2],rib[i+1][2]);
      const v=rest[j+1]*(guide ? 1 : p.width);
      const angle=angles[i], twist=(p.twist || 0)*rad*u;
      const w=h*cos(slope[i]), along=h*sin(slope[i]);
      const side=v*cos(twist)-w*sin(twist), up=w*cos(twist)+v*sin(twist);
      points.push(lerp(x[i],x[i+1])+along*cos(angle)-up*sin(angle),side,
                  lerp(z[i],z[i+1])+along*sin(angle)+up*cos(angle));
      wind.push(u,0,0);
    }
    return {points,faces,wind,stations:[d.map(s=>s/d[n])],skeleton:[x.map((a,i)=>[a,0,z[i]])]};
  };
})();
