import SwiftUI
import UserNotifications
import Sparkle

final class Releases {
    static let shared=Releases()
    let updater:SPUStandardUpdaterController?
    init(){
        let bundle=Bundle.main
        if let key=bundle.object(forInfoDictionaryKey:"SUPublicEDKey") as? String,
           Data(base64Encoded:key)?.count==32,
           let feed=bundle.object(forInfoDictionaryKey:"SUFeedURL") as? String,URL(string:feed)?.scheme=="https" {
            updater=SPUStandardUpdaterController(startingUpdater:true,updaterDelegate:nil,userDriverDelegate:nil)
        } else {updater=nil}
    }
}
struct FlowSettings:View {
    @ObservedObject var lib:Library
    @AppStorage("quality") var quality="Auto"
    @AppStorage("fallback") var fallback=true
    @AppStorage("prefetch") var prefetch=true
    @AppStorage("audioLanguage") var audio="English"
    @AppStorage("subtitleLanguage") var subtitles="English"
    @AppStorage("captionFont") var font="System"
    @AppStorage("captionColor") var color="White"
    @AppStorage("captionBackground") var opacity=0.25
    @AppStorage("notify") var notify=false
    @AppStorage("privateViewing") var privacy=false
    @AppStorage("battery") var battery=false
    @AppStorage("organize") var organize=false
    @AppStorage("vpnID") var vpn=""
    @AppStorage("cacheGB") var limit=0
    @AppStorage("profile") var profile="Default"
    @AppStorage("profiles") var profiles="Default"
    @AppStorage("hotkeyRevision") var revision=0
    @AppStorage("destination") var destination=URL.downloadsDirectory.path
    @ViewState private var keys=Hotkeys.keys
    @ViewState private var services=[VPNService]()
    @ViewState private var name=""
    @ViewState private var notice=""
    @ViewState private var clear=false
    @ViewState private var automatic=Releases.shared.updater?.updater.automaticallyChecksForUpdates ?? false
    @AppStorage(SubtitleSize.key) private var captionSize=SubtitleSize.standard
    @AppStorage("manifest2") private var manifest=Catalog.standard
    @AppStorage("extraManifests") private var extra=""
    @ViewState private var candidate=""
    @AppStorage("searchWiki") private var wiki=true
    @AppStorage("searchMaze") private var maze=true
    @AppStorage("searchAddon") private var addon=""
    @ViewState private var catalogURL=""
    @ViewState private var checking=false
    @ViewState private var result=""
    @ViewState private var managing=false
    @ViewState private var showVPN=false
    var body:some View {
        TabView{
            LayoutSettings().tabItem{Label("Layout",systemImage:"rectangle.grid.2x2")}
            resources.tabItem{Label("Resources",systemImage:"globe")}
            playback.tabItem{Label("Playback",systemImage:"play.circle")}
            storageView.tabItem{Label("Transfers",systemImage:"externaldrive")}
            personal.tabItem{Label("Profiles",systemImage:"person.2")}
            bindings.tabItem{Label("Shortcuts",systemImage:"keyboard")}
            updates.tabItem{Label("Updates",systemImage:"arrow.triangle.2.circlepath")}
        }.formStyle(.grouped).frame(width:680,height:565)
    }
    var resources:some View {
        Form {
            Section("Movie and TV search"){
                Text("Cinemeta searches by default. These switches show extra search buttons. Each service receives your query only when you click its button.")
                Toggle("Wikidata · Movies and TV shows",isOn:$wiki)
                Toggle("TVmaze · TV shows",isOn:$maze)
                Link("TV data by TVmaze",destination:URL(string:"https://www.tvmaze.com/")!)
            }
            Section("Additional search catalog"){
                Text("Use a trusted public Stremio manifest with title search and IMDb IDs. Only the first searchable catalog per type is used.").font(.caption)
                if !addon.isEmpty {
                    HStack{
                        Text(addon).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Remove"){addon="";result=""}
                    }
                }
                HStack{
                    TextField("Catalog",text:$catalogURL,prompt:Text("https://…/manifest.json")).disabled(checking)
                    let link=catalogURL.trimmingCharacters(in:.whitespacesAndNewlines)
                    Button(checking ? "Checking…" : "Check and save"){
                        checking=true;result=""
                        Task {
                            defer {checking=false}
                            do {
                                let entries=try await Catalog.searchEntries(link)
                                guard !entries.isEmpty else{result="No movie or TV search catalog found.";return}
                                addon=link;catalogURL=""
                                result="Search enabled for "+Set(entries.map(\.type)).sorted().joined(separator:", ")+"."
                            }catch{result="Couldn’t read this catalog. Check the URL and try again."}
                        }
                    }.disabled(checking || !Catalog.validManifest(link))
                }
                if !result.isEmpty {Text(result).font(.caption)}
            }
        }
    }
    var playback:some View {
        Form {
            Section("Sources and privacy"){
                TextField("Primary HTTPS manifest",text:$manifest)
                if !Catalog.validManifest(manifest) {Text("Enter an HTTPS URL ending in /manifest.json without credentials.").foregroundStyle(.secondary)}
                Button("Restore default primary source"){manifest=Catalog.standard}
                let additional=extra.split(separator:"\n").map(String.init)
                ForEach(additional,id:\.self){url in
                    HStack{
                        Text(url).lineLimit(1).truncationMode(.middle).help(url)
                        Spacer()
                        Button("Remove"){extra=additional.filter{$0 != url}.joined(separator:"\n")}
                    }
                }
                let link=candidate.trimmingCharacters(in:.whitespacesAndNewlines)
                HStack{
                    TextField("Additional source",text:$candidate,prompt:Text("https://…/manifest.json"))
                    Button("Add"){
                        extra=(additional+[link]).joined(separator:"\n")
                        candidate=""
                    }.disabled(!Catalog.validManifest(link) || link==manifest || additional.contains(link))
                }
                Text("Use trusted public Stremio torrent add-ons without credentials. All configured sources receive title or episode IDs. Peers see your IP address. Cinemeta receives searches. Wikidata receives the title when you choose Search Wikidata.").font(.caption)
            }
            Section("Smart Pick"){
                Picker("Preferred resolution",selection:$quality){ForEach(["Auto","720p","1080p","4K"],id:\.self){Text($0)}}
                Toggle("Try another English source if streaming stalls",isOn:$fallback)
                Text("Smart Pick can try three alternatives and resume near your last position.").font(.caption)
                Toggle("Prepare the next episode during the last 90 seconds",isOn:$prefetch)
            }
            Section("Preferred tracks"){
                Picker("Audio",selection:$audio){ForEach(Preferences.languages+["Source default"],id:\.self){Text($0)}}
                Picker("Subtitles",selection:$subtitles){ForEach(Preferences.languages+["Off","Source default"],id:\.self){Text($0)}}
                Text("Applies to the next video when a matching embedded track exists.").font(.caption)
            }
            Section("Subtitle size"){
                Stepper("Default size · "+String(captionSize)+"%",value:$captionSize,in:50...200,step:5)
            }
            Section("Online and imported captions"){
                Picker("Font",selection:$font){ForEach(CaptionStyle.fonts,id:\.self){Text($0)}}
                Picker("Color",selection:$color){ForEach(CaptionStyle.colors.keys.sorted(),id:\.self){Text($0)}}
                Slider(value:$opacity,in:0...1){Text("Background opacity")}
                Text("A sample subtitle").font(font=="System" ? .headline:.custom(font,size:17))
                    .foregroundStyle(CaptionStyle.colors[color] ?? .white).padding(5).background(.black.opacity(opacity)).padding(5).background(.gray)
            }
        }
    }
    var storageView:some View {
        Form{
            Section("Global bandwidth"){
                TextField("Download · KiB/s",value:$lib.down,format:.number)
                TextField("Upload · KiB/s",value:$lib.up,format:.number)
                Text("Zero means unlimited. Catalog downloads use normal piece selection. Streams prioritize video playback.").font(.caption)
                Button("Remove global download limit"){lib.down=0;lib.limits()}
                if let id=lib.priorityID {
                    Text("Priority · "+(lib.snapshots[id]?.name ?? "Download"))
                    Button("Restore normal bandwidth sharing"){lib.prioritize(nil)}
                }
                Button("Manage VPN…"){showVPN=true}.sheet(isPresented:$showVPN){VPNPanel()}
            }.onChange(of:lib.down){_,_ in lib.limits()}.onChange(of:lib.up){_,_ in lib.limits()}
            Section("Downloads"){
                LabeledContent("Destination"){Button(URL(filePath:destination).lastPathComponent){if let path=choose(true){destination=path}}}
                Toggle("Organize new titles by Movies or TV Shows and name",isOn:$organize)
                Toggle("Notify when a download completes",isOn:$notify).onChange(of:notify){_,on in
                    if on {Task{
                        if (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])) != true {notify=false;notice="Allow notifications in System Settings."}
                    }}
                }
                Toggle("Pause transfers on battery power",isOn:$battery)
                Picker("Require VPN profile",selection:$vpn){
                    Text("Off").tag("")
                    ForEach(services){Text($0.name).tag($0.id)}
                    if !vpn.isEmpty && !services.contains(where:{$0.id==vpn}) {Text("Unavailable").tag(vpn)}
                }.task {services=(try? await Task.detached{try VPNService.list()}.value) ?? []}
                Text("The app polls macOS and pauses transfers if the profile disconnects. Active streams stop. This cannot guarantee traffic routing or prevent every leak.").font(.caption)
                if !lib.blocked.isEmpty {Text(lib.blocked).foregroundStyle(.white)}
            }
            Section("Storage"){
                Button("Manage storage…"){managing=true}.sheet(isPresented:$managing){StorageManager(lib:lib)}
                LabeledContent("Saved transfer data",value:bytes(lib.jobs.reduce(0){$0+(lib.snapshots[$1.id]?.value("done") ?? 0)}))
                LabeledContent("Active stream",value:bytes(lib.stream.flatMap{lib.snapshots[$0.id]?.value("done")} ?? 0))
                Picker("Stop temporary playback at",selection:$limit){
                    Text("Unlimited").tag(0)
                    ForEach([1,2,4,8,16,32,64],id:\.self){Text("\($0) GiB").tag($0)}
                }
                Button("Clean abandoned caches older than a day"){StreamCache.clean(excluding:lib.stream?.folder);notice="Cache check complete."}
                if !notice.isEmpty {Text(notice)}
            }
        }
    }
    private func selectProfile(_ next:String){
        guard next != profile else{return}
        Playback.shared.stop()
        lib.stopStream()
        profile=next
        Shelf.shared.reload()
        ViewingHistory.shared.reload()
        Task {await Shelf.shared.poll()}
    }
    var personal:some View {
        Form {
            Section("Local profiles"){
                Picker("Active profile",selection:Binding(get:{profile},set:selectProfile)){ForEach(profiles.components(separatedBy:"|"),id:\.self){Text($0)}}
                HStack{
                    TextField("New profile",text:$name)
                    Button("Create"){
                        profiles+="|"+name;selectProfile(name);name=""
                    }.disabled(name.trimmingCharacters(in:.whitespaces).isEmpty || name.count>32 || name.contains(where:{"|/:".contains($0)}) || profiles.components(separatedBy:"|").contains(name))
                }
                Text("Profiles have separate history, lists and recommendations. Downloads and settings are shared. Switching profiles closes playback.").font(.caption)
                Toggle("Private viewing",isOn:$privacy)
                Text("Stops new playback records and hides history. Peers and metadata providers can still see network requests.").font(.caption)
                Button("Clear viewing history…",role:.destructive){clear=true}
                .confirmationDialog("Clear this profile’s history and watched marks?",isPresented:$clear){
                    Button("Clear history",role:.destructive){
                        ViewingHistory.shared.clear()
                        Shelf.shared.data.watched=[];Shelf.shared.data.episodes=[];Shelf.shared.data.recent=[];Shelf.shared.data.lastEpisode=nil;Shelf.shared.data.dismissed=nil
                    }
                }
            }
            TraktImport().id(profile)
        }
    }
    var bindings:some View {
        Form{
            Section("Choose a key to swap assignments"){
                ForEach(keys.indices,id:\.self){i in
                    Picker(Hotkeys.titles[i],selection:Binding(get:{keys[i]},set:{key in
                        if let other=keys.firstIndex(of:key){keys[other]=keys[i]}
                        keys[i]=key;Hotkeys.keys=keys;revision+=1
                    })){
                        ForEach(Array(" abcdefghijklmnopqrstuvwxyz0123456789[]").map{String($0)},id:\.self){Text(Hotkeys.label($0))}
                    }
                }
                Button("Restore defaults"){keys=Hotkeys.originals;Hotkeys.keys=keys;revision+=1}
            }
        }
    }
    var updates:some View {
        Form{
            Section("Pixel "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "")){
                if let updater=Releases.shared.updater {
                    Toggle("Automatically check for updates",isOn:$automatic).onChange(of:automatic){_,value in updater.updater.automaticallyChecksForUpdates=value}
                    Button("Check for updates"){updater.checkForUpdates(nil)}
                }else{Text("This build has no signed Sparkle feed. Automatic updates are unavailable.")}
                Link("View GitHub releases",destination:URL(string:"https://github.com/jawedhakimi/TorrentFlow/releases")!)
            }
        }
    }
}

struct TraktImport:View {
    @ViewState private var client=""
    @ViewState private var token=""
    @ViewState private var status=""
    @ViewState private var busy=false
    struct Entry:Decodable {
        struct Title:Decodable {struct IDs:Decodable{let imdb:String?};let ids:IDs}
        let movie,show:Title?
    }
    var body:some View {
        Section("Trakt · optional"){
            Text("Import your 50 most recently watched movies and shows. Credentials stay in this window. Title IDs are looked up on Cinemeta.").font(.caption)
            TextField("Trakt client ID",text:$client)
            SecureField("Personal access token",text:$token)
            Button("Import watched titles"){
                busy=true;status="Importing…"
            }.disabled(client.isEmpty || token.isEmpty || busy || Preferences.privateMode)
            .task(id:busy){if busy {await load()}}
            if !status.isEmpty {Text(status)}
        }
    }
    func load() async {
        let owner=Preferences.profile
        defer{busy=false;token=""}
        do{
            var request=URLRequest(url:URL(string:"https://api.trakt.tv/users/me/history?limit=50")!)
            request.allHTTPHeaderFields=["Authorization":"Bearer "+token,"trakt-api-key":client,"trakt-api-version":"2","Content-Type":"application/json"]
            let (data,response)=try await URLSession(configuration:.ephemeral).data(for:request)
            guard (response as? HTTPURLResponse)?.statusCode==200 else{throw URLError(.userAuthenticationRequired)}
            var seen=Set<String>()
            for entry in try JSONDecoder().decode([Entry].self,from:data).reversed(){
                guard let id=(entry.movie ?? entry.show)?.ids.imdb,id.range(of:"^tt[0-9]+$",options:.regularExpression) != nil,!seen.contains(id) else{continue}
                struct Result:Decodable {let meta:Film}
                let type=entry.movie==nil ? "series":"movie"
                if let item=try? await Catalog.fetch(Catalog.base+"/meta/"+type+"/"+id+".json",as:Result.self){
                    try Task.checkCancellation()
                    guard Preferences.profile==owner,!Preferences.privateMode else{return}
                    Shelf.shared.viewed(item.meta);seen.insert(id)
                }
            }
            status="Imported \(seen.count) titles."
        }catch{status=error.localizedDescription}
    }
}
