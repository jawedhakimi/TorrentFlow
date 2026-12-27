import SwiftUI
import UniformTypeIdentifiers
import AVKit

@main struct PixelApp: App {
    @StateObject var library = Library()
    var body: some Scene {
        Window("Pixel",id:"main"){
            PlaybackSurface {Dashboard(lib:library).pixelTheme()}
        }.defaultSize(width:1080,height:670)
        .commands { ShortcutHelpCommands() }

        Settings {FlowSettings(lib:library).pixelTheme()}
        MenuBarExtra("Pixel",systemImage:"arrow.down.circle"){
            TransferMini(lib:library).pixelTheme()
        }.menuBarExtraStyle(.window)
        Window("Keyboard Shortcuts",id:"player-shortcuts"){
            VStack(alignment:.leading,spacing:16){
                Label("Player shortcuts",systemImage:"keyboard").font(.title2.bold())
                Text("Use these keys while the video player is active.").foregroundStyle(.secondary)
                Divider()
                PlayerShortcutList()
            }.padding(24).frame(width:490).pixelTheme()
        }.windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
    }
}

private struct ShortcutHelpCommands:Commands {
    @Environment(\.openWindow) private var openWindow
    var body:some Commands {
        CommandGroup(after:.help){
            Button("Keyboard Shortcuts"){openWindow(id:"player-shortcuts")}
        }
    }
}

struct Dashboard:View {
    @ObservedObject private var connectivity=Connectivity.shared
    @ObservedObject var lib:Library
    @ViewState private var section:String? = "Discover"
    @ViewState private var selected:String?
    @ViewState private var query = ""
    @ViewState private var draft:Transfer?
    @ViewState private var removing:Transfer?
    @AppStorage("iconRail") private var compact=false
    @AppStorage("destination") var destination = URL.downloadsDirectory.path
    @AppStorage("profile") var profile="Default"
    @AppStorage("sidebarLayout") private var sidebarData=Data()
    private var layout:SidebarLayout {SidebarLayout.decode(sidebarData)}
    private var destinations:[String] {layout.visible(lib.jobs.map(\.tag))}
    let browse=SidebarLayout.watch
    let browseIcons = ["sparkles.tv","film","tv","chart.line.uptrend.xyaxis","clock","calendar","sparkles","bookmark","heart","clock.arrow.circlepath","externaldrive"]
    let groups=SidebarLayout.library
    func icon(_ key:String)->String {
        if let index=browse.firstIndex(of:key){return browseIcons[index]}
        if let index=groups.firstIndex(of:key){return icons[index]}
        return "tag"
    }
    func chooseFirst(){
        let first=destinations.first ?? "Discover"
        section=first
        query=""
        selected=lib.jobs.first{matches($0,first)}?.id
    }
    let icons = ["tray.full","arrow.down.circle","arrow.up.circle","pause.circle","clock"]
    var current:Transfer? {lib.jobs.first{$0.id == selected}}
    func stats(_ j:Transfer)->Stats {lib.snapshots[j.id] ?? Stats()}
    func matches(_ j:Transfer,_ group:String)->Bool {
        switch group {
        case groups[0]:return true
        case groups[1]:return !j.waiting && !stats(j).complete
        case groups[2]:return !j.paused && !j.waiting && stats(j).complete
        case groups[3]:return j.paused
        case groups[4]:return j.waiting
        default:return group == "#"+j.tag
        }
    }
    var visible:[Transfer] {lib.jobs.filter{matches($0,section ?? groups[0]) && (query.isEmpty || stats($0).name.localizedCaseInsensitiveContains(query))}}
    func add(_ source:String = "") {draft = Transfer(source:source,folder:destination)}
    func toggle(_ job:Transfer){
        var j = job
        j.paused = !(j.paused || j.waiting)
        j.scheduled = nil
        lib.update(j)
    }
    func destinationRow(_ name:String,_ icon:String,_ key:String,_ count:Int?=nil)->some View {
        Button {
            query=""
            section=key
            selected=lib.jobs.first{matches($0,key)}?.id
        } label:{
            HStack{
                PixelGlyph(icon).accessibilityHidden(true)
                Text(name).lineLimit(1).font(.system(size:12, weight:.medium, design:.monospaced))
                Spacer()
                if let count {Text(String(count)).monospacedDigit()}
            }.padding(.horizontal,7).padding(.vertical,6)
            .foregroundStyle(section==key ? Color.black : Color.white.opacity(0.88))
            .background(section==key ? Color.white : Color.clear,in:PixelFrame())
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(section==key ? .isSelected : [])
    }
    @ViewBuilder var sidebar:some View {
        if compact {
            ScrollView {
                VStack(spacing:6){
                    PixelGlyph("pixelP",size:24).padding(6)
                    ForEach(destinations,id:\.self){name in rail(name,icon(name))}
                    SettingsLink{PixelGlyph("gear")}.buttonStyle(.plain).help("Settings")
                }.frame(maxWidth:.infinity)
            }.background(Color(white:0.065)).navigationSplitViewColumnWidth(min:52,ideal:52,max:52)
        } else {expandedSidebar}
    }
    private func rail(_ name:String,_ icon:String)->some View {
        Button {
            query="";section=name;selected=lib.jobs.first{matches($0,name)}?.id
        } label:{
            PixelGlyph(icon).frame(width:36,height:32)
                .foregroundStyle(section==name ? Color.black:Color.white)
                .background(section==name ? Color.white:Color.clear,in:PixelFrame())
        }.buttonStyle(.plain).help(SidebarLayout.label(name)).accessibilityLabel(SidebarLayout.label(name))
    }
    var expandedSidebar:some View {
        VStack(spacing: 0) {
            sidebarNavigation
            Divider()
            transferStatus.fixedSize(horizontal: false, vertical: true)
        }.background(Color(white:0.065)).navigationSplitViewColumnWidth(min:178,ideal:205)
    }

    private var sidebarNavigation: some View {
        ScrollView{
            VStack(alignment:.leading,spacing:2){
                SettingsLink {HStack{PixelGlyph("pixelP",size:23);PixelHeading("Pixel");Spacer();Text(profile).font(.caption).lineLimit(1)}}.buttonStyle(.plain)
                if !lib.blocked.isEmpty {Text(lib.blocked).foregroundStyle(.white).font(.caption)}
                let rows=destinations
                let grouped=rows == rows.filter{browse.contains($0)}+rows.filter{!browse.contains($0)}
                ForEach(rows,id:\.self){key in
                    if grouped && rows.first==key && browse.contains(key) {
                        PixelHeading("Watch",unit:1.5).padding(.vertical,7).foregroundStyle(.secondary)
                    }
                    if grouped && key==rows.first(where:{!browse.contains($0)}) {
                        PixelHeading("Library",unit:1.5).padding(.vertical,7).foregroundStyle(.secondary)
                    }
                    destinationRow(SidebarLayout.label(key),icon(key),key,groups.contains(key) ? lib.jobs.filter{matches($0,key)}.count:nil)
                }
            }.padding(10)
        }.clipped()
    }

    private var transferStatus: some View {
        VStack(alignment:.leading){
            if layout.showStatus {
            HStack {PixelHeading("Transfer",unit:1.5);Spacer();Text("60s").font(.caption).foregroundStyle(.secondary)}
            Canvas { context,size in
                let peak = Double(max(1,lib.history.max() ?? 1))
                var line = Path()
                for (i,n) in lib.history.enumerated(){
                    let point = CGPoint(x:Double(i+60-lib.history.count)*size.width/60,y:(1-Double(n)/peak)*size.height)
                    if i==0 {line.move(to:point)} else {line.addLine(to:point)}
                }
                context.stroke(line,with:.color(.white),lineWidth:2)
            }.frame(height:36)
            Text("↓ "+bytes(lib.total("down"))+"/s").foregroundStyle(.white)
            Text("↑ "+bytes(lib.total("up"))+"/s"+(lib.uploadCount>0 ? " · \(lib.uploadCount) active":"")).foregroundStyle(.white)
            }
            if let next=lib.upcoming,let stats=lib.snapshots[next.id] {
                Text("Next episode · "+stats.progress.formatted(.percent.precision(.fractionLength(0)))).font(.caption).help(stats.name)
            }
            if let stream=lib.stream {
                Text(stream.displayName ?? "Streaming").lineLimit(1)
                Text(lib.streamingStatus).font(.caption)
                Button("Stop streaming"){lib.stopStream()}.disabled(lib.saving != nil)
            }
            SettingsLink {Label("Settings",systemImage:"gearshape")}
        }.monospacedDigit().frame(maxWidth:.infinity,alignment:.leading).padding(12)
    }
    func rowActions(_ j:Transfer,_ s:Stats)->some View {
        let resume=j.paused || j.waiting
        return HStack(spacing:5){
            if let path=s.primary {
                Button(s.complete ? "Play" : "Watch now",systemImage:"play.fill"){
                    selected=j.id
                    Playback.shared.play(j,s,path){lib.message=$0}
                }.disabled(j.waiting || (j.paused && !s.complete))
            }
            if s.complete {
                Button("Go to file",systemImage:"folder"){s.revealDownload(j)}
                    .help("Reveal the downloaded file in Finder")
            }
            Spacer(minLength:0)
            if !s.complete && !resume {
                Button {lib.prioritize(lib.priorityID==j.id ? nil:j.id)} label:{
                    Image(systemName:lib.priorityID==j.id ? "bolt.fill":"bolt")
                }.help(lib.priorityID==j.id ? "Stop prioritizing":"Prioritize this transfer. Other background downloads are limited to 32 KiB/s each.")
                .accessibilityLabel("Prioritize download")
            }
            Button(resume ? "Resume":"Pause",systemImage:resume ? "arrow.down.circle.fill":"pause.fill"){
                toggle(j)
            }
            Button("Delete",systemImage:"trash",role:.destructive){removing=j}
                .help("Remove transfer and keep files on disk")
        }.buttonStyle(.bordered).controlSize(.small).fixedSize(horizontal:false,vertical:true)
    }
    var queue:some View {
        List(visible,selection:$selected){ j in
            let s = stats(j)
            VStack(alignment:.leading,spacing:9){
                HStack{
                    Image(systemName:s.complete ? "checkmark.circle.fill":"arrow.down.doc").foregroundStyle(s.complete ? Color.white : .gray)
                    Text(j.displayName ?? j.film?.name ?? s.name).font(.headline).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(s.progress,format:.percent.precision(.fractionLength(1))).monospacedDigit()
                }
                if let film=j.film {
                    HStack{
                        Text(film.summary).font(.caption).lineLimit(1)
                        if let url=film.imdbURL {Link("IMDb ↗",destination:url).font(.caption)}
                    }
                }
                rowActions(j,s)
                ProgressView(value:s.progress).tint(s.complete ? .white : .gray)
                HStack{
                    Text(s.state(j)).lineLimit(1)
                    Spacer()
                    Text(bytes(s.value("done"))+" / "+bytes(s.value("size")))
                    Text("↓ "+bytes(s.value("down"))+"/s")
                }.font(.caption).foregroundStyle(.secondary)
            }.padding(.vertical,9).tag(j.id)
            .contextMenu{
                Button(j.paused || j.waiting ? "Resume":"Pause"){toggle(j)}
                Button("Edit transfer…"){draft=j}
                Button("Remove…"){removing=j}
            }
        }.listStyle(.inset)
        .overlay {
            if visible.isEmpty {
                ContentUnavailableView {
                    Label(lib.jobs.isEmpty ? "Your library is empty":"No matching transfers",systemImage:"arrow.down.circle")
                } description:{
                    Text("Add a torrent file or paste a magnet link.")
                } actions:{Button("Add transfer"){add()}.buttonStyle(.borderedProminent)}
            }
        }
    }
    @ToolbarContentBuilder var actions:some ToolbarContent {
        ToolbarItemGroup {
            Button {compact.toggle()} label:{Image(systemName:compact ? "sidebar.left":"rectangle.compress.horizontal")}
                .help(compact ? "Show sidebar labels":"Show icons only")
            Button { add() } label: { PixelGlyph("plus") }
                .help("Add transfer").accessibilityLabel("Add transfer").keyboardShortcut("n")
            Button { if let path = choose(false) { add(path) } } label: { PixelGlyph("folder.badge.plus") }
                .help("Open torrent").accessibilityLabel("Open torrent").keyboardShortcut("o")
            Button { if let j=current { toggle(j) } } label: {
                PixelGlyph((current?.paused == true || current?.waiting == true) ? "play.fill":"pause.fill")
            }.help("Pause or resume").accessibilityLabel("Pause or resume").disabled(current==nil)
            Button { removing=current } label: { PixelGlyph("minus.circle") }
                .help("Remove").accessibilityLabel("Remove").disabled(current==nil)
        }
    }
    func addSeason(_ jobs:[Transfer]){
        var failures=[String]()
        var first:String?
        for job in jobs {
            if lib.add(job,persist:false) { first=first ?? job.id }
            else {failures.append((job.displayName ?? "Episode")+" — "+(lib.message ?? "Unavailable"))}
        }
        lib.message=failures.isEmpty ? nil : failures.joined(separator:"\n")
        if first != nil {lib.save(true)}
        section=groups[0]
        query=""
        selected=first
    }
    var body:some View {
        NavigationSplitView {sidebar} detail:{
            HStack(spacing:0){
                if let section, browse.contains(section) {
                    if section=="Downloaded" || connectivity.offline {
                        VStack(alignment:.leading){
                            if connectivity.offline {Label("Offline · Downloaded videos",systemImage:"wifi.slash").padding(.horizontal)}
                            DownloadedLibrary(lib:lib,query:query)
                        }
                    }
                    else {
                        Cinema(page:section,query:query,folder:destination,watch:{lib.watch($0,alternates:$1)},resume:lib.resumeVideo,season:addSeason){ job in draft=job }.id(profile)
                    }
                } else {
                queue.frame(minWidth:360)
                if let j = current {
                    Divider()
                    Inspector(job:j,s:stats(j),edit:{draft=j},match:{lib.match(j.id,$0)}).id(j.id).frame(width:255)
                }
                }
            }.navigationTitle(section ?? groups[0])
            .searchable(text:$query)
            .toolbar{actions}
        }
        .onChange(of:visible.map(\.id)){_,ids in if !ids.contains(selected ?? "") && !browse.contains(section ?? "") {selected=ids.first} }
        .onChange(of:lib.snapshots[selected ?? ""]?.complete){_,done in
            if done==true && section==groups[1] && visible.isEmpty {section=groups[0]}
        }
        .onAppear{_=Releases.shared;chooseFirst()}
        .onChange(of:destinations){_,items in
            if !items.contains(section ?? "") {chooseFirst()}
        }
        .onChange(of:profile){_,_ in
            chooseFirst()
        }
        .onOpenURL{url in add(url.isFileURL ? url.path : url.absoluteString)}
        .sheet(item:$draft){j in
            Editor(job:j,editing:lib.jobs.contains{$0.id==j.id}){ job in
                if lib.jobs.contains(where:{$0.id==job.id}) {lib.update(job)}
                else if lib.add(job){if job.film==nil || !UserDefaults.standard.bool(forKey:"organize"){destination=job.folder};section=job.paused || job.waiting ? groups[0] : groups[1];query="";selected=job.id}
                draft=nil
            }
        }
        .alert("Delete transfer?",isPresented:Binding(get:{removing != nil},set:{if !$0{removing=nil}}),presenting:removing){j in
            Button("Delete transfer",role:.destructive){lib.remove(j)}
            Button("Cancel",role:.cancel){}
        } message:{j in Text("Remove “\(stats(j).name)” from Pixel? Downloaded files will stay on disk.")}
        .alert("Pixel",isPresented:Binding(get:{lib.message != nil},set:{if !$0{lib.message=nil}})){
            Button("OK"){lib.message=nil}
        } message:{Text(lib.message ?? "")}
    }
}
