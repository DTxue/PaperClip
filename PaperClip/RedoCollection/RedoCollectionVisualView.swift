// Adapted from the local Redo project collection workflow.
import SwiftUI
import WebKit

enum RedoCollectionVisualAssetImages {
    static func crop(_ image: UIImage, asset: RedoCollectionVisualAsset) -> UIImage {
        guard let c = asset.crop else { return image }
        let rect = CGRect(x: c.x * image.size.width, y: c.y * image.size.height, width: c.width * image.size.width, height: c.height * image.size.height)
        return RedoCollectionLocalFiles.crop(image, rect: rect) ?? image
    }
}

struct RedoCollectionVisualMarkdownPreview: View {
    let markdown: String
    let assets: [RedoCollectionVisualAsset]
    let fallbackImage: UIImage?
    var fontSize: CGFloat = 16
    var onRenderedSVG: (String, String) -> Void = { _, _ in }
    var body: some View {
        let parts = split(markdown)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                if let id = part.1, let asset = assets.first(where: { $0.id == id }) {
                    if asset.type == .group, let panels = asset.panels {
                        let original = RedoCollectionLocalFiles.image(asset.sourceImagePath) ?? fallbackImage.map { RedoCollectionVisualAssetImages.crop($0, asset: asset) }
                        GeometryReader { proxy in
                            ZStack(alignment: .topLeading) {
                                if asset.showsOriginalBackground == true, let original {
                                    Image(uiImage: original).resizable().scaledToFit()
                                        .frame(width: proxy.size.width, height: proxy.size.height)
                                }
                                ForEach(panels) { panel in
                                    if let crop = panel.crop {
                                        RedoCollectionVisualPanelView(asset: panel, fallbackImage: original, onSVG: onRenderedSVG)
                                            .frame(width: proxy.size.width * crop.width, height: proxy.size.height * crop.height)
                                            .background(asset.showsOriginalBackground == true ? Color.white : Color.clear)
                                            .offset(x: proxy.size.width * crop.x, y: proxy.size.height * crop.y)
                                    }
                                }
                            }
                        }.aspectRatio(original.map { $0.size.width / $0.size.height } ?? 1.8, contentMode: .fit)
                    } else {
                        RedoCollectionVisualPanelView(asset: asset, fallbackImage: fallbackImage, onSVG: onRenderedSVG).frame(height: 260)
                    }
                } else if let text = part.0, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    RedoMistakeMathPreview(markdown: text, fontSize: fontSize).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
    private func split(_ text: String) -> [(String?, String?)] {
        guard let regex = try? NSRegularExpression(pattern: #"\{\{visual:([A-Za-z0-9_-]+)\}\}"#) else { return [(text, nil)] }
        let ns = text as NSString, matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var result: [(String?, String?)] = [], cursor = 0
        for match in matches {
            if match.range.location > cursor { result.append((ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor)), nil)) }
            result.append((nil, ns.substring(with: match.range(at: 1))))
            cursor = NSMaxRange(match.range)
        }
        if cursor < ns.length { result.append((ns.substring(from: cursor), nil)) }
        return result.isEmpty ? [(text, nil)] : result
    }
}

private struct RedoCollectionVisualPanelView: View {
    let asset: RedoCollectionVisualAsset
    let fallbackImage: UIImage?
    let onSVG: (String, String) -> Void
    var body: some View {
        if asset.displayMode == "original", let image = fallbackImage.map({ RedoCollectionVisualAssetImages.crop($0, asset: asset) }) {
            Image(uiImage: image).resizable().scaledToFit()
        } else if asset.type == .originalImage, let image = asset.cleanedImageData.flatMap(UIImage.init(data:))
                    ?? RedoCollectionLocalFiles.image(asset.sourceImagePath)
                    ?? fallbackImage.map({ RedoCollectionVisualAssetImages.crop($0, asset: asset) }) {
            Image(uiImage: image).resizable().scaledToFit()
        } else if let schema = asset.schema {
            RedoCollectionJSXGraphView(schema: schema, type: asset.type, assetID: asset.id,
                                      backgroundImage: asset.showsOriginalBackground == true ? fallbackImage.map { RedoCollectionVisualAssetImages.crop($0, asset: asset) } : nil,
                                      onSVG: onSVG)
        }
    }
}

struct RedoCollectionJSXGraphView: UIViewRepresentable {
    let schema: [String: RedoCollectionJSONValue]
    let type: RedoCollectionVisualType
    let assetID: String
    let backgroundImage: UIImage?
    let onSVG: (String, String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onSVG: onSVG) }
    func makeUIView(context: Context) -> WKWebView {
        let content = WKUserContentController(); content.add(context.coordinator, name: "svg")
        let config = WKWebViewConfiguration(); config.userContentController = content
        let v = WKWebView(frame: .zero, configuration: config); v.isOpaque = false; v.backgroundColor = .clear; v.scrollView.isScrollEnabled = false
        v.scrollView.contentInsetAdjustmentBehavior = .never
        v.isUserInteractionEnabled = false
        v.addGestureRecognizer(RedoCollectionEditorScrollIsolationGesture())
        return v
    }
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.gestureRecognizers?.compactMap { $0 as? RedoCollectionEditorScrollIsolationGesture }.forEach { $0.restoreScrolling() }
        view.configuration.userContentController.removeScriptMessageHandler(forName: "svg")
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onSVG = onSVG
        // Read-only diagrams pass touches through to the surrounding page.
        // Release an active scroll lock before turning editing off.
        for gesture in view.gestureRecognizers?.compactMap({ $0 as? RedoCollectionEditorScrollIsolationGesture }) ?? [] {
            gesture.restoreScrolling()
            gesture.isEnabled = false
        }
        view.isUserInteractionEnabled = false
        guard let html = RedoCollectionJSXGraphDocument.html(schema: schema, type: type, assetID: assetID, backgroundImage: backgroundImage), context.coordinator.lastHTML != html else { return }
        context.coordinator.lastHTML = html
        view.loadHTMLString(html, baseURL: Bundle.main.resourceURL)
    }
    final class Coordinator: NSObject, WKScriptMessageHandler {
        var lastHTML: String?
        var onSVG: (String, String) -> Void
        init(onSVG: @escaping (String, String) -> Void) { self.onSVG = onSVG }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let id = body["id"] as? String, let svg = body["svg"] as? String else { return }
            DispatchQueue.main.async { self.onSVG(id, svg) }
        }
    }
}

// One renderer for preview and fidelity-check snapshots.
enum RedoCollectionJSXGraphDocument {
    static func html(schema: [String: RedoCollectionJSONValue], type: RedoCollectionVisualType, assetID: String, backgroundImage: UIImage? = nil) -> String? {
        let data = (try? JSONEncoder().encode(schema)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let safe = data.replacingOccurrences(of: "</", with: "<\\/")
        let kind = type == .geometry ? "geometry" : "function_plot"
        let safeID = String(decoding: (try? JSONEncoder().encode(assetID)) ?? Data("\"\"".utf8), as: UTF8.self).replacingOccurrences(of: "</", with: "<\\/")
        let backgroundURL = backgroundImage?.jpegData(compressionQuality: 0.9).map { "data:image/jpeg;base64," + $0.base64EncodedString() } ?? ""
        let opacity = min(1, max(0.08, schema["backgroundOpacity"]?.number ?? 0.45))
        let backgroundCSS = backgroundURL.isEmpty ? "" : "background-image:linear-gradient(rgba(255,255,255,\(1-opacity)),rgba(255,255,255,\(1-opacity))),url('\(backgroundURL)');background-size:100% 100%;background-repeat:no-repeat;"
        let keepAspect = schema["editorBounds"]?.array != nil || !backgroundURL.isEmpty ? "false" : "true"
        guard let js = Bundle.main.url(forResource: "jsxgraphcore", withExtension: "js", subdirectory: "JSXGraph"),
              let css = Bundle.main.url(forResource: "jsxgraph", withExtension: "css", subdirectory: "JSXGraph") else { return nil }
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"><link rel="stylesheet" href="\(css.absoluteString)"><style>html,body,#box{margin:0;width:100%;height:100%;background:#fff}#box{\(backgroundCSS)}.jxgbox{border:0}</style><script src="\(js.absoluteString)"></script></head><body><div id="box" class="jxgbox"></div><script>
        JXG.Options.text.display='internal'; JXG.Options.text.parse=false;
        const s=\(safe); const b=JXG.JSXGraph.initBoard('box',{boundingbox:[-10,10,10,-10],axis:false,showNavigation:false,showCopyright:false,keepAspectRatio:\(keepAspect)});
        const get=(k)=>s[k]; const pts={};
        if(Array.isArray(s.editorBounds)) b.setBoundingBox(s.editorBounds,false);
        if('\(kind)'==='geometry'){
          const ps=(s.elements||[]).filter(e=>['point','text'].includes(e.type)).map(e=>({x:e.x,y:e.y}));
          (s.elements||[]).filter(e=>e.type==='path').forEach(e=>(e.vertices||[]).forEach(v=>ps.push({x:v[0],y:v[1]})));
          (s.elements||[]).filter(e=>['circle','arc','ellipse','ellipseArc'].includes(e.type)).forEach(e=>{
            const c=(s.elements||[]).find(p=>p.type==='point'&&p.id===e.center);
            if(c){const rx=e.radiusX||e.radius,ry=e.radiusY||e.radius;ps.push({x:c.x-rx,y:c.y-ry},{x:c.x+rx,y:c.y+ry});}
          }); if(ps.length&&!s.editorBounds){
            const bounds=ps.reduce((r,p)=>[Math.min(r[0],p.x),Math.min(r[1],p.y),Math.max(r[2],p.x),Math.max(r[3],p.y)],[Infinity,Infinity,-Infinity,-Infinity]);
            const dx=bounds[2]-bounds[0],dy=bounds[3]-bounds[1],pad=Math.max(dx,dy,1)*.18;
            const cx=(bounds[0]+bounds[2])/2,cy=(bounds[1]+bounds[3])/2;
            const aspect=b.canvasWidth/b.canvasHeight, w=Math.max(dx+2*pad,(dy+2*pad)*aspect),h=w/aspect;
            b.setBoundingBox([cx-w/2,cy+h/2,cx+w/2,cy-h/2],true);
          }
          if(!s.editorBounds&&Array.isArray(s.imageBounds)&&s.imageBounds.length===4) b.setBoundingBox(s.imageBounds,true);
          if(s.showAxes===true){const xr=s.xRange||[-5,5],yr=s.yRange||[-5,5];if(!s.editorBounds)b.setBoundingBox([xr[0],yr[1],xr[1],yr[0]],true);if(s.showGrid===true)b.create('grid',[],{strokeColor:'#d9dedb'});b.create('axis',[[0,0],[1,0]],{ticks:{insertTicks:true,minorTicks:0}});b.create('axis',[[0,0],[0,1]],{ticks:{insertTicks:true,minorTicks:0}});}
          const plain=(v)=>String(v||'').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;').replace(/'/g,'&#39;');
          (s.elements||[]).filter(e=>e.type==='point').forEach(e=>pts[e.id]=b.create('point',[e.x,e.y],{name:plain(e.label),size:2,visible:e.visible===true||!!e.label&&!/^[①②③④⑤⑥⑦⑧⑨⑩]$/.test(e.label),withLabel:!!e.label&&!/^[①②③④⑤⑥⑦⑧⑨⑩]$/.test(e.label),fixed:true,highlight:false,strokeColor:'#303633',fillColor:e.filled===false?'#ffffff':'#303633'}));
          (s.elements||[]).forEach(e=>{const dash=e.dashed?2:0, st={strokeColor:'#303633',strokeWidth:1.4,highlight:false,fixed:true,dash,layer:Math.min(9,Math.max(1,Number(e.layer)||5))}; if(['segment','arrow','line','ray'].includes(e.type)&&e.from!==e.to&&pts[e.from]&&pts[e.to]) b.create(e.type,[pts[e.from],pts[e.to]],{...st,name:plain(e.label),lastArrow:e.type==='arrow'?{type:2,size:4}:false}); if(['triangle','quadrilateral','polygon'].includes(e.type)) b.create('polygon',(e.points||[]).map(p=>pts[p]),{...st,borders:{...st,withLabel:false},hasInnerPoints:false,fillColor:'#89968f',fillOpacity:e.filled===true?.25:0}); if(e.type==='circle'&&pts[e.center]) b.create('circle',[pts[e.center],e.radius],st);
            if(e.type==='path') {
              const vertices=(e.vertices||[]).map(v=>[v[0],v[1]]);
              if(vertices.length>=2){const first=vertices[0],last=vertices[vertices.length-1];
                if(e.closed===true&&(first[0]!==last[0]||first[1]!==last[1])) vertices.push([...first]);
                b.create('curve',[vertices.map(v=>v[0]),vertices.map(v=>v[1])],{...st,withLabel:false,hasInnerPoints:false,fillColor:e.fillColor||'#89968f',fillOpacity:e.filled===true&&e.closed===true?(e.fillOpacity??.25):0,strokeOpacity:e.stroke===false?0:1});
              }
            }
            if(['arc','ellipse','ellipseArc'].includes(e.type)&&pts[e.center]) {
              const c=pts[e.center],rx=e.radiusX||e.radius,ry=e.radiusY||e.radius;
              const start=(e.type==='ellipse'?0:e.startAngle)*Math.PI/180,end=(e.type==='ellipse'?360:e.endAngle)*Math.PI/180;
              b.create('curve',[t=>c.X()+rx*Math.cos(start+(end-start)*t),t=>c.Y()+ry*Math.sin(start+(end-start)*t),0,1],{...st,fillColor:'#89968f',fillOpacity:e.type==='ellipse'&&e.filled===true?.25:0});
            } if(e.type==='angle'&&pts[e.a]&&pts[e.vertex]&&pts[e.c]) b.create('angle',[pts[e.a],pts[e.vertex],pts[e.c]],{name:plain(e.label),radius:e.radius||0.8}); if(e.type==='rightAngle'&&pts[e.a]&&pts[e.vertex]&&pts[e.c]) b.create('angle',[pts[e.a],pts[e.vertex],pts[e.c]],{type:'square',fillOpacity:.1}); if(e.type==='point'&&/^[①②③④⑤⑥⑦⑧⑨⑩]$/.test(e.label||'')&&!(s.elements||[]).some(t=>t.type==='text'&&t.text===e.label)) b.create('text',[e.x,e.y,plain(e.label)],{fixed:true,highlight:false,fontSize:13,strokeColor:'#303633',anchorX:'middle',anchorY:'middle'}); if(e.type==='text') b.create('text',[e.x||0,e.y||0,plain(e.text)],{fixed:true,highlight:false,fontSize:13,strokeColor:'#303633',anchorX:e.anchorX||'middle',anchorY:e.anchorY||'middle'}); });
        } else {
          const xr=s.xRange||[-5,5],yr=s.yRange||[-5,5]; b.setBoundingBox([xr[0],yr[1],xr[1],yr[0]],true); if(s.showGrid!==false){b.create('grid',[],{strokeColor:'#d9dedb'});} if(s.showAxes!==false){b.create('axis',[[0,0],[1,0]],{name:'x'});b.create('axis',[[0,0],[0,1]],{name:'y'});}
          (s.functions||[]).forEach(f=>{let expr=String(f.expression||'').replace(/\\^/g,'**').replace(/π/g,'Math.PI').replace(/\\bpi\\b/g,'Math.PI').replace(/\\b(sin|cos|tan|asin|acos|atan|sqrt|abs|log|ln|exp)\\b/g,'Math.$1').replace(/Math\\.ln/g,'Math.log');try{const fn=new Function('x','return '+expr);b.create('functiongraph',[fn,xr[0],xr[1]],{strokeColor:'#167d59',strokeWidth:2,dash:f.style==='dashed'?2:0});}catch(_){}});
          (s.points||[]).forEach(p=>b.create('point',[p.x,p.y],{name:p.label||'',size:2}));
        }
        function clippedLabels(){const box=document.getElementById('box').getBoundingClientRect();return b.objectsList.filter(o=>o.elType==='text'&&o.rendNode).filter(o=>{const r=o.rendNode.getBoundingClientRect();return r.left<box.left+1||r.right>box.right-1||r.top<box.top+1||r.bottom>box.bottom-1;}).length;}
        function fitLabels(pass=0){
          const box=document.getElementById('box').getBoundingClientRect(), pad=4;
          let l=0,r=0,t=0,d=0;
          b.objectsList.filter(o=>o.elType==='text'&&o.rendNode).forEach(o=>{
            const q=o.rendNode.getBoundingClientRect();
            l=Math.max(l,box.left+pad-q.left);r=Math.max(r,q.right-box.right+pad);
            t=Math.max(t,box.top+pad-q.top);d=Math.max(d,q.bottom-box.bottom+pad);
          });
          if(!s.editorBounds && pass<5 && Math.max(l,r,t,d)>.5){
            const bb=b.getBoundingBox(), ux=(bb[2]-bb[0])/box.width,uy=(bb[1]-bb[3])/box.height;
            b.setBoundingBox([bb[0]-(l+1)*ux,bb[1]+(t+1)*uy,bb[2]+(r+1)*ux,bb[3]-(d+1)*uy],true);
            requestAnimationFrame(()=>fitLabels(pass+1));return;
          }
          const svg=document.querySelector('#box svg');if(svg)window.webkit.messageHandlers.svg.postMessage({id:\(safeID),svg:svg.outerHTML,clippedLabels:clippedLabels()});
        }
        requestAnimationFrame(()=>requestAnimationFrame(()=>fitLabels()));
        </script></body></html>
        """
        return html
    }
}

@MainActor
final class RedoCollectionDiagramSnapshot: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private var webView: WKWebView?
    private var continuation: CheckedContinuation<UIImage, Error>?
    private var timeout: Task<Void, Never>?

    static func render(schema: [String: RedoCollectionJSONValue], type: RedoCollectionVisualType, size: CGSize, backgroundImage: UIImage? = nil) async throws -> UIImage {
        let worker = RedoCollectionDiagramSnapshot()
        return try await worker.snapshot(schema: schema, type: type, size: size, backgroundImage: backgroundImage)
    }

    private func snapshot(schema: [String: RedoCollectionJSONValue], type: RedoCollectionVisualType, size: CGSize, backgroundImage: UIImage?) async throws -> UIImage {
        guard let html = RedoCollectionJSXGraphDocument.html(schema: schema, type: type, assetID: "quality_check", backgroundImage: backgroundImage) else {
            throw RedoCollectionServiceError.message("无法加载图形绘制资源。")
        }
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "svg")
        let view = WKWebView(frame: CGRect(x: -10000, y: 0, width: max(1, size.width), height: max(1, size.height)), configuration: config)
        view.navigationDelegate = self
        view.isOpaque = true
        view.backgroundColor = .white
        view.scrollView.isScrollEnabled = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        webView = view
        // Attach outside the visible area so WebKit paints without covering the editor.
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)?.addSubview(view)
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            timeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                self?.finish(.failure(RedoCollectionServiceError.message("图形渲染校验超时。")))
            }
            view.loadHTMLString(html, baseURL: Bundle.main.resourceURL)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard continuation != nil, let webView else { return }
        if let body = message.body as? [String:Any], let clipped = body["clippedLabels"] as? Int, clipped > 0 {
            finish(.failure(RedoCollectionServiceError.message("绘图仍有 \(clipped) 个文字越出画布，不能作为有效题图")))
            return
        }
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = true
        configuration.snapshotWidth = NSNumber(value: min(900, webView.bounds.width * 2))
        webView.takeSnapshot(with: configuration) { [weak self] image, error in
            if let image { self?.finish(.success(image)) }
            else { self?.finish(.failure(error ?? RedoCollectionServiceError.message("无法生成题图校验截图。"))) }
        }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(.failure(error)) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(.failure(error)) }
    private func finish(_ result: Result<UIImage, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        timeout?.cancel(); timeout = nil
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "svg")
        webView?.stopLoading(); webView?.removeFromSuperview(); webView = nil
        continuation.resume(with: result)
    }
}
