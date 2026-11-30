// Adapted from the local Redo project collection workflow.
import Foundation
#if canImport(UIKit)
import UIKit
#endif
#if canImport(Vision)
import Vision
import CoreGraphics
#endif

/// Refines an already recognised construction against the source pixels. This is
/// deliberately local: it cannot invent a shape, a connection, or a dimension.
enum RedoCollectionDiagramGeometryFitter {
    struct Result: Sendable {
        let construction: [String: RedoCollectionJSONValue]
        let summary: String
        var validationIssue: String? = nil
        var dimensionMeasurements: [[String:RedoCollectionJSONValue]] = []
    }

    #if canImport(UIKit)
    /// UIImage drawing handles EXIF orientation and composites transparency on
    /// white before measurement. Bitmap work and fitting run off the main actor.
    static func fit(construction: [String: RedoCollectionJSONValue], image: UIImage) async -> Result {
        await Task.detached(priority: .userInitiated) {
            guard image.size.width > 0, image.size.height > 0 else {
                return Result(construction: construction, summary: "像素拟合未调整：图片尺寸无效。")
            }
            let scale = min(1, 600 / max(image.size.width, image.size.height))
            let width = max(1, Int((image.size.width * scale).rounded()))
            let height = max(1, Int((image.size.height * scale).rounded()))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            format.preferredRange = .standard
            let bitmap = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            guard let cgImage = bitmap.cgImage else {
                return Result(construction: construction, summary: "像素拟合未调整：无法读取图片。")
            }
            var pixels = [UInt8](repeating: 255, count: width * height)
            let converted = pixels.withUnsafeMutableBytes { bytes -> Bool in
                guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            guard converted else {
                return Result(construction: construction, summary: "像素拟合未调整：无法读取灰度。")
            }
            let hasDimensions = (construction["panels"]?.array ?? []).contains { !($0["dimensions"]?.array ?? []).isEmpty }
            let numbers = hasDimensions ? recognizeNumbers(cgImage) : []
            let shaded = restorePartialFill(construction,grayscale:pixels,width:width,height:height)
            let evidence = locateDimensionEndpoints(shaded, numbers:numbers, grayscale:pixels, width:width, height:height)
            let measured = evidence.construction
            var fitted = fit(construction: measured, grayscale: pixels, width: width, height: height)
            if evidenceIssue(construction:fitted.construction,grayscale:pixels,width:width,height:height) != nil {
                fitted = fit(construction:measured,grayscale:pixels,width:width,height:height,maxDisplacement:120)
            }
            fitted.validationIssue = evidenceIssue(construction:fitted.construction,grayscale:pixels,width:width,height:height)
            return Result(construction:fitted.construction,summary:fitted.summary + (shaded != construction ? " 已依据原图分界线与明暗差恢复局部阴影。" : "") + " 独立数字定位 \(numbers.count) 个，尺寸界线核验 \(evidence.measurements.count) 组。",validationIssue:fitted.validationIssue,dimensionMeasurements:evidence.measurements)
        }.value
    }
    #endif

    #if canImport(Vision)
    // Isolate connected ink before OCR: a dimension arrow is not part of its digit.
    // The fast recognizer is sufficient for isolated printed numerals and avoids
    // loading the large language model for dozens of overlapping image tiles.
    static func recognizeNumbers(_ image: CGImage) -> [SourceNumber] {
        let width=image.width, height=image.height
        var pixels=[UInt8](repeating:255,count:width*height)
        pixels.withUnsafeMutableBytes { bytes in
            let context=CGContext(data:bytes.baseAddress,width:width,height:height,bitsPerComponent:8,bytesPerRow:width,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0)!
            context.draw(image,in:CGRect(x:0,y:0,width:width,height:height))
        }
        let threshold=inkThreshold(pixels)
        var visited=[Bool](repeating:false,count:pixels.count), result:[SourceNumber]=[]
        for y in 0..<height { for x in (width*3/5)..<width {
            let index=y*width+x
            guard !visited[index],pixels[index]<threshold else {continue}
            var queue=[index], cursor=0, minX=x,maxX=x,minY=y,maxY=y
            visited[index]=true
            while cursor<queue.count {
                let i=queue[cursor];cursor += 1
                let a=i%width,b=i/width
                minX=min(minX,a);maxX=max(maxX,a);minY=min(minY,b);maxY=max(maxY,b)
                for (c,d) in [(a-1,b),(a+1,b),(a,b-1),(a,b+1)] where c>=0 && c<width && d>=0 && d<height {
                    let next=d*width+c
                    if !visited[next] && pixels[next]<threshold {visited[next]=true;queue.append(next)}
                }
            }
            let w=maxX-minX+1,h=maxY-minY+1
            guard queue.count>=8,w>=4,h>=8,Double(w)<Double(width)*0.16,Double(h)<Double(height)*0.17,
                  Double(w)/Double(h)>0.25,Double(w)/Double(h)<1.1 else {continue}
            let pad=4, scale=6, cropWidth=(w+pad*2)*scale,cropHeight=(h+pad*2)*scale
            guard let crop=image.cropping(to:CGRect(x:minX,y:minY,width:w,height:h)),
                  let context=CGContext(data:nil,width:cropWidth,height:cropHeight,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0) else {continue}
            context.setFillColor(gray:1,alpha:1);context.fill(CGRect(x:0,y:0,width:cropWidth,height:cropHeight))
            context.interpolationQuality = .high
            context.draw(crop,in:CGRect(x:pad*scale,y:pad*scale,width:w*scale,height:h*scale))
            guard let scaled=context.makeImage() else {continue}
            let request=VNRecognizeTextRequest();request.recognitionLevel = .fast
            request.usesLanguageCorrection=false;request.minimumTextHeight=0.02;request.recognitionLanguages=["en-US"]
            guard (try? VNImageRequestHandler(cgImage:scaled).perform([request])) != nil else {continue}
            for observation in request.results ?? [] {
                guard let text=observation.topCandidates(1).first,text.confidence>=0.8,
                      text.string.range(of:"^[0-9]$",options:.regularExpression) != nil else {continue}
                result.append(SourceNumber(text:text.string,x:Double(minX+maxX)/2/Double(width)*1000,y:Double(minY+maxY)/2/Double(height)*1000,width:Double(w)/Double(width)*1000,height:Double(h)/Double(height)*1000))
            }
        } }
        return result
    }
    #endif

    /// Foundation-only entry point also used by regression tests. Coordinates
    /// remain normalised to the original image; resizing changes only sampling.
    static func fit(construction: [String: RedoCollectionJSONValue], grayscale: [UInt8], width: Int, height: Int, maxDisplacement: Double = 20) -> Result {
        func unchanged(_ reason: String) -> Result {
            Result(construction: construction, summary: "像素拟合未调整：" + reason)
        }
        guard width >= 24, height >= 24, width <= 4096, height <= 4096,
              grayscale.count == width * height else { return unchanged("图片尺寸或像素数据无效。") }
        guard let originalContours = try? RedoCollectionParametricGeometry.contours(from: construction), !originalContours.isEmpty else {
            return unchanged("参数结构未通过校验。")
        }
        let pixels: [UInt8], w: Int, h: Int
        if max(width, height) > 600 {
            let scale = 600.0 / Double(max(width, height))
            w = max(24, Int((Double(width) * scale).rounded()))
            h = max(24, Int((Double(height) * scale).rounded()))
            pixels = downsample(grayscale, width: width, height: height, toWidth: w, toHeight: h)
        } else { pixels = grayscale; w = width; h = height }
        guard let darkest = pixels.min(), let lightest = pixels.max(), Int(lightest) - Int(darkest) >= 35 else {
            return unchanged("对比度不足，保留识别参数。")
        }
        let masks = evidenceMasks(construction: construction, width: w, height: h)
        guard let field = EdgeField(pixels: pixels, width: w, height: h,
                                   edgeExclusion: masks.edges, measurementMask: masks.text) else {
            return unchanged("没有足够清晰的轮廓边缘，保留识别参数。")
        }
        let parameters = adjustableParameters(construction, range: maxDisplacement)
        guard !parameters.isEmpty, parameters.count <= 120 else { return unchanged("没有适合局部拟合的参数。") }
        guard let initial = field.measure(originalContours), initial.samples >= 40,
              initial.nearFraction >= 0.45, initial.meanDistance < field.cap * 0.8 else {
            return unchanged("初始轮廓附近的边缘证据不足，保留识别参数。")
        }
        if initial.supportFraction >= 0.9 && initial.meanDistance <= 0.65 {
            return unchanged(String(format: "轮廓已对齐（平均边缘距离 %.2f 像素）。", initial.meanDistance))
        }

        var best = construction
        var bestContours = originalContours
        var bestMeasurement = initial
        var bestObjective = initial.loss
        var values = parameters.map(\.initial)
        var evaluations = 0
        // Coarse-to-fine coordinate descent is bounded in both displacement and
        // work. Every candidate is compiled, preserving topology and bounds.
        for step in (maxDisplacement > 20 ? [40.0,20.0,10.0,5.0,2.0,1.0] : [10.0,5.0,2.0,1.0]) {
            for _ in 0..<2 {
                var changed = false
                for (index, parameter) in parameters.enumerated() {
                    if evaluations >= 1200 { break }
                    var selected: ([String: RedoCollectionJSONValue], Measurement, Double, Double, [[[Double]]])?
                    for direction in [-1.0, 1.0] {
                        let next = values[index] + step * direction
                        guard abs(next - parameter.initial) <= parameter.range + 0.0001 else { continue }
                        let candidate = setting(next, for: parameter, in: best)
                        evaluations += 1
                        guard preservesStepStructure(candidate, original: construction),
                              let contours = try? RedoCollectionParametricGeometry.contours(from: candidate), contours.count == originalContours.count,
                              let measured = field.measure(contours), measured.samples >= initial.samples * 4 / 5 else { continue }
                        // A lower average can otherwise be obtained by changing
                        // the relative lengths of well-supported and missing
                        // edges. Require evidence for the stroke that actually
                        // moves, independently of the rest of the drawing.
                        guard let moved = field.measure(contours, movingFrom: bestContours), moved.samples >= 4,
                              moved.nearFraction >= 0.45, moved.meanDistance < field.cap * 0.8 else { continue }
                        var candidateValues = values
                        candidateValues[index] = next
                        let prior = zip(candidateValues, parameters).reduce(0.0) { total, pair in
                            total + pow((pair.0 - pair.1.initial) / pair.1.range, 2)
                        } / Double(parameters.count)
                        let objective = measured.loss + 0.2 * prior
                        if objective + 0.005 < (selected?.2 ?? bestObjective) {
                            selected = (candidate, measured, objective, next, contours)
                        }
                    }
                    if let selected {
                        best = selected.0
                        bestMeasurement = selected.1
                        bestObjective = selected.2
                        values[index] = selected.3
                        bestContours = selected.4
                        changed = true
                    }
                }
                if !changed || evaluations >= 1200 { break }
            }
            if evaluations >= 1200 { break }
        }
        let gain = initial.loss - bestMeasurement.loss
        guard best != construction, gain >= max(0.05, initial.loss * 0.05),
              initial.meanDistance - bestMeasurement.meanDistance >= 0.12,
              bestMeasurement.supportFraction >= 0.65,
              bestMeasurement.supportFraction >= initial.supportFraction - 0.02 else {
            return unchanged(String(format: "改善或边缘支持不足（平均距离 %.2f → %.2f 像素），保留识别参数。", initial.meanDistance, bestMeasurement.meanDistance))
        }
        let changedCount = zip(values, parameters).filter { abs($0.0 - $0.1.initial) > 0.01 }.count
        return Result(construction: best, summary: String(format:
            "像素拟合已校正 %d 个参数：平均边缘距离 %.2f → %.2f 像素，轮廓支持率 %.0f%% → %.0f%%（采样图 %d×%d）。",
            changedCount, initial.meanDistance, bestMeasurement.meanDistance,
            initial.supportFraction * 100, bestMeasurement.supportFraction * 100, w, h))
    }

    private static func inkThreshold(_ pixels:[UInt8]) -> UInt8 {
        guard !pixels.isEmpty else {return 100}
        var histogram=[Int](repeating:0,count:256)
        for p in pixels {histogram[Int(p)] += 1}
        var count=0
        for i in histogram.indices {count += histogram[i];if count>=pixels.count*85/100 {return UInt8(max(40,min(180,Double(i)*0.65)))}}
        return 100
    }

    // A missing partial fill is recoverable only when the source has a long
    // internal horizontal boundary and a sustained darker region beneath it.
    // This is shading evidence, not an inference that the subject is a liquid.
    static func restorePartialFill(_ input:[String:RedoCollectionJSONValue],grayscale:[UInt8],width:Int,height:Int) -> [String:RedoCollectionJSONValue] {
        guard width>=24,height>=40,grayscale.count == width*height,var panels=input["panels"]?.array else {return input}
        var result=input
        let threshold=inkThreshold(grayscale)
        for pi in panels.indices {
            guard var panel=panels[pi].object,var shapes=panel["shapes"]?.array else {continue}
            for si in shapes.indices {
                guard var shape=shapes[si].object,shape["liquidY"] == nil,shape["filled"] != .bool(true) else {continue}
                let levels:[Double],bands:[[Double]]
                switch shape["type"]?.string {
                case "steppedProfile":
                    guard let ys=shape["levels"]?.array?.compactMap(\.number),let xs=shape["intervals"]?.array?.compactMap({$0.array?.compactMap(\.number)}),!xs.isEmpty else {continue}
                    levels=ys;bands=xs
                case "cuboid":
                    guard let x=shape["x"]?.number,let y=shape["y"]?.number,let w=shape["width"]?.number,let h=shape["height"]?.number else {continue}
                    levels=[y,y+h];bands=[[x,x+w]]
                case "cylinderCuboid":
                    guard shape["cylinderFilled"] == .bool(true),let cx=shape["cx"]?.number,let cy=shape["cylinderTopY"]?.number,
                          let w=shape["boxWidth"]?.number,let h=shape["boxHeight"]?.number,let dx=shape["depthX"]?.number,let dy=shape["depthY"]?.number else {continue}
                    let x=cx-(w+dx)/2,bottom=cy+dy/2
                    levels=[bottom-h,bottom];bands=[[x,x+w]]
                default:continue
                }
                guard let top=levels.first,let bottom=levels.last else {continue}
                let l=bands.map{$0[0]}.max()!,r=bands.map{$0[1]}.min()!
                let x0=max(0,Int((l+(r-l)*0.2)/1000*Double(width))),x1=min(width-1,Int((r-(r-l)*0.2)/1000*Double(width)))
                let y0=max(14,Int(top/1000*Double(height))+14),y1=min(height-26,Int(bottom/1000*Double(height))-26)
                guard x1-x0>=12,y1>y0 else {continue}
                func mean(_ a:Int,_ b:Int)->Double {
                    var sum=0
                    for y in a...b {for x in x0...x1 {sum += Int(grayscale[y*width+x])}}
                    return Double(sum)/Double((b-a+1)*(x1-x0+1))
                }
                var candidates:[(row:Int,score:Double)]=[]
                for y in y0...y1 {
                    let above=mean(y-12,y-5),below=mean(y+5,y+12),far=mean(y+18,y+25)
                    guard above-below>=18,above-far>=15 else {continue}
                    let support=(x0...x1).filter{grayscale[y*width+$0]<threshold}.count
                    guard Double(support)/Double(x1-x0+1)>=0.7 else {continue}
                    candidates.append((y,255-mean(y,y)+(above-below)*0.2))
                }
                guard let best=candidates.max(by:{$0.score<$1.score}),!candidates.contains(where:{abs($0.row-best.row)>12 && $0.score>best.score*0.9}) else {continue}
                let edgeRow=candidates.filter{abs($0.row-best.row)<=8}.map(\.row).min() ?? best.row
                let measured=Double(edgeRow)/Double(height)*1000
                let matchingLevel=levels.indices.dropFirst().dropLast().first { index in
                    bands[index-1] == bands[index] && abs(levels[index]-measured)<=20
                }
                shape.removeValue(forKey:"filled");shape["liquidY"] = .number(matchingLevel.map{levels[$0]} ?? measured)
                shapes[si] = .object(shape)
            }
            panel["shapes"] = .array(shapes);panels[pi] = .object(panel)
        }
        result["panels"] = .array(panels)
        return result
    }

    struct DimensionEvidence {
        var construction:[String:RedoCollectionJSONValue]
        var measurements:[[String:RedoCollectionJSONValue]]
    }

    // Locate the two horizontal extension lines around the isolated source digit.
    // Their measured rows, not the numeric value or a model's interpretation of
    // the liquid, determine which pair of shape anchors the dimension refers to.
    static func locateDimensionEndpoints(_ input:[String:RedoCollectionJSONValue], numbers:[SourceNumber], grayscale:[UInt8], width:Int,height:Int) -> DimensionEvidence {
        var result=DimensionEvidence(construction:input,measurements:[])
        guard width>0,height>0,grayscale.count == width*height,
              var panels=input["panels"]?.array,panels.count == 1,
              var panel=panels[0].object,let shapes=panel["shapes"]?.array,
              var dimensions=panel["dimensions"]?.array else {return result}
        let threshold=inkThreshold(grayscale)
        for i in dimensions.indices {
            guard var dimension=dimensions[i].object,dimension["axis"]?.string == "y",
                  let label=dimension["label"]?.string,
                  let shape=shapes.first(where:{$0["id"] == dimension["shape"]}),shape["type"]?.string == "steppedProfile",
                  let levels=shape["levels"]?.array?.compactMap(\.number),
                  let bands=shape["intervals"]?.array?.compactMap({$0.array?.compactMap(\.number)}),bands.count+1 == levels.count else {continue}
            let candidates=numbers.filter{$0.text == label && $0.width>0 && $0.height>0 && $0.y>(levels.first ?? 0) && $0.y<(levels.last ?? 1000)}
            guard candidates.count == 1,let n=candidates.first else {continue}
            let boundaries=Array(Set(levels + (shape["liquidY"]?.number.map{[$0]} ?? []))).sorted()
            let left=max(0,Int((n.x-n.width*0.8)/1000*Double(width)))
            let right=min(width-1,Int((n.x+n.width*0.6)/1000*Double(width)))
            guard right-left>=6 else {continue}
            var lines:[(anchor:Double, measured:Double)]=[]
            for boundary in boundaries where abs(boundary-n.y)>n.height*0.45 {
                let center=Int(boundary/1000*Double(height)),radius=max(2,Int(Double(height)*0.018))
                var bestRow:Int?,bestCount=0
                for row in max(0,center-radius)...min(height-1,center+radius) {
                    let normalized=Double(row)/Double(height)*1000
                    guard normalized<n.y-n.height/2-2 || normalized>n.y+n.height/2+2 else {continue}
                    var count=0
                    for column in left...right {if grayscale[row*width+column]<threshold {count += 1}}
                    if count>bestCount {bestCount=count;bestRow=row}
                }
                if let row=bestRow,Double(bestCount)/Double(right-left+1)>=0.65 {
                    lines.append((boundary,Double(row)/Double(height)*1000))
                }
            }
            guard let top=lines.filter({$0.measured<n.y}).max(by:{$0.measured<$1.measured}),
                  let bottom=lines.filter({$0.measured>n.y}).min(by:{$0.measured<$1.measured}) else {continue}
            func anchor(_ y:Double,upper:Bool)->(String,Double)? {
                if shape["liquidY"]?.number == y {
                    let band=levels.indices.dropLast().first(where:{y>=levels[$0] && y<levels[$0+1]}) ?? bands.count-1
                    return ("liquidRight",bands[band][1])
                }
                guard let index=levels.firstIndex(of:y) else{return nil}
                let band=upper ? min(index,bands.count-1) : max(0,index-1)
                return ("level\(index)\(upper ? "Below" : "Above")Right",bands[band][1])
            }
            guard let a=anchor(top.anchor,upper:true),let b=anchor(bottom.anchor,upper:false) else {continue}
            let offset=n.x-max(15,n.width*0.25)-max(a.1,b.1)
            guard offset>=5,offset<=200 else {continue}
            dimension["from"] = .string(a.0);dimension["to"] = .string(b.0);dimension["offset"] = .number(offset)
            dimensions[i] = .object(dimension)
            result.measurements.append(["label":.string(label),"sourceTopY":.number(top.measured),"sourceBottomY":.number(bottom.measured),"sourceLabelX":.number(n.x),"sourceLabelY":.number(n.y),"from":.string(a.0),"to":.string(b.0),"method":.string("isolatedDigitAndExtensionLines")])
        }
        panel["dimensions"] = .array(dimensions);panels[0] = .object(panel)
        result.construction["panels"] = .array(panels)
        return result
    }

    struct SourceNumber {
        let text: String
        let x: Double
        let y: Double
        var width: Double = 0
        var height: Double = 0
    }

    // A measured number constrains a dimension's midpoint, not its numeric length.
    // Only an unambiguous adjacent interval with strong centre agreement is repaired.
    static func bindDimensions(_ input: [String:RedoCollectionJSONValue], numbers: [SourceNumber]) -> [String:RedoCollectionJSONValue] {
        var result=input
        guard var panels=input["panels"]?.array, panels.count == 1,
              var panel=panels[0].object, let shapes=panel["shapes"]?.array,
              var dimensions=panel["dimensions"]?.array else { return input }
        for i in dimensions.indices {
            guard var d=dimensions[i].object, d["axis"]?.string == "y", let label=d["label"]?.string,
                  let shape=shapes.first(where:{$0["id"] == d["shape"]}), shape["type"]?.string == "steppedProfile",
                  let levels=shape["levels"]?.array?.compactMap(\.number),
                  let bands=shape["intervals"]?.array?.compactMap({$0.array?.compactMap(\.number)}), bands.count+1 == levels.count else {continue}
            let matches=numbers.filter{$0.text == label}
            guard let n=matches.first, matches.allSatisfy({abs($0.y-n.y)<25 && abs($0.x-n.x)<40}) else {continue}
            var boundaries=levels
            if let liquid=shape["liquidY"]?.number {boundaries.append(liquid)}
            boundaries=Array(Set(boundaries)).sorted()
            let pairs=zip(boundaries,boundaries.dropFirst()).filter { abs(($0+$1)/2-n.y)<35 }
            guard pairs.count == 1, let pair=pairs.first else {continue}
            func anchor(_ y:Double, upper:Bool)->(String,Double)? {
                if shape["liquidY"]?.number == y {
                    let band=levels.indices.dropLast().first(where:{y>=levels[$0] && y<levels[$0+1]}) ?? bands.count-1
                    return ("liquidRight",bands[band][1])
                }
                guard let index=levels.firstIndex(of:y) else{return nil}
                let band=upper ? min(index,bands.count-1) : max(0,index-1)
                return ("level\(index)\(upper ? "Below" : "Above")Right",bands[band][1])
            }
            guard let a=anchor(pair.0,upper:true), let b=anchor(pair.1,upper:false) else {continue}
            let offset=n.x-30-max(a.1,b.1)
            guard offset>=8 && offset<=200 else {continue}
            d["from"] = .string(a.0);d["to"] = .string(b.0);d["offset"] = .number(offset)
            dimensions[i] = .object(d)
        }
        panel["dimensions"] = .array(dimensions);panels[0] = .object(panel);result["panels"] = .array(panels)
        return result
    }

    static func evidenceIssue(construction: [String:RedoCollectionJSONValue], grayscale:[UInt8], width:Int,height:Int) -> String? {
        guard grayscale.count == width*height, width>=24,height>=24,
              let contours=try? RedoCollectionParametricGeometry.contours(from:construction) else {return "无法取得可核验的原图轮廓"}
        let masks=evidenceMasks(construction:construction,width:width,height:height)
        guard let field=EdgeField(pixels:grayscale,width:width,height:height,edgeExclusion:masks.edges,measurementMask:masks.text),
              let overall=field.measure(contours) else{return "原图边缘证据不足，不能确认重建比例"}
        let bad=contours.filter { path in
            guard let m=field.measure([path]),m.samples>=20 else{return false}
            return m.supportFraction<0.45 && m.meanDistance>3
        }
        guard overall.supportFraction>=0.7, overall.meanDistance<=2.4, bad.isEmpty else {
            let locations=bad.prefix(4).compactMap { $0.first }.map { String(format:"(%.0f,%.0f)",$0[0],$0[1]) }.joined(separator:"、")
            return String(format:"原图像素核验失败：轮廓支持率%.0f%%，平均偏离%.2f像素。重新测量外轮廓及投影比例；不匹配轮廓起点（0...1000）：%@",overall.supportFraction*100,overall.meanDistance,locations)
        }
        return nil
    }

    private struct Parameter {
        let panel: Int
        let shape: Int
        let key: String
        let indices: [Int]
        let linkedIntervals: [Int]
        let initial: Double
        let range: Double
    }

    private static func adjustableParameters(_ construction: [String: RedoCollectionJSONValue], range searchRange: Double) -> [Parameter] {
        var result: [Parameter] = []
        for (panelIndex, panel) in (construction["panels"]?.array ?? []).enumerated() {
            for (shapeIndex, shapeValue) in (panel["shapes"]?.array ?? []).enumerated() {
                guard let shape = shapeValue.object else { continue }
                // A liquid surface coinciding with a structural boundary is a
                // semantic equality (empty/full, or exactly at a shoulder), not
                // an independent measurement. Leave that shape fixed.
                if liquidTouchesBoundary(shape) { continue }
                let keys: [String]
                switch shape["type"]?.string {
                case "cylinder": keys = ["cx", "topY", "radiusX", "radiusY", "height"]
                case "cuboid": keys = ["x", "y", "width", "height", "depthX", "depthY", "liquidY"]
                case "cylinderCuboid": keys = ["cx", "cylinderTopY", "radiusX", "radiusY", "cylinderHeight", "boxWidth", "boxHeight", "depthX", "depthY", "liquidY"]
                case "steppedProfile": keys = ["liquidY"]
                default: continue
                }
                for key in keys {
                    guard let value = shape[key]?.number, value.isFinite else { continue }
                    let isLength = !["cx", "x", "y", "topY", "cylinderTopY", "liquidY"].contains(key)
                    let range = isLength ? min(searchRange, max(3, abs(value) * (searchRange > 20 ? 0.6 : 0.2))) : searchRange
                    result.append(Parameter(panel: panelIndex, shape: shapeIndex, key: key, indices: [], linkedIntervals: [], initial: value, range: range))
                }
                if shape["type"]?.string == "steppedProfile" {
                    for (index, level) in (shape["levels"]?.array ?? []).enumerated() {
                        if let value = level.number, structuralLevels(shape).contains(value) {
                            result.append(Parameter(panel: panelIndex, shape: shapeIndex, key: "levels", indices: [index], linkedIntervals: [], initial: value, range: searchRange))
                        }
                    }
                    let intervals = shape["intervals"]?.array ?? []
                    for (intervalIndex, interval) in intervals.enumerated() {
                        for (side, coordinate) in (interval.array ?? []).enumerated() {
                            if let value = coordinate.number {
                                let equalIntervals = intervals.indices.filter { intervals[$0].array?[side].number == value }
                                guard equalIntervals.first == intervalIndex else { continue }
                                result.append(Parameter(panel: panelIndex, shape: shapeIndex, key: "intervals", indices: [intervalIndex, side], linkedIntervals: equalIntervals, initial: value, range: searchRange))
                            }
                        }
                    }
                }
            }
        }
        return result
    }

    private static func structuralLevels(_ shape:[String:RedoCollectionJSONValue]) -> [Double] {
        let levels=shape["levels"]?.array?.compactMap(\.number) ?? []
        let bands=shape["intervals"]?.array ?? []
        return levels.enumerated().compactMap { i,y in
            i == 0 || i == levels.count-1 || (i<bands.count && bands[i] != bands[i-1]) ? y : nil
        }
    }

    private static func liquidTouchesBoundary(_ shape: [String: RedoCollectionJSONValue]) -> Bool {
        guard let liquid = shape["liquidY"]?.number else { return false }
        let boundaries: [Double]
        switch shape["type"]?.string {
        case "steppedProfile": boundaries = structuralLevels(shape)
        case "cuboid":
            guard let y = shape["y"]?.number, let height = shape["height"]?.number else { return true }
            boundaries = [y, y + height]
        case "cylinderCuboid":
            guard let y = shape["cylinderTopY"]?.number, let depth = shape["depthY"]?.number,
                  let height = shape["boxHeight"]?.number else { return true }
            boundaries = [y + depth / 2, y + depth / 2 - height]
        default: return false
        }
        return boundaries.contains { abs($0 - liquid) < 0.000001 }
    }

    private static func preservesStepStructure(_ candidate: [String: RedoCollectionJSONValue], original: [String: RedoCollectionJSONValue]) -> Bool {
        let originals = original["panels"]!.array!, candidates = candidate["panels"]!.array!
        for (p, q) in zip(originals, candidates) {
            for (a, b) in zip(p["shapes"]!.array!, q["shapes"]!.array!) where a["type"]?.string == "steppedProfile" {
                let old = a["intervals"]!.array!, new = b["intervals"]!.array!
                for index in 1..<old.count {
                    for side in 0..<2 {
                        let before = old[index].array![side].number! - old[index - 1].array![side].number!
                        let after = new[index].array![side].number! - new[index - 1].array![side].number!
                        if before == 0 ? after != 0 : before * after <= 0 { return false }
                    }
                }
                if let oldLiquid = a["liquidY"]?.number, let newLiquid = b["liquidY"]?.number {
                    let oldBand = structuralLevels(a.object!).filter { $0 <= oldLiquid }.count
                    let newBand = structuralLevels(b.object!).filter { $0 <= newLiquid }.count
                    if oldBand != newBand { return false }
                }
            }
        }
        return true
    }

    private static func setting(_ value: Double, for parameter: Parameter, in construction: [String: RedoCollectionJSONValue]) -> [String: RedoCollectionJSONValue] {
        var result = construction
        var panels = result["panels"]!.array!
        var panel = panels[parameter.panel].object!
        var shapes = panel["shapes"]!.array!
        var shape = shapes[parameter.shape].object!
        if parameter.indices.isEmpty { shape[parameter.key] = .number(value) }
        else {
            var array = shape[parameter.key]!.array!
            if parameter.indices.count == 1 { array[parameter.indices[0]] = .number(value) }
            else {
                for index in parameter.linkedIntervals {
                    var interval = array[index].array!
                    interval[parameter.indices[1]] = .number(value)
                    array[index] = .array(interval)
                }
            }
            shape[parameter.key] = .array(array)
        }
        shapes[parameter.shape] = .object(shape)
        panel["shapes"] = .array(shapes)
        panels[parameter.panel] = .object(panel)
        result["panels"] = .array(panels)
        return result
    }

    private static func downsample(_ pixels: [UInt8], width: Int, height: Int, toWidth: Int, toHeight: Int) -> [UInt8] {
        var result = [UInt8](repeating: 255, count: toWidth * toHeight)
        for y in 0..<toHeight {
            let y0 = y * height / toHeight, y1 = max(y0 + 1, (y + 1) * height / toHeight)
            for x in 0..<toWidth {
                let x0 = x * width / toWidth, x1 = max(x0 + 1, (x + 1) * width / toWidth)
                var total = 0, count = 0
                for sy in y0..<min(height, y1) {
                    for sx in x0..<min(width, x1) { total += Int(pixels[sy * width + sx]); count += 1 }
                }
                result[y * toWidth + x] = UInt8(total / max(count, 1))
            }
        }
        return result
    }

    private static func evidenceMasks(construction: [String: RedoCollectionJSONValue], width: Int, height: Int) -> (text: [Bool], edges: [Bool]) {
        var textMask = [Bool](repeating: false, count: width * height)
        // The compiler resolves dimension anchors; this includes their labels
        // without moving or interpreting any of the recognised text.
        let schema = try? RedoCollectionParametricGeometry.schema(from: construction, expectedLabels: [])
        let elements = schema?["elements"]?.array ?? []
        for text in elements where text["type"]?.string == "text" {
            guard let x = text["x"]?.number, let y = text["y"]?.number else { continue }
            let count = max(1, text["text"]?.string?.count ?? 1)
            let halfWidth = min(100.0, max(18, Double(count) * 12))
            let centerX = x + (text["anchorX"]?.string == "left" ? halfWidth - 3 : text["anchorX"]?.string == "right" ? 3 - halfWidth : 0)
            let centerY = y + (text["anchorY"]?.string == "top" ? 19 : text["anchorY"]?.string == "bottom" ? -19 : 0)
            let left = max(0, Int((centerX - halfWidth) / 1000 * Double(width)))
            let right = min(width - 1, Int((centerX + halfWidth) / 1000 * Double(width)))
            let top = max(0, Int((centerY - 22) / 1000 * Double(height)))
            let bottom = min(height - 1, Int((centerY + 22) / 1000 * Double(height)))
            guard left <= right, top <= bottom else { continue }
            for row in top...bottom { for column in left...right { textMask[row * width + column] = true } }
        }
        var edgeMask = textMask
        var points: [String: [Double]] = [:]
        for element in elements where element["type"]?.string == "point" {
            if let id = element["id"]?.string, let x = element["x"]?.number, let y = element["y"]?.number {
                points[id] = [x, y]
            }
        }
        for element in elements where element["role"]?.string == "dimension" {
            if element["type"]?.string == "path", let vertices = element["vertices"]?.array {
                let path = vertices.compactMap { $0.array?.compactMap(\.number) }.filter { $0.count == 2 }
                for (a, b) in zip(path, path.dropFirst()) {
                    excludeLine(a, b, radius: dimensionExclusionRadius(a, b, width: width, height: height),
                                width: width, height: height, mask: &edgeMask)
                }
            } else if element["type"]?.string == "arrow",
                      let from = element["from"]?.string, let to = element["to"]?.string,
                      let a = points[from], let b = points[to] {
                excludeLine(a, b, radius: dimensionExclusionRadius(a, b, width: width, height: height),
                            width: width, height: height, mask: &edgeMask)
                excludeLine(b, b, radius: 6 + Double(max(width, height)) * 0.02,
                            width: width, height: height, mask: &edgeMask)
            }
        }
        // Dimension guides are excluded as edge evidence, but stay in the
        // measurement domain: moving a silhouette onto a masked guide must not
        // improve the objective simply by making those samples disappear.
        return (textMask, edgeMask)
    }

    private static func dimensionExclusionRadius(_ a: [Double], _ b: [Double], width: Int, height: Int) -> Double {
        // Dimension positions inherit uncertainty from the recognised anchors.
        // Cover the same 20/1000 local search range as the shape fitter. Nearby
        // weak silhouettes then remain unchanged instead of snapping to a guide
        // whose true location differs from the initial model's estimate.
        let dx = abs(b[0] - a[0]) * Double(width), dy = abs(b[1] - a[1]) * Double(height)
        return 2.5 + Double(dx >= dy ? height : width) * 0.02
    }

    private static func excludeLine(_ first: [Double], _ second: [Double], radius: Double,
                                    width: Int, height: Int, mask: inout [Bool]) {
        let ax = first[0] / 1000 * Double(width - 1), ay = first[1] / 1000 * Double(height - 1)
        let bx = second[0] / 1000 * Double(width - 1), by = second[1] / 1000 * Double(height - 1)
        let x0 = max(0, Int(floor(min(ax, bx) - radius))), x1 = min(width - 1, Int(ceil(max(ax, bx) + radius)))
        let y0 = max(0, Int(floor(min(ay, by) - radius))), y1 = min(height - 1, Int(ceil(max(ay, by) + radius)))
        guard x0 <= x1, y0 <= y1 else { return }
        let lengthSquared = pow(bx - ax, 2) + pow(by - ay, 2)
        for y in y0...y1 { for x in x0...x1 {
            let projection = lengthSquared > 0 ? ((Double(x) - ax) * (bx - ax) + (Double(y) - ay) * (by - ay)) / lengthSquared : 0
            let t = min(1, max(0, projection))
            if hypot(Double(x) - ax - t * (bx - ax), Double(y) - ay - t * (by - ay)) <= radius {
                mask[y * width + x] = true
            }
        } }
    }

    private struct Measurement {
        let loss: Double
        let meanDistance: Double
        let supportFraction: Double
        let nearFraction: Double
        let samples: Int
    }

    private struct EdgeField {
        let width: Int
        let height: Int
        let fields: [[Float]]
        let measurementMask: [Bool]
        let cap: Double

        init?(pixels: [UInt8], width: Int, height: Int, edgeExclusion: [Bool], measurementMask: [Bool]) {
            self.width = width; self.height = height; self.measurementMask = measurementMask
            cap = max(6, min(12, Double(min(width, height)) * 0.025))
            let count = width * height
            var blurred = [Float](repeating: 255, count: count)
            for y in 1..<(height - 1) { for x in 1..<(width - 1) {
                let i = y * width + x
                blurred[i] = (Float(pixels[i-width-1]) + 2*Float(pixels[i-width]) + Float(pixels[i-width+1])
                    + 2*Float(pixels[i-1]) + 4*Float(pixels[i]) + 2*Float(pixels[i+1])
                    + Float(pixels[i+width-1]) + 2*Float(pixels[i+width]) + Float(pixels[i+width+1])) / 16
            } }
            var strength = [Float](repeating: 0, count: count)
            var gxValues = [Float](repeating: 0, count: count)
            var gyValues = [Float](repeating: 0, count: count)
            for y in 2..<(height - 2) { for x in 2..<(width - 2) {
                let i = y * width + x
                let gx = blurred[i-width+1] + 2*blurred[i+1] + blurred[i+width+1]
                    - blurred[i-width-1] - 2*blurred[i-1] - blurred[i+width-1]
                let gy = blurred[i+width-1] + 2*blurred[i+width] + blurred[i+width+1]
                    - blurred[i-width-1] - 2*blurred[i-width] - blurred[i-width+1]
                gxValues[i] = gx; gyValues[i] = gy
                strength[i] = (gx * gx + gy * gy).squareRoot() / 4
            } }
            var maps = (0..<4).map { _ in [Float](repeating: 10_000, count: count) }
            var edgeCount = 0
            for y in 2..<(height - 2) { for x in 2..<(width - 2) {
                let i = y * width + x
                guard !edgeExclusion[i], strength[i] >= 24 else { continue }
                let gx = gxValues[i], gy = gyValues[i]
                let offset: Int
                if abs(gx) > 2.414 * abs(gy) { offset = 1 }
                else if abs(gy) > 2.414 * abs(gx) { offset = width }
                else { offset = gx * gy >= 0 ? width + 1 : width - 1 }
                guard strength[i] >= strength[i-offset], strength[i] >= strength[i+offset] else { continue }
                edgeCount += 1
                var tangent = atan2(Double(gy), Double(gx)) + Double.pi / 2
                while tangent < 0 { tangent += Double.pi }
                while tangent >= Double.pi { tangent -= Double.pi }
                for bin in 0..<4 {
                    let difference = abs(tangent - Double(bin) * Double.pi / 4)
                    if min(difference, Double.pi - difference) <= Double.pi / 5 { maps[bin][i] = 0 }
                }
            } }
            guard edgeCount >= max(24, count / 10_000), edgeCount < count / 3 else { return nil }
            for bin in 0..<4 {
                // Two-pass chamfer distance, with directional edge bins, limits
                // attraction to diagonal hatching and unrelated letter strokes.
                for y in 1..<height { for x in 1..<(width - 1) {
                    let i = y * width + x
                    maps[bin][i] = min(maps[bin][i], maps[bin][i-1] + 1, maps[bin][i-width] + 1,
                        maps[bin][i-width-1] + 1.4142, maps[bin][i-width+1] + 1.4142)
                } }
                for y in stride(from: height - 2, through: 0, by: -1) { for x in stride(from: width - 2, through: 1, by: -1) {
                    let i = y * width + x
                    maps[bin][i] = min(maps[bin][i], maps[bin][i+1] + 1, maps[bin][i+width] + 1,
                        maps[bin][i+width-1] + 1.4142, maps[bin][i+width+1] + 1.4142)
                } }
            }
            fields = maps
        }

        func measure(_ contours: [[[Double]]], movingFrom previous: [[[Double]]]? = nil) -> Measurement? {
            var loss = 0.0, distance = 0.0, supported = 0, near = 0, samples = 0
            for (contourIndex, contour) in contours.enumerated() {
                guard contour.count >= 2 else { continue }
                let previousPath = previous?[contourIndex].map { [$0[0] / 1000 * Double(width - 1), $0[1] / 1000 * Double(height - 1)] }
                for index in 1..<contour.count {
                    let a = contour[index - 1], b = contour[index]
                    guard a.count == 2, b.count == 2 else { return nil }
                    let ax = a[0] / 1000 * Double(width - 1), ay = a[1] / 1000 * Double(height - 1)
                    let bx = b[0] / 1000 * Double(width - 1), by = b[1] / 1000 * Double(height - 1)
                    guard [ax, ay, bx, by].allSatisfy({ $0.isFinite }), min(ax, bx) >= 0, min(ay, by) >= 0,
                          max(ax, bx) <= Double(width - 1), max(ay, by) <= Double(height - 1) else { return nil }
                    let length = hypot(bx - ax, by - ay)
                    if length < 0.01 { continue }
                    var angle = atan2(by - ay, bx - ax)
                    if angle < 0 { angle += Double.pi }
                    let bin = Int((angle * 4 / Double.pi).rounded()) % 4
                    let intervals = max(1, Int(ceil(length / 2)))
                    for j in 0..<intervals {
                        let fraction = (Double(j) + 0.5) / Double(intervals)
                        let x = ax + (bx - ax) * fraction, y = ay + (by - ay) * fraction
                        if let previousPath, isNearPath(x: x, y: y, path: previousPath, tolerance: 0.35) { continue }
                        let ix = min(width - 2, Int(x)), iy = min(height - 2, Int(y))
                        if measurementMask[iy * width + ix] { continue }
                        let tx = Float(x - Double(ix)), ty = Float(y - Double(iy))
                        let offset = iy * width + ix
                        let top = fields[bin][offset] * (1 - tx) + fields[bin][offset + 1] * tx
                        let bottom = fields[bin][offset + width] * (1 - tx) + fields[bin][offset + width + 1] * tx
                        let raw = Double(top * (1 - ty) + bottom * ty)
                        let d = min(cap, raw)
                        loss += d * d; distance += d; samples += 1
                        if raw <= 2.5 { supported += 1 }
                        if raw < cap * 0.95 { near += 1 }
                        if samples >= 8_000 { break }
                    }
                    if samples >= 8_000 { break }
                }
                if samples >= 8_000 { break }
            }
            guard samples > 0 else { return nil }
            return Measurement(loss: loss / Double(samples), meanDistance: distance / Double(samples),
                supportFraction: Double(supported) / Double(samples), nearFraction: Double(near) / Double(samples), samples: samples)
        }

        private func isNearPath(x: Double, y: Double, path: [[Double]], tolerance: Double) -> Bool {
            for (a, b) in zip(path, path.dropFirst()) {
                if x < min(a[0], b[0]) - tolerance || x > max(a[0], b[0]) + tolerance ||
                    y < min(a[1], b[1]) - tolerance || y > max(a[1], b[1]) + tolerance { continue }
                let dx = b[0] - a[0], dy = b[1] - a[1]
                let lengthSquared = dx * dx + dy * dy
                let t = lengthSquared > 0 ? min(1, max(0, ((x - a[0]) * dx + (y - a[1]) * dy) / lengthSquared)) : 0
                if pow(x - a[0] - t * dx, 2) + pow(y - a[1] - t * dy, 2) <= tolerance * tolerance { return true }
            }
            return false
        }
    }
}
