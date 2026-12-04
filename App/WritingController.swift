import UIKit
import PDFKit
import PencilKit

final class WritingController: UIViewController, PKCanvasViewDelegate, UIScrollViewDelegate {
    var book: Book
    let folder: URL, pdf: PDFDocument
    let scroll=UIScrollView(), paper=UIView(), pageView=PDFView(), canvas=PKCanvasView()
    var onExit:(()->Void)?
    var onEdit: ((PageEdit) throws -> Void)?
    private var originalLines = [Date: Line]()
    private var moving = false
    private var drawingInProgress = false
    private let colors: [(String, UIColor)] = [
        ("먹색", UIColor(red:0.145,green:0.149,blue:0.161,alpha:1)),
        ("파랑", UIColor(red:0.137,green:0.306,blue:0.675,alpha:1)),
        ("초록", UIColor(red:0.129,green:0.302,blue:0.247,alpha:1)),
        ("빨강", UIColor(red:0.639,green:0.196,blue:0.251,alpha:1))
    ]
    private var colorIndex = 0
    private var penColor: UIColor { colors[colorIndex].1 }
    private var penWidth: CGFloat = 2.2
    private var cachedWidths = [Date: Double]()
    private var index=0, size=CGSize.zero, fittedWidth:CGFloat=0
    private var modified=false, loading=false, timer:Timer?
    private var baseline=[Line]()
    private let count=UIButton(type: .system)
    private var previousItem: UIBarButtonItem!
    private var nextItem: UIBarButtonItem!
    init(book:Book,folder:URL,pdf:PDFDocument){
        self.book=book;self.folder=folder;self.pdf=pdf
        super.init(nibName:nil,bundle:nil)
        index=max(0,min(pdf.pageCount-1,UserDefaults.standard.integer(forKey:"page-"+book.file)))
    }
    required init?(coder:NSCoder){fatalError("Programmatic controller")}
    override func viewDidLoad(){
        super.viewDidLoad();title=book.title;view.backgroundColor = .secondarySystemBackground
        canvas.overrideUserInterfaceStyle = .light
        canvas.drawingPolicy = UIDevice.current.userInterfaceIdiom == .pad ? .pencilOnly : .anyInput
        canvas.backgroundColor = .clear;canvas.isOpaque=false;canvas.isScrollEnabled=false
        let defaults = UserDefaults.standard
        let previousColor = defaults.integer(forKey:"pencil-color")
        if colors.indices.contains(previousColor) { colorIndex = previousColor }
        let previousWidth = defaults.double(forKey:"pencil-width")
        if [1.4,2.2,3.6].contains(previousWidth) { penWidth = CGFloat(previousWidth) }
        canvas.tool=PKInkingTool(.pen,color:penColor,width:penWidth)
        canvas.delegate=self;scroll.delegate=self
        scroll.panGestureRecognizer.allowedTouchTypes=[NSNumber(value:UITouch.TouchType.direct.rawValue)]
        scroll.bounces=false
        scroll.pinchGestureRecognizer?.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        pageView.displayMode = .singlePage;pageView.displayBox = .cropBox
        pageView.displaysPageBreaks=false;pageView.backgroundColor = .white
        pageView.autoScales=true;pageView.isUserInteractionEnabled=false
        scroll.addSubview(paper);paper.addSubview(pageView);paper.addSubview(canvas);view.addSubview(scroll)
        scroll.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([scroll.leadingAnchor.constraint(equalTo:view.leadingAnchor),scroll.trailingAnchor.constraint(equalTo:view.trailingAnchor),scroll.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor),scroll.bottomAnchor.constraint(equalTo:view.safeAreaLayoutGuide.bottomAnchor)])
        func item(_ name:String,_ symbol:String,_ action:Selector)->UIBarButtonItem {
            let button=UIBarButtonItem(image:UIImage(systemName:symbol),style:.plain,target:self,action:action)
            button.accessibilityLabel=name;return button
        }
        navigationItem.leftBarButtonItem=UIBarButtonItem(title:"서재",style:.plain,target:self,action:#selector(closeBook))
        navigationItem.rightBarButtonItem=UIBarButtonItem(title:"이동",style:.plain,target:self,action:#selector(toggleMove))
        let penItem=item("펜","pencil.tip",#selector(pen))
        let colorActions = colors.enumerated().map { index, choice in
            UIAction(title:choice.0) { [weak self] _ in
                self?.colorIndex = index
                UserDefaults.standard.set(index, forKey:"pencil-color")
                self?.pen()
            }
        }
        let widths:[(String,CGFloat)]=[("가는 펜",1.4),("보통 펜",2.2),("굵은 펜",3.6)]
        let widthActions = widths.map { name, width in
            UIAction(title: name) { [weak self] _ in
                self?.penWidth = width
                UserDefaults.standard.set(Double(width), forKey:"pencil-width")
                self?.pen()
            }
        }
        penItem.menu=UIMenu(children:[UIMenu(title:"색",children:colorActions),UIMenu(title:"굵기",children:widthActions)])
        previousItem = item("이전","chevron.left",#selector(previousPage))
        nextItem = item("다음","chevron.right",#selector(nextPage))
        count.titleLabel?.font = .monospacedDigitSystemFont(ofSize:15,weight:.medium)
        count.accessibilityHint = "페이지 번호를 입력해 이동합니다"
        count.addTarget(self, action:#selector(pickPage), for:.touchUpInside)
        toolbarItems=[previousItem,UIBarButtonItem(customView:count),nextItem,UIBarButtonItem(barButtonSystemItem:.flexibleSpace,target:nil,action:nil),penItem,item("형광펜","highlighter",#selector(marker)),item("지우개","eraser",#selector(erase)),item("실행 취소","arrow.uturn.backward",#selector(undo))]
        setMoving(false)
        NotificationCenter.default.addObserver(self,selector:#selector(saveOnBackground),name:UIApplication.willResignActiveNotification,object:nil)
        loadPage()
    }
    override func viewWillAppear(_ animated:Bool){super.viewWillAppear(animated);navigationController?.setToolbarHidden(false,animated:animated)}
    override func viewWillDisappear(_ animated:Bool){super.viewWillDisappear(animated);saveOnBackground();navigationController?.setToolbarHidden(true,animated:animated)}
    override func viewDidLayoutSubviews(){super.viewDidLayoutSubviews();if abs(fittedWidth-scroll.bounds.width)>1{fit()}}
    func viewForZooming(in scrollView:UIScrollView)->UIView?{paper}
    private func fit(){
        guard size.width>0,scroll.bounds.width>0 else{return}
        fittedWidth=scroll.bounds.width
        let scale=fittedWidth/size.width
        scroll.minimumZoomScale=min(scale,1);scroll.maximumZoomScale=max(4,scale*4);scroll.zoomScale=scale
    }
    @objc private func closeBook(){guard persist() else{return};onExit?()}
    private func setMoving(_ value:Bool){
        moving=value;canvas.isUserInteractionEnabled = !value
        updateGestures()
        navigationItem.rightBarButtonItem?.title=value ? "필기" : "이동"
    }
    private func updateGestures() {
        let enabled = moving || (UIDevice.current.userInterfaceIdiom == .pad && !drawingInProgress)
        scroll.panGestureRecognizer.minimumNumberOfTouches = moving ? 1 : 2
        scroll.panGestureRecognizer.isEnabled = enabled
        scroll.pinchGestureRecognizer?.isEnabled = enabled
    }
    @objc private func toggleMove(){setMoving(!moving)}
    @objc func pen(){setMoving(false);canvas.tool=PKInkingTool(.pen,color:penColor,width:penWidth)}
    @objc func marker(){setMoving(false);canvas.tool=PKInkingTool(.marker,color:.systemYellow,width:18)}
    @objc func erase(){setMoving(false);canvas.tool=PKEraserTool(.vector)}
    @objc func undo(){canvas.undoManager?.undo()}
    @objc func previousPage(){turn(-1)}
    @objc func nextPage(){turn(1)}
    @objc private func pickPage() {
        let picker = UIAlertController(title:"페이지 이동",message:"1–\(pdf.pageCount)쪽",preferredStyle:.alert)
        picker.addTextField { field in
            field.placeholder = String(self.index + 1)
            field.keyboardType = .numberPad
            field.accessibilityLabel = "페이지 번호"
        }
        let go = UIAlertAction(title:"이동",style:.default) { [weak self, weak picker] _ in
            guard let self, let value = picker?.textFields?.first?.text, let page = Int(value) else { return }
            self.turn(page - 1 - self.index)
        }
        go.isEnabled = false
        picker.textFields?.first?.addAction(UIAction { [weak picker] _ in
            let page = Int(picker?.textFields?.first?.text ?? "") ?? 0
            go.isEnabled = (1...self.pdf.pageCount).contains(page)
        }, for:.editingChanged)
        picker.addAction(UIAlertAction(title:"취소",style:.cancel))
        picker.addAction(go)
        present(picker,animated:true)
    }
    private func turn(_ step:Int){let next=index+step;guard (0..<pdf.pageCount).contains(next),persist() else{return};index=next;loadPage()}
    private func queueFile()->URL{folder.appendingPathComponent(String(index+1)+".drawing")}
    private func loadPage(){
        guard let page=pdf.page(at:index) else{return}
        loading=true;defer{loading=false}
        scroll.minimumZoomScale=0.05;scroll.maximumZoomScale=8;scroll.zoomScale=1
        let bounds=page.bounds(for:.cropBox)
        let sideways=page.rotation % 180 != 0
        let width=sideways ? bounds.height : bounds.width
        let height=sideways ? bounds.width : bounds.height
        size=CGSize(width:1000,height:1000*height/max(1,width))
        paper.frame=CGRect(origin:.zero,size:size);pageView.frame=paper.bounds
        if pageView.document !== pdf{pageView.document=pdf}
        pageView.go(to:page);pageView.layoutIfNeeded()
        pageView.scaleFactor=pageView.scaleFactorForSizeToFit
        canvas.frame=paper.bounds;canvas.contentSize=size
        scroll.contentSize=size;scroll.contentOffset = .zero;fit()
        let cached=try? readJSON(PageEdit.self,queueFile())
        let lines=book.ink[String(index+1)] ?? []
        baseline=lines;cachedWidths.removeAll(keepingCapacity:true)
        if let cached, cached.after == lines, let bytes=cached.drawing,let original=try? PKDrawing(data:bytes){canvas.drawing=original}
        else{canvas.drawing=PKDrawing(strokes:lines.compactMap(makeStroke))}
        remember(canvas.drawing.strokes,lines)
        canvas.undoManager?.removeAllActions();modified=false
        count.setTitle("\(index+1) / \(pdf.pageCount)",for:.normal)
        count.sizeToFit()
        previousItem.isEnabled = index > 0
        nextItem.isEnabled = index + 1 < pdf.pageCount
        UserDefaults.standard.set(index,forKey:"page-"+book.file)
    }
    private func makeStroke(_ line:Line)->PKStroke?{
        let marker=line.tool=="형광펜",width:CGFloat=marker ? 18 : CGFloat(line.width ?? 3)
        let points=line.points.enumerated().compactMap{ (i,s) -> PKStrokePoint? in
            let parts=s.split(separator:",")
            guard parts.count==2,let x=Double(parts[0]),let y=Double(parts[1]) else{return nil}
            return PKStrokePoint(location:CGPoint(x:CGFloat(x),y:CGFloat(y)*size.height/1000),timeOffset:Double(i)*0.01,size:CGSize(width:width,height:width),opacity:1,force:1,azimuth:0,altitude:.pi/2)
        }
        guard !points.isEmpty else{return nil}
        let rgb=UInt32((line.color ?? "#214d3f").dropFirst(),radix:16) ?? 0x214d3f
        let color=UIColor(red:CGFloat((rgb>>16)&255)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
        return PKStroke(ink:PKInk(marker ? .marker : .pen,color:marker ? .systemYellow : color),path:PKStrokePath(controlPoints:points,creationDate:Date()))
    }
    private func remember(_ strokes:[PKStroke],_ lines:[Line]){
        originalLines.removeAll(keepingCapacity:true)
        for (stroke,line) in zip(strokes,lines){originalLines[stroke.path.creationDate]=line}
    }
    private func portable(_ stroke:PKStroke)->Line{
        if let original=originalLines[stroke.path.creationDate]{return original}
        var points=[String]()
        for p in stroke.path.interpolatedPoints(in:nil,by:.distance(2)){
            let v=p.location.applying(stroke.transform)
            let coord="\(Int(v.x.rounded())),\(Int((v.y*1000/size.height).rounded()))"
            if points.last != coord {points.append(coord)}
        }
        if points.count==1{points.append(points[0])}
        if stroke.ink.inkType == .marker{return Line(tool:"형광펜",points:points)}
        var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
        stroke.ink.color.getRed(&r,green:&g,blue:&b,alpha:&a)
        let hex=String(format:"#%02x%02x%02x",Int((r*255).rounded()),Int((g*255).rounded()),Int((b*255).rounded()))
        return Line(tool:"펜",points:points,color:hex,width:cachedWidths[stroke.path.creationDate] ?? Double(penWidth))
    }
    func canvasViewDrawingDidChange(_ canvasView:PKCanvasView){
        guard !loading else{return};modified=true;timer?.invalidate()
        guard !drawingInProgress else{return};timer=Timer.scheduledTimer(withTimeInterval:0.35,repeats:false){[weak self] _ in self?.saveOnBackground()}
    }
    func canvasViewDidBeginUsingTool(_ canvasView:PKCanvasView){drawingInProgress=true;updateGestures();timer?.invalidate()}
    func canvasViewDidEndUsingTool(_ canvasView:PKCanvasView){
        drawingInProgress=false
        updateGestures()
        if let stroke=canvasView.drawing.strokes.last,originalLines[stroke.path.creationDate] == nil{
            cachedWidths[stroke.path.creationDate]=Double(penWidth)
        }
        canvasViewDrawingDidChange(canvasView)
    }
    @objc func saveOnBackground(){_ = persist()}
    @discardableResult private func persist()->Bool{
        timer?.invalidate();guard modified else{return true}
        let drawing = canvas.drawing
        let lines = drawing.strokes.map(portable)
        if lines == baseline {modified=false;return true}
        let edit=PageEdit(doc:book.doc,file:book.file,title:book.title,page:index+1,change:UUID().uuidString.lowercased(),before:baseline,after:lines,drawing:drawing.dataRepresentation())
        do{
            guard let onEdit else{throw LibraryFailure("저장소가 연결되지 않았습니다.")}
            try onEdit(edit)
            baseline=edit.after;book.ink[String(index+1)]=edit.after
            remember(canvas.drawing.strokes,edit.after)
            try writeJSON(edit,queueFile());modified=false;return true
        }
        catch{title="저장 실패 · 기기 공간 확인";return false}
    }
}
