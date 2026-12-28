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
    @AppStorage("lowSpaceCleanup") var lowSpaceCleanup=true
    @AppStorage("askResume") var askResume=false
    @AppStorage("rememberShow") var rememberShow=true
    @AppStorage("detectSegments") var detectSegments=true
    @AppStorage("favorPlayback") var favorPlayback=true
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
    @AppStorage("cacheHours") private var cacheHours=24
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
    @ViewState private var downloads=Releases.shared.updater?.updater.automaticallyDownloadsUpdates ?? false
    @ViewState private var automatic=Releases.shared.updater?.updater.automaticallyChecksForUpdates ?? false
    @AppStorage(SubtitleSize.key) private var captionSize=SubtitleSize.standard
    @AppStorage("manifest2") private var manifest=Catalog.standard
    @AppStorage("extraManifests") private var extra=""
    @ViewState private var candidate=""
    @ViewState private var findingSources=false
    @AppStorage("archiveEnabled") private var archiveEnabled=false
    @AppStorage("shortsEnabled") private var shortsEnabled=false
    @AppStorage("seedMinutes") private var seedMinutes=0
    @AppStorage("isolatedPlayback") private var isolated=false
    @AppStorage("searchWiki") private var wiki=true
    @AppStorage("searchMaze") private var maze=true
    @AppStorage("searchAddon") private var addon=""
    @ViewState private var catalogURL=""
    @ViewState private var checking=false
    @ViewState private var result=""
    @ViewState private var managing=false
    @ViewState private var showVPN=false
    @AppStorage("sidebarLayout") private var sidebarData=Data()
    @ViewState private var sidebarDraft=SidebarLayout()
    @ViewState private var applied=false
    var body:some View {
        VStack(spacing:0){
        TabView{
            LayoutSettings(sidebar:$sidebarDraft,tags:lib.jobs.map(\.tag)).tabItem{Label("Layout",systemImage:"rectangle.grid.2x2")}
            security.tabItem{Label("Security",systemImage:"lock.shield")}
            resources.tabItem{Label("Resources",systemImage:"globe")}
            playback.tabItem{Label("Playback",systemImage:"play.circle")}
            storageView.tabItem{Label("Transfers",systemImage:"externaldrive")}
            personal.tabItem{Label("Profiles",systemImage:"person.2")}
            bindings.tabItem{Label("Shortcuts",systemImage:"keyboard")}
            updates.tabItem{Label("Updates",systemImage:"arrow.triangle.2.circlepath")}
        }.formStyle(.grouped)
        Divider()
        HStack{
            let changed=sidebarDraft != SidebarLayout.decode(sidebarData)
            Text(changed ? "Sidebar changes are pending." : applied ? "Settings applied." : "Other preferences save automatically.").font(.caption).foregroundStyle(.secondary)
            Spacer()
            if changed {Button("Revert sidebar"){sidebarDraft=SidebarLayout.decode(sidebarData)}}
            Button("Apply"){
                NSApp.keyWindow?.makeFirstResponder(nil)
                if let data=try? JSONEncoder().encode(sidebarDraft){sidebarData=data}
                lib.limits()
                lib.monitorPolicy()
                applied=true
            }.keyboardShortcut("s",modifiers:.command).buttonStyle(.borderedProminent)
        }.padding(.horizontal,18).padding(.vertical,10)
        }.frame(width:680,height:585)
        .onAppear{sidebarDraft=SidebarLayout.decode(sidebarData);applied=false}
        .task(id:applied){
            if applied {try? await Task.sleep(for:.seconds(2));applied=false}
        }
    }
    var security:some View {
        Form {
            Section("Security & privacy"){
                LabeledContent("Required VPN",value:vpn.isEmpty ? "Off" : lib.verifiedVPN==vpn ? "Connected" : "Unverified")
                LabeledContent("Torrent interface",value:vpn.isEmpty ? "System default" : lib.tunnel.isEmpty ? "Blocked" : lib.tunnel)
                if !lib.blocked.isEmpty {Text(lib.blocked)}
                Text("Choose a required profile in Transfers. Pixel pauses transfers if its check fails. Other requests may still use the network. A VPN cannot guarantee anonymity.").font(.caption)
                LabeledContent("Uploading now",value:"\(lib.uploadCount) transfers · "+bytes(lib.total("up"))+"/s")
                Picker("Seed after completion",selection:$seedMinutes){
                    Text("Pause on completion").tag(0)
                    ForEach([15,30,60,120],id:\.self){Text("\($0) minutes").tag($0)}
                    Text("Until paused").tag(-1)
                }
                Text("Peers can see your IP and receive pieces while you download or watch. Limits use cumulative completed time for saved transfers, checked every second.").font(.caption)
                LabeledContent("Private viewing",value:privacy ? "On":"Off")
                LabeledContent("Active stream cache",value:bytes(lib.stream.flatMap{lib.snapshots[$0.id]?.value("done")} ?? 0))
                Text("Watched streams are cleared automatically. Set the retention time for unfinished videos in Transfers.").font(.caption)
                LabeledContent("Torrent screening",value:"On")
                Text("Links, executable extensions, scripts and archives can block the whole torrent. File names alone cannot prove safety.").font(.caption)
                Toggle("Use sandboxed playback for finished MP4, M4V and MOV files",isOn:$isolated)
                    .disabled(Playback.isolatedApp==nil)
                Text("The standalone app includes an isolated Apple player with standard controls. Playback history, watch parties and custom subtitles require the regular player. Streaming and other formats use the regular player.").font(.caption)
                LabeledContent("Build signing",value:Bundle.main.object(forInfoDictionaryKey:"PixelSigning") as? String ?? "Development build")
            }
            Section("Privacy policy & terms of use"){
                Text("Use only material you are allowed to access and share. Check rights in your country, including uploader claims. Pixel does not license content or verify third-party catalogs.")
                Text("Pixel saves settings, downloads and viewing history locally. Private viewing stops new history entries. It does not erase existing data or hide network activity. Manage history in Profiles.")
                Text("Search services receive queries, artwork hosts receive image requests and configured sources receive title IDs. Archive and WebTorrent receive requests for torrent metadata. Trailers, subtitles, Trakt and watch parties contact their respective providers when used. Peers and trackers can observe network addresses and torrent identifiers.")
            }.font(.callout)
        }
    }
    @AppStorage("smartSearch") private var smartSearch=true
    @AppStorage("imdbRatings") private var imdbRatings=true
    var resources:some View {
        Form {
            Section("Open films & TV"){
                Toggle("Internet Archive · Public-domain films and classic TV",isOn:$archiveEnabled)
                Toggle("WebTorrent · Blender open movies",isOn:$shortsEnabled)
                Text("Select Open films & TV only in the filter menu on Discover, Movies or TV Shows. Archive rights are uploader-supplied. Check the original listing before sharing.").font(.caption)
            }
            Section("IMDb ratings"){
                Toggle("Fill missing ratings from IMDb",isOn:$imdbRatings)
                Text("For personal, non-commercial use. Pixel downloads the ratings table at most once a day and looks up titles locally.").font(.caption)
                Link("IMDb non-commercial datasets",destination:URL(string:"https://developer.imdb.com/non-commercial-datasets/")!)
            }
            Section("Movie and TV search"){
                Toggle("Smart search · Include related topics",isOn:$smartSearch)
                Text("Pixel matches plots and genres locally and searches Cinemeta for related words. The optional services below receive your query only when you click their buttons.").font(.caption)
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
                HStack{
                    Button("Search sources",systemImage:"magnifyingglass"){findingSources=true}
                        .sheet(isPresented:$findingSources){
                            SourceFinder(primary:$manifest,extra:$extra,archive:$archiveEnabled,shorts:$shortsEnabled)
                        }
                    Spacer()
                    Text("Only sources you add are enabled.").font(.caption).foregroundStyle(.secondary)
                }
                TextField("Primary HTTPS manifest",text:$manifest)
                if !manifest.isEmpty && !Catalog.validManifest(manifest) {Text("Enter an HTTPS URL ending in /manifest.json without credentials.").foregroundStyle(.secondary)}
                Button("Clear primary source"){manifest=Catalog.standard}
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
                if !link.isEmpty {
                    if link==manifest || additional.contains(link) {
                        Text("Source already added.").font(.caption)
                    }else if !Catalog.validManifest(link){
                        Text("Enter an HTTPS address ending in /manifest.json without credentials.").font(.caption)
                    }
                }
                Text("Use trusted public Stremio torrent add-ons without credentials. All configured sources receive title or episode IDs. Peers see your IP address. Cinemeta receives searches. Wikidata receives the title when you choose Search Wikidata.").font(.caption)
            }
            Section("Player"){
                Toggle("Ask before resuming a video",isOn:$askResume)
                Toggle("Remember speed, audio and captions per show",isOn:$rememberShow)
                Button("Reset per-show preferences"){Shelf.shared.data.showSettings=nil}
                Toggle("Detect recurring openings and credits",isOn:$detectSegments)
                Text("Pixel compares small visual fingerprints on this Mac. Matching scenes offer a skip button.").font(.caption)
                Toggle("Prioritize playback over background downloads",isOn:$favorPlayback)
                    .onChange(of:favorPlayback){_,_ in lib.prioritize(lib.priorityID)}
            }
            Section("Smart Pick"){
                Picker("Preferred resolution",selection:$quality){ForEach(["Auto","720p","1080p","4K"],id:\.self){Text($0)}}
                Toggle("Try another English source if streaming stalls",isOn:$fallback)
                Text("Smart Pick can try three alternatives and resume near your last position.").font(.caption)
                Toggle("Download the next episode when playback starts",isOn:$prefetch)
                Text("Starts a background transfer for the next available episode, even during saved playback. This uses additional data and disk space.").font(.caption)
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
                }.onChange(of:vpn){_,_ in lib.monitorPolicy()}.task {services=(try? await Task.detached{try VPNService.list()}.value) ?? []}
                Text("Requires a connected macOS profile reporting a tunnel interface. Pixel requests interface binding and pauses on failed checks. This cannot guarantee routing or prevent every leak.").font(.caption)
                if !lib.blocked.isEmpty {Text(lib.blocked).foregroundStyle(.white)}
            }
            Section("Storage"){
                Toggle("Clear oldest idle video caches below 2 GB free",isOn:$lowSpaceCleanup)
                Button("Manage storage…"){managing=true}.sheet(isPresented:$managing){StorageManager(lib:lib)}
                LabeledContent("Saved transfer data",value:bytes(lib.jobs.reduce(0){$0+(lib.snapshots[$1.id]?.value("done") ?? 0)}))
                LabeledContent("Active stream",value:bytes(lib.stream.flatMap{lib.snapshots[$0.id]?.value("done")} ?? 0))
                Picker("Stop temporary playback at",selection:$limit){
                    Text("Unlimited").tag(0)
                    ForEach([1,2,4,8,16,32,64],id:\.self){Text("\($0) GiB").tag($0)}
                }
                if let job=lib.upcoming {
                    LabeledContent("Next episode",value:bytes(lib.snapshots[job.id]?.value("done") ?? 0))
                }
                Stepper(value:$cacheHours,in:0...720){
                    LabeledContent("Keep unfinished videos",value:cacheHours==0 ? "Until stopped" : cacheHours==24 ? "1 day" : cacheHours%24==0 ? "\(cacheHours/24) days" : "\(cacheHours) h")
                }
                HStack{
                    ForEach([0,6,24,72,168],id:\.self){hours in
                        Button(hours==0 ? "Off":hours<24 ? "6 hours":"\(hours/24)d"){cacheHours=hours}
                    }
                }
                Text("Pixel caches full videos and checks expiry every minute while open and at launch. Private sessions clear on stop. Saved downloads stay in your library.").font(.caption)
                Button("Clean expired caches"){lib.cleanCache();notice="Cache check complete."}
                if !notice.isEmpty {Text(notice)}
            }
        }
    }
    private func selectProfile(_ next:String){
        guard next != profile else{return}
        Playback.shared.stop()
        lib.stopStream()
        profile=next
        ProfileSync.shared.note="";ProfileSync.shared.conflict=false
        Shelf.shared.reload()
        ViewingHistory.shared.reload()
        Task {await Shelf.shared.poll()}
    }
    var personal:some View {
        Form {
            ProfileTools()
            Section("Local profiles"){
                Picker("Active profile",selection:Binding(get:{profile},set:selectProfile)){ForEach(profiles.components(separatedBy:"|"),id:\.self){Text($0)}}
                HStack{
                    TextField("New profile",text:$name)
                    Button("Create"){
                        profiles+="|"+name;selectProfile(name);name=""
                    }.disabled(name.trimmingCharacters(in:.whitespaces).isEmpty || name.count>32 || name.contains(where:{"|/:".contains($0)}) || profiles.components(separatedBy:"|").contains(name))
                }
                Text("Each profile keeps its watch history on this Mac until you clear it. Downloads and settings are shared. Switching profiles closes playback.").font(.caption)
                Toggle("Private viewing",isOn:$privacy).onChange(of:privacy){_,_ in Task {await Shelf.shared.poll()}}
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
            Section("Browsing"){BrowseHelp()}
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
                    Toggle("Automatically download signed updates",isOn:$downloads)
                        .disabled(!automatic).onChange(of:downloads){_,value in updater.updater.automaticallyDownloadsUpdates=value}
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

private struct SourceFinder:View {
    @Binding var primary:String
    @Binding var extra:String
    @Binding var archive:Bool
    @Binding var shorts:Bool
    @Environment(\.dismiss) private var dismiss
    @ViewState private var matches=[SourceDiscovery.Match]()
    @ViewState private var pending:SourceDiscovery.Match?
    @ViewState private var failed=""
    @ViewState private var filter=""
    private var visible:[SourceDiscovery.Match] {
        let term=filter.trimmingCharacters(in:.whitespacesAndNewlines)
        return matches.filter{term.isEmpty || $0.name.localizedCaseInsensitiveContains(term) || $0.id.localizedCaseInsensitiveContains(term)}
    }
    @ViewState private var checking=true
    @ViewState private var revision=0

    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack{
                Text("Search sources").font(.title2.bold())
                Spacer()
                Button("Done"){dismiss()}.keyboardShortcut(.defaultAction)
            }
            Text("Pixel searches online directories. Add checks the selected provider’s manifest and enables it if compatible. Enabled providers receive title and episode IDs.").foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment:.leading,spacing:12){
                    Text("Open films & TV").font(.headline)
                    row("Internet Archive","Public-domain collections · Movies and classic TV",archive){archive=true}
                    row("WebTorrent","Blender Foundation open films",shorts){shorts=true}
                    Divider()
                    HStack{
                        Text("Online results · \(matches.count)").font(.headline)
                        Spacer()
                        if checking {ProgressView().controlSize(.small);Text("Searching…").font(.caption)}
                    }
                    TextField("Filter by provider or host",text:$filter)
                    ForEach(visible){match in
                        let host=URL(string:match.id)?.host ?? match.id
                        let added=Catalog.providers(primary,extra).contains(match.id)
                        row(match.name,host+" · "+match.coverage,added,busy:pending?.id==match.id){
                            failed=""
                            pending=match
                        }.disabled(pending != nil).help(match.id)
                        if failed==match.id {
                            Text("Couldn’t verify a compatible manifest. Nothing was added.").font(.caption)
                        }
                    }
                    if !checking && matches.isEmpty {
                        Text("No matching providers found. The directories may be unavailable. Retry or add a manifest manually in Playback.")
                    }else if !checking && visible.isEmpty {Text("No matches for this filter.")}
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            Divider()
            Text("A manifest describes what a provider supports. Torrent availability and playback can vary. Choose trusted sources and only share authorized content.").font(.caption).foregroundStyle(.secondary)
            HStack{
                Button("Search again"){revision+=1}.disabled(checking || pending != nil)
                Spacer()
                Text("Manage open collections in Resources.").font(.caption)
            }
        }.padding(22).frame(width:555,height:525)
        .task(id:revision){
            checking=true;matches=[];failed="";filter=""
            _=await SourceDiscovery.search{results in
                if !Task.isCancelled {matches=results}
            }
            if !Task.isCancelled {checking=false}
        }
        .task(id:pending?.id){
            guard let match=pending else{return}
            let verified=await SourceDiscovery.verify(match)
            guard !Task.isCancelled else{return}
            if verified {SourceDiscovery.add(match.id,primary:&primary,extra:&extra)}
            else {failed=match.id}
            pending=nil
        }
    }
    private func row(_ name:String,_ detail:String,_ added:Bool,busy:Bool=false,action:@escaping ()->Void)->some View {
        HStack{
            VStack(alignment:.leading,spacing:4){
                Text(name).font(.body.bold()).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Button(busy ? "Checking…" : added ? "Added":"Add",action:action).disabled(added)
                .accessibilityLabel((added ? "Added ":"Add ")+name)
        }.padding(10).background(Color.secondary.opacity(0.09),in:PixelFrame())
    }
}
