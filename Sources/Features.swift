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
    var watched=[Film]()
    var favorites=[Film]()
    var groups=[String:[Film]]()
    var episodes=Set<String>()
    var recent=[Film]()
}
final class Shelf:ObservableObject {
    static let shared=Shelf()
    @Published var data=ShelfData(){didSet{if let json=try? JSONEncoder().encode(data){try? json.write(to:file,options:.atomic)}}}
    var file:URL {storage.appending(path:"shelf"+Preferences.suffix+".json")}
    init(){reload()}
    func reload(){data=(try? JSONDecoder().decode(ShelfData.self,from:Data(contentsOf:file))) ?? ShelfData()}
    func seen(_ film:Film)->Bool {data.watched.contains{$0.id==film.id}}
    func viewed(_ film:Film,episode:String?=nil){
        guard !Preferences.privateMode else{return}
        var copy=data
        copy.watched.removeAll{$0.id==film.id}
        copy.watched.insert(film,at:0)
        if let episode {copy.episodes.insert(film.id+":"+episode)}
        data=copy
    }
    func remember(_ film:Film){
        guard !Preferences.privateMode else{return}
        data.recent=[film]+data.recent.filter{$0.id != film.id}.prefix(199)
    }
    func toggle(_ film:Film,group:String){
        var items=group=="Favorites" ? data.favorites : data.groups[group] ?? []
        if items.contains(where:{$0.id==film.id}){items.removeAll{$0.id==film.id}}else{items.insert(film,at:0)}
        if group=="Favorites" {data.favorites=items}else{data.groups[group]=items}
    }
    func recommendations(_ titles:[Film])->[Film] {
        let tastes=(data.favorites+data.recent.prefix(20)+data.watched.prefix(20)).flatMap{$0.genres ?? []}
        let scores=Dictionary(grouping:tastes,by:{$0}).mapValues(\.count)
        return titles.filter{!seen($0)}.map{f in (f,(f.genres ?? []).reduce(0){$0+(scores[$1] ?? 0)})}
            .filter{$0.1>0}.sorted{$0.1>$1.1}.map{$0.0}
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
        try? Data("TorrentFlow".utf8).write(to:url.appending(path:".torrentflow-cache"))
    }
    static func clean(excluding:String?){
        let fm=FileManager.default
        for url in (try? fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)) ?? [] {
            let prefix="TorrentFlow-watch-"
            guard url.path != excluding,url.lastPathComponent.hasPrefix(prefix),
                  UUID(uuidString:String(url.lastPathComponent.dropFirst(prefix.count))) != nil,
                  (try? url.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink)==false,
                  let attrs=try? url.appending(path:".torrentflow-cache").resourceValues(forKeys:[.contentModificationDateKey]),
                  let date=attrs.contentModificationDate,Date().timeIntervalSince(date)>86400 else{continue}
            try? fm.removeItem(at:url)
        }
    }
}

extension Library {
    func monitorPolicy(){
        let vpn=UserDefaults.standard.string(forKey:"vpnID") ?? ""
        if !vpn.isEmpty && !checkingVPN {
            checkingVPN=true
            Task { @MainActor in
                let connected=await Task.detached{(try? VPNService.list().contains{$0.id==vpn && $0.state=="Connected"})==true}.value
                checkingVPN=false
                if UserDefaults.standard.string(forKey:"vpnID")==vpn {verifiedVPN=connected ? vpn:""}
            }
        }
        let reason = !vpn.isEmpty && vpn != verifiedVPN ? "VPN disconnected or unverified" :
            (UserDefaults.standard.bool(forKey:"battery") && Preferences.onBattery ? "On battery power":"")
        if reason != blocked {
            blocked=reason
            if !reason.isEmpty {
                if let stream,saving != nil {controlTask(stream.id,true,0,0,false)}
                stopStream()
            }
            for job in jobs where activeIDs.contains(job.id) {
                if reason.isEmpty {job.apply()}else{controlTask(job.id,true,0,0,false)}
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
