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
  assert.equal(pose.wind.length,points.length);
  for(let i=0;i<points.length;i++)
    assert.ok(Math.abs(pose.points[i]-points[i])<1e-7,name+" coordinate "+i);
  const [carrier,...leaflets] = pose.skeleton;
  for(const [base] of leaflets)
    assert.ok(carrier.some(pt=>pt.every((v,i)=>Math.abs(v-base[i])<1e-10)));
}
