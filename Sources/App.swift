import SwiftUI
import UniformTypeIdentifiers
import AVKit

@main struct TorrentFlowApp: App {
    @StateObject var library = Library()
    var body: some Scene {
        Window("TorrentFlow",id:"main"){
            Dashboard(lib:library)
                .frame(minWidth:850,minHeight:520)
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)){ _ in
                    library.save(true)
                    shutdownEngine()
                }
        }.defaultSize(width:1080,height:670)
    }
}

struct Dashboard:View {
    @ObservedObject var lib:Library
    @ViewState private var section:String? = "Discover"
    @ViewState private var selected:String?
    @ViewState private var query = ""
    @ViewState private var draft:Transfer?
    @ViewState private var removing:Transfer?
    @ViewState private var limits = false
    @AppStorage("destination") var destination = URL.downloadsDirectory.path
    let browse = ["Discover","Movies","TV Shows","Watchlist"]
    let browseIcons = ["sparkles.tv","film","tv","bookmark"]
    let groups = ["All transfers","Downloading","Seeding","Paused","Scheduled"]
    let icons = ["tray.full","arrow.down.circle","arrow.up.circle","pause.circle","clock"]
    var current:Transfer? {lib.jobs.first{$0.id == selected}}
    func stats(_ j:Transfer)->Stats {lib.snapshots[j.id] ?? Stats()}
    func matches(_ j:Transfer,_ group:String)->Bool {
        switch group {
        case groups[0]:return true
        case groups[1]:return !j.paused && !j.waiting && !stats(j).complete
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
    var sidebar:some View {
        List(selection:$section){
            Section("Watch"){
                ForEach(browse.indices,id:\.self){i in Label(browse[i],systemImage:browseIcons[i]).tag(browse[i])}
            }
            Section("Library"){
                ForEach(groups.indices,id:\.self){ i in
                    Label(groups[i],systemImage:icons[i]).tag(groups[i])
                        .badge(lib.jobs.filter{matches($0,groups[i])}.count)
                }
            }
            Section("Tags"){
                ForEach(Set(lib.jobs.map(\.tag)).sorted().filter{!$0.isEmpty},id:\.self){ tag in
                    Label(tag,systemImage:"tag").tag("#"+tag)
                }
            }
        }.navigationSplitViewColumnWidth(min:170,ideal:195)
        .safeAreaInset(edge:.bottom){
            VStack(alignment:.leading){
                Text("Download · 60 seconds").font(.caption).foregroundStyle(.secondary)
                Canvas { context,size in
                    let peak = Double(max(1,lib.history.max() ?? 1))
                    var line = Path()
                    for (i,n) in lib.history.enumerated(){
                        let point = CGPoint(x:Double(i+60-lib.history.count)*size.width/60,y:(1-Double(n)/peak)*size.height)
                        if i==0 {line.move(to:point)} else {line.addLine(to:point)}
                    }
                    context.stroke(line,with:.color(.teal),lineWidth:2)
                }.frame(height:48)
                Text("↓ "+bytes(lib.total("down"))+"/s").foregroundStyle(.teal)
                Text("↑ "+bytes(lib.total("up"))+"/s").foregroundStyle(.blue)
                Button("Bandwidth limits…"){limits=true}.padding(.top,6)
            }.monospacedDigit().frame(maxWidth:.infinity,alignment:.leading).padding()
        }
    }
    var queue:some View {
        List(visible,selection:$selected){ j in
            let s = stats(j)
            VStack(alignment:.leading,spacing:9){
                HStack{
                    Image(systemName:s.complete ? "checkmark.circle.fill":"arrow.down.doc").foregroundStyle(s.complete ? Color.green : .teal)
                    Text(s.name).font(.headline).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(s.progress,format:.percent.precision(.fractionLength(1))).monospacedDigit()
                }
                ProgressView(value:s.progress).tint(s.complete ? .green : .teal)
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
    var body:some View {
        NavigationSplitView {sidebar} detail:{
            HStack(spacing:0){
                if let section, browse.contains(section) {
                    Cinema(page:section,query:query,folder:destination){ job in draft=job }
                } else {
                queue.frame(minWidth:360)
                if let j = current {
                    Divider()
                    Inspector(job:j,s:stats(j),edit:{draft=j}).id(j.id).frame(width:255)
                }
                }
            }.navigationTitle(section ?? groups[0])
            .searchable(text:$query)
            .toolbar{
                Button("Add transfer",systemImage:"plus"){add()}.keyboardShortcut("n")
                Button("Open torrent",systemImage:"folder.badge.plus"){if let path = choose(false){add(path)}}.keyboardShortcut("o")
                Button("Pause or resume",systemImage:(current?.paused == true || current?.waiting == true) ? "play.fill":"pause.fill"){if let j=current{toggle(j)}}.disabled(current==nil)
                Button("Remove",systemImage:"minus.circle"){removing=current}.disabled(current==nil)
            }
        }
        .onChange(of:section){_,_ in query="";if browse.contains(section ?? "") {selected=nil}}
        .onChange(of:visible.map(\.id)){_,ids in if !ids.contains(selected ?? "") && !browse.contains(section ?? "") {selected=nil} }
        .onOpenURL{url in add(url.isFileURL ? url.path : url.absoluteString)}
        .onReceive(Timer.publish(every:1,on:.main,in:.common).autoconnect()){_ in lib.tick()}
        .sheet(item:$draft){j in
            Editor(job:j,editing:lib.jobs.contains{$0.id==j.id}){ job in
                if lib.jobs.contains(where:{$0.id==job.id}) {lib.update(job)}
                else if lib.add(job){destination=job.folder;section=groups[0];query="";selected=job.id}
                draft=nil
            }
        }
        .sheet(isPresented:$limits){
            VStack{
                Text("Global bandwidth").font(.headline)
                Rates(down:$lib.down,up:$lib.up)
                Button("Done"){limits=false}.keyboardShortcut(.defaultAction)
            }.padding(24).frame(width:340).onDisappear{lib.limits()}
        }
        .alert("Remove transfer?",isPresented:Binding(get:{removing != nil},set:{if !$0{removing=nil}}),presenting:removing){j in
            Button("Remove",role:.destructive){lib.remove(j)}
            Button("Cancel",role:.cancel){}
        } message:{_ in Text("Downloaded files will stay on disk.")}
        .alert("TorrentFlow",isPresented:Binding(get:{lib.message != nil},set:{if !$0{lib.message=nil}})){
            Button("OK"){lib.message=nil}
        } message:{Text(lib.message ?? "")}
    }
}
typealias ViewState<Value> = SwiftUI.State<Value>
