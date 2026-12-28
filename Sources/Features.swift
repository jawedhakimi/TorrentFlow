import CryptoKit
import SwiftUI
import UserNotifications
import IOKit.ps

enum Preferences {
    static let defaults=UserDefaults.standard
    static var privateMode:Bool {defaults.bool(forKey:"privateViewing")}
    static var profile:String {defaults.string(forKey:"profile") ?? "Default"}
    static var suffix:String {profile=="Default" ? "" : "-"+profile}
    static var limit:Int {defaults.integer(forKey:"cacheGB")}
    static var fallback:Bool {defaults.object(forKey:"fallback") as? Bool ?? true}
    static var prefetch:Bool {defaults.object(forKey:"prefetch") as? Bool ?? true}
    static var languages:[String] {["English","Spanish","French","German","Italian","Swedish","Portuguese","Japanese","Korean","Arabic","Persian","Hindi","Russian","Chinese"]}
    static func folder(_ root:String,_ film:Film?)->String {
        guard defaults.bool(forKey:"organize"),let film else{return root}
        let category=film.type=="series" ? "TV Shows":"Movies"
        let safe=String(film.name.filter{!"/:\0".contains($0)}.prefix(90)).trimmingCharacters(in:.whitespacesAndNewlines)
        let base=URL(filePath:root).appending(path:category)
        return ["",".",".."].contains(safe) ? base.path : base.appending(path:safe).path
    }
    static func buffer(speed:Int,length:Int,duration:Int)->Int {
        guard duration>0,length>0 else{return 4}
        let rate=Double(length)/Double(duration)
        return Int(min(32,max(2,ceil(rate*(Double(speed)<rate*1.25 ? 35:12)/1048576))))
    }
    static var onBattery:Bool {
        guard let info=IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source=IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else{return false}
        return (source as String)==kIOPSBatteryPowerValue
    }
    static func notify(_ name:String){
        guard defaults.bool(forKey:"notify"),!privateMode,Bundle.main.bundleIdentifier != nil else{return}
        let content=UNMutableNotificationContent()
        content.title="Download complete"
        content.body=name
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:UUID().uuidString,content:content,trigger:nil))
    }
}

struct ShelfData:Codable {
    var watchSeconds:Int?
    var showSettings:[String:ShowSettings]?
    var covers:[String:String]?
    var layout:[HomeRow]?
    var hidden:[HomeRow]?
    var actors:[String]?
    var dismissed:[String]?
    var checked:[String:Date]?
    var lastEpisode:[String:String]?
    var alerts:Bool?
    var followedSeries:[Film]?
    var mutedSeries:Set<String>?
    var notificationShows:[Film] {
        var ids=Set<String>()
        return ((followedSeries ?? [])+favorites).filter{notifies($0) && ids.insert($0.id).inserted}
    }
    func notifies(_ film:Film)->Bool {
        guard film.type=="series",film.imdbURL != nil else{return false}
        if followedSeries?.contains(where:{$0.id==film.id})==true {return true}
        return alerts==true && mutedSeries?.contains(film.id) != true && favorites.contains{$0.id==film.id}
    }
    mutating func setBell(_ film:Film,on:Bool){
        guard film.type=="series",film.imdbURL != nil else{return}
        followedSeries?.removeAll{$0.id==film.id}
        mutedSeries?.remove(film.id)
        if on {
            followedSeries=(followedSeries ?? [])+[film]
            var dates=checked ?? [:];dates[film.id]=Date();checked=dates
        } else {
            if favorites.contains(where:{$0.id==film.id}) {mutedSeries=(mutedSeries ?? []).union([film.id])}
            checked?[film.id]=nil
        }
    }
    mutating func setFavoriteAlerts(_ on:Bool){
        let now=Date()
        var dates=checked ?? [:]
        for film in favorites where film.type=="series" && !notifies(film) && on {dates[film.id]=now}
        alerts=on
        checked=dates
    }
    var watched=[Film]()
    var favorites=[Film]()
    var groups=[String:[Film]]()
    var episodes=Set<String>()
    var recent=[Film]()
}
final class Shelf:ObservableObject {
    static let shared=Shelf()
    var checking=false
    @Published var data=ShelfData(){didSet{
        if let json=try? JSONEncoder().encode(data){try? json.write(to:file,options:.atomic)}
        #if !SESSION_TEST
        if data.notificationShows.map(\.id) != oldValue.notificationShows.map(\.id) {
            Task { @MainActor in await self.poll() }
        }
        #endif
    }}
    var pollAgain=false
    var file:URL {storage.appending(path:"shelf"+Preferences.suffix+".json")}
    init(){reload()}
    func reload(){data=(try? JSONDecoder().decode(ShelfData.self,from:Data(contentsOf:file))) ?? ShelfData()}
    func seen(_ film:Film)->Bool {data.watched.contains{$0.id==film.id}}
    func viewed(_ film:Film,episode:String?=nil){
        guard !Preferences.privateMode else{return}
        var copy=data
        copy.watched.removeAll{$0.id==film.id}
        copy.watched.insert(film,at:0)
        if let episode {
            copy.episodes.insert(film.id+":"+episode)
            var last=copy.lastEpisode ?? [:]
            last[film.id]=episode
            copy.lastEpisode=last
        }
        data=copy
    }
    func remember(_ film:Film){
        guard !Preferences.privateMode else{return}
        data.recent=[film]+data.recent.filter{$0.id != film.id}.prefix(199)
    }
    func toggle(_ film:Film,group:String){
        var items=group=="Favorites" ? data.favorites : data.groups[group] ?? []
        if items.contains(where:{$0.id==film.id}){items.removeAll{$0.id==film.id}}else{items.insert(film,at:0)}
        if group=="Favorites" {
            var next=data
            next.favorites=items
            if film.type=="series",items.contains(where:{$0.id==film.id}){
                if !data.notifies(film){var dates=next.checked ?? [:];dates[film.id]=Date();next.checked=dates}
                next.dismissed?.removeAll{$0==film.id}
            } else {next.mutedSeries?.remove(film.id)}
            data=next
        }else{data.groups[group]=items}
    }
    func recommendations(_ titles:[Film])->[Film] {
        guard !Preferences.privateMode else{return []}
        var genres=[String:Int](),cast=[String:Int](),directors=[String:Int]()
        for film in data.favorites+data.recent.prefix(20)+data.watched.prefix(20) {
            let weight=favorite(film) ? 4:1
            for g in film.genres ?? [] {genres[g,default:0]+=weight}
            for a in film.cast ?? [] {cast[a,default:0]+=weight*2}
            for d in film.director ?? [] {directors[d,default:0]+=weight*3}
        }
        for a in data.actors ?? [] {cast[a,default:0]+=30}
        var ranked=[(Film,Int)]()
        for f in titles where !seen(f) && !favorite(f) {
            var score=0
            for g in f.genres ?? [] {score+=genres[g] ?? 0}
            for a in f.cast ?? [] {score+=cast[a] ?? 0}
            for d in f.director ?? [] {score+=directors[d] ?? 0}
            if score>0 {ranked.append((f,score))}
        }
        return ranked.sorted{$0.1>$1.1}.map{$0.0}
    }
}

extension SourceRank {
    var health:(String,Color) {
        guard let seeds else{return ("Unknown",.gray)}
        if seeds<5 {return ("Low",Color(white:0.65))}
        if seeds<30 || (gigabytes ?? 0)>Double(seeds) {return ("Fair",Color(white:0.82))}
        return ("Good",.white)
    }
}

enum StreamCache {
    static var root:URL {FileManager.default.temporaryDirectory}
    static func mark(_ url:URL){
        try? Data("TorrentFlow".utf8).write(to:url.appending(path:".torrentflow-cache"),options:.atomic)
    }
    static var hours:Int {max(0,min(720,UserDefaults.standard.object(forKey:"cacheHours") as? Int ?? 24))}
    static func owned(_ url:URL)->Date? {
        let marker=url.appending(path:".torrentflow-cache")
        guard url.deletingLastPathComponent().standardizedFileURL.path==root.standardizedFileURL.path,
              url.lastPathComponent.hasPrefix("TorrentFlow-watch-"),
              UUID(uuidString:String(url.lastPathComponent.dropFirst("TorrentFlow-watch-".count))) != nil,
              let dir=try? url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]),
              dir.isDirectory==true,dir.isSymbolicLink==false,
              let attrs=try? marker.resourceValues(forKeys:[.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
              attrs.isRegularFile==true,attrs.isSymbolicLink==false,attrs.fileSize==11,
              (try? Data(contentsOf:marker))==Data("TorrentFlow".utf8) else{return nil}
        return attrs.contentModificationDate
    }
    static func prepare(_ request:Transfer) throws ->Transfer {
        var job=request
        let key=Preferences.profile+"|"+request.source
        let hash=Array(SHA256.hash(data:Data(key.utf8)).prefix(16))
        let uuid=hash.withUnsafeBytes{NSUUID(uuidBytes:$0.bindMemory(to:UInt8.self).baseAddress!).uuidString}
        job.id="watch-"+(Preferences.privateMode ? UUID().uuidString:uuid)
        let dir=root.appending(path:"TorrentFlow-"+job.id)
        let fm=FileManager.default
        if let date=owned(dir),Date().timeIntervalSince(date)>=Double(hours)*3600 {try fm.removeItem(at:dir)}
        if owned(dir)==nil {
            try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        }
        mark(dir)
        job.folder=dir.path
        return job
    }
    static func close(_ job:Transfer,retain:Bool){
        let dir=root.appending(path:"TorrentFlow-"+job.id)
        guard dir.path==job.folder,owned(dir) != nil else{return}
        if retain && !Preferences.privateMode && hours>0 {mark(dir)}
        else {try? FileManager.default.removeItem(at:dir)}
    }
    static func clean(excluding:String?,next:String?=nil){
        let fm=FileManager.default
        // FileManager can list /var through its /private/var alias.
        let protected=Set([excluding,next].compactMap{$0}.map{URL(filePath:$0).lastPathComponent})
        for url in (try? fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)) ?? [] {
            guard !protected.contains(url.lastPathComponent),let date=owned(url),
                  Date().timeIntervalSince(date)>=Double(hours)*3600 else{continue}
            try? fm.removeItem(at:url)
        }
    }

}

extension Library {
    func monitorPolicy(){
        let vpn=UserDefaults.standard.string(forKey:"vpnID") ?? ""
        if vpn.isEmpty || vpn != verifiedVPN || Date().timeIntervalSince(lastVPNCheck)>3 {verifiedVPN="";if !tunnel.isEmpty {tunnel=""}}
        if !vpn.isEmpty && !checkingVPN {
            checkingVPN=true
            Task { @MainActor in
                let device=await Task.detached{VPNService.connectedInterface(vpn)}.value
                checkingVPN=false
                if UserDefaults.standard.string(forKey:"vpnID")==vpn {
                    verifiedVPN=device==nil ? "":vpn
                    if tunnel != device ?? "" {tunnel=device ?? ""}
                    lastVPNCheck=Date()
                    enforcePolicy(vpn)
                }
            }
        }
        enforcePolicy(vpn)
    }
    private func enforcePolicy(_ vpn:String){
        let reason = !vpn.isEmpty && vpn != verifiedVPN ? "VPN disconnected or unverified" :
            (UserDefaults.standard.bool(forKey:"battery") && Preferences.onBattery ? "On battery power":"")
        bindTransfers(vpn.isEmpty ? "":(tunnel.isEmpty ? "pixelBlocked":tunnel))
        if reason != blocked {
            blocked=reason
            if !reason.isEmpty {
                if let stream,saving != nil {controlTask(stream.id,true,0,0,false)}
                stopStream()
            }
            for job in jobs where activeIDs.contains(job.id) {
                if reason.isEmpty {applyLimits(job)}else{controlTask(job.id,true,0,0,false)}
            }
        }
    }

    func fallbackFrom(_ id:String,seconds:Int){
        guard let job=stream,job.id==id,saving==nil,Preferences.fallback,!alternatives.isEmpty else{return}
        let next=alternatives.removeFirst()
        let remaining=alternatives
        var replacement=job
        replacement.source=next.source
        replacement.fileIndex=next.index
        replacement.episodeIDs=next.index.flatMap{index in job.episodeIDs?.values.first.map{[index:$0]}}
        replacement.displayName=next.name
        let position=max(seconds,pendingPosition)
        watch(replacement,alternates:remaining,position:position)
        streamingStatus="Switching source…"
    }
}

struct Alternate {
    let source:String
    let index:Int?
    let name:String
    static func options(_ releases:[Release],excluding selected:Release,title:String)->[Alternate]{
        var seen=Set([selected.magnet ?? ""])
        return releases.compactMap{item in
            guard item.rank?.recommended==true,let link=item.magnet,seen.insert(link).inserted else{return nil}
            return Alternate(source:link,index:item.fileIdx.flatMap{$0>=0 ? $0:nil},name:title+" · "+item.quality)
        }.prefix(3).map{$0}
    }
}
typealias ViewState<Value> = SwiftUI.State<Value>
