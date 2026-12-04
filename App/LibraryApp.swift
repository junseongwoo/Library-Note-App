import SwiftUI
import PDFKit
import UniformTypeIdentifiers

@main struct LibraryApp: App {
    @AppStorage("library-server") private var server = ""
    var body: some Scene {
        WindowGroup {
            if let url = serverURL(server) {
                VaultHost(site:url, changeServer:{ server="" }).id(url)
            } else { ServerSetup { server = $0.absoluteString } }
        }
    }
}

private func serverURL(_ text: String) -> URL? {
    guard let parts = URLComponents(string:text.trimmingCharacters(in:.whitespacesAndNewlines)),
          parts.scheme == "https", let host = parts.host?.lowercased(), host.hasSuffix(".ts.net"),
          parts.port == nil, parts.user == nil, parts.password == nil,
          parts.query == nil, parts.fragment == nil, ["","/"].contains(parts.path) else { return nil }
    return URL(string:"https://"+host)
}
private struct ServerSetup: View {
    let connect: (URL)->Void
    @State private var address = ""
    @State private var hint = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("개인 서재 주소") {
                    TextField("https://…ts.net", text:$address).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    Button("이 서재 열기") {
                        if let url = serverURL(address) { connect(url) }
                        else { hint = "PC의 기기 연결 메뉴에 표시되는 https://…ts.net 주소를 입력하세요." }
                    }
                    if !hint.isEmpty { Text(hint) }
                }
            }.navigationTitle("LIBRARY 연결")
        }
    }
}
private struct VaultHost: View {
    let site: URL
    let changeServer: ()->Void
    @State private var vault: Vault?
    @State private var error = ""
    var body: some View {
        Group {
            if let vault { Shelf(vault:vault, changeServer:changeServer) }
            else if !error.isEmpty { VStack { Text(error); Button("서버 주소 확인", action:changeServer) } }
            else { ProgressView() }
        }.task { do { vault=try Vault.open(site) } catch { self.error=error.localizedDescription } }
    }
}
private func titleOf(_ row:Record) -> String {
    for key in ["title","name","text"] {
        if let str=row[key] as? String,let first=str.split(whereSeparator:{ $0.isNewline }).first { return String(first.prefix(100)) }
    }
    return "제목 없는 메모"
}
private func seedOf(_ row:Record) -> Record {
    var seed=row
    seed.removeValue(forKey:"ink");seed.removeValue(forKey:"nativeClock")
    return seed
}
private struct Selection: Identifiable {
    let id:String
    let row:Record
}
@MainActor private struct Shelf: View {
    @ObservedObject var vault:Vault
    let changeServer:()->Void
    @Environment(\.scenePhase) private var phase
    @State private var filter=UIDevice.current.userInterfaceIdiom == .pad ? "PDF" : "메모"
    @State private var query=""
    @State private var importing=false
    @State private var selection:Selection?
    @State private var error=""
    var rows:[Record] {
        vault.docs.filter { doc in
            let name=(doc["name"] as? String ?? "").lowercased()
            let pdf=name.hasSuffix(".pdf") && doc["file"] is String
            return (pdf || doc["file"] == nil) &&
                (filter=="전체" || (filter=="PDF" ? pdf : (!pdf || doc["handwritten"] as? Bool == true))) &&
                (query.isEmpty || titleOf(doc).localizedCaseInsensitiveContains(query) || (doc["text"] as? String ?? "").localizedCaseInsensitiveContains(query))
        }.sorted{ ($0["time"] as? Double ?? 0) > ($1["time"] as? Double ?? 0) }
    }
    func create(_ paper:String?,name:String="") {
        do {
            let id=uid()
            var row:Record=["id":id,"title":"","text":"","folder":"","time":Int(Date().timeIntervalSince1970*1000)]
            if let paper {
                guard let bundled=Bundle.main.url(forResource:paper,withExtension:"pdf") else {throw LibraryFailure("노트 용지를 열 수 없습니다.")}
                let file=uid(),target=try vault.folder(file).appendingPathComponent("book.pdf")
                try FileManager.default.copyItem(at:bundled,to:target)
                row["title"]="손글씨 메모 · "+Date().formatted(date:.abbreviated,time:.shortened)
                row["file"]=file;row["name"]=name+".pdf";row["handwritten"]=true;row["ink"]=Record()
            }
            try vault.stage(["kind":"create","doc":id,"fork":uid(),"seed":row])
            selection=Selection(id:id,row:row)
        } catch {self.error=error.localizedDescription}
    }
    var body:some View {
        NavigationStack {
            List {
                Picker("자료 분류",selection:$filter){ForEach(["전체","PDF","메모"],id:\.self){Text($0)}}.pickerStyle(.segmented)
                ForEach(rows.compactMap{ record -> Selection? in
                    guard let id=record["id"] as? String else{return nil};return Selection(id:id,row:record)
                }) { item in
                    Button {selection=item} label:{
                        Label(titleOf(item.row),systemImage:item.row["file"] == nil ? "note.text" : "book")
                    }
                }
            }.navigationTitle("LIBRARY").searchable(text:$query,prompt:"자료 검색")
            .toolbar {
                ToolbarItem(placement:.topBarLeading) { Menu {
                    Button("PDF 가져오기"){importing=true}
                    Button("지금 동기화"){Task{await vault.sync()}}
                    Link("홈 화면용 웹 서재 열기", destination:vault.site)
                    Button("서버 주소 변경",action:changeServer)
                } label:{Image(systemName:"ellipsis.circle").accessibilityLabel("서재 메뉴")} }
                ToolbarItem(placement:.topBarTrailing){Button{create(nil)}label:{Image(systemName:"square.and.pencil").accessibilityLabel("새 메모")}}
                ToolbarItem(placement:.topBarTrailing){Menu {
                    ForEach(["ruled","blank","grid","dotted","cornell"],id:\.self){ key in
                        let name=["ruled":"줄노트","blank":"무지","grid":"모눈","dotted":"도트","cornell":"코넬"][key]!
                        Button(name){create(key,name:name)}
                    }
                } label:{Image(systemName:"pencil.tip").accessibilityLabel("손글씨 메모")}}
            }
            .safeAreaInset(edge:.bottom){Text(vault.status).font(.footnote).foregroundStyle(.secondary).padding(6)}
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.pdf]){result in
            do{let row=try vault.importPDF(result.get());if let id=row["id"] as? String{selection=Selection(id:id,row:row)}}
            catch{self.error=error.localizedDescription}
        }
        .fullScreenCover(item:$selection){item in
            if let file=item.row["file"] as? String {
                PDFScreen(vault:vault,row:item.row,file:file,exit:{selection=nil})
            } else {NoteScreen(vault:vault,row:item.row,exit:{selection=nil})}
        }
        .task(id:phase){
            guard phase == .active else{return}
            while !Task.isCancelled {
                await vault.sync()
                do {try await Task.sleep(nanoseconds:10_000_000_000)} catch{return}
            }
        }
        .alert("서재",isPresented:Binding(get:{!error.isEmpty},set:{if !$0{error=""}})){Button("확인") {}} message:{Text(error)}
    }
}
@MainActor private struct NoteScreen: View {
    @ObservedObject var vault:Vault
    let row:Record, exit:()->Void
    @Environment(\.scenePhase) private var phase
    @State private var title:String
    @State private var bodyText:String
    @State private var savedTitle:String
    @State private var savedText:String
    @State private var fork=uid()
    @State private var error=""
    @FocusState private var editing:Bool
    init(vault:Vault,row:Record,exit:@escaping()->Void) {
        self.vault=vault;self.row=row;self.exit=exit
        let title=row["title"] as? String ?? "",text=row["text"] as? String ?? ""
        _title=State(initialValue:title);_savedTitle=State(initialValue:title)
        _bodyText=State(initialValue:text);_savedText=State(initialValue:text)
    }
    @discardableResult private func save()->Bool{
        var before=[String:String](),after=[String:String]()
        if title != savedTitle {before["title"]=savedTitle;after["title"]=title}
        if bodyText != savedText {before["text"]=savedText;after["text"]=bodyText}
        guard !after.isEmpty else{return true}
        guard let id=row["id"] as? String else{return false}
        do {
            try vault.stage(["kind":"note","doc":id,"fork":fork,"seed":seedOf(row),"before":before,"after":after])
            savedTitle=title;savedText=bodyText;error="";return true
        } catch {self.error=error.localizedDescription;return false}
    }
    var body:some View {
        NavigationStack {
            VStack(alignment:.leading){
                TextField("제목 없는 메모",text:$title).font(.title2.bold())
                Divider()
                TextEditor(text:$bodyText).focused($editing)
                Text(error.isEmpty ? vault.status : error).font(.footnote)
            }.padding().navigationTitle("메모").navigationBarTitleDisplayMode(.inline)
            .toolbar{ToolbarItem(placement:.topBarLeading){Button("서재"){if save(){exit()}}}}
        }.task(id:[title,bodyText]){
            do{try await Task.sleep(nanoseconds:300_000_000)}catch{return}
            save()
        }.onAppear{if bodyText.isEmpty{editing=true}}
        .onChange(of:phase){ _,newPhase in if newPhase != .active{save()} }
        .onDisappear{save()}
    }
}
private struct PDFScreen:View {
    @ObservedObject var vault:Vault
    let row:Record,file:String,exit:()->Void
    @State private var document:PDFDocument?
    @State private var error=""
    @State private var fork=uid()
    var body:some View {
        Group {
            if let document {
                NativePaper(vault:vault,row:row,file:file,pdf:document,fork:fork,exit:exit)
                    .ignoresSafeArea()
            } else {
                VStack(spacing:16){
                    if error.isEmpty {ProgressView("교재 여는 중…")}else{Text(error)}
                    Button("서재로",action:exit)
                }
            }
        }.task {
            do{
                let url=try await vault.bookFile(file)
                guard let pdf=PDFDocument(url:url),pdf.pageCount>0 else{throw LibraryFailure("PDF를 열 수 없습니다.")}
                document=pdf
            }catch{self.error=error.localizedDescription}
        }
    }
}
@MainActor private struct NativePaper:UIViewControllerRepresentable {
    let vault:Vault,row:Record,file:String,pdf:PDFDocument,fork:String,exit:()->Void
    func makeUIViewController(context:Context)->UINavigationController {
        do{
            let ink=try JSONDecoder().decode([String:[Line]].self,from:JSONSerialization.data(withJSONObject:row["ink"] ?? Record()))
            guard let id=row["id"] as? String,UUID(uuidString:id) != nil else{throw LibraryFailure("PDF 자료 식별자를 확인해 주세요.")}
            let book=Book(doc:id,file:file,title:titleOf(row),ink:ink)
            let reader=WritingController(book:book,folder:try vault.folder(file).appendingPathComponent(id,isDirectory:true),pdf:pdf)
            try FileManager.default.createDirectory(at:reader.folder,withIntermediateDirectories:true)
            reader.onExit=exit
            reader.onEdit={edit in
                try vault.stage(["kind":"ink","doc":id,"fork":fork,"seed":seedOf(row),"page":edit.page,"before":try jsonValue(edit.before),"after":try jsonValue(edit.after)])
            }
            return UINavigationController(rootViewController:reader)
        }catch{
            let controller=UIViewController();controller.title=error.localizedDescription
            controller.navigationItem.leftBarButtonItem=UIBarButtonItem(title:"서재",primaryAction:UIAction{_ in exit()})
            return UINavigationController(rootViewController:controller)
        }
    }
    func updateUIViewController(_ controller:UINavigationController,context:Context){
        controller.topViewController?.navigationItem.prompt=vault.status
    }
}
