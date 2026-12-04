import Foundation
import Combine
import CryptoKit
import JavaScriptCore
import PDFKit

typealias Record = [String: Any]
struct Line: Codable, Equatable {
    var tool: String
    var points: [String]
    var color: String?
    var width: Double?
}
struct Book: Codable {
    let doc: String
    let file: String
    var title: String
    var ink: [String: [Line]]
}
struct PageEdit: Codable {
    var doc: String; var file: String; var title: String; var page: Int
    var change: String; var before: [Line]; var after: [Line]; var drawing: Data?
}
func readJSON<T: Decodable>(_ type: T.Type, _ url: URL) throws -> T {
    try JSONDecoder().decode(type, from: Data(contentsOf: url))
}
func writeJSON<T: Encodable>(_ value: T, _ file: URL) throws {
    try JSONEncoder().encode(value).write(to: file, options: [.atomic, .completeFileProtection])
}
struct LibraryFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}
private struct HTTPFailure: Error { let code: Int }
func uid() -> String { UUID().uuidString.lowercased() }
func jsonValue<T: Encodable>(_ value: T) throws -> Any {
    try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
}

@MainActor final class Vault: ObservableObject {
    @Published private(set) var docs: [Record] = []
    @Published private(set) var status = "서재 여는 중"
    let site: URL
    private let root: URL
    private let engine: JSContext
    private let session: URLSession
    private let fm = FileManager.default
    private var remote: [Record] = [], jobs: [Record] = []
    private var head: String?, next = 1, device = uid(), running = false, inFlight = 0
    private var later: Task<Void, Never>?
    private static var vaults=[URL:Vault]()
    static func open(_ site:URL) throws -> Vault {
        if let vault=vaults[site]{return vault}
        let vault=try Vault(site:site);vaults[site]=vault;return vault
    }
    private init(site: URL) throws {
        self.site = site
        let key = SHA256.hash(data: Data(site.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent(key)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 1800
        session = URLSession(configuration: config)
        guard let js = JSContext(), let source = Bundle.main.url(forResource: "SyncPlan", withExtension: "js") else { throw LibraryFailure("동기화 모듈을 열 수 없습니다.") }
        engine = js
        js.evaluateScript(try String(contentsOf: source, encoding: .utf8))
        if let saved = try readRecord("server.json") {
            head = saved["id"] as? String; remote = saved["docs"] as? [Record] ?? []
        }
        if let saved = try readRecord("changes.json") {
            guard let d = saved["device"] as? String, let n = saved["next"] as? Int, let j = saved["jobs"] as? [Record] else { throw LibraryFailure("기기 변경 기록을 확인해 주세요.") }
            device = d; next = n; jobs = j
        }
        try display()
    }
    private func readRecord(_ name: String) throws -> Record? {
        let file = root.appendingPathComponent(name)
        guard fm.fileExists(atPath: file.path) else { return nil }
        guard let value = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? Record else { throw LibraryFailure("서재 기록을 읽을 수 없습니다.") }
        return value
    }
    private func write(_ value: Record, _ name: String) throws {
        try JSONSerialization.data(withJSONObject: value).write(to: root.appendingPathComponent(name), options: [.atomic, .completeFileProtection])
    }
    private func plan(_ base: [Record], _ edits: [Record]) throws -> Record {
        guard let result = engine.objectForKeyedSubscript("planLibrary")?.call(withArguments: [base, edits, device]),
              let value = result.toDictionary() as? Record, value["docs"] is [Record] else { throw LibraryFailure("변경 기록을 합치지 못했습니다.") }
        return value
    }
    private func display() throws {
        docs = jobs.isEmpty ? remote : (try plan(remote, jobs)["docs"] as? [Record] ?? remote)
    }
    func stage(_ entry: Record) throws {
        var job = entry, updated = jobs
        job["seq"] = next; job["time"] = Int(Date().timeIntervalSince1970 * 1000)
        let intent=job
        let affected=docs.filter { row in
            let id=row["id"] as? String
            return id==job["doc"] as? String || id==job["fork"] as? String
        }
        guard let projected=try plan(affected,[intent])["docs"] as? [Record] else{throw LibraryFailure("수정 내용을 표시할 수 없습니다.")}
        // Keep the first baseline when several offline saves update the same page or text fields.
        if let last = updated.last, (last["seq"] as? Int ?? 0) > inFlight,
           let kind = job["kind"] as? String, kind != "create", kind == last["kind"] as? String,
           last["fork"] as? String == job["fork"] as? String, last["doc"] as? String == job["doc"] as? String,
           last["page"] as? Int == job["page"] as? Int,
           kind == "ink" || Set((last["after"] as? Record ?? [:]).keys) == Set((job["after"] as? Record ?? [:]).keys) {
            job["before"] = last["before"]; updated.removeLast()
        }
        updated.append(job)
        try write(["device":device,"next":next+1,"jobs":updated], "changes.json")
        next += 1; jobs = updated
        for doc in projected {
            if let index=docs.firstIndex(where:{$0["id"] as? String == doc["id"] as? String}) {docs[index]=doc}
            else {docs.append(doc)}
        }
        status = "이 기기에 저장 · 전송 대기"
        later?.cancel()
        later = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 1_200_000_000) } catch { return }
            await self?.sync()
        }
    }
    func folder(_ file: String) throws -> URL {
        guard UUID(uuidString: file) != nil else { throw LibraryFailure("PDF 식별자가 올바르지 않습니다.") }
        let dir = root.appendingPathComponent(file)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private func request(_ path: String, method: String = "GET", body: Data? = nil) -> URLRequest {
        var req = URLRequest(url: URL(string:"/api/"+path,relativeTo:site)!.absoluteURL)
        req.httpMethod = method; req.httpBody = body; req.cachePolicy = .reloadIgnoringLocalCacheData
        if method != "GET" {
            req.setValue("https://" + (site.host ?? ""), forHTTPHeaderField: "Origin")
            req.setValue(method == "PUT" ? "application/pdf" : "application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }
    private func checked(_ response: URLResponse) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard response.url?.host == site.host, (200..<300).contains(code) else { throw HTTPFailure(code: code) }
    }
    private func api(_ path: String, method: String = "GET", body: Data? = nil) async throws -> Record {
        let (data, response) = try await session.data(for: request(path, method: method, body: body))
        try checked(response)
        guard let result = try JSONSerialization.jsonObject(with: data) as? Record else { throw LibraryFailure("서버 응답을 확인해 주세요.") }
        return result
    }
    func bookFile(_ file: String) async throws -> URL {
        let url = try folder(file).appendingPathComponent("book.pdf")
        if fm.fileExists(atPath: url.path) { return url }
        let (temp, response) = try await session.download(for: request("file/"+file))
        try checked(response)
        guard let pdf = PDFDocument(url: temp), pdf.pageCount > 0 else { throw LibraryFailure("PDF를 읽을 수 없습니다.") }
        if !fm.fileExists(atPath: url.path) { try fm.moveItem(at: temp, to: url) }
        return url
    }
    func importPDF(_ source:URL) throws -> Record {
        let scoped=source.startAccessingSecurityScopedResource()
        defer{if scoped{source.stopAccessingSecurityScopedResource()}}
        let size=try source.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
        guard (1...300*1024*1024).contains(size), let pdf=PDFDocument(url:source),pdf.pageCount>0 else{throw LibraryFailure("300MB 이하의 PDF를 선택하세요.")}
        let file=uid(),id=uid(),dir=try folder(file)
        try fm.copyItem(at:source,to:dir.appendingPathComponent("book.pdf"))
        var doc:Record=["id":id,"file":file,"title":source.deletingPathExtension().lastPathComponent,"name":source.lastPathComponent,"text":"","folder":"","ink":Record(),"time":Int(Date().timeIntervalSince1970*1000)]
        if size>8*1024*1024{doc["book"]=["id":file,"size":size] as Record}
        try stage(["kind":"create","doc":id,"fork":uid(),"seed":doc])
        return doc
    }
    private func upload(_ doc:Record,file:String) async throws {
        let url=try folder(file).appendingPathComponent("book.pdf")
        guard let size=(doc["book"] as? Record)?["size"] as? Int else{
            let (_,response)=try await session.upload(for:request("file/"+file,method:"PUT"),fromFile:url)
            try checked(response);return
        }
        let route="book/"+file+"?size="+String(size),chunk=8*1024*1024
        let state=try await api(route)
        if state["complete"] as? Bool == true{return}
        let received=Set(state["parts"] as? [Int] ?? [])
        let handle=try FileHandle(forReadingFrom:url);defer{try? handle.close()}
        for index in 0..<((size+chunk-1)/chunk) where !received.contains(index){
            try handle.seek(toOffset:UInt64(index*chunk))
            let count=min(chunk,size-index*chunk)
            guard let bytes=try handle.read(upToCount:count),bytes.count==count else{throw LibraryFailure("기기의 PDF 원본을 확인해 주세요.")}
            _ = try await api(route+"&part="+String(index),method:"PUT",body:bytes)
        }
        _ = try await api(route,method:"POST")
    }
    private func commit(_ docs: [Record], id: String?, through: Int) throws {
        try write(["id":(id as Any?) ?? NSNull(),"docs":docs], "server.json")
        head = id; remote = docs
        if through > 0 {
            let rest = jobs.filter { ($0["seq"] as? Int ?? 0) > through }
            try write(["device":device,"next":next,"jobs":rest], "changes.json"); jobs = rest
        }
        try display()
    }
    func sync() async {
        guard !running else { return }
        running = true
        defer { running = false; inFlight = 0 }
        do {
            for _ in 0..<3 {
                let id = try await api("head")["id"] as? String
                var latest = remote
                if id != head {
                    if let id {
                        guard UUID(uuidString:id) != nil else{throw LibraryFailure("서재 버전이 올바르지 않습니다.")}
                        let query=head.map{"?changes=1&since="+$0} ?? ""
                        let revision=try await api("revision/"+id+query)
                        guard let records=engine.objectForKeyedSubscript("readLibraryRevision")?.call(withArguments:[remote,revision])?.toArray() as? [Record] else{throw LibraryFailure("서재 기록을 읽을 수 없습니다.")}
                        latest=records
                    }
                    else { latest = [] }
                }
                let edits = jobs
                guard !edits.isEmpty else {
                    if id != head { try commit(latest, id:id, through:0) }
                    status = "동기화됨"; return
                }
                inFlight = edits.last?["seq"] as? Int ?? 0
                let planned = try plan(latest, edits)
                guard let patches = planned["patches"] as? [Record], let result = planned["docs"] as? [Record], let order = planned["order"] as? [String] else { throw LibraryFailure("동기화 자료가 올바르지 않습니다.") }
                if patches.isEmpty { try commit(latest,id:id,through:inFlight);status = jobs.isEmpty ? "동기화됨" : "전송 대기";return }
                for edit in edits where edit["kind"] as? String == "create" {
                    if let seed = edit["seed"] as? Record, let file = seed["file"] as? String, !latest.contains(where: { $0["file"] as? String == file }) {
                        try await upload(seed,file:file)
                    }
                }
                let revision = uid()
                let payload: Record = ["id":revision,"parent":(id as Any?) ?? NSNull(),"message":"모바일 자동 동기화","time":Int(Date().timeIntervalSince1970*1000),"changes":true,"docs":patches,"order":order]
                do { _ = try await api("push",method:"POST",body:JSONSerialization.data(withJSONObject:payload)) }
                catch let e as HTTPFailure where e.code == 409 { continue }
                try commit(result,id:revision,through:inFlight);status = jobs.isEmpty ? "동기화됨" : "이 기기에 저장 · 전송 대기";return
            }
            status = "동시 수정 중 · 잠시 후 다시 연결"
        } catch let error as HTTPFailure {
            status = error.code == 403 ? "접근 거부 · Tailscale 계정을 확인하세요" : "서버 응답 "+String(error.code)+" · 재시도 대기"
        } catch { status = jobs.isEmpty ? "오프라인 · 기기에 보관된 자료" : "이 기기에 저장 · 연결되면 재전송" }
    }
}
