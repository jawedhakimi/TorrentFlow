import SwiftUI

#if SESSION_TEST
let storage = URL(filePath:FileManager.default.currentDirectoryPath).appending(path:"session-library")
#else
let storage = URL.applicationSupportDirectory.appending(path: "TorrentFlow")
#endif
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
    var pack:[Int]?
    var episodeIDs:[Int:String]?
    var indices:[NSNumber] {(pack ?? fileIndex.map{[$0]} ?? []).map{NSNumber(value:$0)}}
    var displayName:String?
    var film:Film?
    var resume:URL { storage.appending(path:id+".fastresume") }
    var waiting:Bool { scheduled != nil }
    func apply() { controlTask(id, paused || waiting, rate(down), rate(up), sequential) }
}

struct Stats {
    var data:[String:Any] = [:]
    func value(_ key:String)->Int { data[key] as? Int ?? 0 }
    var files:[String] { data["files"] as? [String] ?? [] }
    var media:[String:[Int]] {data["video"] as? [String:[Int]] ?? [:]}
    static func native(_ path:String)->Bool {["mp4","m4v","mov","mp3","m4a"].contains(URL(filePath:path).pathExtension.lowercased())}
    static func video(_ path:String)->Bool {["mp4","m4v","mov","mkv","avi","webm","ts","m2ts","mpg","mpeg","wmv","flv"].contains(URL(filePath:path).pathExtension.lowercased())}
    var primary:String? {files.filter(Self.video).max{(media[$0]?.last ?? 0)<(media[$1]?.last ?? 0)}}
    func downloadURL(_ job:Transfer,index:Int?=nil)->URL? {
        guard complete else{return nil}
        let preferred=(index ?? job.fileIndex).flatMap{target in files.first{media[$0]?.first==target}}
        guard let path=preferred ?? primary ?? files.first else{return nil}
        return URL(filePath:job.folder,directoryHint:.isDirectory).appending(path:path)
    }
    func revealDownload(_ job:Transfer,index:Int?=nil){
        if let url=downloadURL(job,index:index),FileManager.default.fileExists(atPath:url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.selectFile(nil,inFileViewerRootedAtPath:job.folder)
        }
    }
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
    @Published var stream:Transfer?
    @Published var streamingStatus=""
    private(set) var saving:Transfer?
    private(set) var saveError=""
    private var launched=false
    private(set) var upcoming:Transfer?
    private var warming=false
    private var playingIndex:Int32?
    private var samePackNext:Int32?
    private var watched=false
    private var privateSession=false
    func beginCache(_ id:String,index:Int32){
        guard stream?.id==id,playingIndex != index,saving==nil else{return}
        if cacheVideo(id,index,-1) {playingIndex=index;watched=false;samePackNext=nil}
    }
    func finishedCache(_ id:String){
        guard let job=stream,job.id==id,saving==nil else{return}
        watched=true
        if samePackNext==nil {
            // Leave the player window up for the next-episode countdown.
            forgetTask(id);active.remove(id);snapshots[id]=nil
            stream=nil;launched=false;playingIndex=nil
            StreamCache.close(job,retain:false)
        }
    }
    func prepareNext(_ request:Transfer,from id:String){
        guard Preferences.prefetch,blocked.isEmpty,saving==nil,upcoming==nil,
              stream?.id==id || jobs.contains(where:{$0.id==id}),
              !jobs.contains(where:{$0.source==request.source}) else{return}
        if let current=stream,current.source==request.source {
            if let index=playingIndex,let next=request.fileIndex,Int(index) != next,
               cacheVideo(current.id,index,Int32(next)) {samePackNext=Int32(next);applyLimits(current)}
            return
        }
        guard let job=try? StreamCache.prepare(request) else{return}
        upcoming=job;warming=false
        if !restore(job){releaseUpcoming(retain:false)}
    }
    private func releaseUpcoming(retain:Bool){
        guard let job=upcoming else{return}
        forgetTask(job.id);active.remove(job.id);snapshots[job.id]=nil
        StreamCache.close(job,retain:retain && warming && !privateSession)
        upcoming=nil;warming=false
    }
    private func updateUpcoming(){
        guard let job=upcoming else{return}
        guard Preferences.prefetch,blocked.isEmpty,!Playback.shared.jobID.isEmpty else{
            releaseUpcoming(retain:true);return
        }
        refresh(job)
        guard let stats=snapshots[job.id],stats.error.isEmpty else{releaseUpcoming(retain:false);return}
        let current=stream.flatMap{snapshots[$0.id]?.value("done")} ?? 0
        if Preferences.limit>0 && (current+stats.value("done"))/1073741824>=Preferences.limit {
            releaseUpcoming(retain:false);return
        }
        if !warming,let file=stats.primary,let index=stats.media[file]?.first {
            warming=cacheVideo(job.id,Int32(index),-1)
        }
        if stats.complete {controlTask(job.id,true,0,0,false)}
    }
    func cleanCache(){StreamCache.clean(excluding:stream?.folder,next:upcoming?.folder)}

    private var active = Set<String>()
    var activeIDs:Set<String> {active}
    @Published var tunnel=""
    var verifiedVPN=""
    var lastVPNCheck=Date.distantPast
    var uploadCount:Int { snapshots.values.filter{$0.value("up")>0}.count }
    static func seedLimitReached(_ stats:Stats, minutes:Int)->Bool {
        stats.complete && minutes>=0 && stats.value("finishedSeconds")/60>=minutes
    }
    var checkingVPN=false
    @Published var blocked=""
    var alternatives=[Alternate]()
    private var resumeAlternates:Task<Void,Never>?
    var pendingPosition=0
    var startedWatching=Date()
    var announced=Set<String>()
    private var ticker:Timer?
    private var termination:NSObjectProtocol?
    deinit {
        ticker?.invalidate()
        if let termination {NotificationCenter.default.removeObserver(termination)}
    }
    @Published private(set) var priorityID:String?
    private var playingID=""
    private var playbackLimited=false
    func prioritize(_ id:String?) {
        priorityID=id
        playingID=Playback.shared.jobID
        for job in jobs where active.contains(job.id) {applyLimits(job)}
    }
    func effectiveDown(_ job:Transfer)->Int {
        guard stream?.id != job.id,Playback.shared.jobID != job.id else{return job.down}
        if priorityID==nil {
            guard !Playback.shared.jobID.isEmpty,Preferences.defaults.object(forKey:"favorPlayback") as? Bool != false,
                  snapshots[Playback.shared.jobID]?.complete==false else{return job.down}
            return job.down>0 ? min(job.down,128):128
        }
        guard priorityID != job.id else{return job.down}
        return job.down>0 ? min(job.down,32):32
    }
    func applyLimits(_ job:Transfer) {
        guard blocked.isEmpty else {controlTask(job.id,true,0,0,false);return}
        var current=job
        current.down=effectiveDown(job)
        current.apply()
    }
    private var ticks = 0
    private let index = storage.appending(path:"library.json")
    private var writable = false
    init(){
        Playback.shared.library=self
        #if !SESSION_TEST
        let timer=Timer(timeInterval:1,repeats:true){[weak self] _ in self?.tick()}
        RunLoop.main.add(timer,forMode:.common)
        ticker=timer
        termination=NotificationCenter.default.addObserver(forName:NSApplication.willTerminateNotification,object:nil,queue:.main){[weak self] _ in
            self?.ticker?.invalidate()
            Playback.shared.stop()
            self?.stopStream()
            self?.save(true)
            shutdownEngine()
        }
        #endif
        monitorPolicy()
        #if !SESSION_TEST
        StreamCache.clean(excluding:nil)
        #endif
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
        monitorPolicy()
        if active.isEmpty { bandwidth(rate(down),rate(up)) }
        let err = startPack(job.id,job.source,job.folder,job.resume.path,job.paused || job.waiting || !blocked.isEmpty,job.indices,stream?.id==job.id || upcoming?.id==job.id)
        guard err.isEmpty else {
            snapshots[job.id] = Stats(data:["error":err])
            return false
        }
        active.insert(job.id)
        if blocked.isEmpty {applyLimits(job)} else {controlTask(job.id,true,0,0,false)}
        refresh(job)
        return true
    }
    func add(_ job:Transfer,persist:Bool=true)->Bool {
        guard writable else { message = "Library unavailable"; return false }
        guard restore(job) else {
            message = snapshots.removeValue(forKey:job.id)?.error
            return false
        }
        jobs.insert(job,at:0)
        if persist {save(true)}
        return true
    }
    func match(_ id:String,_ film:Film){
        guard let i=jobs.firstIndex(where:{$0.id==id}) else{return}
        jobs[i].film=film
        save()
    }
    func update(_ job:Transfer){
        guard let i = jobs.firstIndex(where:{$0.id == job.id}) else {return}
        jobs[i] = job
        if active.contains(job.id) { if blocked.isEmpty {applyLimits(job)} } else { restore(job) }
        save()
    }
    func remove(_ job:Transfer){
        if Playback.shared.jobID==job.id {Playback.shared.stop()}
        ViewingHistory.shared.forgetTransfer(job.id)
        forgetTask(job.id)
        active.remove(job.id)
        snapshots[job.id] = nil
        jobs.removeAll{$0.id == job.id}
        if priorityID==job.id {prioritize(nil)}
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
    private var cachedFilms=Set<String>()
    func refresh(_ j:Transfer){
        var data=pollTask(j.id)
        if let name=j.displayName {data["name"]=name}
        let stats=Stats(data:data)
        #if !SESSION_TEST
        if stats.complete,stream?.id != j.id,let film=j.film,cachedFilms.insert(film.id).inserted {
            Task {_ = await PosterStore.shared.poster(film)}
        }
        #endif
        if let prior=snapshots[j.id],!prior.files.isEmpty,!prior.complete,stats.complete,stream?.id != j.id,announced.insert(j.id).inserted {
            Preferences.notify(stats.name)
        }
        snapshots[j.id]=stats
    }
    func watch(_ request:Transfer){watch(request,alternates:[],position:0)}
    func watch(_ request:Transfer,alternates:[Alternate],position:Int=0){
        monitorPolicy()
        guard blocked.isEmpty else {message=blocked;return}
        guard saving==nil else{message="Wait for the current video to move.";return}
        saveError=""
        let promote=upcoming.flatMap{$0.source==request.source && $0.fileIndex==request.fileIndex ? $0:nil}
        if promote != nil {upcoming=nil;warming=false}
        if let current=stream,current.source==request.source,let index=request.fileIndex,
           samePackNext==Int32(index),cacheVideo(current.id,Int32(index),-1) {
            Playback.shared.stop()
            var next=request
            next.id=current.id;next.folder=current.folder
            stream=next;watched=false;launched=false;playingIndex=nil;samePackNext=nil
            startedWatching=Date();pendingPosition=position;alternatives=alternates
            applyLimits(next)
            updateStream()
            return
        }
        stopStream()
        if let existing=jobs.first(where:{$0.source==request.source}),let stats=snapshots[existing.id] {
            guard !existing.waiting, !existing.paused || stats.complete else {message="Resume this transfer in your library first.";return}
            let path=request.fileIndex.map{index in stats.files.first{stats.media[$0]?.first==index}} ?? stats.primary
            guard let path else {message="This torrent is already active. Check its selected files in All transfers.";return}
            Playback.shared.play(existing,stats,path,position:position){[weak self] in self?.message=$0}
            return
        }
        alternatives=alternates
        startedWatching=Date()
        pendingPosition=position
        readAheadMB(4)
        privateSession=Preferences.privateMode
        watched=false;playingIndex=nil;samePackNext=nil
        if let promote {
            stream=promote
            applyLimits(promote)
            updateStream()
            return
        }
        do {
            let job=try StreamCache.prepare(request)
            stream=job
            streamingStatus="Finding peers…"
            if !restore(job){message=snapshots[job.id]?.error;stopStream()}
        }catch {message=error.localizedDescription}
    }
    func keep(_ id:String,index:Int32,folder:URL){
        guard writable, saving==nil, var job=stream,job.id==id else {
            saveError="The stream cannot be saved right now.";return
        }
        job.folder=folder.path
        job.fileIndex=Int(index)
        job.pack=nil
        job.sequential=true
        saveError=keepVideo(id,index,job.folder)
        if saveError.isEmpty {saving=job}
    }
    func finishMove(){
        guard let job=saving else{return}
        let result=moveResult(job.id)
        if result=="pending" {return}
        saving=nil
        guard result.isEmpty else {saveError=result;return}
        let temp=stream?.folder
        stream=nil
        launched=false
        jobs.insert(job,at:0)
        if blocked.isEmpty {applyLimits(job)} else {controlTask(job.id,true,0,0,false)}
        refresh(job)
        save(true)
        let dir=FileManager.default.temporaryDirectory.appending(path:"TorrentFlow-"+job.id)
        if temp==dir.path {try? FileManager.default.removeItem(at:dir)}
    }
    func stopStream(discard:Bool=false){
        resumeAlternates?.cancel();resumeAlternates=nil
        releaseUpcoming(retain:!discard)
        guard saving==nil else{return}
        guard let job=stream else{return}
        if Playback.shared.jobID==job.id {Playback.shared.stop()}
        forgetTask(job.id)
        active.remove(job.id)
        snapshots[job.id]=nil
        stream=nil
        launched=false
        StreamCache.close(job,retain:!discard && playingIndex != nil && !watched && !privateSession)
        playingIndex=nil;samePackNext=nil;watched=false
    }
    func updateStream(){
        if saving != nil {finishMove();return}
        guard let job=stream else{return}
        if launched && Playback.shared.jobID != job.id {stopStream();return}
        refresh(job)
        guard let stats=snapshots[job.id] else{return}
        let bytesReceived=(stats.data["verified"] as? [String:Int])?.values.reduce(0,+) ?? stats.value("done")
        if Preferences.limit>0 && bytesReceived/1073741824>=Preferences.limit {
            message="Temporary cache limit reached. Increase the limit in Settings or download the video."
            stopStream();return
        }
        if (!launched && Date().timeIntervalSince(startedWatching)>25 || !stats.error.isEmpty) && !alternatives.isEmpty && Preferences.fallback {
            fallbackFrom(job.id,seconds:Playback.shared.position);return
        }
        if !stats.error.isEmpty {message=stats.error;stopStream();return}
        streamingStatus="Finding video · "+String(stats.value("peers"))+" peers · "+bytes(stats.value("down"))+"/s"
        if playingIndex != nil {
            if stats.complete && (samePackNext==nil || stats.files.count>1) {
                controlTask(job.id,true,0,0,false)
            }else if samePackNext != nil && blocked.isEmpty {applyLimits(job)}
        }
        let requested=job.fileIndex.flatMap{index in stats.files.first{stats.media[$0]?.first==index}}
        guard let path=requested ?? stats.primary else {
            if !stats.files.isEmpty {message="No playable video in the selected source.";stopStream()}
            return
        }
        streamingStatus="Streaming · "+bytes(stats.value("down"))+"/s"
        guard !launched else{return}
        launched=true
        Playback.shared.play(job,stats,path){[weak self] error in
            guard self?.stream?.id==job.id else{return}
            self?.message=error
            self?.stopStream()
        }
    }
    func tick(){
        monitorPolicy()
        updateStream()
        updateUpcoming()
        for var j in jobs {
            if let date = j.scheduled, date <= Date() { j.scheduled = nil; update(j) }
            if active.contains(j.id) {
                refresh(j)
                if !j.paused,!j.waiting,let stats=snapshots[j.id],
                   Self.seedLimitReached(stats,minutes:UserDefaults.standard.integer(forKey:"seedMinutes")) {
                    j.paused=true
                    update(j)
                }
            }
        }
        history = Array(history.suffix(59)) + [total("down")]
        if let id=priorityID {
            if !jobs.contains(where:{$0.id==id && !$0.paused && !$0.waiting}) || snapshots[id]?.complete==true || snapshots[id]?.error.isEmpty==false {
                prioritize(nil)
            } else if playingID != Playback.shared.jobID {prioritize(id)}
        }
        let playing=Playback.shared.jobID
        let limited=snapshots[playing]?.complete==false && !playing.isEmpty
        if playingID != playing || limited != playbackLimited {
            playbackLimited=limited
            prioritize(priorityID)
        }
        ticks += 1
        if ticks % 30 == 0 { save(true) }
        #if !SESSION_TEST
        if ticks % 60 == 0 {cleanCache();reclaimSpace();Task { @MainActor in ProfileSync.shared.sync() }}
        if ticks % 1800 == 1 {Task { @MainActor in await Shelf.shared.poll() }}
        #endif
    }
    func total(_ key:String)->Int { snapshots.values.reduce(0){$0+$1.value(key)} }
}

struct WatchPoint:Codable,Identifiable {
    let id:String
    let jobID:String
    let magnet:String?
    let index:Int
    let film:Film?
    let title:String
    let episode:String?
    var seconds:Int
    var duration:Int

    init(job:Transfer,stats:Stats,path:String,index:Int,temporary:Bool) {
        let hash=stats.data["hash"] as? String ?? ""
        id=(hash.isEmpty ? job.id : hash)+"#"+String(index)
        jobID=job.id
        magnet=temporary && job.source.hasPrefix("magnet:?") ? job.source : nil
        self.index=index
        film=job.film
        let single=stats.files.filter(Stats.video).count==1
        let filename=URL(filePath:path).deletingPathExtension().lastPathComponent
        episode=job.episodeIDs?[index] ?? Self.parseEpisode(single ? (job.displayName ?? "")+" "+path : path)
        title=job.film?.name ?? (single ? job.displayName : nil) ?? filename
        seconds=0
        duration=0
    }

    static func parseEpisode(_ value:String)->String? {
        let pattern="(?i)s([0-9]{1,3})[ ._-]*e([0-9]{1,4})"
        guard let regex=try? NSRegularExpression(pattern:pattern),let match=regex.firstMatch(in:value,range:NSRange(value.startIndex...,in:value)),let a=Range(match.range(at:1),in:value),let b=Range(match.range(at:2),in:value),let s=Int(value[a]),let e=Int(value[b]) else{return nil}
        return "\(s):\(e)"
    }
}

extension WatchPoint {
    var historyKey:String {
        guard let film else{return "file:"+id}
        return film.id+(episode.map{":"+$0} ?? "")
    }
}

// Store playback metadata independently of temporary caches and resumable URLs.
struct WatchProgress:Codable {
    let title:String
    let seconds:Int
    let duration:Int
    let completed:Bool
    var fraction:Double {
        if completed {return 1}
        return duration>0 ? min(0.999,max(0,Double(seconds)/Double(duration))) : 0
    }
    var label:String {
        if completed {return "Watched"}
        if duration<=0 {return String(format:"%d:%02d watched",seconds/60,seconds%60)}
        return String(max(1,Int(fraction*100)))+"% watched"
    }
}

final class ViewingHistory:ObservableObject {
    static let shared=ViewingHistory()
    @Published private(set) var items=[WatchPoint]()
    @Published private(set) var progress=[String:WatchProgress]()
    private var url:URL {storage.appending(path:"continue-watching"+Preferences.suffix+".json")}
    private var archive:URL {storage.appending(path:"watch-history"+Preferences.suffix+".json")}
    init(){reload()}
    func reload(){
        items=(try? JSONDecoder().decode([WatchPoint].self,from:Data(contentsOf:url))) ?? []
        progress=(try? JSONDecoder().decode([String:WatchProgress].self,from:Data(contentsOf:archive))) ?? [:]
        let previous=progress.count
        for point in items where progress[point.historyKey]==nil {
            progress[point.historyKey]=WatchProgress(title:point.title,seconds:point.seconds,duration:point.duration,completed:false)
        }
        if previous != progress.count {persist()}
    }
    private func persist(){
        do {try JSONEncoder().encode(progress).write(to:archive,options:.atomic)}
        catch {NSLog("Unable to save watch history: %@",error.localizedDescription)}
    }
    func replace(_ values:[String:WatchProgress]){
        progress=values
        save(items.compactMap{point in
            guard let saved=values[point.historyKey],!saved.completed else{return nil}
            var result=point
            result.seconds=saved.seconds;result.duration=saved.duration
            return result
        })
        persist()
    }
    func mark(_ keys:Set<String>,title:String,watched:Bool){
        guard !Preferences.privateMode else{return}
        var updated=progress
        for key in keys {
            let duration=updated[key]?.duration ?? 0
            updated[key]=watched ? WatchProgress(title:title,seconds:duration,duration:duration,completed:true):nil
        }
        progress=updated
        save(items.filter{!keys.contains($0.historyKey)})
        persist()
    }
    func clear(){
        save([]);progress=[:];persist()
        Shelf.shared.data.watchSeconds=0
        try? FileManager.default.removeItem(at:SegmentDetector.directory)
        try? FileManager.default.removeItem(at:storage.appending(path:"before-sync"+Preferences.suffix+".json"))
    }
    func resumePoint(_ film:Film,episode:String?=nil)->WatchPoint? {
        guard !Preferences.privateMode,film.type != "series" || episode != nil else{return nil}
        return items.first{point in
            point.film?.id==film.id && point.episode==episode && point.seconds>0 &&
            progress[point.historyKey]?.completed != true
        }
    }
    func record(_ point:WatchPoint){
        guard !Preferences.privateMode,point.seconds>0 else{return}
        if items.first?.id==point.id && items.first?.seconds==point.seconds && items.first?.duration==point.duration {return}
        if progress[point.historyKey]?.completed != true {
            progress[point.historyKey]=WatchProgress(title:point.title,seconds:point.seconds,duration:point.duration,completed:false)
            persist()
        }
        save([point]+items.filter{$0.id != point.id && $0.historyKey != point.historyKey}.prefix(49))
    }
    func complete(_ point:WatchPoint,duration:Int){
        guard !Preferences.privateMode else{return}
        let length=max(duration,point.duration)
        progress[point.historyKey]=WatchProgress(title:point.title,seconds:max(length,point.seconds),duration:length,completed:true)
        persist()
        save(items.filter{$0.id != point.id && $0.historyKey != point.historyKey})
    }
    func unmark(_ film:Film){
        guard !Preferences.privateMode else{return}
        progress=progress.filter{key,value in
            !value.completed || (key != film.id && !key.hasPrefix(film.id+":"))
        }
        persist()
    }
    func status(_ key:String,watched:Bool=false)->WatchProgress? {
        guard !Preferences.privateMode else{return nil}
        if watched {return WatchProgress(title:"",seconds:0,duration:0,completed:true)}
        return progress[key]
    }
    func remove(_ id:String){
        if let point=items.first(where:{$0.id==id}) {
            if progress[point.historyKey]?.completed==false {progress[point.historyKey]=nil;persist()}
            save(items.filter{$0.id != id})
        }
    }
    func forgetTransfer(_ id:String){
        save(items.filter{$0.jobID != id})
    }
    private func save(_ points:[WatchPoint]){
        items=points
        do {try JSONEncoder().encode(points).write(to:url,options:.atomic)}
        catch {NSLog("Unable to save playback history: %@",error.localizedDescription)}
    }
}

extension Library {
    func resumeVideo(_ point:WatchPoint){
        if let job=jobs.first(where:{$0.id==point.jobID || $0.source==point.magnet}) {
            guard let stats=snapshots[job.id],let path=stats.files.first(where:{stats.media[$0]?.first==point.index}),
                  stats.complete || (!job.paused && !job.waiting) else {
                message="Resume the transfer or wait for its file list, then try again."
                return
            }
            Playback.shared.play(job,stats,path){[weak self] in self?.message=$0}
        } else if let magnet=point.magnet {
            var job=Transfer(source:magnet,folder:"",sequential:true,fileIndex:point.index)
            job.film=point.film
            job.displayName=point.title
            if let episode=point.episode {
                job.episodeIDs=[point.index:episode]
                job.displayName=point.title+" · S"+episode.replacingOccurrences(of:":",with:" E")
            }
            job.tag=point.film?.type=="series" ? "TV Shows":"Movies"
            watch(job)
            // Start the saved file immediately. Only look up backup choices if startup is slow.
            guard let active=stream,active.source==magnet,active.fileIndex==point.index,
                  let film=point.film,film.imdbURL != nil,Preferences.fallback,!Preferences.privateMode,
                  film.type != "series" || point.episode != nil else{return}
            let profile=Preferences.profile
            resumeAlternates=Task { @MainActor [weak self] in
                do {try await Task.sleep(for:.seconds(10))} catch {return}
                guard let self,!Task.isCancelled,self.stream?.id==active.id,Preferences.profile==profile,
                      !Preferences.privateMode,Preferences.fallback,Playback.shared.position<=point.seconds else{return}
                let manifest=UserDefaults.standard.string(forKey:"manifest2") ?? Catalog.standard
                guard let rows=try? await Catalog.releases(manifest,film.type,point.historyKey),
                      !Task.isCancelled,self.stream?.id==active.id,Preferences.profile==profile,
                      !Preferences.privateMode,Preferences.fallback else{return}
                var seen=Set([magnet.lowercased()])
                self.alternatives=Array(rows.compactMap{item -> Alternate? in
                    guard item.rank?.recommended==true,let link=item.magnet,seen.insert(link.lowercased()).inserted else{return nil}
                    return Alternate(source:link,index:item.fileIdx.flatMap{$0>=0 ? $0:nil},name:point.title+" · "+item.quality)
                }.prefix(3))
                if !self.launched {self.pendingPosition=point.seconds}
            }
        } else {message="This transfer is no longer available."}
    }
}
