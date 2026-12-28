// Visual wind only. Static geometry, the mechanics calculation and OBJ stay unchanged.
(() => {
  "use strict";
  const vertex = `#version 300 es
    layout(location=0) in vec3 point;
    layout(location=1) in vec2 joint; // axis index, station along that axis
    uniform highp sampler2D axes;     // two texels per axis, shared by every vertex
    uniform vec2 breeze;             // seconds, strength
    uniform vec3 rightAxis, upAxis;
    uniform vec4 frame;              // projected centre, clip scale
    out vec3 view;

    vec2 turn(vec2 p, float a) {
      return cos(a)*p + sin(a)*vec2(-p.y,p.x);
    }
    void main() {
      vec3 p=point;
      int axis=int(joint.x), columns=textureSize(axes,0).x/2;
      float u=joint.y, t=breeze.x;
      // Compose rotations from tip to root in the static pose. At a joint,
      // skip the local motion entirely and inherit the parent's exact station.
      while (axis>0) {
        ivec2 pos=ivec2(2*(axis%columns),axis/columns);
        vec4 pivot=texelFetch(axes,pos,0);
        vec4 link=texelFetch(axes,pos+ivec2(1,0),0);
        if (u>0.) {
          float phase=link.y, blade=link.z;
          float flutter=sin(mix(4.2,7.4,blade)*t-2.9*u+phase);
          float gust=sin(2.6*t-1.3*link.x);
          float bend=breeze.y*u*mix(.52,1.,blade);
          p-=pivot.xyz;
          p.yz=turn(p.yz,bend*(.22*flutter+.12*gust));
          p.xz=turn(p.xz,bend*.14*sin(5.3*t+phase-1.9*u));
          p+=pivot.xyz;
        }
        axis=int(pivot.w);
        u=link.x;
      }
      float gust=.68*sin(2.6*t-1.3*u)+.32*sin(4.7*t-2.4*u);
      float mainBend=breeze.y*u;
      p.yz=turn(p.yz,mainBend*.15*sin(3.4*t-1.8*u));
      p.xz=turn(p.xz,mainBend*.14*gust);
      p.xy=turn(p.xy,mainBend*.065*sin(2.1*t-1.1*u));
      view=vec3(dot(rightAxis,p),dot(upAxis,p),dot(cross(rightAxis,upAxis),p));
      gl_Position=vec4((view.xy-frame.xy)*frame.zw,-.5*view.z,1.);
    }`;
  const fragment = `#version 300 es
    precision highp float;
    in vec3 view;
    out vec4 color;
    void main() {
      // Recompute the face normal after deformation, including the underside.
      vec3 n=normalize(cross(dFdx(view),dFdy(view)));
      float light=max(0.,dot(n,normalize(vec3(-.36,.61,.7))));
      color=vec4(vec3(.196,.561,.329)*(.64+.52*light)+.125*pow(light,6.),1.);
    }`;

  // One fixed-size binding per vertex, even for nested pinnae. The shader
  // walks the parent links, so the vertex layout never limits branching depth.
  function attributes({points,wind,axes,vertices}) {
    let min=Infinity, max=-Infinity, radius=0;
    const origin=axes?.[0].base || [0,0,0];
    for(let i=0;i<points.length;i+=3) {
      min=Math.min(min,points[i]);
      max=Math.max(max,points[i]);
      radius=Math.max(radius,Math.hypot(points[i]-origin[0],points[i+1]-origin[1],
                                       points[i+2]-origin[2]));
    }
    const data=new Float32Array(points.length/3*5);
    for(let i=0;i<points.length/3;i++) {
      for(let j=0;j<3;j++) data[5*i+j]=(points[3*i+j]-origin[j])/(radius || 1);
      data[5*i+3]=axes ? vertices[i][0] : 0;
      data[5*i+4]=axes ? vertices[i][1] : wind?.[3*i] ?? (points[3*i]-min)/(max-min || 1);
    }
    const count=axes?.length || 1;
    const columns=Math.ceil(Math.sqrt(count)), rows=Math.ceil(count/columns);
    const links=new Float32Array(8*columns*rows);
    for(let i=1;i<count;i++) {
      const {parent,base,u,id}=axes[i];
      // A strictly smaller index guarantees the shader always reaches the root.
      if(!Number.isInteger(parent) || parent<0 || parent>=i)
        throw Error("Wind axes must be in parent-first order");
      for(let j=0;j<3;j++) links[8*i+j]=(base[j]-origin[j])/(radius || 1);
      links[8*i+3]=parent;
      links[8*i+4]=u;
      links[8*i+5]=i*2.399963; // Distinct phase even for opposite leaflets.
      links[8*i+6]=id>0 ? 1 : 0;
    }
    return {data,links,columns,rows};
  }

  window.plantWind=canvas=>{
    const gl=canvas.getContext("webgl2",{alpha:true,antialias:true});
    if(!gl) return null;
    let program, vertices, indices, texture, uniforms, current, data, camera;
    function release() {
      if(program) {
        gl.useProgram(null);
        gl.deleteProgram(program);
      }
      if(vertices) gl.deleteBuffer(vertices);
      if(indices) gl.deleteBuffer(indices);
      if(texture) gl.deleteTexture(texture);
      program=vertices=indices=texture=uniforms=current=data=camera=null;
    }
    function setup() {
      try {
        program=gl.createProgram();
        for(const [kind,source] of [[gl.VERTEX_SHADER,vertex],[gl.FRAGMENT_SHADER,fragment]]) {
          const shader=gl.createShader(kind);
          gl.shaderSource(shader,source);
          gl.compileShader(shader);
          gl.attachShader(program,shader);
          gl.deleteShader(shader);
        }
        gl.linkProgram(program);
        if(!gl.getProgramParameter(program,gl.LINK_STATUS)) {
          throw Error(gl.getProgramInfoLog(program));
        }
        gl.useProgram(program);
        uniforms={};
        for(const name of ["breeze","rightAxis","upAxis","frame"])
          uniforms[name]=gl.getUniformLocation(program,name);
        gl.enable(gl.DEPTH_TEST);
        vertices=gl.createBuffer();
        indices=gl.createBuffer();
        gl.bindBuffer(gl.ARRAY_BUFFER,vertices);
        gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,indices);
        gl.enableVertexAttribArray(0);
        gl.enableVertexAttribArray(1);
        gl.vertexAttribPointer(0,3,gl.FLOAT,false,20,0);
        gl.vertexAttribPointer(1,2,gl.FLOAT,false,20,12);
        texture=gl.createTexture();
        gl.bindTexture(gl.TEXTURE_2D,texture);
        gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.NEAREST);
        gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.NEAREST);
        return true;
      } catch(error) {
        release();
        console.warn("Wind preview unavailable",error);
        return false;
      }
    }
    // Same camera as gallery.js. Fit the static pose once per view, with
    // clearance for gusts so the camera never follows the moving tip.
    function fit(pitch,yaw,w,h,strength) {
      const ca=Math.cos(pitch), sa=Math.sin(pitch), cb=Math.cos(yaw), sb=Math.sin(yaw);
      const ct=Math.cos(.88), st=Math.sin(.88);
      const x=[ca*ct,-sb*sa*ct-cb*st,-cb*sa*ct+sb*st];
      const y=[ca*st,-sb*sa*st+cb*ct,-cb*sa*st-sb*ct];
      gl.uniform3fv(uniforms.rightAxis,x);
      gl.uniform3fv(uniforms.upAxis,y);
      let l=Infinity,r=-Infinity,b=Infinity,t=-Infinity;
      for(let i=0;i<data.length;i+=5) {
        const a=data[i]*x[0]+data[i+1]*x[1]+data[i+2]*x[2];
        const c=data[i]*y[0]+data[i+1]*y[1]+data[i+2]*y[2];
        l=Math.min(l,a); r=Math.max(r,a);
        b=Math.min(b,c); t=Math.max(t,c);
      }
      const margin=(current.axes ? .42 : .28)*strength;
      const scale=Math.min(w/Math.max((r-l)/.85,r-l+margin,1e-8),
                           h/Math.max((t-b)/.85,t-b+margin,1e-8));
      gl.uniform4f(uniforms.frame,(l+r)/2,(b+t)/2,2*scale/w,2*scale/h);
      camera={pitch,yaw,w,h,strength};
    }
    function draw(model,pitch,yaw,seconds,strength) {
      if(!program || gl.isContextLost()) return false;
      const w=2*canvas.clientWidth, h=2*canvas.clientHeight;
      if(!w || !h) return true;
      if(canvas.width!==w) canvas.width=w;
      if(canvas.height!==h) canvas.height=h;
      if(current!==model) {
        const packed=attributes(model);
        current=model;
        data=packed.data;
        gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA32F,2*packed.columns,packed.rows,0,
                      gl.RGBA,gl.FLOAT,packed.links);
        gl.bufferData(gl.ARRAY_BUFFER,data,gl.STATIC_DRAW);
        gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,new Uint32Array(model.faces),gl.STATIC_DRAW);
        camera=null;
      }
      if(!camera || pitch!==camera.pitch || yaw!==camera.yaw || strength!==camera.strength ||
          w!==camera.w || h!==camera.h) {
        gl.viewport(0,0,w,h);
        fit(pitch,yaw,w,h,strength);
      }
      gl.uniform2f(uniforms.breeze,seconds,strength);
      gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);
      gl.drawElements(gl.TRIANGLES,model.faces.length,gl.UNSIGNED_INT,0);
      return true;
    }
    function lost(event) {
      event.preventDefault();
      release();
    }
    function dispose() {
      canvas.removeEventListener("webglcontextlost",lost);
      canvas.removeEventListener("webglcontextrestored",setup);
      release();
    }
    if(!setup()) return null;
    canvas.addEventListener("webglcontextlost",lost);
    canvas.addEventListener("webglcontextrestored",setup);
    return {draw,dispose};
  };
})();
