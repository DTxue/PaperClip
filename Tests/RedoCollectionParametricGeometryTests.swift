// Regression scenarios adapted from the local Redo project.
import Foundation

@main
struct RedoCollectionParametricGeometryTests {
    static func main() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: "Tests/Fixtures/RedoCollection/cylinder-parametric.json"))
        let fixture = try JSONDecoder().decode(RedoCollectionJSONValue.self, from: data)
        let construction = fixture["construction"]!.object!
        let schema = try RedoCollectionParametricGeometry.schema(from: construction, expectedLabels: ["①", "②", "③"])
        let elements = schema["elements"]!.array!
        precondition(elements.count < 200)
        precondition(schema["construction"]?.object == construction)
        precondition(schema["coordinateSystem"]?.string == "imageNormalized1000")
        let coverage = schema["coverage"]!["panels"]!.array!
        let indices = coverage.flatMap { $0["elementIndices"]!.array!.map { Int($0.number!) } }
        precondition(indices == Array(elements.indices), "Coverage must be built from actual emitted elements")
        precondition(elements.filter { $0["type"]?.string == "text" && ["①","②","③"].contains($0["text"]?.string ?? "") }.count == 3)
        let contours = try RedoCollectionParametricGeometry.contours(from: construction)
        precondition(!contours.isEmpty)
        precondition(contours.flatMap { $0 }.allSatisfy { $0.count == 2 && $0.allSatisfy { $0.isFinite && (0...1000).contains($0) } })
        precondition(!contours.flatMap { $0 }.contains { $0[1] == 950 }, "Panel labels are not contour evidence")
        
        func one(_ shape: [String:RedoCollectionJSONValue], dimensions: [RedoCollectionJSONValue] = []) -> [String:RedoCollectionJSONValue] {
            ["version":.number(1), "coordinateSystem":.string("imageNormalized1000"), "complete":.bool(true),
             "panels":.array([.object(["label":.string("panel_1"),"shapes":.array([.object(shape)]),"dimensions":.array(dimensions)])])]
        }
        func rejects(_ construction: [String:RedoCollectionJSONValue], labels: [String] = []) {
            do { _ = try RedoCollectionParametricGeometry.schema(from:construction,expectedLabels:labels); fatalError("Malformed construction accepted") }
            catch let error as NSError { precondition(error.domain == "Redo.RedoCollectionParametricGeometry", error.localizedDescription) }
        }
        let upright: [String:RedoCollectionJSONValue] = ["id":.string("s"),"type":.string("steppedProfile"),"levels":.array([.number(100),.number(400),.number(800)]),"intervals":.array([.array([.number(350),.number(650)]),.array([.number(200),.number(800)])]),"liquidY":.number(300)]
        let step = one(upright)
        let stepContours = try RedoCollectionParametricGeometry.contours(from:step)
        precondition(stepContours.count == 2, "One liquid line and one closed outline")
        for contour in stepContours {
            for (a,b) in zip(contour,contour.dropFirst()) {
                precondition(a[0] == b[0] || a[1] == b[1], "T outline must never replace a corner with a diagonal")
            }
        }
        precondition(stepContours[0] == [[350,300],[650,300]], "Liquid must be horizontal and clipped to the active layer")
        precondition(stepContours[1].contains([800,400]) && stepContours[1].contains([650,400]))
        let dimension: RedoCollectionJSONValue = .object(["shape":.string("s"),"from":.string("liquidRight"),"to":.string("level1Right"),"axis":.string("y"),"offset":.number(30),"label":.string("3")])
        let dimensioned = one(upright,dimensions:[dimension])
        let dimensionedContours = try RedoCollectionParametricGeometry.contours(from:dimensioned)
        precondition(dimensionedContours == stepContours, "Dimensions must not influence contour fitting")
        let ds = try RedoCollectionParametricGeometry.schema(from:dimensioned,expectedLabels:[])
        let dimensionElements = ds["elements"]!.array!.filter { $0["role"]?.string == "dimension" }
        precondition(dimensionElements.filter { $0["type"]?.string == "path" }.count == 2 &&
                     dimensionElements.filter { $0["type"]?.string == "arrow" }.count == 2 &&
                     dimensionElements.filter { $0["type"]?.string == "text" }.count == 1,
                     "Dimension guides, arrows and text must be identifiable as non-shape evidence")
        let dimPoints = ds["elements"]!.array!.filter { ($0["id"]?.string ?? "").hasPrefix("param_dim_") }
        precondition(dimPoints.count == 2 && dimPoints.map { $0["y"]!.number! } == [300,400], "Dimensions must follow liquid and step anchors")
        var neckDimension = dimension.object!
        neckDimension["to"] = .string("level1AboveRight")
        let neckSchema = try RedoCollectionParametricGeometry.schema(from:one(upright,dimensions:[.object(neckDimension)]),expectedLabels:[])
        let neckPoints = neckSchema["elements"]!.array!.filter { ($0["id"]?.string ?? "").hasPrefix("param_dim_") }
        precondition(neckPoints.allSatisfy { $0["x"]?.number == 680 }, "Neck height dimension must stay beside neck, not extend to outer base")
        var changedLabel = dimension.object!; changedLabel["label"] = .string("999")
        let changedLabelContours = try RedoCollectionParametricGeometry.contours(from:one(upright,dimensions:[.object(changedLabel)]))
        precondition(changedLabelContours == stepContours, "Dimension text must never rescale geometry")
        
        var duplicated = dimensioned
        var duplicatePanel = duplicated["panels"]!.array![0].object!
        duplicatePanel["texts"] = .array([.object(["x":.number(800),"y":.number(350),"text":.string("3")])])
        duplicated["panels"] = .array([.object(duplicatePanel)])
        rejects(duplicated)
        
        var inverted = upright
        inverted["intervals"] = .array([.array([.number(200),.number(800)]),.array([.number(350),.number(650)])])
        let invertedContours = try RedoCollectionParametricGeometry.contours(from:one(inverted))
        precondition(invertedContours[0] == [[200,300],[800,300]])
        precondition(invertedContours[1].contains([800,400]) && invertedContours[1].contains([650,400]))
        
        var invalid = construction; invalid["complete"] = .bool(false); rejects(invalid)
        invalid = construction; invalid.removeValue(forKey:"coordinateSystem"); rejects(invalid)
        invalid = construction; invalid["arbitrary"] = .bool(true); rejects(invalid)
        rejects(construction,labels:["④"])
        var panels = construction["panels"]!.array!; var first = panels[0].object!; first["texts"] = .array([]); panels[0] = .object(first)
        invalid = construction; invalid["panels"] = .array(panels); rejects(invalid)
        var bad = upright; bad["levels"] = .array([.number(100),.number(100),.number(800)]); rejects(one(bad))
        bad = upright; bad["intervals"] = .array([.array([.number(100),.number(200)]),.array([.number(300),.number(800)])]); rejects(one(bad))
        bad = upright; bad["liquidY"] = .number(900); rejects(one(bad))
        bad = upright; bad["filled"] = .string("true"); rejects(one(bad))
        bad = upright; bad["filled"] = .bool(true); rejects(one(bad))
        bad = upright; bad["rotation"] = .number(30); rejects(one(bad))
        bad = upright; bad["type"] = .string("custom"); rejects(one(bad))
        var wrongDimension = dimension.object!; wrongDimension["from"] = .string("missing"); rejects(one(upright,dimensions:[.object(wrongDimension)]))
        wrongDimension = dimension.object!; wrongDimension["offset"] = .number(300); rejects(one(upright,dimensions:[.object(wrongDimension)]))
        
        let cylinder: [String:RedoCollectionJSONValue] = ["id":.string("c"),"type":.string("cylinder"),"cx":.number(500),"topY":.number(300),"radiusX":.number(80),"radiusY":.number(120),"height":.number(40),"filled":.bool(true)]
        _ = try RedoCollectionParametricGeometry.schema(from:one(cylinder),expectedLabels:[]) // Axes use different image units; no rx>=ry or height>ry assumption.
        let cylinderContours = try RedoCollectionParametricGeometry.contours(from:one(cylinder))
        precondition(cylinderContours.count == 4)
        precondition(cylinderContours.last!.allSatisfy { $0[1] >= 340-0.00001 }, "Hidden back half of lower ellipse must be absent")
        var invalidCylinder = cylinder; invalidCylinder["radiusX"] = .number(.nan); rejects(one(invalidCylinder))
        invalidCylinder = cylinder; invalidCylinder["topY"] = .number(20); rejects(one(invalidCylinder))
        
        let combo = construction["panels"]!.array![0]["shapes"]!.array![0].object!
        let comboContours = try RedoCollectionParametricGeometry.contours(from:one(combo))
        // The front upper block hides the top ellipse at its middle front. Visible sampled
        // cylinder arcs must not retain points inside that face (x=137.5...227.5,y<627.5).
        let visibleEllipse = comboContours.dropFirst(2).dropLast(4).flatMap { $0 }
        precondition(!visibleEllipse.contains { $0[0] > 137.6 && $0[0] < 227.4 && $0[1] > 535 && $0[1] < 627.4 })
        var invalidCombo = combo; invalidCombo["boxWidth"] = .number(400); rejects(one(invalidCombo))
        invalidCombo = combo; invalidCombo.removeValue(forKey:"cylinderFilled"); rejects(one(invalidCombo))
        invalidCombo = combo; invalidCombo["cylinderFilled"] = .bool(false); rejects(one(invalidCombo))
        
        print("PASS: parameterized construction, topology, liquid and dimension anchors, occlusion, strict validation, coverage")
    }
}
