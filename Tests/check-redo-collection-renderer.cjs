// Exercise production geometry drawing commands without a WebKit host.
const fs = require('fs');
const vm = require('vm');
const assert = require('assert/strict');
const path = require('path');
const source = fs.readFileSync(path.join(__dirname, '../PaperClip/RedoCollection/RedoCollectionVisualView.swift'), 'utf8');
const start = source.indexOf('          const ps=(s.elements||[])');
const end = source.indexOf('\n        } else {', start);
assert(start >= 0 && end > start);
const calls = [];
const b = {canvasWidth: 320, canvasHeight: 260, setBoundingBox() {}, create(type, args, attrs) {
    const obj = {type, args, attrs}; calls.push(obj); return obj;
}};
const s = {elements: [
    {type: 'point', id: 'A', label: '', x: 0, y: 0},
    {type: 'point', id: 'B', x: 30, y: 0},
    {type: 'point', id: 'C', label: 'C', x: 30, y: 20},
    {type: 'polygon', points: ['A', 'B', 'C'], filled: true},
    {type: 'polygon', points: ['A', 'B', 'C'], filled: false},
    {type: 'text', x: 15, y: 0, text: '30'}
]};
vm.runInNewContext(source.slice(start, end), {s, b, pts: {}});
const points = calls.filter(c => c.type === 'point');
assert.equal(points[0].attrs.withLabel, false);
assert.equal(points[0].attrs.visible, false);
assert.equal(points[1].attrs.withLabel, false);
assert.equal(points[2].attrs.name, 'C');
assert.equal(points[2].attrs.visible, true);
assert.equal(points[2].args[1], 20);
const polygons = calls.filter(c => c.type === 'polygon');
assert(polygons[0].attrs.fillOpacity > 0);
assert.equal(polygons[1].attrs.fillOpacity, 0);
assert.equal(calls.find(c => c.type === 'text').args[2], '30');
console.log('PASS: empty/missing labels stay hidden; visible labels, shading, text and coordinates preserved');

// Use the bundled JSXGraph implementation: a stub cannot detect aspect resets.
const core = fs.readFileSync(path.join(__dirname, '../PaperClip/RedoCollection/JSXGraph/jsxgraphcore.js'), 'utf8');
const methodStart = core.indexOf('setBoundingBox:function') + 'setBoundingBox:'.length;
const methodEnd = core.indexOf(',getBoundingBox:', methodStart);
let dimensions = {width: 320, height: 260};
const setBoundingBox = vm.runInNewContext('(' + core.slice(methodStart, methodEnd) + ')', {
    e: {A: {getDimensions: () => dimensions}},
    s: {A: {isArray: Array.isArray, exists: v => v !== undefined && v !== null}},
    o: {A: {eps: 1e-10, sign: Math.sign}}
});
const board = {canvasWidth: 320, canvasHeight: 260, unitX: 10, unitY: 10, keepaspectratio: true,
    maxboundingbox: [-Infinity, Infinity, Infinity, -Infinity],
    attr: {}, moveOrigin() {}, setBoundingBox, create() { return {}; }};
const rectangle = {elements: [
    {type: 'point', id: 'A', x: 0, y: 0},
    {type: 'point', id: 'B', x: 30, y: 0},
    {type: 'point', id: 'C', x: 30, y: 20},
    {type: 'point', id: 'D', x: 0, y: 20}
]};
vm.runInNewContext(source.slice(start, end), {s: rectangle, b: board, pts: {}});
assert(Math.abs(board.unitX / board.unitY - 1) < 1e-10,
    `Renderer stretched a 30:20 rectangle: unitX=${board.unitX}, unitY=${board.unitY}`);
console.log('PASS: actual JSXGraph viewport preserves equal X/Y scale');

// Wide, two-panel diagrams must fit both dimensions, not just preserve scale.
rectangle.elements.forEach(p => { p.x *= 4; });
vm.runInNewContext(source.slice(start, end), {s: rectangle, b: board, pts: {}});
assert(120 * board.unitX <= 320 && 20 * board.unitY <= 260, 'Wide diagram clipped');
console.log('PASS: wide diagram fits inside viewport');

// Execute the editor setup, geometry and label fitting with the bundled viewport math.
const editorSetup = source.slice(source.indexOf('        if(Array.isArray(s.editorBounds))'), source.lastIndexOf("        if('", start));
const labelStart = source.indexOf('        function fitLabels(');
const labelScript = source.slice(labelStart, source.indexOf('        </script>', labelStart))
    .replace(String.raw`\(safeID)`, '"editor"');
for (dimensions of [{width: 540, height: 260}, {width: 180, height: 260}]) {
    const editor = { ...board, moveOrigin(x, y) { this.origin = [x, y]; },
        objectsList: [{elType: 'text', rendNode: {getBoundingClientRect: () => ({left: -10, right: 20, top: 10, bottom: 20})}}] };
    const box = {getBoundingClientRect: () => ({left: 0, right: dimensions.width, top: 0, bottom: dimensions.height})};
    const schema = {editorBounds: [0, 75, 100, 0], imageBounds: [0, 75, 100, 0],
        showAxes: true, xRange: [-5, 5], yRange: [-5, 5], elements: rectangle.elements};
    vm.runInNewContext(editorSetup + source.slice(start, end) + labelScript,
        {s: schema, b: editor, pts: {}, document: {getElementById: () => box, querySelector: () => null},
            requestAnimationFrame: fn => fn()});
    // Swift maps a tap at 80% across and 20% down to (80, 60).
    assert(Math.abs(editor.origin[0] + 80 * editor.unitX - dimensions.width * 0.8) < 1e-9);
    assert(Math.abs(editor.origin[1] - 60 * editor.unitY - dimensions.height * 0.2) < 1e-9);
}
dimensions = {width: 320, height: 260};
console.log('PASS: editor taps match JSXGraph in wide and narrow viewports with axes, an image and clipped labels');

// A cylindrical silhouette needs a lower half ellipse, not a full circle.
const curveCalls=[];
const curveBoard={canvasWidth:320,canvasHeight:260,setBoundingBox(bb){this.bb=bb;},create(type,args,attrs){
    const obj={type,args,attrs,X:()=>args[0],Y:()=>args[1]};curveCalls.push(obj);return obj;
}};
vm.runInNewContext(source.slice(start,end),{s:{elements:[
    {type:'point',id:'O',x:50,y:50},
    {type:'ellipse',center:'O',radiusX:30,radiusY:10},
    {type:'ellipseArc',center:'O',radiusX:30,radiusY:10,startAngle:0,endAngle:-180,layer:8},
    {type:'arc',center:'O',radius:20,startAngle:0,endAngle:-90}
]},b:curveBoard,pts:{}});
const curves=curveCalls.filter(c=>c.type==='curve');
assert.equal(curves.length,3);
assert.equal(curveCalls.filter(c=>c.type==='circle').length,0);
assert(Math.abs(curves[1].args[0](0)-80)<1e-9);
assert(Math.abs(curves[1].args[1](0.5)-40)<1e-9);
assert(Math.abs(curves[1].args[0](1)-20)<1e-9);
assert(Math.abs(curves[2].args[1](1)-30)<1e-9);
assert.equal(curves[1].attrs.layer,8);
assert(curveBoard.bb[0]<20 && curveBoard.bb[2]>80,'Ellipse extents must fit viewport');
console.log('PASS: cylinder half ellipse, circle arc, drawing layers and curve bounds');

// Replay the actual cylinder response, including forward point references,
// dimension arrows and the redundant zero-length segment at index 38.
const captured = JSON.parse(fs.readFileSync(path.join(__dirname,'Fixtures/RedoCollection/cylinder-response.json'),'utf8')).schema;
const capturedCalls=[];
const capturedBoard={canvasWidth:320,canvasHeight:260,setBoundingBox(){},create(type,args,attrs){
    const obj={type,args,attrs,X:()=>args[0],Y:()=>args[1]};capturedCalls.push(obj);return obj;
}};
vm.runInNewContext(source.slice(start,end),{s:captured,b:capturedBoard,pts:{}});
assert.equal(capturedCalls.filter(c=>c.type==='arrow').length,5,'All five dimension arrows must render');
assert.equal(capturedCalls.filter(c=>c.type==='curve').length,2,'Both elliptical outlines must render');
assert(!capturedCalls.some(c=>c.type==='segment'&&c.args[0]===c.args[1]),'Skip zero-length segment');
for (const label of ['①','②','③']) assert(capturedCalls.some(c=>c.type==='text'&&c.args[2]===label));
console.log('PASS: captured cylinder response renders three labels, elliptical outlines and five arrows, skipping the no-op segment');

const styleCalls=[];
const styleBoard={canvasWidth:320,canvasHeight:260,setBoundingBox(){},create(type,args,attrs){
    const obj={type,args,attrs,X:()=>args[0],Y:()=>args[1]};styleCalls.push(obj);return obj;
}};
vm.runInNewContext(source.slice(start,end),{s:{elements:[
 {type:'point',id:'A',x:0,y:0,label:'A'}, {type:'point',id:'B',x:10,y:0}, {type:'point',id:'C',x:10,y:10},
 {type:'point',id:'caption1',x:5,y:-3,label:'①'}, {type:'text',x:5,y:-3,text:'①'},
 {type:'point',id:'caption2',x:15,y:-3,label:'②'},
 {type:'polygon',points:['A','B','C'],filled:true}, {type:'arrow',from:'A',to:'B'}
]},b:styleBoard,pts:{}});
assert.equal(styleCalls.filter(c=>c.type==='text'&&c.args[2]==='①').length,1);
assert.equal(styleCalls.filter(c=>c.type==='text'&&c.args[2]==='②').length,1);
assert.equal(styleCalls.find(c=>c.type==='point'&&c.attrs.name==='①').attrs.visible,false);
assert.equal(styleCalls.find(c=>c.type==='point'&&c.attrs.name==='A').attrs.visible,true);
const outline=styleCalls.find(c=>c.type==='polygon').attrs.borders;
assert.equal(outline.strokeColor,'#303633');assert.equal(outline.withLabel,false);
assert.equal(styleCalls.find(c=>c.type==='arrow').attrs.lastArrow.size,4);
console.log('PASS: neutral polygon borders, small arrows, one caption per panel and named geometry points preserved');

const dimensionTextCalls=[];
vm.runInNewContext(source.slice(start,end),{s:{elements:[
    {type:'text',x:80,y:40,text:'12 cm',anchorX:'left',anchorY:'top'},
    {type:'text',x:20,y:40,text:'5',anchorX:'right',anchorY:'bottom'},
    {type:'text',x:50,y:10,text:'①'}
]},b:{canvasWidth:320,canvasHeight:260,setBoundingBox(){},create(type,args,attrs){dimensionTextCalls.push({type,args,attrs});}},pts:{}});
assert.equal(dimensionTextCalls[0].attrs.anchorX,'left');assert.equal(dimensionTextCalls[0].attrs.anchorY,'top');
assert.equal(dimensionTextCalls[1].attrs.anchorX,'right');assert.equal(dimensionTextCalls[1].attrs.anchorY,'bottom');
assert.equal(dimensionTextCalls[2].attrs.anchorX,'middle');assert.equal(dimensionTextCalls[2].attrs.anchorY,'middle');
assert.equal(dimensionTextCalls[0].args[0],80,'Anchoring must not change the dimension label position');
console.log('PASS: dimension text can extend away from its line while legacy labels remain centered');

// Parameterized silhouettes have no helper points. Close only filled outlines,
// retain exact sampled corners, and allow an opaque white face to occlude a rim.
const pathCalls=[];
const pathBoard={canvasWidth:320,canvasHeight:260,setBoundingBox(bb){this.bb=bb;},create(type,args,attrs){
    const obj={type,args,attrs};pathCalls.push(obj);return obj;
}};
const pathSchema={elements:[
    {type:'path',vertices:[[200,300],[280,300],[280,340],[200,340]],closed:true,filled:true,fillColor:'#FFFFFF',fillOpacity:1,stroke:false,layer:6},
    {type:'path',vertices:[[200,300],[210,320],[280,340]],closed:false,filled:false,layer:7},
    {type:'path',vertices:[[200,300],[280,300],[280,340],[200,300]],closed:true,filled:true,fillOpacity:0}
]};
const originalPaths=JSON.stringify(pathSchema);
vm.runInNewContext(source.slice(start,end),{s:pathSchema,b:pathBoard,pts:{}});
assert.equal(pathCalls.length,3);
assert(pathCalls.every(c=>c.type==='curve'),'Paths must not add interactive points or polygon borders');
assert.deepEqual(Array.from(pathCalls[0].args[0]),[200,280,280,200,200]);
assert.deepEqual(Array.from(pathCalls[0].args[1]),[300,300,340,340,300]);
assert.equal(pathCalls[0].attrs.fillColor,'#FFFFFF');
assert.equal(pathCalls[0].attrs.fillOpacity,1,'White masking face must be opaque');
assert.equal(pathCalls[0].attrs.strokeOpacity,0,'Fill-only face must not introduce extra edges');
assert.equal(pathCalls[0].attrs.layer,6);
assert.equal(pathCalls[1].args[0].length,3,'An open silhouette must not gain a closing chord');
assert.equal(pathCalls[1].attrs.fillOpacity,0);
assert.equal(pathCalls[1].attrs.strokeOpacity,1);
assert.equal(pathCalls[2].args[0].length,4,'Already closed samples must not gain another endpoint');
assert.equal(pathCalls[2].attrs.fillOpacity,0,'Explicit zero opacity must remain zero');
assert(pathBoard.bb[0]<200&&pathBoard.bb[2]>280&&pathBoard.bb[1]>340&&pathBoard.bb[3]<300,'Path-only drawings must determine viewport bounds');
assert.equal(JSON.stringify(pathSchema),originalPaths,'Drawing must not mutate stored vertex arrays');
console.log('PASS: path-only bounds, exact closure, open edges, white occlusion, layer and opacity preservation without helper points');

// Verify the bundled SVG renderer accepts these paths and opacity attributes;
// creation-call stubs alone cannot prove that white faces remain opaque in SVG.
const svgPathStart=core.indexOf('updatePathStringPrim:function(t){var i,s,r,o,n,a,h,l=" M "')+'updatePathStringPrim:'.length;
const svgPathEnd=core.indexOf(',updatePathStringBezierPrim:',svgPathStart);
assert(svgPathStart>30&&svgPathEnd>svgPathStart);
const svgPath=vm.runInNewContext('('+core.slice(svgPathStart,svgPathEnd)+')',{e:{A:{maxScreenCoord:1000000}}});
const mask=pathCalls[0];
const pathData=svgPath({numberPoints:mask.args[0].length,bezierDegree:1,
    points:mask.args[0].map((x,i)=>({scrCoords:[1,x,mask.args[1][i]]}))});
assert.equal(pathData.trim(),'M 200 300 L 280 300 L 280 340 L 200 340 L 200 300');
const svgFillStart=core.indexOf('setObjectFillColor:function(e,i,r,o)')+'setObjectFillColor:'.length;
const svgFillEnd=core.indexOf(',setObjectStrokeColor:',svgFillStart);
const svgStrokeStart=svgFillEnd+1+'setObjectStrokeColor:'.length;
const svgStrokeEnd=core.indexOf(',setObjectStrokeWidth:',svgStrokeStart);
const svgEnvironment={s:{A:{exists:v=>v!==null&&v!==undefined}},t:{A:{OBJECT_TYPE_IMAGE:30}},
    i:{A:{OBJECT_CLASS_TEXT:1,OBJECT_CLASS_CURVE:2,OBJECT_CLASS_LINE:3}}};
const svgFill=vm.runInNewContext('('+core.slice(svgFillStart,svgFillEnd)+')',svgEnvironment);
const svgStroke=vm.runInNewContext('('+core.slice(svgStrokeStart,svgStrokeEnd)+')',svgEnvironment);
const attributes={};
const svgElement={type:4,elementClass:2,visPropOld:{},evalVisProp:()=>null,
    rendNode:{setAttributeNS(namespace,name,value){attributes[name]=value;}}};
const svgRenderer={_setAttribute(fn){fn();}};
svgFill.call(svgRenderer,svgElement,mask.attrs.fillColor,mask.attrs.fillOpacity);
svgStroke.call(svgRenderer,svgElement,mask.attrs.strokeColor,mask.attrs.strokeOpacity);
assert.equal(attributes.fill,'#FFFFFF');assert.equal(attributes['fill-opacity'],1);
assert.equal(attributes['stroke-opacity'],0);
console.log('PASS: bundled SVG renderer emits exact line segments and opaque white fills with hidden stroke');
