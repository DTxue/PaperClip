// Adapted from the local Redo project collection workflow.
import Foundation

/// A small, deterministic vocabulary for common textbook diagrams. Image measurements
/// choose the parameters; printed dimension labels never determine drawing scale.
enum RedoCollectionParametricGeometry {
    static let prompt = """
    常见规则图形优先返回 {"type":"geometry","construction":{"version":1,"coordinateSystem":"imageNormalized1000","complete":true,"panels":[...]}}，由程序生成轮廓；不能可靠表达全部内容时继续使用原来的完整 schema，不能删掉不支持的细节以套模板。只用下面列出的字段；每个参数必须来源于原图测量。
    construction.panels 每项为 {"label":"①","shapes":[...],"texts":[{"x":500,"y":930,"text":"①"}],"dimensions":[...]}。label 必须逐字对应原图编号，无编号用 panel_1。所有位置和长度使用当前输入图归一化 0...1000 图像坐标（左上原点，y向下），不是数学尺寸。不得按文字标注强制修改比例。shapes 必须有唯一 id。
    返回对象可先附 observation:{"outline":"完整外轮廓及空白部分","liquid":"液面位于哪条边之间，或无液体","dimensions":"每个尺寸数字对应的两个端点"}，然后填写 construction。先读外轮廓，再读填色，最后读尺寸，三者不要互相替代。
    容器截面必须用完整外轮廓作为 steppedProfile（包括液面上方的空白容器）；levels 只记录轮廓宽度发生变化处，不把液面另当一个台阶。部分液体用 liquidY，禁止用 filled:true 填满整个容器，禁止只画液体轮廓。liquidY 独立于 levels，由原图水平液面测得。
    例如窄颈宽底的容器：levels=[80,500,850],intervals=[[300,650],[150,850]],liquidY=360；如果标注从液面到台阶，必须绑定 liquidRight 到 level1AboveRight。倒置宽顶窄底同样采用完整轮廓+liquidY，尺寸3并不自动指顶部空白段。示例数字不可照抄。
    尺寸数字在 dimensions.label 中输出一次后，texts 绝对不要再输出同一个数字；texts 只保留图号和未绑定尺寸的其他文字。
    支持的 shapes：
    1. {"id":"s","type":"cylinder","cx":500,"topY":500,"radiusX":200,"radiusY":50,"height":200,"filled":true}。topY 是顶面椭圆中心，height 是轴向投影高；只画可见前半下底弧，不画隐藏下底后半弧。
    2. {"id":"s","type":"cuboid","x":300,"y":200,"width":180,"height":350,"depthX":60,"depthY":35,"liquidY":480}。x/y 是正面左上角；后面向右 depthX、向上 depthY；liquidY 可省略，指正面水平液面，程序生成侧面液面及遮挡。
    3. {"id":"s","type":"cylinderCuboid","cx":500,"cylinderTopY":650,"radiusX":220,"radiusY":65,"cylinderHeight":180,"boxWidth":180,"boxHeight":360,"depthX":60,"depthY":35,"cylinderFilled":true,"liquidY":570}。这是连通圆柱底座+长方体上部；共享中心和接合面，不要另画重复圆柱/长方体。参数必须先从完整图测得：cylinderTopY 是圆柱顶面椭圆中心，不是长方体液面；cylinderHeight 只到下底椭圆中心；boxHeight 是长方体正面上下边之差。接合处正面底边 y=cylinderTopY+depthY/2；正面顶边 y=该底边-boxHeight，后顶边 y=正面顶边-depthY，必须>=0。liquidY 必须在正面顶边与底边之间。不要把圆柱上沿与下沿间距误读为长方体高度。长方体 footprint 必须在圆柱顶面内。cylinderFilled 必须显式 true/false。liquidY 可省略，若有则在长方体正面内且 cylinderFilled 必须 true。程序确定隐藏轮廓，不要补贯穿实体的椭圆。
    4. {"id":"s","type":"steppedProfile","levels":[150,500,800],"intervals":[[350,650],[200,800]],"liquidY":420}。每个 intervals[i] 是 y=levels[i] 到 levels[i+1] 的水平左右界；levels 严格递增，intervals.count=levels.count-1，相邻区间必须重叠。可表示正T、倒T、阶梯截面；只能用于确实水平/竖直的截面，不能用来拉直立体斜棱。liquidY 或 filled:true 可选，未填色不添加阴影。
    texts 独立保留自由文字及编号，不要在 shapes 重复拼字，也不要重复 dimensions 已有的 label。dimensions 项 {"shape":"s","from":"topRight","to":"bottomRight","axis":"y","offset":40,"label":"5"}，只能引用已定义形状锚点，axis为x或y，offset为有符号外移距离；label忠实抄图，程序将尺寸线绑定到该边界。不能用测量数字推导几何长度。
    cylinder/cuboid 锚点：topLeft,topRight,bottomLeft,bottomRight；cylinder 的 top/bottom 是椭圆中心高度左右端。cuboid 指定液面时另有 liquidLeft/liquidRight。
    cylinderCuboid 锚点：boxTopLeft,boxTopRight,boxBottomLeft,boxBottomRight,cylinderTopLeft,cylinderTopRight,cylinderBottomLeft,cylinderBottomRight；指定液面时有 boxLiquidLeft/boxLiquidRight。
    steppedProfile 锚点：topLeft,topRight,bottomLeft,bottomRight，以及 level0Left/Right,level1Left/Right...；levelN表示第N层的上缘，最后一个level表示末层底缘；每个台阶还提供 levelNAboveLeft/Right（该高度上方窄颈或横梁的边界）和 levelNBelowLeft/Right（该高度下方部分的边界）。标注窄颈高度用上方边界，标注底座/下部高度用下方边界，不要让延长线横穿空白区形成假轮廓。指定液面时另有 liquidLeft/liquidRight。例如 {"shape":"s","from":"liquidRight","to":"level1AboveRight","axis":"y","offset":30,"label":"3"} 标注液面至台阶。尺寸只跨需要的层；不要把台阶标注错误绑定到总高度。
    cylinder/cuboid/steppedProfile 的 filled 可省略，默认 false；cuboid 或 steppedProfile 的 filled:true 表示全部填色，不能同时指定 liquidY。模板不支持任意旋转、任意隐藏线或非水平液面；遇到这些情况使用原有 schema。必须保留完整子图和标注，不能凭空增加直角/等长等条件。
    """

    static func schema(from construction: [String: RedoCollectionJSONValue], expectedLabels: [String]) throws -> [String: RedoCollectionJSONValue] {
        let compiled = try compile(construction, expectedLabels: expectedLabels)
        return ["version": .number(1), "type": .string("geometry"),
                "coordinateSystem": .string("imageNormalized1000"),
                "elements": .array(compiled.elements), "relations": .array([]),
                "coverage": .object(["complete": .bool(true), "panels": .array(compiled.panels)]),
                "construction": .object(construction)]
    }

    /// Visible geometric strokes only, in image coordinates. Text, arrowheads,
    /// dimension guides and hidden cylinder arcs are deliberately excluded.
    static func contours(from construction: [String: RedoCollectionJSONValue]) throws -> [[[Double]]] {
        try compile(construction, expectedLabels: []).contours.map { $0.map { [$0.x, $0.y] } }
    }

    private struct P: Equatable {
        var x: Double
        var y: Double
    }
    private struct Compiled {
        var elements: [RedoCollectionJSONValue] = []
        var panels: [RedoCollectionJSONValue] = []
        var contours: [[P]] = []
    }
    private struct Shape {
        var anchors: [String: P]
        var occluders: [[P]] = []
    }
    private static func fail(_ message: String) -> NSError {
        NSError(domain: "Redo.RedoCollectionParametricGeometry", code: 1, userInfo: [NSLocalizedDescriptionKey: "参数化图形：" + message])
    }
    private static func fields(_ object: [String: RedoCollectionJSONValue], allowed: Set<String>) throws {
        guard Set(object.keys).isSubset(of: allowed) else { throw fail("存在模板未定义的字段：" + Set(object.keys).subtracting(allowed).sorted().joined(separator: "、")) }
        for key in ["filled", "cylinderFilled"] where object[key] != nil {
            guard object[key] == .bool(true) || object[key] == .bool(false) else { throw fail("\(key) 必须是布尔值") }
        }
        if object["filled"] == .bool(true), object["liquidY"] != nil { throw fail("完整填色与局部液面不能同时指定") }
    }
    private static func value(_ object: [String: RedoCollectionJSONValue], _ key: String, positive: Bool = false) throws -> Double {
        guard let n = object[key]?.number, n.isFinite, abs(n) <= 1000, !positive || n > 0 else {
            throw fail("\(key) 必须是有效\(positive ? "正" : "")数值")
        }
        return n
    }
    private static func optionalValue(_ object: [String: RedoCollectionJSONValue], _ key: String) throws -> Double? {
        guard object[key] != nil else { return nil }
        return try value(object, key)
    }
    private static func checked(_ points: [P]) throws -> [P] {
        guard !points.isEmpty, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.x >= -0.000001 && $0.y >= -0.000001 && $0.x <= 1000.000001 && $0.y <= 1000.000001 }) else {
            let bad = points.first { !$0.x.isFinite || !$0.y.isFinite || $0.x < -0.000001 || $0.x > 1000.000001 || $0.y < -0.000001 || $0.y > 1000.000001 }
            throw fail("生成轮廓或标注超出当前图片0...1000范围" + (bad.map { "，越界坐标(\($0.x),\($0.y))；重新测量形状边界，不要直接裁掉越界棱线" } ?? ""))
        }
        return points.map { P(x: min(1000, max(0, $0.x)), y: min(1000, max(0, $0.y))) }
    }
    private static func path(_ points: [P], closed: Bool, filled: Bool = false, stroke: Bool = true, layer: Int = 6, white: Bool = false) throws -> RedoCollectionJSONValue {
        let vertices = try checked(points)
        guard vertices.count >= (closed ? 3 : 2) else { throw fail("路径顶点不足") }
        return .object(["type": .string("path"), "vertices": .array(vertices.map { .array([.number($0.x), .number($0.y)]) }),
                        "closed": .bool(closed), "filled": .bool(filled), "stroke": .bool(stroke),
                        "fillColor": .string(white ? "#ffffff" : "#89968f"),
                        "fillOpacity": .number(white ? 1 : 0.25), "layer": .number(Double(layer))])
    }
    private static func ellipse(_ c: P, rx: Double, ry: Double, start: Double, end: Double) -> [P] {
        let count = max(2, Int(ceil(abs(end - start) / 5)))
        return (0...count).map { i in
            let angle = (start + (end - start) * Double(i) / Double(count)) * .pi / 180
            return P(x: c.x + rx * cos(angle), y: c.y + ry * sin(angle))
        }
    }
    private static func appendArc(_ c: P, rx: Double, ry: Double, start: Double, end: Double, into result: inout Compiled, layer: Int = 3) throws {
        _ = try checked(ellipse(c, rx: rx, ry: ry, start: start, end: end))
        let id = "param_arc_\(result.elements.count)"
        result.elements.append(.object(["type": .string("point"), "id": .string(id), "label": .string(""), "x": .number(c.x), "y": .number(c.y)]))
        result.elements.append(.object(["type": .string("ellipseArc"), "center": .string(id), "radiusX": .number(rx), "radiusY": .number(ry), "startAngle": .number(start), "endAngle": .number(end), "layer": .number(Double(layer))]))
    }
    private static func appendStroke(_ points: [P], closed: Bool = false, into result: inout Compiled, layer: Int = 6) throws {
        result.elements.append(try path(points, closed: closed, layer: layer))
        result.contours.append(closed ? points + [points[0]] : points)
    }
    private static func appendText(_ p: P, text: String, into result: inout Compiled, anchorX: String = "middle", anchorY: String = "middle") throws {
        _ = try checked([p])
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= 120 else { throw fail("文字为空或过长") }
        result.elements.append(.object(["type": .string("text"), "x": .number(p.x), "y": .number(p.y), "text": .string(text), "anchorX": .string(anchorX), "anchorY": .string(anchorY)]))
    }

    private static func compile(_ construction: [String: RedoCollectionJSONValue], expectedLabels: [String]) throws -> Compiled {
        try fields(construction, allowed: ["version", "coordinateSystem", "complete", "panels"])
        guard construction["version"]?.number == 1, construction["coordinateSystem"]?.string == "imageNormalized1000", construction["complete"] == .bool(true),
              let panels = construction["panels"]?.array, (1...8).contains(panels.count) else {
            throw fail("需要 version:1、imageNormalized1000、complete:true 和 1–8 个 panels")
        }
        var result = Compiled()
        var labels = Set<String>()
        for panelValue in panels {
            guard let panel = panelValue.object, let label = panel["label"]?.string, !label.isEmpty, label.count <= 40,
                  labels.insert(label).inserted, let shapes = panel["shapes"]?.array, (1...8).contains(shapes.count) else {
                throw fail("子图编号或形状列表无效")
            }
            try fields(panel, allowed: ["label", "shapes", "texts", "dimensions"])
            let start = result.elements.count
            var built: [String: Shape] = [:]
            for shapeValue in shapes {
                guard let shape = shapeValue.object, let id = shape["id"]?.string, !id.isEmpty, id.count <= 64, built[id] == nil,
                      let kind = shape["type"]?.string else { throw fail("形状 id 缺失或重复") }
                switch kind {
                case "cylinder":
                    try fields(shape, allowed: ["id", "type", "cx", "topY", "radiusX", "radiusY", "height", "filled"])
                    built[id] = try cylinder(shape, into: &result)
                case "cuboid":
                    try fields(shape, allowed: ["id", "type", "x", "y", "width", "height", "depthX", "depthY", "filled", "liquidY"])
                    built[id] = try cuboid(shape, into: &result)
                case "cylinderCuboid":
                    try fields(shape, allowed: ["id", "type", "cx", "cylinderTopY", "radiusX", "radiusY", "cylinderHeight", "boxWidth", "boxHeight", "depthX", "depthY", "cylinderFilled", "liquidY"])
                    built[id] = try combined(shape, into: &result)
                case "steppedProfile":
                    try fields(shape, allowed: ["id", "type", "levels", "intervals", "filled", "liquidY"])
                    built[id] = try stepped(shape, into: &result)
                default: throw fail("不支持形状 \(kind)，请使用通用 schema")
                }
            }
            var textLabels: [String] = []
            if let textsValue = panel["texts"] {
                guard let texts = textsValue.array, texts.count <= 30 else { throw fail("texts 无效") }
                for entry in texts {
                    guard let text = entry.object, let content = text["text"]?.string else { throw fail("文字格式无效") }
                    try fields(text, allowed: ["x", "y", "text"])
                    try appendText(P(x: value(text, "x"), y: value(text, "y")), text: content, into: &result)
                    textLabels.append(content)
                }
            }
            if !label.hasPrefix("panel_") && textLabels.filter({ $0 == label }).count != 1 {
                throw fail("子图 \(label) 必须且只能有一个对应编号文字")
            }
            if let dimensionsValue = panel["dimensions"] {
                guard let dimensions = dimensionsValue.array, dimensions.count <= 12 else { throw fail("dimensions 无效") }
                for entry in dimensions {
                    guard let item = entry.object else { throw fail("尺寸格式无效") }
                    if let dimensionLabel = item["label"]?.string, textLabels.contains(dimensionLabel) {
                        throw fail("尺寸数字 \(dimensionLabel) 在 texts 和 dimensions 重复；只在 dimensions 保留一次，不要删除尺寸线")
                    }
                    try dimension(item, shapes: built, into: &result)
                }
            }
            guard result.elements.count <= 200 else { throw fail("绘图元素超过 200 个") }
            result.panels.append(.object(["label": .string(label), "elementIndices": .array((start..<result.elements.count).map { .number(Double($0)) })]))
        }
        guard expectedLabels.allSatisfy(labels.contains) else { throw fail("遗漏了已知子图编号") }
        return result
    }

    private static func cylinder(_ s: [String: RedoCollectionJSONValue], into result: inout Compiled, occluders: [[P]] = []) throws -> Shape {
        let cx = try value(s, "cx"), y = try value(s, "topY"), rx = try value(s, "radiusX", positive: true)
        let ry = try value(s, "radiusY", positive: true), h = try value(s, "height", positive: true)
        let top = P(x: cx, y: y), bottom = P(x: cx, y: y + h)
        let disk = Array(ellipse(top, rx: rx, ry: ry, start: 0, end: 360).dropLast())
        let body = ellipse(top, rx: rx, ry: ry, start: 180, end: 0) + ellipse(bottom, rx: rx, ry: ry, start: 0, end: 180)
        if s["filled"] == .bool(true) {
            result.elements.append(try path(body, closed: true, filled: true, stroke: false, layer: 1))
            result.elements.append(try path(disk, closed: true, filled: true, stroke: false, layer: 1))
        }
        try appendArc(top, rx: rx, ry: ry, start: 0, end: 360, into: &result)
        try appendArc(bottom, rx: rx, ry: ry, start: 0, end: 180, into: &result)
        try appendStroke([P(x: cx-rx, y: y), P(x: cx-rx, y: y+h)], into: &result, layer: 3)
        try appendStroke([P(x: cx+rx, y: y), P(x: cx+rx, y: y+h)], into: &result, layer: 3)
        result.contours += visibleRuns(ellipse(top, rx: rx, ry: ry, start: 0, end: 360), occluders: occluders)
        result.contours.append(ellipse(bottom, rx: rx, ry: ry, start: 0, end: 180))
        return Shape(anchors: ["topLeft": P(x: cx-rx, y: y), "topRight": P(x: cx+rx, y: y), "bottomLeft": P(x: cx-rx, y: y+h), "bottomRight": P(x: cx+rx, y: y+h)])
    }

    private static func cuboid(_ s: [String: RedoCollectionJSONValue], into result: inout Compiled) throws -> Shape {
        let x = try value(s, "x"), y = try value(s, "y"), w = try value(s, "width", positive: true), h = try value(s, "height", positive: true)
        let dx = try value(s, "depthX", positive: true), dy = try value(s, "depthY", positive: true)
        guard y-dy >= 0, x >= 0, x+w+dx <= 1000, y+h <= 1000 else {
            throw fail("长方体投影越界：后顶边 y-depthY=\(y-dy)，最右 x+width+depthX=\(x+w+dx)，正面底边 y+height=\(y+h)；均须在0...1000内，按原图重新测量正面与深度")
        }
        let a = P(x: x, y: y), b = P(x: x+w, y: y), c = P(x: x+w, y: y+h), d = P(x: x, y: y+h)
        let e = P(x: x+dx, y: y-dy), f = P(x: x+w+dx, y: y-dy), g = P(x: x+w+dx, y: y+h-dy)
        let faces = [[a,b,c,d], [a,e,f,b], [b,f,g,c]]
        var anchors = ["topLeft":a,"topRight":b,"bottomLeft":d,"bottomRight":c]
        for face in faces { result.elements.append(try path(face, closed: true, filled: true, stroke: false, layer: 4, white: true)) }
        if s["filled"] == .bool(true) {
            for face in faces { result.elements.append(try path(face, closed: true, filled: true, stroke: false, layer: 5)) }
        }
        if let level = try optionalValue(s, "liquidY") {
            guard level >= y, level <= y+h else { throw fail("长方体液面必须在正面高度内") }
            anchors["liquidLeft"] = P(x:x,y:level); anchors["liquidRight"] = P(x:x+w,y:level)
            if level < y+h {
                let l = P(x:x, y:level), r = P(x:x+w, y:level), back = P(x:x+w+dx, y:level-dy)
                result.elements.append(try path([l,r,c,d], closed: true, filled: true, stroke: false, layer: 5))
                result.elements.append(try path([r,back,g,c], closed: true, filled: true, stroke: false, layer: 5))
                try appendStroke([l,r,back], into: &result)
            }
        }
        // Draw each visible edge once; back/bottom hidden edges never enter the schema.
        try appendStroke([a,e,f,g,c,d,a,b,c], into: &result)
        try appendStroke([b,f], into: &result)
        return Shape(anchors: anchors, occluders: faces)
    }

    private static func combined(_ s: [String: RedoCollectionJSONValue], into result: inout Compiled) throws -> Shape {
        let cx = try value(s, "cx"), cy = try value(s, "cylinderTopY")
        let w = try value(s, "boxWidth", positive: true), h = try value(s, "boxHeight", positive: true)
        let dx = try value(s, "depthX", positive: true), dy = try value(s, "depthY", positive: true)
        let rx = try value(s, "radiusX", positive: true), ry = try value(s, "radiusY", positive: true)
        guard s["cylinderFilled"] == .bool(true) || s["cylinderFilled"] == .bool(false) else { throw fail("组合图必须明确 cylinderFilled") }
        guard s["liquidY"] == nil || s["cylinderFilled"] == .bool(true) else { throw fail("连通容器上部有液体时圆柱必须填充") }
        let x = cx - (w+dx)/2, bottom = cy+dy/2, y = bottom-h
        let footprint = [P(x:x,y:bottom),P(x:x+w,y:bottom),P(x:x+w+dx,y:bottom-dy),P(x:x+dx,y:bottom-dy)]
        guard footprint.allSatisfy({ pow(($0.x-cx)/rx,2) + pow(($0.y-cy)/ry,2) <= 1.000001 }) else { throw fail("长方体接合面超出圆柱顶面") }
        var box = s
        box["x"] = .number(x); box["y"] = .number(y); box["width"] = .number(w); box["height"] = .number(h)
        var boxResult = Compiled()
        let boxShape = try cuboid(box, into: &boxResult)
        var base = s
        base["topY"] = .number(cy); base["height"] = .number(try value(s, "cylinderHeight", positive: true))
        base["filled"] = s["cylinderFilled"]
        let baseShape = try cylinder(base, into: &result, occluders: boxShape.occluders)
        result.elements += boxResult.elements
        result.contours += boxResult.contours
        var anchors: [String:P] = [:]
        for (name,p) in boxShape.anchors { anchors["box"+name.prefix(1).uppercased()+name.dropFirst()] = p }
        for (name,p) in baseShape.anchors { anchors["cylinder"+name.prefix(1).uppercased()+name.dropFirst()] = p }
        return Shape(anchors: anchors)
    }

    private static func stepped(_ s: [String: RedoCollectionJSONValue], into result: inout Compiled) throws -> Shape {
        guard let rawLevels = s["levels"]?.array, (2...10).contains(rawLevels.count),
              let rawIntervals = s["intervals"]?.array, rawIntervals.count == rawLevels.count-1 else { throw fail("阶梯层数或区间数无效") }
        let levels = rawLevels.compactMap(\.number)
        guard levels.count == rawLevels.count, levels.allSatisfy({ $0.isFinite && (0...1000).contains($0) }),
              zip(levels,levels.dropFirst()).allSatisfy({ $0 < $1 }) else { throw fail("levels 必须严格递增") }
        let intervals: [[Double]] = try rawIntervals.map { entry in
            guard let a = entry.array, a.count == 2, let l = a[0].number, let r = a[1].number,
                  l.isFinite, r.isFinite, l >= 0, r <= 1000, l < r else { throw fail("水平区间无效") }
            return [l,r]
        }
        for i in 1..<intervals.count {
            guard max(intervals[i-1][0],intervals[i][0]) < min(intervals[i-1][1],intervals[i][1]) else { throw fail("阶梯相邻层必须连续重叠") }
        }
        var outline = [P(x:intervals[0][0],y:levels[0]),P(x:intervals[0][1],y:levels[0])]
        for i in intervals.indices {
            outline.append(P(x:intervals[i][1],y:levels[i+1]))
            if i+1 < intervals.count { outline.append(P(x:intervals[i+1][1],y:levels[i+1])) }
        }
        outline.append(P(x:intervals.last![0],y:levels.last!))
        for i in intervals.indices.reversed() {
            outline.append(P(x:intervals[i][0],y:levels[i]))
            if i > 0 { outline.append(P(x:intervals[i-1][0],y:levels[i])) }
        }
        outline = deduplicated(outline)
        if s["filled"] == .bool(true) { result.elements.append(try path(outline, closed: true, filled: true, stroke: false, layer: 1)) }
        if let liquid = try optionalValue(s, "liquidY") {
            guard liquid >= levels[0], liquid <= levels.last! else { throw fail("截面液面超出轮廓") }
            if liquid < levels.last! {
                let region = clippedBelow(outline, y:liquid)
                result.elements.append(try path(region, closed: true, filled: true, stroke: false, layer: 2))
                if liquid > levels[0], let i = intervals.indices.first(where: { liquid >= levels[$0] && liquid < levels[$0+1] }) {
                    try appendStroke([P(x:intervals[i][0],y:liquid),P(x:intervals[i][1],y:liquid)], into: &result)
                }
            }
        }
        try appendStroke(outline, closed: true, into: &result)
        var anchors: [String:P] = [:]
        for i in levels.indices {
            let interval = intervals[min(i,intervals.count-1)]
            anchors["level\(i)Left"] = P(x:interval[0],y:levels[i]); anchors["level\(i)Right"] = P(x:interval[1],y:levels[i])
            let above = intervals[max(0,i-1)]
            anchors["level\(i)AboveLeft"] = P(x:above[0],y:levels[i]); anchors["level\(i)AboveRight"] = P(x:above[1],y:levels[i])
            anchors["level\(i)BelowLeft"] = P(x:interval[0],y:levels[i]); anchors["level\(i)BelowRight"] = P(x:interval[1],y:levels[i])
        }
        anchors["topLeft"] = anchors["level0Left"]; anchors["topRight"] = anchors["level0Right"]
        anchors["bottomLeft"] = anchors["level\(levels.count-1)Left"]; anchors["bottomRight"] = anchors["level\(levels.count-1)Right"]
        if let liquid = try optionalValue(s,"liquidY") {
            let i = intervals.indices.first(where: { liquid >= levels[$0] && liquid < levels[$0+1] }) ?? intervals.count-1
            anchors["liquidLeft"] = P(x:intervals[i][0],y:liquid); anchors["liquidRight"] = P(x:intervals[i][1],y:liquid)
        }
        return Shape(anchors:anchors)
    }

    private static func dimension(_ d: [String:RedoCollectionJSONValue], shapes: [String:Shape], into result: inout Compiled) throws {
        try fields(d, allowed: ["shape", "from", "to", "axis", "offset", "label"])
        guard let shapeID = d["shape"]?.string, let shape = shapes[shapeID],
              let from = d["from"]?.string, let to = d["to"]?.string,
              let a = shape.anchors[from], let b = shape.anchors[to], a != b,
              let axis = d["axis"]?.string, ["x","y"].contains(axis), let label = d["label"]?.string else { throw fail("尺寸必须绑定已知形状的两个不同锚点及 axis") }
        let offset = try value(d,"offset")
        guard abs(offset) >= 5 else { throw fail("尺寸外移距离过小") }
        let sign: Double = offset < 0 ? -1 : 1
        let p: P, q: P, text: P
        if axis == "y" {
            guard abs(a.y-b.y) > 1 else { throw fail("竖向尺寸没有高度") }
            let x = (offset > 0 ? max(a.x,b.x) : min(a.x,b.x)) + offset
            p = P(x:x,y:a.y); q = P(x:x,y:b.y); text = P(x:x+sign*15,y:(a.y+b.y)/2)
        } else {
            guard abs(a.x-b.x) > 1 else { throw fail("横向尺寸没有宽度") }
            let y = (offset > 0 ? max(a.y,b.y) : min(a.y,b.y)) + offset
            p = P(x:a.x,y:y); q = P(x:b.x,y:y); text = P(x:(a.x+b.x)/2,y:y+sign*18)
        }
        _ = try checked([p,q])
        // Dimensions are not silhouette evidence and never enter contours.
        let dimensionStart = result.elements.count
        result.elements.append(try path([a,p],closed:false,layer:7)); result.elements.append(try path([b,q],closed:false,layer:7))
        let first = "param_dim_\(result.elements.count)", second = first+"_end"
        for (id,point) in [(first,p),(second,q)] { result.elements.append(.object(["type":.string("point"),"id":.string(id),"label":.string(""),"x":.number(point.x),"y":.number(point.y)])) }
        for (from,to) in [(first,second),(second,first)] { result.elements.append(.object(["type":.string("arrow"),"from":.string(from),"to":.string(to),"layer":.number(7)])) }
        try appendText(text,text:label,into:&result,
                       anchorX: axis == "y" ? (offset > 0 ? "left" : "right") : "middle",
                       anchorY: axis == "x" ? (offset > 0 ? "top" : "bottom") : "middle")
        for index in dimensionStart..<result.elements.count {
            var element = result.elements[index].object!
            element["role"] = .string("dimension")
            result.elements[index] = .object(element)
        }
    }

    private static func deduplicated(_ points: [P]) -> [P] {
        var output: [P] = []
        for p in points where output.last != p { output.append(p) }
        if output.count > 1, output.first == output.last { output.removeLast() }
        return output
    }
    private static func clippedBelow(_ polygon: [P], y: Double) -> [P] {
        var result: [P] = []
        for i in polygon.indices {
            let a = polygon[i], b = polygon[(i+1)%polygon.count]
            if a.y >= y { result.append(a) }
            if (a.y >= y) != (b.y >= y) { result.append(P(x:a.x+(b.x-a.x)*(y-a.y)/(b.y-a.y),y:y)) }
        }
        return deduplicated(result)
    }
    private static func inside(_ point: P, polygon: [P]) -> Bool {
        var inside = false
        for i in polygon.indices {
            let a = polygon[i], b = polygon[(i+1)%polygon.count]
            if (a.y > point.y) != (b.y > point.y), point.x < (b.x-a.x)*(point.y-a.y)/(b.y-a.y)+a.x { inside.toggle() }
        }
        return inside
    }
    private static func visibleRuns(_ points: [P], occluders: [[P]]) -> [[P]] {
        guard !occluders.isEmpty else { return [points] }
        var runs: [[P]] = [], current: [P] = []
        for p in points {
            if occluders.contains(where: { inside(p,polygon:$0) }) {
                if current.count >= 2 { runs.append(current) }; current = []
            } else { current.append(p) }
        }
        if current.count >= 2 { runs.append(current) }
        return runs
    }
}
