// Regression scenarios adapted from the local Redo project.
import Foundation

@main
struct RedoCollectionVisualValidationTests {
    static func main() throws {
        let cleaned = RedoCollectionVisualAsset(id: "question_diagram", type: .originalImage, cleanedImageData: Data([1, 2, 3]))
        let cleanedData = try JSONEncoder().encode(cleaned)
        let stored = try JSONDecoder().decode(RedoCollectionVisualAsset.self, from: cleanedData).validatedForDisplay()
        precondition(stored.cleanedImageData == cleaned.cleanedImageData && stored.sourceImagePath == nil)
        let namedPoints: [RedoCollectionJSONValue] = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map {
            .object(["type": .string("point"), "label": .string(String($0))])
        }
        precondition(RedoCollectionVisualAsset.nextPointLabel(in: []) == "A")
        precondition(RedoCollectionVisualAsset.nextPointLabel(in: [namedPoints[0], namedPoints[2]]) == "B")
        precondition(RedoCollectionVisualAsset.nextPointLabel(in: namedPoints) == "A2")

        let capturedCylinder = try JSONDecoder().decode(RedoCollectionJSONValue.self, from: Data(contentsOf: URL(fileURLWithPath: "Tests/Fixtures/RedoCollection/cylinder-response.json")))
        let capturedSchema = try RedoCollectionVisualValidator.prepareImageGeometry(capturedCylinder["schema"]!.object!, width: 900, height: 300)
        let capturedVisual = RedoCollectionRecognizedVisual(id: "cylinder", type: "geometry", schema: capturedSchema)
        precondition(RedoCollectionVisualValidator.validate(capturedVisual) != nil, RedoCollectionVisualValidator.validationIssue(capturedVisual) ?? "Captured cylinder rejected")
        let json = """
        {"version":1,"type":"geometry","elements":[
        {"type":"point","id":"A","x":0,"y":4},
        {"type":"point","id":"B","x":-3,"y":0},
        {"type":"point","id":"C","x":3,"y":0},
        {"type":"point","id":"M","x":0,"y":0},
        {"type":"point","id":"N","x":1.92,"y":1.44},
        {"type":"segment","from":"A","to":"B"},
        {"type":"segment","from":"A","to":"C"},
        {"type":"segment","from":"B","to":"C"},
        {"type":"segment","from":"M","to":"N"},
        {"type":"rightAngle","a":"M","vertex":"N","c":"A"}
        ],"relations":[{"type":"perpendicular","a":"MN","b":"AC"}]}
        """
        let schema = try JSONDecoder().decode([String: RedoCollectionJSONValue].self, from: Data(json.utf8))
        let valid = RedoCollectionRecognizedVisual(id: "manual_diagram", type: "geometry", schema: schema)
        precondition(RedoCollectionVisualValidator.validate(valid)?.type == .geometry)
        precondition(RedoCollectionVisualValidator.validationIssue(valid) == nil)
        let handDrawnJSON = #"{"version":1,"type":"geometry","showAxes":true,"showGrid":true,"xRange":[-5,5],"yRange":[-5,5],"elements":[{"type":"point","id":"A","x":-2,"y":1,"label":"A","filled":false},{"type":"point","id":"B","x":2,"y":-1,"label":"B"},{"type":"segment","from":"A","to":"B","dashed":true},{"type":"circle","center":"A","radius":1},{"type":"text","x":0,"y":2,"text":"标注"},{"type":"path","vertices":[[-2,1],[0,2],[2,-1]],"closed":false,"filled":false,"stroke":true}]}"#
        let handDrawn = try JSONDecoder().decode([String: RedoCollectionJSONValue].self, from: Data(handDrawnJSON.utf8))
        var handDrawnAsset = RedoCollectionVisualAsset(id: "drawing_1", type: .geometry, schema: handDrawn, crop: .init(x: 0.1, y: 0.2, width: 0.6, height: 0.5))
        handDrawnAsset.showsOriginalBackground = true
        handDrawnAsset.backgroundOpacity = 0.45
        handDrawnAsset.displayMode = "drawing"
        precondition(RedoCollectionVisualValidator.validGeometry(handDrawn))
        let roundTripped = try JSONDecoder().decode(RedoCollectionVisualAsset.self, from: JSONEncoder().encode(handDrawnAsset))
        precondition(roundTripped == handDrawnAsset, "hand-drawn geometry must survive storage and reopen")
        print("PASS: manual points, dashed segment, circle, annotation, polyline, axes, ranges and source crop/background preferences survive JSON round-trip")
        var draft = RedoCollectionPolylineDraft()
        draft.append(x: 0, y: 0); draft.append(x: 1, y: 1); draft.append(x: 2, y: 1)
        let first = draft.finish()!
        precondition(first.count == 3 && draft.vertices.isEmpty)
        draft.append(x: -1, y: -1); draft.append(x: -2, y: -1)
        let second = draft.finish()!
        var history = [first, second]
        let undone = history.removeLast()
        precondition(history == [first] && undone == second)
        history.append(undone)
        precondition(history == [first, second])
        draft.append(x: 5, y: 5); precondition(draft.finish() == nil)
        print("PASS: two consecutive polylines remain separate across undo/redo; incomplete path is discarded")
        let viewport = RedoCollectionDrawingViewport(minX: -4, maxY: 9, width: 12, height: 7)
        let size = CGSize(width: 403, height: 260)
        let screen = viewport.screenPoint(x: 2.75, y: -1.5, size: size)
        let user = viewport.userPoint(at: screen, size: size)
        precondition(abs(user.0 - 2.75) < 1e-9 && abs(user.1 + 1.5) < 1e-9)
        print("PASS: non-square drawing viewport screen/math coordinate round-trip")
        func rejects(_ candidate: RedoCollectionRecognizedVisual, containing: String) {
            precondition(RedoCollectionVisualValidator.validate(candidate) == nil)
            let reason = RedoCollectionVisualValidator.validationIssue(candidate) ?? ""
            precondition(reason.contains(containing), reason)
        }
        var candidate = valid
        candidate.schema = nil
        rejects(candidate, containing: "schema")
        candidate = valid
        candidate.schema?["version"] = .string("1")
        rejects(candidate, containing: "version")
        candidate = valid
        candidate.schema?["type"] = .string("triangle")
        rejects(candidate, containing: "type")
        candidate = valid
        candidate.schema?["elements"] = .array([])
        rejects(candidate, containing: "elements")
        candidate = valid
        candidate.schema?["elements"] = .array((schema["elements"]?.array ?? []) + [.object(["type": .string("segment"), "from": .string("M"), "to": .string("missing")])])
        rejects(candidate, containing: "elements[10]")
        candidate = valid
        candidate.schema?["relations"] = .array([.object(["type": .string("unknown")])])
        rejects(candidate, containing: "relations[0]")
        let responseData = try Data(contentsOf: URL(fileURLWithPath: "Tests/Fixtures/RedoCollection/right-angle-response.json"))
        let response = try JSONDecoder().decode(RedoCollectionJSONValue.self, from: responseData)
        let captured = RedoCollectionRecognizedVisual(id: "manual_diagram", type: response["type"]!.string!, schema: response["schema"]!.object)
        guard let reconstructed = RedoCollectionVisualValidator.validate(captured) else {
            print("FAIL: captured response falls back to original image: " + (RedoCollectionVisualValidator.validationIssue(captured) ?? "unknown"))
            exit(1)
        }
        let marker = reconstructed.schema!["elements"]!.array![9]
        precondition(marker["type"]?.string == "rightAngle")
        precondition(marker["a"]?.string == "M")
        precondition(marker["vertex"]?.string == "N")
        precondition(marker["c"]?.string == "C")
        precondition(reconstructed.schema!["elements"]!.array!.prefix(9) == captured.schema!["elements"]!.array!.prefix(9))
        // Malformed aliases must not silently lose or relocate the marker.
        func withMarker(_ marker: [String: RedoCollectionJSONValue]) -> RedoCollectionRecognizedVisual {
            var result = captured
            var elements = result.schema!["elements"]!.array!
            elements[9] = .object(marker)
            result.schema!["elements"] = .array(elements)
            return result
        }
        rejects(withMarker(["type": .string("right_angle"), "at": .string("M"),
            "between": .array([.string("M"), .string("N"), .string("C")])]), containing: "elements[9]")
        rejects(withMarker(["type": .string("right_angle"), "at": .string("N"),
            "between": .array([.string("missing"), .string("N"), .string("C")])]), containing: "直角")
        rejects(withMarker(["type": .string("right_angle"), "at": .string("N"),
            "between": .array([.string("N"), .string("N"), .string("C")])]), containing: "直角")
        rejects(withMarker(["type": .string("rightAngle"), "vertex": .string("N")]), containing: "直角")
        precondition(RedoCollectionVisualValidator.validationIssue(captured) == nil)
        let canonical = RedoCollectionRecognizedVisual(id: captured.id, type: captured.type, schema: reconstructed.schema)
        precondition(RedoCollectionVisualValidator.validate(canonical)?.schema == reconstructed.schema)
        // Captured garden response: empty labels and image-like coordinates without metadata.
        let gardenJSON = """
        {"version":1,"type":"geometry","elements":[
        {"type":"point","id":"Q","label":"","x":572,"y":500},
        {"type":"point","id":"S","label":"","x":926,"y":400},
        {"type":"segment","from":"Q","to":"S"}]}
        """
        let garden = try JSONDecoder().decode([String: RedoCollectionJSONValue].self, from: Data(gardenJSON.utf8))
        do {
            _ = try RedoCollectionVisualValidator.prepareImageGeometry(garden, width: 900, height: 300)
            fatalError("Ambiguous captured coordinates must fall back to original")
        } catch {}
        var imageSchema = garden
        imageSchema["coordinateSystem"] = .string("imageNormalized1000")
        imageSchema["elements"] = .array(imageSchema["elements"]!.array! + [
            .object(["type": .string("text"), "x": .number(572), "y": .number(500), "text": .string("20")])])
        let prepared = try RedoCollectionVisualValidator.prepareImageGeometry(imageSchema, width: 900, height: 300)
        let points = prepared["elements"]!.array!
        precondition(points[1]["y"]!.number! > points[0]["y"]!.number!, "Road must rise to the right")
        precondition(abs(points[0]["x"]!.number! - 57.2) < 0.0001)
        precondition(abs(points[0]["y"]!.number! - 16.6666667) < 0.0001, "Preserve image aspect ratio")
        precondition(points[3]["x"] == points[0]["x"] && points[3]["y"] == points[0]["y"], "Text must follow the same transform")
        precondition(points[0]["label"]?.string == "")
        let preparedVisual = RedoCollectionRecognizedVisual(id: "garden", type: "geometry", schema: prepared)
        precondition(RedoCollectionVisualValidator.validate(preparedVisual)?.schema == prepared, "No second flip during validation")
        do {
            _ = try RedoCollectionVisualValidator.prepareImageGeometry(prepared, width: 900, height: 300)
            fatalError("Must reject double conversion")
        } catch {}
        var invalidImage = imageSchema
        invalidImage["elements"] = .array([.object(["type": .string("point"), "id": .string("A"), "x": .number(1001), "y": .number(10)])])
        do {
            _ = try RedoCollectionVisualValidator.prepareImageGeometry(invalidImage, width: 900, height: 300)
            fatalError("Must reject out-of-range coordinates")
        } catch {}
        let bowtieJSON = """
        {"version":1,"type":"geometry","elements":[
        {"type":"point","id":"E","x":200,"y":180},
        {"type":"point","id":"F","x":260,"y":180},
        {"type":"point","id":"G","x":317,"y":765},
        {"type":"point","id":"H","x":257,"y":765},
        {"type":"polygon","points":["E","F","H","G"],"filled":true}]}
        """
        let bowtie = try JSONDecoder().decode([String: RedoCollectionJSONValue].self, from: Data(bowtieJSON.utf8))
        rejects(RedoCollectionRecognizedVisual(id: "garden", type: "geometry", schema: bowtie), containing: "自交")
        var good = bowtie
        var es = good["elements"]!.array!
        es[4] = .object(["type": .string("polygon"), "points": .array(["E","F","G","H"].map { .string($0) })])
        good["elements"] = .array(es)
        precondition(RedoCollectionVisualValidator.validate(RedoCollectionRecognizedVisual(id: "garden", type: "geometry", schema: good)) != nil)
        let cylinderJSON = """
        {"version":1,"type":"geometry","coordinateSystem":"imageNormalized1000","elements":[
        {"type":"point","id":"O","x":500,"y":500},
        {"type":"ellipseArc","center":"O","radiusX":200,"radiusY":100,"startAngle":0,"endAngle":180}],
        "coverage":{"complete":true,"panels":[{"label":"①","elementIndices":[0,1]}]}}
        """
        let cylinder = try JSONDecoder().decode([String: RedoCollectionJSONValue].self, from: Data(cylinderJSON.utf8))
        precondition(RedoCollectionVisualValidator.coverageIssue(cylinder, expectedLabels: ["①"]) == nil)
        precondition(RedoCollectionVisualValidator.coverageIssue(cylinder, expectedLabels: ["①", "②", "③"]) != nil)
        var missing = cylinder
        missing["coverage"] = .object(["complete": .bool(true), "panels": .array([
            .object(["label": .string("①"), "elementIndices": .array([.number(0)])])])])
        precondition(RedoCollectionVisualValidator.coverageIssue(missing, expectedLabels: ["①"]) != nil, "Point-only panel must fall back")
        missing["coverage"] = nil
        precondition(RedoCollectionVisualValidator.coverageIssue(missing, expectedLabels: []) != nil)
        let cylinderPrepared = try RedoCollectionVisualValidator.prepareImageGeometry(cylinder, width: 900, height: 300)
        let arc = cylinderPrepared["elements"]!.array![1]
        precondition(abs(arc["radiusX"]!.number! - 20) < 0.0001)
        precondition(abs(arc["radiusY"]!.number! - 3.33333333) < 0.0001)
        precondition(arc["endAngle"]!.number == -180)
        precondition(RedoCollectionVisualValidator.validGeometry(cylinderPrepared))
        var invalidArc = cylinderPrepared
        var arcElements = invalidArc["elements"]!.array!
        var badArc = arc.object!
        badArc.removeValue(forKey: "endAngle")
        arcElements[1] = .object(badArc)
        invalidArc["elements"] = .array(arcElements)
        precondition(!RedoCollectionVisualValidator.validGeometry(invalidArc))
        // Parameter templates emit direct paths, without adding one point per sample.
        let pathJSON = """
        {"version":1,"type":"geometry","coordinateSystem":"imageNormalized1000","elements":[
        {"type":"path","vertices":[[200,100],[800,100],[800,900],[200,900]],"closed":true,"filled":true,"stroke":false,"fillColor":"#FFFFFF","fillOpacity":1,"layer":6}],
        "coverage":{"complete":true,"panels":[{"label":"①","elementIndices":[0]}]}}
        """
        let pathSchema = try JSONDecoder().decode([String: RedoCollectionJSONValue].self, from: Data(pathJSON.utf8))
        let preparedPath = try RedoCollectionVisualValidator.prepareImageGeometry(pathSchema, width: 900, height: 300)
        precondition(RedoCollectionVisualValidator.coverageIssue(preparedPath, expectedLabels: ["①"]) == nil)
        precondition(RedoCollectionVisualValidator.validGeometry(preparedPath))
        let pathVertices = preparedPath["elements"]!.array![0]["vertices"]!.array!
        precondition(abs(pathVertices[0].array![0].number! - 20) < 1e-9)
        precondition(abs(pathVertices[0].array![1].number! - 30) < 1e-9)
        precondition(abs(pathVertices[2].array![1].number! - 3.333333333) < 1e-8, "Paths need the same aspect and vertical transform as points")
        precondition(preparedPath["elements"]!.array![0]["fillColor"] == .string("#FFFFFF"))
        func pathChanging(_ field: String, _ value: RedoCollectionJSONValue) -> RedoCollectionRecognizedVisual {
            var schema = preparedPath
            var element = schema["elements"]!.array![0].object!
            element[field] = value
            schema["elements"] = .array([.object(element)])
            return RedoCollectionRecognizedVisual(id: "template", type: "geometry", schema: schema)
        }
        rejects(pathChanging("vertices", .array([.array([.number(0), .number(1)])])), containing: "顶点")
        rejects(pathChanging("vertices", .array(Array(repeating: .array([.number(0), .number(1)]), count: 513))), containing: "顶点")
        rejects(pathChanging("vertices", .array([.array([.number(0), .number(1)]), .array([.number(.infinity), .number(2)])])), containing: "有限")
        rejects(pathChanging("vertices", .array([.array([.number(0), .number(1)]), .array([.number(1001), .number(2)])])), containing: "有限")
        rejects(pathChanging("vertices", .array([.array([.number(0), .number(1)]), .array([.number(2), .number(2), .number(3)])])), containing: "有限")
        rejects(pathChanging("closed", .bool(false)), containing: "闭合")
        rejects(pathChanging("stroke", .string("false")), containing: "布尔")
        rejects(pathChanging("fillColor", .string("url(https://example.com/image)")), containing: "fillColor")
        rejects(pathChanging("fillOpacity", .number(1.01)), containing: "fillOpacity")
        rejects(pathChanging("fillOpacity", .number(.nan)), containing: "fillOpacity")
        rejects(pathChanging("layer", .number(1.5)), containing: "layer")
        let crossedPath: RedoCollectionJSONValue = .array([[0.0,0],[10,10],[0,10],[10,0]].map { .array($0.map { .number($0) }) })
        rejects(pathChanging("vertices", crossedPath), containing: "自交")
        let flatPath: RedoCollectionJSONValue = .array([[0.0,0],[10,0],[20,0]].map { .array($0.map { .number($0) }) })
        rejects(pathChanging("vertices", flatPath), containing: "面积")
        let closedVertices = preparedPath["elements"]!.array![0]["vertices"]!.array! + [pathVertices[0]]
        precondition(RedoCollectionVisualValidator.validate(pathChanging("vertices", .array(closedVertices))) != nil, "An explicitly repeated closing vertex is valid")
        var anchoredText = valid
        anchoredText.schema?["elements"] = .array([.object(["type": .string("text"), "x": .number(20), "y": .number(30), "text": .string("12 cm"), "anchorX": .string("left"), "anchorY": .string("top")])])
        precondition(RedoCollectionVisualValidator.validate(anchoredText) != nil)
        var badText = anchoredText.schema!["elements"]!.array![0].object!
        badText["anchorX"] = .string("center")
        anchoredText.schema?["elements"] = .array([.object(badText)])
        rejects(anchoredText, containing: "anchorX")
        badText["anchorX"] = .string("right"); badText["anchorY"] = .number(0)
        anchoredText.schema?["elements"] = .array([.object(badText)])
        rejects(anchoredText, containing: "anchorY")
        var badImagePath = pathSchema
        var badImageElement = badImagePath["elements"]!.array![0].object!
        badImageElement["vertices"] = .array([.array([.number(-1), .number(0)]), .array([.number(100), .number(100)])])
        badImagePath["elements"] = .array([.object(badImageElement)])
        do {
            _ = try RedoCollectionVisualValidator.prepareImageGeometry(badImagePath, width: 900, height: 300)
            fatalError("Must reject image path coordinates outside 0–1000")
        } catch {}
        print("PASS: parameterized paths preserve image scale, direction and coverage; malformed coordinates/styles, crossing fills and open fills rejected")
        print("PASS: ellipse scale/direction; missing subfigures, point-only panels and ambiguous arcs rejected")
        print("PASS: captured crossed road rejected; correctly ordered road accepted")
        print("PASS: captured ambiguous response rejected; orientation, aspect ratio, text and single conversion verified")
        print("PASS: malformed markers rejected; canonical schema is stable")
        print("PASS: captured response reconstructs with renderer-compatible right-angle marker")
        print("PASS: triangle reconstruction schema accepted; six invalid schemas report specific failures")
        
        var unsafe = RedoCollectionVisualAsset(id: "injected", type: .functionPlot, schema: ["version":.number(1), "type":.string("function_plot"), "xRange":.array([.number(-1),.number(1)]), "yRange":.array([.number(-1),.number(1)]), "functions":.array([.object(["expression":.string("x;fetch('secret')")])])])
        precondition(unsafe.validatedForDisplay().type == .originalImage)
        precondition(!RedoCollectionRecognizedVisual.Crop(x: -1, y: 0, width: 1, height: 1).isValid)
        unsafe.crop = .init(x: -1, y: 0, width: 1, height: 1)
        precondition(unsafe.validatedForDisplay().crop == nil)
        let legitimate = RedoCollectionVisualAsset(id: "plot", type: .functionPlot, schema: ["version":.number(1), "type":.string("function_plot"), "xRange":.array([.number(-1),.number(1)]), "yRange":.array([.number(-1),.number(1)]), "functions":.array([.object(["expression":.string("x^2")])])])
        precondition(legitimate.validatedForDisplay().type == .functionPlot)
    }
}
