// Compare the browser's two geometry kernels with Julia in a local export.
const assert = require("node:assert/strict");
const folder = process.argv[2];
global.window = {plantShapes:Object.create(null)};
for(const file of ["catalogue.js", "blades.js", "compound.js"]) require(folder+"/"+file);
const cases = require(folder+"/poses.json");
for(const {name,params,points,faces} of cases) {
  const row = window.plantCatalogue.find(item=>item.name===name);
  require(folder+"/"+row.chunk);
  const shape = window.plantShapes[name];
  const pose = shape.bindings ? window.compoundPose(name,params,shape) : window.bladePose(shape,params);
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
