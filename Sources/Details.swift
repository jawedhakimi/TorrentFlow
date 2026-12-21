import SwiftUI
import AVKit
import UniformTypeIdentifiers

func choose(_ folder:Bool)->String? {
    let p=NSOpenPanel()
    p.canChooseFiles = !folder
    p.canChooseDirectories = folder
    p.canCreateDirectories = folder
    if !folder {p.allowedContentTypes=[UTType(filenameExtension:"torrent") ?? .data]}
    return p.runModal() == .OK ? p.url?.path : nil
}
struct Rates:View {
    @Binding var down:Int
    @Binding var up:Int
    var body:some View {
        Form{
            TextField("Download",value:$down,format:.number)
            TextField("Upload",value:$up,format:.number)
            Text("KiB/s · 0 means unlimited").foregroundStyle(.secondary)
        }
    }
}
struct Editor:View {
    @Environment(\.dismiss) var dismiss
    @ViewState var job:Transfer
    let editing:Bool
    let submit:(Transfer)->Void
    var body:some View{
        VStack(alignment:.leading,spacing:16){
            Text(editing ? "Transfer settings":"Add transfer").font(.title2.bold())
            if let name=job.displayName { Text(name).font(.headline) }
            if !editing {
                HStack{
                    if job.displayName == nil {
                    TextField("Magnet link or .torrent path",text:$job.source)
                    Button("Browse…"){if let path=choose(false){job.source=path}}
                    } else {Text(job.fileIndex == nil ? "All files in torrent" : "Selected file only").foregroundStyle(.secondary)}
                }
                HStack{
                    Text(job.folder).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Save to…"){if let path=choose(true){job.folder=path}}
                }
            }
            TextField("Tag",text:$job.tag)
            Toggle("Download pieces in order for playback",isOn:$job.sequential)
            Toggle("Schedule start",isOn:Binding(get:{job.waiting},set:{job.scheduled = $0 ? Date().addingTimeInterval(3600):nil; job.paused=false}))
            if job.waiting {
                DatePicker("Start",selection:Binding(get:{job.scheduled ?? Date()},set:{job.scheduled=$0}))
                Text("Keep TorrentFlow running for scheduled starts.").font(.caption)
            }
            Rates(down:$job.down,up:$job.up)
            Text("Active transfers share data with peers and continue seeding after completion.").font(.callout).foregroundStyle(.secondary)
            HStack{
                Spacer()
                Button("Cancel"){dismiss()}.keyboardShortcut(.cancelAction)
                Button(editing ? "Save":"Add"){
                    job.source=job.source.trimmingCharacters(in:.whitespacesAndNewlines)
                    submit(job)
                }.keyboardShortcut(.defaultAction).disabled(job.source.isEmpty || job.down<0 || job.up<0)
            }
        }.padding(24).frame(width:470)
    }
}
struct Inspector:View {
    let job:Transfer
    let s:Stats
    let edit:()->Void
    let match:(Film)->Void
    @ViewState private var matching=false
    @ViewState private var playbackError=""
    @ViewState private var scan = ""
    var body:some View{
        ScrollView{
            VStack(alignment:.leading,spacing:13){
                Text(s.name).font(.headline).textSelection(.enabled)
                Text(s.state(job)).foregroundStyle(.secondary)
                if let film=job.film {
                    Text(film.summary).font(.caption)
                    if let url=film.imdbURL {Link("View on IMDb ↗",destination:url)}
                    if let url=film.trailer {Link("▶ Trailer",destination:url)}
                    else if let url=film.trailerSearch {Link("Find trailer ↗",destination:url)}
                    if let text=film.description {Text(text).lineLimit(4).font(.caption)}
                }
                Button(job.film==nil ? "Match IMDb title…" : "Change IMDb title…"){matching=true}
                    .sheet(isPresented:$matching){
                        MatchTitle(term:job.displayName?.components(separatedBy:" · ").first ?? "",choose:match)
                    }
                if let path=s.primary {
                    if Stats.native(path) {
                        Button(s.complete ? "Play" : "Watch now"){play(path,false)}.buttonStyle(.borderedProminent)
                            .disabled(job.waiting || (job.paused && !s.complete))
                    }
                    if Playback.shared.vlc != nil {
                        Button("Watch in VLC"){play(path,true)}.disabled(job.waiting || (job.paused && !s.complete))
                    } else if !Stats.native(path) {Text("Install VLC to watch this format.")}
                    if !s.complete {Text(job.paused ? "Resume the transfer to watch." : "Playback waits for verified pieces. Keep TorrentFlow open.").font(.caption)}
                } else if s.files.isEmpty {Text("Waiting for the file list…").font(.caption)}
                if !playbackError.isEmpty {Text(playbackError).foregroundStyle(.red)}
                if let date=job.scheduled { Text(date.formatted()) }
                if !job.tag.isEmpty {Label(job.tag,systemImage:"tag")}
                LabeledContent("Connected seeds",value:String(s.value("seeds")))
                LabeledContent("Peers",value:String(s.value("peers")))
                LabeledContent("Upload",value:bytes(s.value("up"))+"/s")
                Button("Transfer settings…",action:edit)
                Divider()
                Button("Show folder"){NSWorkspace.shared.selectFile(nil,inFileViewerRootedAtPath:job.folder)}
                Text("Files (\(s.files.count))").font(.headline)
                LazyVStack(alignment:.leading,spacing:10){
                    ForEach(s.files,id:\.self){path in
                        let url=URL(filePath:job.folder).appending(path:path)
                        HStack{
                            Text(path).font(.caption).lineLimit(2).truncationMode(.middle)
                            Spacer()
                            Button("Reveal",systemImage:"magnifyingglass"){NSWorkspace.shared.activateFileViewerSelecting([url])}.labelStyle(.iconOnly)
                            if Stats.native(path) || Stats.video(path){
                                Button("Watch",systemImage:"play.circle"){play(path,!Stats.native(path))}.labelStyle(.iconOnly)
                                    .disabled(job.waiting || (job.paused && !s.complete))
                            }
                        }
                    }
                }
                Button("Scan files with ClamAV"){scanFiles()}.disabled(!s.complete || scan=="Scanning…")
                Text(scan).font(.caption)
            }.padding()
        }
    }
    func play(_ path:String,_ external:Bool){
        playbackError=""
        Playback.shared.play(job,s,path,external:external){playbackError=$0}
    }
    func scanFiles(){
        let files = s.files.map{URL(filePath:job.folder).appending(path:$0).path}
        scan="Scanning…"
        Task {
            scan = await Task.detached {
                let p=Process()
                let candidates = ["/usr/local/bin/clamscan", "/opt/local/bin/clamscan", "/opt/homebrew/bin/clamscan"]
                guard let scanner = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
                    return "Optional scanning requires ClamAV and current virus definitions."
                }
                p.executableURL=URL(filePath:scanner)
                p.arguments=["--"]+files
                do {
                    try p.run()
                    p.waitUntilExit()
                    switch p.terminationStatus {
                    case 0:return "No threats reported."
                    case 1:return "Threat detected. Do not open these files."
                    default:return "Scan failed. Check ClamAV definitions."
                    }
                } catch {return "Could not start ClamAV. Check its installation."}
            }.value
        }
    }
}

struct MatchTitle:View {
    @Environment(\.dismiss) var dismiss
    @ViewState var term:String
    let choose:(Film)->Void
    @ViewState private var found:[Film]=[]
    @ViewState private var status=""
    @ViewState private var searching=false
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Text("Match an IMDb title").font(.title2.bold())
            Text("Search Cinemeta by movie or series title. Only the text you submit is sent.")
            HStack{
                TextField("Title",text:$term).onSubmit(search)
                Button("Search",action:search).disabled(searching || term.isEmpty)
            }
            if searching {ProgressView()}
            Text(status)
            List(found){film in
                HStack{
                    VStack(alignment:.leading){
                        Text(film.name).bold()
                        Text((film.type=="movie" ? "Movie   ":"Series   ")+film.summary)
                    }
                    Spacer()
                    if let url=film.imdbURL {Link("IMDb ↗",destination:url)}
                    Button("Select"){
                        Task {
                            let full=try? await Catalog.details(film)
                            choose(full ?? film)
                            dismiss()
                        }
                    }
                }
            }
            Button("Cancel"){dismiss()}.keyboardShortcut(.cancelAction)
        }.padding(20).frame(width:580,height:440)
    }
    func search(){
        guard !searching,!term.isEmpty else{return}
        searching=true
        found=[]
        status=""
        let title=term
        Task {
            defer {searching=false}
            do {
                async let movies=Catalog.listing("movie",title)
                async let series=Catalog.listing("series",title)
                found=try await (movies+series).filter{$0.imdbURL != nil}
                if found.isEmpty {status="No titles found."}
            } catch {status=error.localizedDescription}
        }
    }
}
