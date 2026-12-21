import SwiftUI

let storage = URL.applicationSupportDirectory.appending(path: "TorrentFlow")
func bytes(_ n:Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(n), countStyle:.file) }
func rate(_ n:Int) -> Int32 { Int32(clamping: min(max(n,0),2097151)*1024) }

struct Transfer: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var source:String
    var folder:String
    var paused = false
    var sequential = false
    var tag = ""
    var down = 0, up = 0
    var scheduled:Date?
    var fileIndex:Int?
    var displayName:String?
    var resume:URL { storage.appending(path:id+".fastresume") }
    var waiting:Bool { scheduled != nil }
    func apply() { controlTask(id, paused || waiting, rate(down), rate(up), sequential) }
}

struct Stats {
    var data:[String:Any] = [:]
    func value(_ key:String)->Int { data[key] as? Int ?? 0 }
    var files:[String] { data["files"] as? [String] ?? [] }
    var name:String { (data["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Retrieving metadata…" }
    var error:String { data["error"] as? String ?? "" }
    var complete:Bool { data["complete"] as? Bool == true }
    var progress:Double { complete ? 1 : min(1,Double(value("done")) / Double(max(1,value("size")))) }
    func state(_ job:Transfer)->String {
        if !error.isEmpty { return error }
        if job.waiting { return "Scheduled" }
        if job.paused { return "Paused" }
        if complete { return "Seeding" }
        if data["checking"] as? Bool == true { return "Checking" }
        return files.isEmpty ? "Finding metadata" : "Downloading"
    }
}

final class Library:ObservableObject {
    @Published var jobs:[Transfer] = []
    @Published var snapshots:[String:Stats] = [:]
    @Published var message:String?
    @Published var history:[Int] = []
    @Published var down = UserDefaults.standard.integer(forKey:"down")
    @Published var up = UserDefaults.standard.integer(forKey:"up")
    private var active = Set<String>()
    private var ticks = 0
    private let index = storage.appending(path:"library.json")
    private var writable = false
    init(){
        do {
            try FileManager.default.createDirectory(at:storage,withIntermediateDirectories:true)
            if FileManager.default.fileExists(atPath:index.path) {
                jobs = try JSONDecoder().decode([Transfer].self,from:Data(contentsOf:index))
            }
            writable = true
            for job in jobs { restore(job) }
            tick()
        } catch { message = error.localizedDescription }
    }
    func limits(){
        UserDefaults.standard.set(down,forKey:"down")
        UserDefaults.standard.set(up,forKey:"up")
        if !active.isEmpty { bandwidth(rate(down),rate(up)) }
    }
    @discardableResult func restore(_ job:Transfer)->Bool {
        if active.isEmpty { bandwidth(rate(down),rate(up)) }
        let err = startTask(job.id,job.source,job.folder,job.resume.path,job.paused || job.waiting,Int32(job.fileIndex ?? -1))
        guard err.isEmpty else {
            snapshots[job.id] = Stats(data:["error":err])
            return false
        }
        active.insert(job.id)
        job.apply()
        refresh(job)
        return true
    }
    func add(_ job:Transfer)->Bool {
        guard writable else { message = "Library unavailable"; return false }
        guard restore(job) else {
            message = snapshots.removeValue(forKey:job.id)?.error
            return false
        }
        jobs.insert(job,at:0)
        save(true)
        return true
    }
    func update(_ job:Transfer){
        guard let i = jobs.firstIndex(where:{$0.id == job.id}) else {return}
        jobs[i] = job
        if active.contains(job.id) { job.apply() } else { restore(job) }
        save()
    }
    func remove(_ job:Transfer){
        forgetTask(job.id)
        active.remove(job.id)
        snapshots[job.id] = nil
        jobs.removeAll{$0.id == job.id}
        save()
        try? FileManager.default.removeItem(at:job.resume)
    }
    func save(_ flush:Bool = false){
        guard writable else {return}
        do { try JSONEncoder().encode(jobs).write(to:index,options:.atomic) }
        catch { message = error.localizedDescription }
        if flush {
            for j in jobs where active.contains(j.id) {
                let err = checkpoint(j.id,j.resume.path)
                if !err.isEmpty { message = err }
            }
        }
    }
    func refresh(_ j:Transfer){
        var data=pollTask(j.id)
        if let name=j.displayName {data["name"]=name}
        snapshots[j.id]=Stats(data:data)
    }
    func tick(){
        for var j in jobs {
            if let date = j.scheduled, date <= Date() { j.scheduled = nil; update(j) }
            if active.contains(j.id) { refresh(j) }
        }
        history = Array(history.suffix(59)) + [total("down")]
        ticks += 1
        if ticks % 30 == 0 { save(true) }
    }
    func total(_ key:String)->Int { snapshots.values.reduce(0){$0+$1.value(key)} }
}
