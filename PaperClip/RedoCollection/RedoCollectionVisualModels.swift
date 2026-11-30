// Adapted from the local Redo project collection workflow.
import Foundation
import JavaScriptCore

enum RedoCollectionVisualType: String, Codable, Sendable { case geometry, functionPlot, originalImage, group }

struct RedoCollectionPolylineDraft: Equatable {
    private(set) var vertices: [[Double]] = []
    mutating func append(x: Double, y: Double) { guard x.isFinite, y.isFinite else { return }; vertices.append([x, y]) }
    mutating func cancel() { vertices.removeAll() }
    mutating func finish() -> [[Double]]? {
        defer { vertices.removeAll() }
        return vertices.count >= 2 ? vertices : nil
    }
}

struct RedoCollectionDrawingViewport {
    let minX: Double
    let maxY: Double
    let width: Double
    let height: Double
    func userPoint(at point: CGPoint, size: CGSize) -> (Double, Double) {
        (minX + Double(point.x / max(size.width, 1)) * width,
         maxY - Double(point.y / max(size.height, 1)) * height)
    }
    func screenPoint(x: Double, y: Double, size: CGSize) -> CGPoint {
        CGPoint(x: (x - minX) / width * Double(size.width), y: (maxY - y) / height * Double(size.height))
    }
}

struct RedoCollectionVisualAsset: Codable, Equatable, Identifiable {
    static func nextPointLabel(in elements: [RedoCollectionJSONValue]) -> String {
        let used = Set(elements.compactMap { $0["type"]?.string == "point" ? $0["label"]?.string?.uppercased() : nil })
        let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        for cycle in 0...used.count {
            let suffix = cycle == 0 ? "" : String(cycle + 1)
            if let available = letters.lazy.map({ String($0) + suffix }).first(where: { !used.contains($0) }) {
                return available
            }
        }
        return "A\(used.count + 1)"
    }

    var id: String
    var type: RedoCollectionVisualType
    var sourceImagePath: String?
    var schema: [String: RedoCollectionJSONValue]?
    var crop: RedoCollectionRecognizedVisual.Crop?
    var renderedSVG: String?
    var panels: [RedoCollectionVisualAsset]? = nil
    var showsOriginalBackground: Bool? = nil
    var backgroundOpacity: Double? = nil
    var displayMode: String? = nil
    var cleanedImageData: Data? = nil
    var hasReconstruction: Bool { type == .group ? (panels ?? []).contains(where: { $0.hasReconstruction }) : type != .originalImage }
    mutating func updateRenderedSVG(id: String, svg: String) -> Bool {
        if self.id == id {
            guard renderedSVG != svg else { return false }
            renderedSVG = svg
            return true
        }
        guard var children = panels else { return false }
        for index in children.indices {
            if children[index].updateRenderedSVG(id: id, svg: svg) { panels = children; return true }
        }
        return false
    }
    var createdAt: Date = .now
    var updatedAt: Date = .now
}

indirect enum RedoCollectionJSONValue: Codable, Equatable, Sendable {
    case string(String), number(Double), bool(Bool), object([String: RedoCollectionJSONValue]), array([RedoCollectionJSONValue]), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([String: RedoCollectionJSONValue].self) { self = .object(v) }
        else { self = .array(try c.decode([RedoCollectionJSONValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v); case .number(let v): try c.encode(v); case .bool(let v): try c.encode(v)
        case .object(let v): try c.encode(v); case .array(let v): try c.encode(v); case .null: try c.encodeNil()
        }
    }
    var object: [String: RedoCollectionJSONValue]? { if case .object(let v) = self { return v }; return nil }
    var array: [RedoCollectionJSONValue]? { if case .array(let v) = self { return v }; return nil }
    var string: String? { if case .string(let v) = self { return v }; return nil }
    var number: Double? { if case .number(let v) = self { return v }; return nil }
    subscript(_ key: String) -> RedoCollectionJSONValue? { object?[key] }
}

struct RedoCollectionAIRecognition: Decodable {
    var markdown: String
    var visuals: [RedoCollectionRecognizedVisual]

    init(markdown: String, visuals: [RedoCollectionRecognizedVisual] = []) {
        self.markdown = markdown
        self.visuals = visuals
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        markdown = try container.decode(String.self, forKey: .markdown)
        visuals = try container.decodeIfPresent([RedoCollectionRecognizedVisual].self, forKey: .visuals) ?? []
    }

    private enum CodingKeys: String, CodingKey { case markdown, visuals }
}
struct RedoCollectionRecognizedVisual: Decodable {
    var id: String
    var type: String
    var schema: [String: RedoCollectionJSONValue]?
    var crop: Crop?
    var subfigureLabels: [String]? = nil
    struct Crop: Codable, Equatable { var x: Double; var y: Double; var width: Double; var height: Double }
}

struct RedoCollectionDiagramPanel: Decodable {
    let label: String
    let crop: RedoCollectionRecognizedVisual.Crop
}

enum RedoCollectionDiagramLayout {
    static func valid(_ panels: [RedoCollectionDiagramPanel], expectedLabels: [String]) -> Bool {
        guard (1...8).contains(panels.count), Set(panels.map(\.label)).count == panels.count,
              expectedLabels.allSatisfy(panels.map(\.label).contains) else { return false }
        for (i, panel) in panels.enumerated() {
            let c = panel.crop
            guard !panel.label.isEmpty, [c.x,c.y,c.width,c.height].allSatisfy({ $0.isFinite }),
                  c.x >= 0, c.y >= 0, c.width >= 0.03, c.height >= 0.03,
                  c.x + c.width <= 1.000001, c.y + c.height <= 1.000001 else { return false }
            for other in panels.prefix(i) {
                let d = other.crop
                let overlap = max(0, min(c.x+c.width,d.x+d.width)-max(c.x,d.x)) * max(0,min(c.y+c.height,d.y+d.height)-max(c.y,d.y))
                if overlap > min(c.width*c.height,d.width*d.height) * 0.1 { return false }
            }
        }
        return true
    }
}

enum RedoCollectionVisualValidator {
    // New recognition responses use image coordinates. Stored legacy schemas
    // already use Cartesian coordinates and must never be flipped on rendering.
    static func prepareImageGeometry(_ schema: [String: RedoCollectionJSONValue], width: Double, height: Double) throws -> [String: RedoCollectionJSONValue] {
        func invalid(_ message: String) -> NSError {
            NSError(domain: "Redo.Geometry", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        }
        guard schema["coordinateSystem"]?.string == "imageNormalized1000" else {
            throw invalid("图形缺少 imageNormalized1000 坐标声明，无法可靠确定方向。")
        }
        guard width.isFinite, height.isFinite, width > 0, height > 0,
              let elements = schema["elements"]?.array else { throw invalid("图形尺寸或元素无效。") }
        var result = schema
        result["elements"] = .array(try elements.map { value in
            guard var e = value.object else { throw invalid("图形元素无效。") }
            if ["point", "text"].contains(e["type"]?.string ?? "") {
                guard let x = e["x"]?.number, let y = e["y"]?.number,
                      x.isFinite, y.isFinite, (0...1000).contains(x), (0...1000).contains(y) else {
                    throw invalid("图形坐标超出约定的 0–1000 范围。")
                }
                // Uniform scale in physical image space; longest side is 100.
                let scale = 100 / max(width, height)
                e["x"] = .number(x / 1000 * width * scale)
                e["y"] = .number((1000 - y) / 1000 * height * scale)
            }
            if e["type"]?.string == "path" {
                guard let vertices = e["vertices"]?.array, (2...512).contains(vertices.count) else {
                    throw invalid("图形路径必须包含 2–512 个顶点。")
                }
                let scale = 100 / max(width, height)
                e["vertices"] = .array(try vertices.map { vertex in
                    guard let xy = vertex.array, xy.count == 2,
                          let x = xy[0].number, let y = xy[1].number,
                          x.isFinite, y.isFinite, (0...1000).contains(x), (0...1000).contains(y) else {
                        throw invalid("图形路径坐标超出约定的 0–1000 范围。")
                    }
                    return .array([.number(x / 1000 * width * scale), .number((1000 - y) / 1000 * height * scale)])
                })
            }
            for key in ["radius", "radiusX", "radiusY"] {
                if let radius = e[key]?.number {
                    guard radius.isFinite, radius > 0, radius <= 1000 else { throw invalid("图形半径无效。") }
                    e[key] = .number(radius / 1000 * (key == "radiusY" ? height : width) * 100 / max(width, height))
                }
            }
            for key in ["startAngle", "endAngle"] {
                if let angle = e[key]?.number { e[key] = .number(-angle) }
            }
            return .object(e)
        })
        result["coordinateSystem"] = .string("cartesian")
        result["imageBounds"] = .array([.number(0), .number(height * 100 / max(width, height)), .number(width * 100 / max(width, height)), .number(0)])
        return result
    }

    // Required for new model responses only; stored drawings remain compatible.
    static func coverageIssue(_ schema: [String: RedoCollectionJSONValue], expectedLabels: [String]) -> String? {
        if schema["coverage"]?["complete"] == .bool(false) {
            let reason = schema["coverage"]?["reason"]?.string ?? "未能完整还原所有子图或标注"
            return "图形完整性核验未通过：\(reason.prefix(240))"
        }
        guard schema["coverage"]?["complete"] == .bool(true),
              let panels = schema["coverage"]?["panels"]?.array, !panels.isEmpty,
              let elements = schema["elements"]?.array else { return "图形缺少完整性确认，已保留原图。" }
        let labels = panels.compactMap { $0["label"]?.string }
        guard expectedLabels.allSatisfy(labels.contains) else { return "重绘遗漏了原图中的子图，已保留原图。" }
        var used = Set<Int>()
        for panel in panels {
            guard let indices = panel["elementIndices"]?.array, !indices.isEmpty else { return "子图没有对应绘图元素，已保留原图。" }
            var hasShape = false
            for value in indices {
                guard let n = value.number, n.isFinite, n >= 0, n < Double(elements.count), n.rounded() == n else {
                    return "子图元素索引无效，已保留原图。"
                }
                let index = Int(n)
                guard used.insert(index).inserted else { return "子图重复使用绘图元素，已保留原图。" }
                if ["segment", "arrow", "line", "ray", "polygon", "triangle", "quadrilateral", "circle", "arc", "ellipse", "ellipseArc", "path"].contains(elements[index]["type"]?.string ?? ""),
                   !(elements[index]["type"]?.string == "segment" && elements[index]["from"] == elements[index]["to"]) { hasShape = true }
            }
            if !hasShape { return "子图只有文字或辅助点，已保留原图。" }
        }
        return nil
    }

    static func validate(_ visual: RedoCollectionRecognizedVisual) -> RedoCollectionVisualAsset? {
        guard visual.id.range(of: #"^[A-Za-z0-9_-]{1,64}$"#, options: .regularExpression) != nil else { return nil }
        if visual.type == "geometry", let s = visual.schema, s["version"]?.number == 1, s["type"]?.string == "geometry", s["elements"]?.array != nil {
            let normalized = normalizedGeometry(s)
            guard validGeometry(normalized) else { return nil }
            return RedoCollectionVisualAsset(id: visual.id, type: .geometry, schema: normalized)
        }
        if visual.type == "function_plot", let s = visual.schema, s["version"]?.number == 1, s["type"]?.string == "function_plot",
           let xr = s["xRange"]?.array, let yr = s["yRange"]?.array,
           xr.count == 2, yr.count == 2, let x0 = xr[0].number, let x1 = xr[1].number,
           let y0 = yr[0].number, let y1 = yr[1].number, x0.isFinite, x1.isFinite, y0.isFinite, y1.isFinite,
           x0 < x1, y0 < y1, x1 - x0 <= 100_000, y1 - y0 <= 100_000,
           let fs = s["functions"]?.array, !fs.isEmpty,
           fs.allSatisfy({ validExpression($0["expression"]?.string ?? "") }) {
            return RedoCollectionVisualAsset(id: visual.id, type: .functionPlot, schema: s)
        }
        if visual.type == "originalImage", let c = visual.crop, [c.x,c.y,c.width,c.height].allSatisfy({ $0.isFinite }), c.x >= 0, c.y >= 0, c.width > 0, c.height > 0, c.x + c.width <= 1, c.y + c.height <= 1 {
            return RedoCollectionVisualAsset(id: visual.id, type: .originalImage, crop: c)
        }
        return nil
    }
    static func validationIssue(_ visual: RedoCollectionRecognizedVisual) -> String? {
        if validate(visual) != nil { return nil }
        guard visual.id.range(of: #"^[A-Za-z0-9_-]{1,64}$"#, options: .regularExpression) != nil else { return "图形 id 格式无效" }
        guard ["geometry", "function_plot", "originalImage"].contains(visual.type) else { return "不支持的图形 type：\(visual.type)" }
        if visual.type == "originalImage" { return "原图裁剪范围无效" }
        guard let schema = visual.schema else { return "缺少 schema 对象" }
        guard schema["version"]?.number == 1 else { return "schema.version 必须为数字 1" }
        guard schema["type"]?.string == visual.type else { return "schema.type 与图形 type 不一致" }
        if visual.type == "geometry" { return geometryIssue(schema) }
        return "函数坐标范围或表达式未通过校验"
    }

    static func validGeometry(_ schema: [String: RedoCollectionJSONValue]) -> Bool {
        geometryIssue(schema) == nil
    }

    // Accept the observed model spelling only when the vertex is unambiguous.
    // Store the canonical fields so validation and the renderer use the same data.
    private static func normalizedGeometry(_ schema: [String: RedoCollectionJSONValue]) -> [String: RedoCollectionJSONValue] {
        guard let elements = schema["elements"]?.array else { return schema }
        var result = schema
        result["elements"] = .array(elements.map { element in
            guard var e = element.object, e["type"]?.string == "right_angle",
                  let points = e["between"]?.array, points.count == 3,
                  let vertex = e["at"]?.string, points[1].string == vertex,
                  e["a"] == nil, e["vertex"] == nil, e["c"] == nil else { return element }
            e["type"] = .string("rightAngle")
            e["a"] = points[0]
            e["vertex"] = .string(vertex)
            e["c"] = points[2]
            e.removeValue(forKey: "at")
            e.removeValue(forKey: "between")
            return .object(e)
        })
        return result
    }

    private static func geometryIssue(_ schema: [String: RedoCollectionJSONValue]) -> String? {
        let schema = normalizedGeometry(schema)
        guard let elements = schema["elements"]?.array, !elements.isEmpty, elements.count <= 200 else { return "schema.elements 必须包含 1–200 个元素" }
        var pointIDs = Set<String>()
        for (index, e) in elements.enumerated() {
            guard let type = e["type"]?.string else { return "elements[\(index)] 缺少 type" }
            if type == "point" {
                guard let id = e["id"]?.string, !id.isEmpty, pointIDs.insert(id).inserted else { return "elements[\(index)] 点 id 缺失或重复" }
                guard let x = e["x"]?.number, let y = e["y"]?.number, x.isFinite, y.isFinite, abs(x) <= 1000, abs(y) <= 1000 else { return "elements[\(index)] 点坐标必须为有限数字且绝对值不超过 1000" }
            }
        }
        let known: Set<String> = ["point","segment","arrow","line","ray","triangle","quadrilateral","polygon","circle","arc","ellipse","ellipseArc","path","angle","rightAngle","equalLength","parallel","midpoint","text"]
        for (index, e) in elements.enumerated() {
            guard let type = e["type"]?.string, known.contains(type) else { return "elements[\(index)] 使用了不支持的元素 type" }
            if type == "path", let issue = pathIssue(e) { return "elements[\(index)] \(issue)" }
            if type == "text" {
                if let anchor = e["anchorX"], !["left", "middle", "right"].contains(anchor.string ?? "") { return "elements[\(index)] 文字 anchorX 无效" }
                if let anchor = e["anchorY"], !["top", "middle", "bottom"].contains(anchor.string ?? "") { return "elements[\(index)] 文字 anchorY 无效" }
            }
            if type == "rightAngle" {
                guard let a = e["a"]?.string, let vertex = e["vertex"]?.string, let c = e["c"]?.string,
                      Set([a, vertex, c]).count == 3,
                      [a, vertex, c].allSatisfy(pointIDs.contains) else {
                    return "elements[\(index)] 的直角 a/vertex/c 必须引用三个不同的已定义点"
                }
            }
            if ["segment","arrow","line","ray"].contains(type) {
                guard let a = e["from"]?.string, let b = e["to"]?.string, pointIDs.contains(a), pointIDs.contains(b) else { return "elements[\(index)] 的 from/to 必须引用已定义点" }
                // An unlabeled zero-length segment is a harmless model artifact.
                // Retain its slot so coverage indices remain valid; renderer skips it.
                if a == b && (type != "segment" || !(e["label"]?.string ?? "").isEmpty) { return "elements[\(index)] 的线必须引用两个不同的已定义点" }
            }
            if ["triangle","quadrilateral","polygon"].contains(type) {
                guard let points = e["points"]?.array, points.count >= 3, points.allSatisfy({ $0.string.map(pointIDs.contains) ?? false }) else { return "elements[\(index)] 的 points 必须引用至少三个已定义点" }
                let vertices = points.compactMap { id in elements.first { $0["type"]?.string == "point" && $0["id"]?.string == id.string } }
                func cross(_ a: RedoCollectionJSONValue, _ b: RedoCollectionJSONValue, _ c: RedoCollectionJSONValue) -> Double {
                    (b["x"]!.number! - a["x"]!.number!) * (c["y"]!.number! - a["y"]!.number!) - (b["y"]!.number! - a["y"]!.number!) * (c["x"]!.number! - a["x"]!.number!)
                }
                for i in vertices.indices {
                    for j in vertices.indices where j > i + 1 && !(i == 0 && j == vertices.count - 1) {
                        let a = vertices[i], b = vertices[(i + 1) % vertices.count]
                        let c = vertices[j], d = vertices[(j + 1) % vertices.count]
                        if cross(a,b,c) * cross(a,b,d) < 0 && cross(c,d,a) * cross(c,d,b) < 0 {
                            return "elements[\(index)] 多边形边界自交，端点连接可能有误"
                        }
                    }
                }
            }
            if ["ellipse", "ellipseArc"].contains(type) {
                guard let c = e["center"]?.string, pointIDs.contains(c),
                      let rx = e["radiusX"]?.number, let ry = e["radiusY"]?.number,
                      rx.isFinite, ry.isFinite, rx > 0, ry > 0, rx <= 1000, ry <= 1000 else {
                    return "elements[\(index)] 的椭圆圆心或半轴无效"
                }
            }
            if ["arc", "ellipseArc"].contains(type) {
                guard let start = e["startAngle"]?.number, let end = e["endAngle"]?.number,
                      start.isFinite, end.isFinite, abs(start) <= 720, abs(end) <= 720,
                      abs(end - start) > 0, abs(end - start) <= 360 else {
                    return "elements[\(index)] 的弧必须提供有效 startAngle/endAngle（角度）"
                }
            }
            if ["circle","arc"].contains(type) {
                guard let c = e["center"]?.string, pointIDs.contains(c), (e["radius"]?.number ?? 0) > 0 else { return "elements[\(index)] 的圆心引用或半径无效" }
            }
        }
        if let relations = schema["relations"]?.array {
            for (index, r) in relations.enumerated() {
                guard let type = r["type"]?.string, ["equal_length","midpoint","perpendicular","parallel"].contains(type) else { return "relations[\(index)] 使用了不支持的关系 type" }
                if type == "midpoint", let p = r["point"]?.string, !pointIDs.contains(p) { return "relations[\(index)] 的中点引用未定义" }
            }
        }
        return nil
    }

    private static func pathIssue(_ element: RedoCollectionJSONValue) -> String? {
        guard let values = element["vertices"]?.array, (2...512).contains(values.count) else { return "路径必须包含 2–512 个顶点" }
        var vertices: [(Double, Double)] = []
        for value in values {
            guard let xy = value.array, xy.count == 2, let x = xy[0].number, let y = xy[1].number,
                  x.isFinite, y.isFinite, abs(x) <= 1000, abs(y) <= 1000 else { return "路径顶点必须为两个有限坐标且绝对值不超过 1000" }
            // Sampling adjoining arcs may repeat a shared endpoint. Ignore that
            // repetition when checking geometry, without changing stored data.
            if let last = vertices.last, last.0 == x && last.1 == y { continue }
            vertices.append((x, y))
        }
        for key in ["closed", "filled", "stroke"] {
            if let value = element[key], value != .bool(true), value != .bool(false) { return "路径 \(key) 必须为布尔值" }
        }
        if let color = element["fillColor"], color.string?.range(of: #"^#[0-9A-Fa-f]{6}$"#, options: .regularExpression) == nil { return "路径 fillColor 必须为六位十六进制颜色" }
        if let value = element["fillOpacity"] {
            guard let opacity = value.number, opacity.isFinite, (0...1).contains(opacity) else { return "路径 fillOpacity 必须在 0–1 之间" }
        }
        if let value = element["layer"] {
            guard let layer = value.number, layer.isFinite, (1...9).contains(layer), layer.rounded() == layer else { return "路径 layer 必须为 1–9 的整数" }
        }
        guard vertices.count >= 2 else { return "路径至少需要两个不同顶点" }
        guard element["filled"] == .bool(true) else { return nil }
        guard element["closed"] == .bool(true) else { return "填充路径必须闭合" }
        if let first = vertices.first, let last = vertices.last, first.0 == last.0 && first.1 == last.1 { vertices.removeLast() }
        guard vertices.count >= 3 else { return "填充路径至少需要三个不同顶点" }
        func cross(_ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double)) -> Double {
            (b.0-a.0)*(c.1-a.1) - (b.1-a.1)*(c.0-a.0)
        }
        for i in vertices.indices {
            for j in vertices.indices where j > i + 1 && !(i == 0 && j == vertices.count - 1) {
                let a = vertices[i], b = vertices[(i+1) % vertices.count], c = vertices[j], d = vertices[(j+1) % vertices.count]
                if cross(a,b,c) * cross(a,b,d) < 0 && cross(c,d,a) * cross(c,d,b) < 0 { return "填充路径边界自交" }
            }
        }
        let doubleArea = vertices.indices.reduce(0.0) { area, i in
            let a = vertices[i], b = vertices[(i+1) % vertices.count]
            return area + a.0*b.1 - b.0*a.1
        }
        return abs(doubleArea) > 1e-9 ? nil : "填充路径面积无效"
    }
    static func validExpression(_ input: String) -> Bool {
        guard !input.isEmpty, input.count <= 160 else { return false }
        let stripped = input.replacingOccurrences(of: #"\b(sin|cos|tan|asin|acos|atan|sqrt|abs|log|ln|exp|pi)\b"#, with: "", options: .regularExpression)
        guard stripped.range(of: #"^[0-9xXπ\s+*/^().,_-]*$"#, options: .regularExpression) != nil,
              !input.contains("__"), !input.contains(";") else { return false }
        var depth = 0
        for c in input { if c == "(" { depth += 1 }; if c == ")" { depth -= 1; if depth < 0 { return false } } }
        guard depth == 0, let context = JSContext() else { return false }
        context.exception = nil
        let safe = input.replacingOccurrences(of: "π", with: "Math.PI").replacingOccurrences(of: #"\bpi\b"#, with: "Math.PI", options: .regularExpression).replacingOccurrences(of: "^", with: "**")
        _ = context.evaluateScript("new Function('x','return (\(safe));')")
        return context.exception == nil
    }
}


extension RedoCollectionVisualAsset {
    /// Imported schemas are data, never executable expressions without validation.
    func validatedForDisplay(depth: Int = 0) -> Self {
        var copy = self
        copy.sourceImagePath = nil
        if let crop, !crop.isValid { copy.crop = nil }
        if type == .group, depth < 4 {
            copy.panels = panels?.prefix(8).map { $0.validatedForDisplay(depth: depth + 1) }
            return copy
        }
        let kind = type == .geometry ? "geometry" : "function_plot"
        if (type == .geometry || type == .functionPlot),
           let validated = RedoCollectionVisualValidator.validate(RedoCollectionRecognizedVisual(id: id, type: kind, schema: schema, crop: crop)) {
            copy.schema = validated.schema
        } else {
            copy.type = .originalImage
            copy.schema = nil
            copy.panels = nil
        }
        return copy
    }
}

extension RedoCollectionRecognizedVisual.Crop {
    var isValid: Bool {
        [x, y, width, height].allSatisfy(\.isFinite) && x >= 0 && y >= 0 && width > 0 && height > 0
            && x + width <= 1.000001 && y + height <= 1.000001
    }
}
