import SwiftUI
import UniformTypeIdentifiers
import AVKit
import UserNotifications

@main struct PixelApp: App {
    @StateObject var library = Library()
    @StateObject private var notifications=EpisodeNotifications.shared
    @Environment(\.openWindow) private var openWindow
    init(){UNUserNotificationCenter.current().delegate=EpisodeNotifications.shared}
    var body: some Scene {
        Window("Pixel",id:"main"){
            PlaybackSurface {Dashboard(lib:library).pixelTheme()}
        }.defaultSize(width:1080,height:670)
        .onChange(of:notifications.destination){_,target in
            if target != nil {openWindow(id:"main")}
        }
        .commands { ShortcutHelpCommands() }

        Settings {FlowSettings(lib:library).pixelTheme()}
        MenuBarExtra("Pixel",systemImage:"arrow.down.circle"){
            TransferMini(lib:library).pixelTheme()
        }.menuBarExtraStyle(.window)
        Window("Keyboard Shortcuts",id:"player-shortcuts"){
            VStack(alignment:.leading,spacing:16){
                Label("Keyboard shortcuts",systemImage:"keyboard").font(.title2.bold())
                BrowseHelp()
                Text("During playback").font(.headline)
                Divider()
                PlayerShortcutList()
            }.padding(24).frame(width:490).pixelTheme()
        }.windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
    }
}

private struct AddTransferKey:FocusedValueKey {
    typealias Value=(String)->Void
}

private extension FocusedValues {
    var addTransfer:AddTransferKey.Value? {
        get {self[AddTransferKey.self]}
        set {self[AddTransferKey.self]=newValue}
    }
}

private struct ShortcutHelpCommands:Commands {
    @FocusedValue(\.addTransfer) private var addTransfer
    @Environment(\.openWindow) private var openWindow
    var body:some Commands {
        CommandGroup(replacing:.newItem){
            Button("Add Transfer…"){addTransfer?("")}
                .keyboardShortcut("n").disabled(addTransfer==nil)
            Button("Open Torrent…"){
                if let path=choose(false){addTransfer?(path)}
            }.keyboardShortcut("o").disabled(addTransfer==nil)
        }
        CommandGroup(after:.help){
            Button("Keyboard Shortcuts"){openWindow(id:"player-shortcuts")}
        }
    }
}

struct Dashboard:View {
    @ObservedObject private var connectivity=Connectivity.shared
    @ObservedObject private var notifications=EpisodeNotifications.shared
    @ViewState private var episodeAlert:EpisodeAlert?
    @ObservedObject var lib:Library
    @ViewState private var priorPages=[String]()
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
        .browseKey(.sidebar){query="";section=key;selected=lib.jobs.first{matches($0,key)}?.id}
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
        .browseKey(.sidebar){query="";section=name;selected=lib.jobs.first{matches($0,name)}?.id}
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
                SettingsLink {HStack{PixelHeading("Pixel");Spacer();Text(profile).font(.caption).lineLimit(1)}}.buttonStyle(.plain)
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
            .browseKey{selected=j.id}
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
                        Cinema(page:section,query:$query,folder:destination,notification:$episodeAlert,watch:{lib.watch($0,alternates:$1)},resume:lib.resumeVideo,season:addSeason){ job in draft=job }.id(profile)
                    }
                } else {
                queue.frame(minWidth:360)
                if let j = current {
                    Divider()
                    Inspector(job:j,s:stats(j),edit:{draft=j},match:{lib.match(j.id,$0)}).id(j.id).frame(width:255)
                }
                }
            }.navigationTitle(section ?? groups[0])
            .toolbar {
                if !browse.contains(section ?? "") || section=="Downloaded" || connectivity.offline {
                    ToolbarItem(placement:.principal){PixelSearch(query:$query)}
                }
            }
        }
        .browseKey(.root){
            if !query.isEmpty {query=""}
            else if let last=priorPages.last {section=last}
        }
        .onChange(of:section){old,new in
            if new==priorPages.last,!priorPages.isEmpty {priorPages.removeLast()}
            else if let old,destinations.contains(old){priorPages=Array(priorPages.suffix(49))+[old]}
        }
        .focusedSceneValue(\.addTransfer,add)
        .onChange(of:visible.map(\.id)){_,ids in if !ids.contains(selected ?? "") && !browse.contains(section ?? "") {selected=ids.first} }
        .onChange(of:lib.snapshots[selected ?? ""]?.complete){_,done in
            if done==true && section==groups[1] && visible.isEmpty {section=groups[0]}
        }
        .onAppear{_=Releases.shared;chooseFirst()}
        .onChange(of:notifications.destination,initial:true){_,target in
            guard let target else{return}
            if let player=Playback.shared.player {player.dock(true)}
            query=""
            section=destinations.contains("TV Shows") ? "TV Shows":"Discover"
            episodeAlert=target
            notifications.destination=nil
        }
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

// Geometry comes from mounted controls so navigation follows the adaptive grid,
// horizontal rails and sidebar without guessing how many columns fit.
enum BrowseRole {case sidebar, card, detail, back, root}

extension View {
    func browseKey(_ role:BrowseRole = .card,action:@escaping ()->Void)->some View {
        overlay {BrowseMarker(role:role,action:action).allowsHitTesting(false).accessibilityHidden(true)}
    }
}

private struct BrowseMarker:NSViewRepresentable {
    let role:BrowseRole
    let action:()->Void
    func makeNSView(context:Context)->BrowseTarget {
        let target=BrowseTarget()
        target.role=role
        return target
    }
    func updateNSView(_ view:BrowseTarget,context:Context){
        view.role=role
        view.activate=action
    }
    static func dismantleNSView(_ view:BrowseTarget,coordinator:()){
        view.unregister()
    }
}

private final class BrowseTarget:NSView {
    var role=BrowseRole.card
    var activate:()->Void={}
    private static let targets=NSHashTable<BrowseTarget>.weakObjects()
    private static weak var current:BrowseTarget?
    private static weak var lastCard:BrowseTarget?
    private var monitor:Any?
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    override func viewDidMoveToWindow(){
        super.viewDidMoveToWindow()
        unregister()
        guard window != nil else{return}
        Self.targets.add(self)
        if role == .root {
            monitor=NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.leftMouseDown]){[weak self] event in
                guard let self,let window=self.window,event.window===window,window.isKeyWindow,
                      window.attachedSheet==nil else{return event}
                if event.type == .leftMouseDown {Self.highlight(nil);Self.lastCard=nil;return event}
                guard !(window.firstResponder is NSTextView),
                      event.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty,
                      Playback.shared.player==nil || Playback.shared.docked else{return event}
                return self.handle(event) ? nil:event
            }
        }
    }
    func unregister(){
        if let monitor {NSEvent.removeMonitor(monitor);self.monitor=nil}
        Self.targets.remove(self)
        if Self.current===self {Self.highlight(nil)}
    }
    private var rect:NSRect {convert(bounds,to:nil)}
    private static func highlight(_ target:BrowseTarget?){
        current?.layer?.borderWidth=0
        current=target
        guard let target else{return}
        target.wantsLayer=true
        target.layer?.borderColor=NSColor.white.cgColor
        target.layer?.borderWidth=3
        target.layer?.cornerRadius=6
        var scroll=target.enclosingScrollView
        while let container=scroll,let document=container.documentView {
            document.scrollToVisible(document.convert(target.bounds,from:target))
            scroll=container.superview?.enclosingScrollView
        }
    }
    private func handle(_ event:NSEvent)->Bool {
        let key=event.keyCode
        guard [36,76,51,123,124,125,126].contains(key) else{return false}
        let targets=Self.targets.allObjects.filter{$0.window===window && !$0.isHiddenOrHasHiddenAncestor && !$0.bounds.isEmpty}
        let back=targets.first{$0.role == .back}
        if key==51 {
            if !event.isARepeat {
                (back ?? self).activate()
                Self.highlight(back != nil ? Self.lastCard:nil)
                if back == nil {Self.lastCard=nil}
            }
            return true
        }
        let choices=targets.filter{back != nil ? $0.role == .detail : ($0.role == .card || $0.role == .sidebar)}
        let current=choices.first{$0===Self.current}
        let entering=key==36 || key==76
        if let current,entering {
            if !event.isARepeat {
                if current.role == .card {Self.lastCard=current}
                current.activate()
            }
            return true
        }
        guard let current else{
            if entering && Self.lastCard == nil {return false}
            let visible=choices.filter{!$0.visibleRect.isEmpty}
            let cards=visible.filter{$0.role != .sidebar}
            let first=(cards.isEmpty ? visible:cards).min{
                let a=$0.rect,b=$1.rect
                return a.maxY==b.maxY ? a.minX<b.minX:a.maxY>b.maxY
            }
            let previous=visible.first{$0===Self.lastCard}
            if entering && previous == nil {return false}
            Self.highlight(previous ?? first)
            if entering && !event.isARepeat {previous?.activate()}
            return first != nil
        }
        let horizontal=key==123 || key==124
        let origin=current.rect
        func score(_ item:BrowseTarget)->CGFloat {
            if !horizontal && (item.role == .sidebar) != (current.role == .sidebar) {return .infinity}
            let r=item.rect
            let dx=r.midX-origin.midX,dy=r.midY-origin.midY
            let distance=horizontal ? (key==124 ? dx:-dx):(key==126 ? dy:-dy)
            let cross=horizontal ? abs(dy):abs(dx)
            let overlap=horizontal ? min(origin.maxY,r.maxY)-max(origin.minY,r.minY):min(origin.maxX,r.maxX)-max(origin.minX,r.minX)
            guard distance>1,(!horizontal || overlap>0),horizontal || r.maxY != origin.maxY else{return .infinity}
            return distance+cross*0.6+(overlap>0 ? 0:200)
        }
        if let next=choices.min(by:{score($0)<score($1)}),score(next).isFinite {
            Self.highlight(next)
        }
        return true
    }
}

struct BrowseHelp:View {
    var body:some View {
        VStack(alignment:.leading,spacing:6){
            Text("Arrow keys · Move between items")
            Text("Return / Enter · Open the highlighted item")
            Text("Backspace · Go back")
        }
    }
}
