// Regression scenarios adapted from the local Redo project.
import Foundation

@main
struct RedoCollectionGeometryFitterTests {
    static func main() throws {
        setbuf(stdout, nil)
        struct Raster {
            let width: Int
            let height: Int
            var pixels: [UInt8]
            init(width: Int = 500, height: Int = 500) {
                self.width = width; self.height = height
                pixels = [UInt8](repeating: 255, count: width * height)
            }
            mutating func line(_ a: [Double], _ b: [Double], shade: UInt8 = 15) {
                let ax = a[0] * Double(width-1) / 1000, ay = a[1] * Double(height-1) / 1000
                let bx = b[0] * Double(width-1) / 1000, by = b[1] * Double(height-1) / 1000
                let length2 = pow(bx-ax, 2) + pow(by-ay, 2)
                if length2 == 0 { return }
                let x0 = max(0, Int(floor(min(ax,bx)-2))), x1 = min(width-1, Int(ceil(max(ax,bx)+2)))
                let y0 = max(0, Int(floor(min(ay,by)-2))), y1 = min(height-1, Int(ceil(max(ay,by)+2)))
                guard x0 <= x1, y0 <= y1 else { return }
                for y in y0...y1 { for x in x0...x1 {
                    let t = max(0, min(1, ((Double(x)-ax)*(bx-ax)+(Double(y)-ay)*(by-ay))/length2))
                    let distance = hypot(Double(x)-ax-t*(bx-ax), Double(y)-ay-t*(by-ay))
                    let coverage = max(0, min(1, 1.5-distance))
                    pixels[y*width+x] = min(pixels[y*width+x], UInt8((255*(1-coverage)+Double(shade)*coverage).rounded()))
                } }
            }
            mutating func polyline(_ points: [[Double]], closed: Bool = false, shade: UInt8 = 15) {
                for i in 1..<points.count { line(points[i-1], points[i], shade: shade) }
                if closed { line(points.last!, points[0], shade: shade) }
            }
            mutating func ellipse(cx: Double, cy: Double, rx: Double, ry: Double, start: Int = 0, end: Int = 360) {
                // Rasterise analytic source arcs at 1-degree increments, independently
                // from the production compiler's shape tessellation.
                let points = (start...end).map { angle -> [Double] in
                    let t = Double(angle) * Double.pi / 180
                    return [cx+rx*cos(t), cy+ry*sin(t)]
                }
                polyline(points)
            }
            mutating func erase(_ polygon: [[Double]]) {
                for y in 0..<height { for x in 0..<width {
                    let px = Double(x) / Double(width-1) * 1000, py = Double(y) / Double(height-1) * 1000
                    var inside = false
                    for i in polygon.indices {
                        let a = polygon[i], b = polygon[(i+1)%polygon.count]
                        if (a[1]>py) != (b[1]>py), px < (b[0]-a[0])*(py-a[1])/(b[1]-a[1])+a[0] { inside.toggle() }
                    }
                    if inside { pixels[y*width+x] = 255 }
                } }
            }
            mutating func cylinder(cx: Double, y: Double, rx: Double, ry: Double, height: Double) {
                ellipse(cx: cx, cy: y, rx: rx, ry: ry)
                ellipse(cx: cx, cy: y+height, rx: rx, ry: ry, start: 0, end: 180)
                line([cx-rx,y],[cx-rx,y+height]); line([cx+rx,y],[cx+rx,y+height])
            }
            mutating func box(x: Double, y: Double, width: Double, height: Double, dx: Double, dy: Double, liquid: Double? = nil, eraseFaces: Bool = false) {
                let a = [x,y], b = [x+width,y], c = [x+width,y+height], d = [x,y+height]
                let e = [x+dx,y-dy], f = [x+width+dx,y-dy], g = [x+width+dx,y+height-dy]
                if eraseFaces { for face in [[a,b,c,d],[a,e,f,b],[b,f,g,c]] { erase(face) } }
                polyline([a,e,f,g,c,d,a,b,c]); line(b,f)
                if let liquid { polyline([[x,liquid],[x+width,liquid],[x+width+dx,liquid-dy]]) }
            }
        }
        func parse(_ string: String) -> [String:RedoCollectionJSONValue] { try! JSONDecoder().decode([String:RedoCollectionJSONValue].self, from: Data(string.utf8)) }
        func construction(_ shape: String, dimension: String = "[]") -> [String:RedoCollectionJSONValue] {
            parse("""
            {"version":1,"coordinateSystem":"imageNormalized1000","complete":true,"panels":[{"label":"①","shapes":[\(shape)],"texts":[{"x":500,"y":945,"text":"①"}],"dimensions":\(dimension)}]}
            """)
        }
        func shape(_ value: [String:RedoCollectionJSONValue]) -> [String:RedoCollectionJSONValue] { value["panels"]!.array![0]["shapes"]!.array![0].object! }
        func distance(_ source: [String:RedoCollectionJSONValue], _ target: [String:Double]) -> Double {
            target.reduce(0) { $0 + abs(shape(source)[$1.key]!.number! - $1.value) }
        }
        func assertPreserved(_ before: [String:RedoCollectionJSONValue], _ after: [String:RedoCollectionJSONValue]) {
            precondition(before["version"] == after["version"])
            precondition(before["complete"] == after["complete"])
            let p = before["panels"]!.array![0], q = after["panels"]!.array![0]
            precondition(p["texts"] == q["texts"], "Fitting must not change OCR text")
            precondition(p["dimensions"] == q["dimensions"], "Dimensions must retain their anchor references and labels")
            precondition(shape(before)["id"] == shape(after)["id"] && shape(before)["type"] == shape(after)["type"])
            let contours = try! RedoCollectionParametricGeometry.contours(from: after)
            precondition(contours.flatMap { $0 }.flatMap { $0 }.allSatisfy { $0 >= 0 && $0 <= 1000 })
        }
        func fit(_ seed: [String:RedoCollectionJSONValue], _ raster: Raster) -> RedoCollectionDiagramGeometryFitter.Result {
            let output = RedoCollectionDiagramGeometryFitter.fit(construction: seed, grayscale: raster.pixels, width: raster.width, height: raster.height)
            print(output.summary)
            assertPreserved(seed, output.construction)
            return output
        }
        let started = Date()
        var cylinderPixels = Raster()
        cylinderPixels.cylinder(cx:500,y:320,rx:230,ry:68,height:360)
        let cylinder = construction("""
        {"id":"s","type":"cylinder","cx":512,"topY":306,"radiusX":221,"radiusY":75,"height":374}
        """, dimension: """
        [{"shape":"s","from":"topRight","to":"bottomRight","axis":"y","offset":40,"label":"5"}]
        """)
        let cylinderTarget = ["cx":500.0,"topY":320.0,"radiusX":230.0,"radiusY":68.0,"height":360.0]
        let cylinderFit = fit(cylinder, cylinderPixels)
        precondition(cylinderFit.summary.contains("已校正"), "Cylinder must use pixel evidence")
        precondition(distance(cylinderFit.construction,cylinderTarget) < distance(cylinder,cylinderTarget)*0.65)
        
        var boxPixels = Raster()
        boxPixels.box(x:220,y:250,width:360,height:450,dx:95,dy:70,liquid:560)
        let box = construction("""
        {"id":"s","type":"cuboid","x":232,"y":237,"width":346,"height":463,"depthX":104,"depthY":63,"liquidY":575}
        """)
        let boxTarget = ["x":220.0,"y":250.0,"width":360.0,"height":450.0,"depthX":95.0,"depthY":70.0,"liquidY":560.0]
        let boxFit = fit(box, boxPixels)
        precondition(boxFit.summary.contains("已校正"))
        precondition(distance(boxFit.construction,boxTarget) < distance(box,boxTarget)*0.70)
        
        var steppedPixels = Raster(width:450,height:560)
        steppedPixels.polyline([[350,150],[650,150],[650,500],[810,500],[810,840],[190,840],[190,500],[350,500]],closed:true)
        steppedPixels.line([350,430],[650,430])
        let stepped = construction("""
        {"id":"s","type":"steppedProfile","levels":[164,488,850],"intervals":[[362,640],[204,798]],"liquidY":416}
        """)
        func steppedError(_ value: [String:RedoCollectionJSONValue]) -> Double {
            let s = shape(value)
            let actual = s["levels"]!.array!.map { $0.number! } + s["intervals"]!.array!.flatMap { $0.array!.map { $0.number! } } + [s["liquidY"]!.number!]
            return zip(actual,[150.0,500,840,350,650,190,810,430]).reduce(0) { $0 + abs($1.0-$1.1) }
        }
        let steppedFit = fit(stepped, steppedPixels)
        precondition(steppedFit.summary.contains("已校正"))
        precondition(steppedError(steppedFit.construction) < steppedError(stepped)*0.60)
        let steppedContours = try RedoCollectionParametricGeometry.contours(from:steppedFit.construction)
        for path in steppedContours { for (a,b) in zip(path,path.dropFirst()) {
            precondition(abs(a[0]-b[0]) < 0.001 || abs(a[1]-b[1]) < 0.001, "Fitting must never turn a step into a diagonal")
        } }
        
        var invertedPixels = Raster()
        invertedPixels.polyline([[160,150],[820,150],[820,390],[620,390],[620,850],[360,850],[360,390],[160,390]],closed:true)
        invertedPixels.line([160,240],[820,240])
        let inverted = construction("""
        {"id":"s","type":"steppedProfile","levels":[162,380,838],"intervals":[[172,810],[349,632]],"liquidY":228}
        """)
        let invertedFit = fit(inverted,invertedPixels)
        precondition(invertedFit.summary.contains("已校正"))
        let invertedLevels = shape(invertedFit.construction)["levels"]!.array!.map { $0.number! }
        precondition(zip(invertedLevels,[150.0,390,850]).reduce(0) { $0 + abs($1.0-$1.1) } < 16)
        
        var combinedPixels = Raster()
        combinedPixels.cylinder(cx:500,y:670,rx:245,ry:65,height:180)
        combinedPixels.box(x:370,y:302.5,width:190,height:390,dx:70,dy:45,liquid:570,eraseFaces:true)
        let combined = construction("""
        {"id":"s","type":"cylinderCuboid","cx":512,"cylinderTopY":656,"radiusX":235,"radiusY":70,"cylinderHeight":192,"boxWidth":180,"boxHeight":400,"depthX":77,"depthY":40,"liquidY":584,"cylinderFilled":true}
        """)
        let combinedTarget = ["cx":500.0,"cylinderTopY":670.0,"radiusX":245.0,"radiusY":65.0,"cylinderHeight":180.0,"boxWidth":190.0,"boxHeight":390.0,"depthX":70.0,"depthY":45.0,"liquidY":570.0]
        let combinedFit = fit(combined,combinedPixels)
        precondition(combinedFit.summary.contains("已校正"))
        precondition(distance(combinedFit.construction,combinedTarget) < distance(combined,combinedTarget)*0.7)
        precondition(shape(combinedFit.construction)["cylinderFilled"] == .bool(true))
        
        // Equal boundaries denote the same vertical edge across multiple bands. They
        // must move together instead of producing tiny artificial stair steps.
        var sharedPixels = Raster()
        sharedPixels.polyline([[200,150],[600,150],[600,330],[700,330],[700,850],[300,850],[300,650],[200,650]],closed:true)
        let shared = construction("""
        {"id":"s","type":"steppedProfile","levels":[163,318,660,838],"intervals":[[212,590],[212,712],[288,712]]}
        """)
        let sharedFit = fit(shared,sharedPixels)
        precondition(sharedFit.summary.contains("已校正"))
        let sharedIntervals = shape(sharedFit.construction)["intervals"]!.array!
        precondition(sharedIntervals[0].array![0] == sharedIntervals[1].array![0])
        precondition(sharedIntervals[1].array![1] == sharedIntervals[2].array![1])
        
        // At these equalities, moving only one coordinate could invent/remove a liquid
        // surface or change which compartment is full. Leave that entire shape fixed.
        for (seed,pixels) in [
            (construction("""
            {"id":"s","type":"steppedProfile","levels":[164,488,850],"intervals":[[362,640],[204,798]],"liquidY":488}
            """),steppedPixels),
            (construction("""
            {"id":"s","type":"cuboid","x":232,"y":237,"width":346,"height":463,"depthX":104,"depthY":63,"liquidY":237}
            """),boxPixels),
            (construction("""
            {"id":"s","type":"cuboid","x":232,"y":237,"width":346,"height":463,"depthX":104,"depthY":63,"liquidY":700}
            """),boxPixels),
            (construction("""
            {"id":"s","type":"cylinderCuboid","cx":512,"cylinderTopY":656,"radiusX":235,"radiusY":70,"cylinderHeight":192,"boxWidth":180,"boxHeight":400,"depthX":77,"depthY":40,"liquidY":676,"cylinderFilled":true}
            """),combinedPixels)
        ] {
            precondition(fit(seed,pixels).construction == seed, "An exact liquid-boundary relationship must be preserved")
        }
        
        let blank = Raster()
        precondition(fit(cylinder,blank).construction == cylinder)
        var lowContrast = cylinderPixels
        lowContrast.pixels = lowContrast.pixels.map { UInt8(230 + Int($0) * 20 / 255) }
        precondition(fit(cylinder,lowContrast).construction == cylinder)
        var insufficient = Raster()
        insufficient.line([270,320],[270,680])
        precondition(fit(cylinder,insufficient).construction == cylinder, "A single line must not establish a cylinder")
        // Strong text-like strokes remote from the shape are not silhouette evidence.
        var remoteText = Raster()
        for x in stride(from:40.0,to:180,by:15) { remoteText.polyline([[x,70],[x,120],[x+8,120],[x+8,95],[x,95]]) }
        precondition(fit(cylinder,remoteText).construction == cylinder)
        // Low contrast shape plus high contrast text cannot be promoted into a valid fit.
        for x in stride(from:40.0,to:180,by:15) { lowContrast.polyline([[x,70],[x,120],[x+8,120],[x+8,95],[x,95]]) }
        precondition(fit(cylinder,lowContrast).construction == cylinder)
        // Image illumination changes do not relocate the correctly fitted silhouette.
        var shaded = boxPixels
        for y in 0..<shaded.height { for x in 0..<shaded.width {
            let i = y*shaded.width+x
            shaded.pixels[i] = UInt8(max(0,Int(shaded.pixels[i])-30*x/shaded.width-15*y/shaded.height))
        } }
        let shadedFit = fit(box,shaded)
        precondition(shadedFit.summary.contains("已校正"))
        precondition(distance(shadedFit.construction,boxTarget) < distance(box,boxTarget)*0.70)
        
        // A large input takes the bounded 600px fitting path and retains normalised coordinates.
        var large = Raster(width:900,height:700)
        large.cylinder(cx:500,y:320,rx:230,ry:68,height:360)
        let largeFit = fit(cylinder,large)
        precondition(largeFit.summary.contains("600×467"))
        precondition(distance(largeFit.construction,cylinderTarget) < distance(cylinder,cylinderTarget)*0.7)
        let invalidData = RedoCollectionDiagramGeometryFitter.fit(construction:cylinder,grayscale:[0],width:500,height:500)
        precondition(invalidData.construction == cylinder)
        // A faint but correctly placed outline must not snap to the adjacent strong
        // measurement line. Dimension guides are not evidence for the silhouette.
        var faintRightPixels = Raster(width:300,height:300)
        faintRightPixels.line([300,250],[700,250])
        faintRightPixels.line([300,250],[300,750])
        faintRightPixels.line([300,750],[700,750])
        faintRightPixels.line([700,250],[700,750],shade:235)
        faintRightPixels.line([720,250],[720,750])
        faintRightPixels.line([700,250],[735,250])
        faintRightPixels.line([700,750],[735,750])
        faintRightPixels.polyline([[710,275],[720,250],[730,275]])
        faintRightPixels.polyline([[710,725],[720,750],[730,725]])
        let faintRight = construction("""
        {"id":"s","type":"steppedProfile","levels":[250,750],"intervals":[[300,700]]}
        """,dimension:"""
        [{"shape":"s","from":"topRight","to":"bottomRight","axis":"y","offset":20,"label":"5"}]
        """)
        let faintRightFit = fit(faintRight,faintRightPixels)
        precondition(shape(faintRightFit.construction)["intervals"]!.array![0].array![1] == .number(700),
                     "A weak silhouette must not be replaced by the neighbouring dimension line")
        // The real dimension stays at x=720 even when the recognised silhouette is
        // displaced: its predicted anchor x=712 implies a guide at x=732. An exclusion
        // based only on that exact predicted line would still attract the edge to x=720.
        let offsetSeed = construction("""
        {"id":"s","type":"steppedProfile","levels":[250,750],"intervals":[[300,712]]}
        """,dimension:"""
        [{"shape":"s","from":"topRight","to":"bottomRight","axis":"y","offset":20,"label":"5"}]
        """)
        let offsetFit = fit(offsetSeed,faintRightPixels)
        precondition(shape(offsetFit.construction)["intervals"]!.array![0].array![1] == .number(712),
                     "An uncertain source guide must not become evidence for moving an unsupported silhouette")
        var faintBottomPixels = Raster(width:300,height:300)
        faintBottomPixels.polyline([[300,750],[300,250],[700,250],[700,750]])
        faintBottomPixels.line([300,750],[700,750],shade:235)
        faintBottomPixels.line([300,770],[700,770])
        faintBottomPixels.line([300,750],[300,785])
        faintBottomPixels.line([700,750],[700,785])
        faintBottomPixels.polyline([[325,760],[300,770],[325,780]])
        faintBottomPixels.polyline([[675,760],[700,770],[675,780]])
        let faintBottom = construction("""
        {"id":"s","type":"steppedProfile","levels":[250,750],"intervals":[[300,700]]}
        """,dimension:"""
        [{"shape":"s","from":"bottomLeft","to":"bottomRight","axis":"x","offset":20,"label":"80 cm"}]
        """)
        let bottomFit = fit(faintBottom,faintBottomPixels)
        precondition(shape(bottomFit.construction)["levels"]!.array![1] == .number(750),
                     "Horizontal dimension guides and arrowheads must also be excluded")
        let elapsed = Date().timeIntervalSince(started)
        precondition(elapsed < 20, "Bounded synthetic fitting unexpectedly slow: \(elapsed)s")
        print(String(format:"PASS: independent cylinder, cuboid, upright/inverted step and combined-solid pixels; conservative fallbacks; %.2fs",elapsed))
    }
}
