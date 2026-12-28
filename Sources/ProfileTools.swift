import SwiftUI
import CryptoKit
import UniformTypeIdentifiers

struct ShowSettings:Codable {
    var audio:String?
    var captions:String?
    var size:Int?
    var speed:Double?
}

extension Shelf {
    func setWatched(_ film:Film,episodes:[Episode],watched:Bool) {
        guard !Preferences.privateMode,!episodes.isEmpty else{return}
        var copy=data
        let keys=Set(episodes.map{film.id+":"+$0.id})
        copy.episodes.subtract(keys)
        if watched {
            copy.episodes.formUnion(keys)
            copy.watched.removeAll{$0.id==film.id}
            copy.watched.insert(film,at:0)
        }
        let remaining=copy.episodes.filter{$0.hasPrefix(film.id+":")}
        var last=copy.lastEpisode ?? [:]
        last[film.id]=remaining.max{$0.localizedStandardCompare($1) == .orderedAscending}.map{String($0.dropFirst(film.id.count+1))}
        if remaining.isEmpty {copy.watched.removeAll{$0.id==film.id}}
        copy.lastEpisode=last
        data=copy
        ViewingHistory.shared.mark(keys,title:film.name,watched:watched)
    }
    func similar(_ film:Film,in titles:[Film])->[Film] {
        let genres=Set(film.genres ?? []), cast=Set(film.cast ?? []), directors=Set(film.director ?? [])
        var seen=Set([film.id])
        var ranked=[(Film,Int)]()
        for item in titles where seen.insert(item.id).inserted {
            let score=genres.intersection(item.genres ?? []).count+2*cast.intersection(item.cast ?? []).count+3*directors.intersection(item.director ?? []).count
            if score>0 {ranked.append((item,score))}
        }
        return ranked.sorted{$0.1>$1.1}.map{$0.0}
    }
}

// Backups never contain transfer requests, magnet URLs or account credentials.
struct ProfileArchive:Codable {
    var version=1
    let shelf:ShelfData
    let progress:[String:WatchProgress]
    let later:[Film]
    let preferences:[String:String]
    static let keys=["audioLanguage","subtitleLanguage",SubtitleSize.key,"quality","posterWidth","iconRail","hoverPreview","askResume","rememberShow","detectSegments","hoverTrailers"]
    static func capture()->Self {
        let defaults=UserDefaults.standard
        var prefs=[String:String]()
        for key in keys {prefs[key]=defaults.string(forKey:key)}
        let saved=defaults.data(forKey:"watchlist2"+Preferences.suffix) ?? Data()
        return Self(shelf:Shelf.shared.data,progress:ViewingHistory.shared.progress,later:(try? JSONDecoder().decode([Film].self,from:saved)) ?? [],preferences:prefs)
    }
    func encoded() throws ->Data {
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys]
        let data=try encoder.encode(self)
        // Set order changes on relaunch. Keep the serialized baseline stable.
        guard var root=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              var library=root["shelf"] as? [String:Any] else{throw CocoaError(.coderInvalidValue)}
        library["episodes"]=shelf.episodes.sorted()
        root["shelf"]=library
        return try JSONSerialization.data(withJSONObject:root,options:.sortedKeys)
    }
    static func read(_ url:URL)throws->Self {
        let attrs=try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
        guard attrs.isRegularFile==true,attrs.isSymbolicLink != true,(attrs.fileSize ?? 0)<64_000_000 else{throw CocoaError(.fileReadCorruptFile)}
        let archive=try JSONDecoder().decode(Self.self,from:Data(contentsOf:url))
        guard archive.version==1,archive.progress.values.allSatisfy({(0...31_536_000).contains($0.seconds) && (0...31_536_000).contains($0.duration)}),
              (0...1_000_000_000).contains(archive.shelf.watchSeconds ?? 0) else{throw CocoaError(.fileReadCorruptFile)}
        return archive
    }
    func apply(){
        guard !Preferences.privateMode,Playback.shared.jobID.isEmpty else{return}
        Shelf.shared.data=shelf
        ViewingHistory.shared.replace(progress)
        let defaults=UserDefaults.standard
        defaults.set(try? JSONEncoder().encode(later),forKey:"watchlist2"+Preferences.suffix)
        for key in Self.keys {
            guard let value=preferences[key] else{defaults.removeObject(forKey:key);continue}
            switch key {
            case "posterWidth":defaults.set(min(218,max(120,Double(value) ?? 146)),forKey:key)
            case SubtitleSize.key:defaults.set(min(200,max(50,Int(value) ?? 100)),forKey:key)
            case "audioLanguage","subtitleLanguage","quality":defaults.set(value,forKey:key)
            default:defaults.set((value as NSString).boolValue,forKey:key)
            }
        }
    }
}

@MainActor final class ProfileSync:ObservableObject {
    static let shared=ProfileSync()
    @Published var note=""
    @Published var conflict=false
    private var key:String {"syncFolder"+Preferences.suffix}
    var folder:String {UserDefaults.standard.string(forKey:key) ?? ""}
    func setFolder(_ path:String){
        UserDefaults.standard.set(path,forKey:key)
        UserDefaults.standard.removeObject(forKey:key+"-baseline")
        conflict=false;note=""
        sync()
    }
    // A changed file on both Macs needs an explicit choice. Never silently replace it.
    func sync(force:String=""){
        guard !folder.isEmpty,!Preferences.privateMode,Playback.shared.jobID.isEmpty else{return}
        let defaults=UserDefaults.standard
        let baseline=key+"-baseline"
        let url=URL(filePath:folder).appending(path:"Pixel"+Preferences.suffix+".json")
        do {
            guard FileManager.default.fileExists(atPath:folder) else{throw CocoaError(.fileNoSuchFile)}
            let local=try ProfileArchive.capture().encoded()
            func digest(_ data:Data)->String {Data(SHA256.hash(data:data)).base64EncodedString()}
            let old=defaults.stringArray(forKey:baseline)
            let exists=FileManager.default.fileExists(atPath:url.path)
            if !exists && old != nil && force.isEmpty {conflict=true;note="Sync file missing. Check iCloud Drive.";return}
            if exists {
                let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
                guard info.isRegularFile==true,info.isSymbolicLink != true,(info.fileSize ?? 0)<64_000_000 else{throw CocoaError(.fileReadCorruptFile)}
            }
            let remote=exists ? try Data(contentsOf:url,options:.mappedIfSafe):Data()
            let here=digest(local),there=digest(remote)
            let localChange=old?.first != here, remoteChange=old?.last != there
            if exists && localChange && remoteChange && here != there && force.isEmpty {
                conflict=true;note="Choose which profile to keep. This replaces the other copy.";return
            }
            if force=="cloud" || (force.isEmpty && exists && remoteChange && !localChange) {
                let imported=try ProfileArchive.read(url)
                try local.write(to:storage.appending(path:"before-sync"+Preferences.suffix+".json"),options:.atomic)
                imported.apply()
                defaults.set([digest(try ProfileArchive.capture().encoded()),there],forKey:baseline)
            } else if force=="mac" || localChange || !exists {
                try local.write(to:url,options:.atomic)
                defaults.set([here,here],forKey:baseline)
            }
            conflict=false;note="Last sync · "+Date().formatted(date:.omitted,time:.shortened)
        }catch{note=error.localizedDescription}
    }
}

struct ProfileTools:View {
    @ObservedObject var shelf=Shelf.shared
    @ObservedObject var sync=ProfileSync.shared
    @ObservedObject var playback=Playback.shared
    @AppStorage("privateViewing") var privacy=false
    @ViewState private var pending:ProfileArchive?
    @ViewState private var status=""
    var body:some View {
        if !privacy {
            Section("Viewing statistics"){
                let seconds=shelf.data.watchSeconds ?? 0
                LabeledContent("Time played since 2.5",value:"\(seconds/3600) h \(seconds/60%60) min")
                LabeledContent("Movies watched",value:String(shelf.data.watched.filter{$0.type=="movie"}.count))
                LabeledContent("Episodes watched",value:String(shelf.data.episodes.count))
            }
            Section("Backup and iCloud Drive"){
                Text("Choose the same iCloud Drive folder and profile name on each Mac. Pixel syncs history, favorites, collections and viewing preferences each minute while idle. Videos and source links stay local.").font(.caption)
                HStack{
                    Button("Export backup…"){
                        let panel=NSSavePanel();panel.allowedContentTypes=[.json];panel.nameFieldStringValue="Pixel backup.json"
                        if panel.runModal() == .OK,let url=panel.url {
                            do{try ProfileArchive.capture().encoded().write(to:url,options:.atomic);status="Backup saved."}catch{status=error.localizedDescription}
                        }
                    }
                    Button("Restore…"){
                        let panel=NSOpenPanel();panel.allowedContentTypes=[.json]
                        if panel.runModal() == .OK,let url=panel.url {
                            do{pending=try ProfileArchive.read(url)}catch{status=error.localizedDescription}
                        }
                    }.confirmationDialog("Replace this profile’s history, lists and viewing preferences?",isPresented:Binding(get:{pending != nil},set:{if !$0 {pending=nil}})){
                        Button("Restore",role:.destructive){pending?.apply();pending=nil;status="Profile restored."}
                    }
                    Button("Choose sync folder…"){
                        let panel=NSOpenPanel();panel.canChooseDirectories=true;panel.canChooseFiles=false
                        if panel.runModal() == .OK,let url=panel.url {sync.setFolder(url.path)}
                    }
                }
                if !sync.folder.isEmpty {
                    Text(sync.folder).font(.caption).lineLimit(1).truncationMode(.middle)
                    HStack{
                        Button("Sync now"){sync.sync()}
                        if sync.conflict {
                            Button("Keep this Mac"){sync.sync(force:"mac")}
                            Button("Use synced copy"){sync.sync(force:"cloud")}
                        }
                        Button("Disconnect"){sync.setFolder("")}
                    }
                    Text(sync.note).font(.caption)
                }
                if !status.isEmpty {Text(status).font(.caption)}
                if playback.player != nil {Text("Stop playback to manage backups.").font(.caption)}
            }.disabled(playback.player != nil)
        }
    }
}
