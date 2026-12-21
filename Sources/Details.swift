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
    @ViewState private var player:AVPlayer?
    @ViewState private var scan = ""
    var body:some View{
        ScrollView{
            VStack(alignment:.leading,spacing:13){
                Text(s.name).font(.headline).textSelection(.enabled)
                Text(s.state(job)).foregroundStyle(.secondary)
                if let path=s.files.first(where:{["mov","mp4","m4v"].contains(URL(filePath:$0).pathExtension.lowercased())}) {
                    Button {player=AVPlayer(url:URL(filePath:job.folder).appending(path:path));player?.play()} label:{
                        Label(s.complete ? "Play" : "Watch preview",systemImage:"play.fill")
                    }.buttonStyle(.borderedProminent).disabled(s.value("done")==0)
                } else if job.displayName != nil && !s.files.isEmpty {
                    Text("Use Reveal to open this format in a compatible player.").font(.caption)
                }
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
                            if ["mov","mp4","m4v","mp3","m4a"].contains(url.pathExtension.lowercased()){
                                Button("Preview",systemImage:"play.circle"){player=AVPlayer(url:url)}.labelStyle(.iconOnly)
                            }
                        }
                    }
                }
                Button("Scan files with ClamAV"){scanFiles()}.disabled(!s.complete || scan=="Scanning…")
                Text(scan).font(.caption)
            }.padding()
        }.sheet(isPresented:Binding(get:{player != nil},set:{if !$0{player?.pause();player=nil}})){
            VStack{VideoPlayer(player:player).frame(width:660,height:380)
                Text("Incomplete media may need more data before playback.")
                Button("Close"){player?.pause();player=nil}
            }.padding()
        }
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
