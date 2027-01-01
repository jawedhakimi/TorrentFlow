import Network
import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Keep the dashboard mounted so Back preserves the open show and scroll position.
struct PlaybackSurface<Dashboard:View>:View {
    @ObservedObject private var playback=Playback.shared
    @ViewBuilder let dashboard:()->Dashboard
    var body:some View {
        let playing=playback.player != nil && !playback.docked
        dashboard()
            .frame(minWidth:playing ? 0:850,maxWidth:.infinity,minHeight:playing ? 0:520,maxHeight:.infinity)
            .opacity(playing ? 0:1)
            .disabled(playing)
            .allowsHitTesting(!playing)
            .accessibilityHidden(playing)
            .overlay(alignment:.bottomTrailing) {
                if let player=playback.player {
                    EmbeddedPlayer(controller:player).id(ObjectIdentifier(player))
                        .frame(width:playback.docked ? 426:nil,height:playback.docked ? 240:nil)
                        .background(Color.black)
                        .clipShape(RoundedRectangle(cornerRadius:playback.docked ? 12:0))
                        .shadow(radius:playback.docked ? 15:0)
                        .padding(playback.docked ? 16:0)
                        .transition(.opacity)
                }
            }
            .ignoresSafeArea(.container,edges:playing ? .top:[])
            .background((playing ? Color.black:Color.clear).ignoresSafeArea())
            .animation(.easeInOut(duration:0.18),value:playing)
            .toolbarBackground(playing ? .hidden:.automatic,for:.windowToolbar)
            .toolbar(playing ? .hidden:.automatic,for:.windowToolbar)
    }
}

private struct EmbeddedPlayer:NSViewControllerRepresentable {
    let controller:MoviePlayer
    func makeNSViewController(context:Context)->MoviePlayer {controller}
    func updateNSViewController(_ controller:MoviePlayer,context:Context){}
    func sizeThatFits(_ proposal:ProposedViewSize,nsViewController:MoviePlayer,context:Context)->CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

// One random, loopback-only URL per playback session. Neither the file
// path nor the torrent ID is accepted from a network request.
final class Playback: NSObject, ObservableObject {
    static let shared = Playback()
    weak var library:Library?
    var sleepUntil:Date?
    private var listener:NWListener?
    private var clients:[NWConnection] = []
    @Published var docked=false
    @Published private(set) var player:MoviePlayer?
    private var window:NSWindow? { player?.viewIfLoaded?.window }
    var position:Int {Int(player?.engine.time.intValue ?? 0)/1000}
    func command(_ action:String){
        guard let player else{return}
        switch action {
        case "play":if !player.engine.isPlaying {player.engine.play()}
        case "pause":if player.engine.isPlaying {player.engine.pause()}
        case "toggle":player.toggle()
        case "back":player.back()
        case "next":player.forward()
        case "show":window?.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
        default:break
        }
    }
    private(set) var jobID=""
    private var file:Int32=0
    private var size=0
    private var route=""
    private var mime=""
    private var lastActivity=Date()
    private var timer:Timer?
    func stop(){
        listener?.cancel()
        listener=nil
        clients.forEach{$0.cancel()}
        clients=[]
        timer?.invalidate()
        timer=nil
        player?.stop()
        player=nil
        docked=false
        jobID=""
    }
    func returnToLibrary(){
        stop()
        library?.stopStream()
    }
    func start(id:String,index:Int32,length:Int,ext:String,ready:@escaping(URL)->Void,fail:@escaping(String)->Void) throws {
        stop()
        jobID=id
        file=index
        size=length
        route="/\(UUID().uuidString)/video.\(ext)"
        mime=UTType(filenameExtension:ext)?.preferredMIMEType ?? "application/octet-stream"
        let config=NWParameters.tcp
        config.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:.any)
        let server=try NWListener(using:config)
        listener=server
        server.stateUpdateHandler={ [weak self,weak server] state in
            guard let self,let server,self.listener === server else{return}
            if case .ready=state,let port=server.port,let url=URL(string:"http://127.0.0.1:\(port.rawValue)"+self.route){ready(url)}
            if case .failed(let error)=state {self.stop();fail(error.localizedDescription)}
        }
        server.newConnectionHandler={ [weak self,weak server] client in
            guard let self,self.listener === server,self.clients.count<16 else{client.cancel();return}
            self.clients.append(client)
            client.stateUpdateHandler={ [weak self,weak client] state in
                switch state {
                case .failed,.cancelled:self?.clients.removeAll{$0===client}
                default:break
                }
            }
            client.start(queue:.main)
            self.receive(client,Data())
        }
        server.start(queue:.main)
        lastActivity=Date()
        timer=Timer.scheduledTimer(withTimeInterval:60,repeats:true){ [weak self] _ in
            if let self,self.window==nil,Date().timeIntervalSince(self.lastActivity)>600 {self.stop()}
        }
    }
    private func receive(_ c:NWConnection,_ prefix:Data){
        c.receive(minimumIncompleteLength:1,maximumLength:8192){ [weak self] data,_,_,_ in
            guard let self,let data,self.clients.contains(where:{$0===c}) else{c.cancel();return}
            let input=prefix+data
            guard input.count<=16384,let header=String(data:input,encoding:.utf8) else{c.cancel();return}
            guard header.contains("\r\n\r\n") else{self.receive(c,input);return}
            let lines=header.components(separatedBy:"\r\n")
            let head=lines[0].hasPrefix("HEAD ")
            let requestPath=(head ? "HEAD ":"GET ")+self.route
            let preview=lines[0].hasPrefix(requestPath+"?preview=1 HTTP/")
            guard preview || lines[0].hasPrefix(requestPath+" HTTP/") else{c.cancel();return}
            var start=0,end=self.size-1
            var status="200 OK",range=""
            if let line=lines.first(where:{$0.lowercased().hasPrefix("range:")}) {
                let spec=line.dropFirst(6).trimmingCharacters(in:.whitespaces).lowercased()
                let parts=spec.dropFirst(6).split(separator:"-",omittingEmptySubsequences:false)
                guard spec.hasPrefix("bytes="),parts.count==2 else{c.cancel();return}
                if parts[0].isEmpty,let n=Int(parts[1]),n>0 {start=max(0,self.size-n)}
                else {
                    start=Int(parts[0]) ?? -1
                    if !parts[1].isEmpty {end=min(end,Int(parts[1]) ?? -1)}
                }
                guard start>=0,end>=start else{
                    c.send(content:Data("HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(self.size)\r\nConnection: close\r\n\r\n".utf8),completion:.contentProcessed{_ in c.cancel()})
                    return
                }
                status="206 Partial Content"
                range="Content-Range: bytes \(start)-\(end)/\(self.size)\r\n"
            }
            c.receive(minimumIncompleteLength:1,maximumLength:1){_,_,closed,error in
                if closed || error != nil {c.cancel()}
            }
            let response="HTTP/1.1 \(status)\r\nAccept-Ranges: bytes\r\n\(range)Content-Type: \(self.mime)\r\nContent-Length: \(end-start+1)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
            c.send(content:Data(response.utf8),completion:.contentProcessed{ [weak self] error in
                if head || error != nil {c.cancel()} else{self?.pump(c,start,end,preview)}
            })
        }
    }
    private func pump(_ c:NWConnection,_ offset:Int,_ end:Int,_ preview:Bool){
        let read=preview ? previewChunk:videoChunk
        guard clients.contains(where:{$0===c}),offset<=end,
              let data=read(jobID,file,Int64(offset),Int32(min(262144,end-offset+1))) else {c.cancel();return}
        if data.isEmpty {
            if preview {c.cancel();return}
            DispatchQueue.main.asyncAfter(deadline:.now()+0.35){[weak self] in self?.pump(c,offset,end,preview)}
            return
        }
        lastActivity=Date()
        c.send(content:data,completion:.contentProcessed{[weak self] error in
            if error != nil {c.cancel()}else{self?.pump(c,offset+data.count,end,preview)}
        })
    }
    static var isolatedApp:URL? {
        let url=Bundle.main.bundleURL.appending(path:"Contents/Helpers/Pixel Viewer.app")
        return FileManager.default.fileExists(atPath:url.path) ? url:nil
    }
    func play(_ job:Transfer,_ stats:Stats,_ path:String,position:Int=0,fail:@escaping(String)->Void){
        guard let values=stats.media[path],values.count==2,values[1]>0 else{fail("Waiting for video metadata.");return}
        if stats.complete,Stats.native(path),Stats.video(path),UserDefaults.standard.bool(forKey:"isolatedPlayback"){
            let folder=URL(filePath:job.folder).resolvingSymlinksInPath()
            let file=folder.appending(path:path).standardizedFileURL.resolvingSymlinksInPath()
            guard let app=Self.isolatedApp,file.path.hasPrefix(folder.path+"/"),
                  (try? file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile)==true else{
                fail("Isolated player or file unavailable.");return
            }
            stop()
            NSWorkspace.shared.open([file],withApplicationAt:app,configuration:.init()){_,error in
                if let error {DispatchQueue.main.async{fail(error.localizedDescription)}}
            }
            return
        }
        do {
            let wasDocked=docked
            try start(id:job.id,index:Int32(values[0]),length:values[1],ext:URL(filePath:path).pathExtension.lowercased(),ready:{[weak self] url in
                guard let self else{return}
                let player=MoviePlayer()
                player.library=self.library
                player.transferID=job.id
                player.fileIndex=Int32(values[0])
                player.fileSize=values[1]
                player.configureHistory(WatchPoint(job:job,stats:stats,path:path,index:values[0],temporary:self.library?.stream?.id==job.id))
                if self.library?.stream?.id==job.id,let lib=self.library,lib.pendingPosition>0 {
                    player.automaticResume(lib.pendingPosition)
                    lib.pendingPosition=0
                }
                if position>0 {player.automaticResume(position)}
                self.player=player
                if wasDocked {player.dock(true)}
                player.open(url)
            },fail:fail)
        }catch{fail(error.localizedDescription)}
    }
}
