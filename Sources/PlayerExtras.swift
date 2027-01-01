import SwiftUI
import AVKit
import VLCKit
import MediaPlayer

enum Hotkeys {
    static let originals=[" ","f","z","m","s","a","e","i","[","]","0"]
    static let titles=["Play / pause","Full screen","Fit / fill","Mute","Subtitles","Audio","Episodes","Statistics","Slower","Faster","Normal speed"]
    static var keys:[String] {
        get {let list=UserDefaults.standard.stringArray(forKey:"keys") ?? originals
            return list.count==originals.count ? list:originals}
        set {UserDefaults.standard.set(newValue,forKey:"keys")}
    }
    static func label(_ key:String)->String {key==" " ? "Space":key.uppercased()}
    static func action(_ key:String)->String {
        if let index=keys.firstIndex(of:key){return originals[index]}
        return originals.contains(key) ? "":key
    }
}
enum CaptionStyle {
    static let fonts=["System","Helvetica Neue","Georgia","Menlo"]
    static let colors=["White":Color.white,"Yellow":.yellow,"Mint":.mint,"Black":.black]
}
// One decoder request at a time. While it runs, keep only the latest pointer position.
final class TimelineFrames:NSObject,ObservableObject,VLCMediaThumbnailerDelegate {
    @Published private(set) var image:NSImage?
    @Published private(set) var unavailable=false
    private let cache=NSCache<NSNumber,NSImage>()
    private var requested:Int?
    private var active:Int?
    private var duration=0
    private var url:URL?
    private var generator:AVAssetImageGenerator?
    private var thumbnailer:VLCMediaThumbnailer?
    private var work:Task<Void,Never>?

    override init(){super.init();cache.countLimit=48}

    func request(_ stream:URL,seconds:Int,duration:Int){
        guard duration>0 else{return}
        let source=stream.isFileURL ? stream:stream.appending(queryItems:[URLQueryItem(name:"preview",value:"1")])
        if url != source {
            generator?.cancelAllCGImageGeneration()
            work?.cancel();thumbnailer?.delegate=nil;thumbnailer=nil
            active=nil;generator=nil;cache.removeAllObjects();url=source
        }
        self.duration=duration
        requested=min(duration-1,max(0,seconds))
        unavailable=false
        load()
    }
    func leave(){requested=nil;image=nil;unavailable=false}
    private func load(){
        guard let seconds=requested,let url else{return}
        if let frame=cache.object(forKey:NSNumber(value:seconds)){image=frame;return}
        image=nil
        guard active==nil else{return}
        active=seconds
        if ["mkv","webm","avi","wmv","flv"].contains(url.pathExtension.lowercased()){
            vlc(url,seconds);return
        }
        if generator==nil {
            let g=AVAssetImageGenerator(asset:AVURLAsset(url:url))
            g.maximumSize=CGSize(width:336,height:190)
            g.appliesPreferredTrackTransform=true
            g.requestedTimeToleranceBefore=CMTime(seconds:0.1,preferredTimescale:600)
            g.requestedTimeToleranceAfter=g.requestedTimeToleranceBefore
            generator=g
        }
        guard let generator else{return}
        work=Task { @MainActor [weak self] in
            let result=try? await generator.image(at:CMTime(seconds:Double(seconds),preferredTimescale:600))
            guard !Task.isCancelled,let self else{return}
            if let result {finish(result.image)}
            else if requested==seconds {vlc(url,seconds)}
            else {finish(nil)}
        }
    }
    private func vlc(_ url:URL,_ seconds:Int){
        let t=VLCMediaThumbnailer(media:VLCMedia(url:url),andDelegate:self)
        thumbnailer=t
        t.thumbnailWidth=336;t.thumbnailHeight=190
        t.snapshotPosition=max(0.0001,Float(seconds)/Float(duration))
        t.fetchThumbnail()
    }
    func mediaThumbnailerDidTimeOut(_ t:VLCMediaThumbnailer){complete(t,nil)}
    func mediaThumbnailer(_ t:VLCMediaThumbnailer,didFinishThumbnail frame:CGImage){complete(t,frame)}
    private func complete(_ t:VLCMediaThumbnailer,_ frame:CGImage?){
        DispatchQueue.main.async { [weak self] in
            guard let self,thumbnailer===t else{return}
            thumbnailer=nil
            finish(frame)
        }
    }
    private func finish(_ frame:CGImage?){
        guard let seconds=active else{return}
        active=nil
        if let frame {cache.setObject(NSImage(cgImage:frame,size:.zero),forKey:NSNumber(value:seconds))}
        if requested != seconds {load();return}
        unavailable=frame==nil
        image=cache.object(forKey:NSNumber(value:seconds))
    }
}

struct FramePreview:View {
    @ObservedObject var frames:TimelineFrames
    let url:URL
    let seconds:Int
    let duration:Int
    var body:some View {
        VStack(spacing:4){
            ZStack{
                if let image=frames.image {Image(nsImage:image).resizable().scaledToFit()}
                else if frames.unavailable {Text("Frame unavailable").font(.caption).foregroundStyle(.secondary)}
                else {ProgressView().controlSize(.small)}
            }.frame(width:168,height:95)
            Text(String(format:"%d:%02d:%02d",seconds/3600,seconds/60%60,seconds%60)).font(.caption.bold()).monospacedDigit()
        }.padding(6).background(.black.opacity(0.95),in:PixelFrame())
        .onChange(of:seconds,initial:true){_,value in frames.request(url,seconds:value,duration:duration)}
        .onDisappear{frames.leave()}
    }
}

final class SystemVideo:NSObject,NSWindowDelegate {
    var window:NSWindow?
    var player:AVPlayer?
    var didClose:((Double)->Void)?
    var observation:NSKeyValueObservation?
    func open(_ url:URL,position:Int,close:@escaping(Double)->Void){
        if let window {window.makeKeyAndOrderFront(nil);return}
        let p=AVPlayer(url:url)
        player=p
        didClose=close
        p.allowsExternalPlayback=true
        let video=AVPlayerView()
        video.player=p
        video.controlsStyle = .floating
        video.allowsPictureInPicturePlayback=true
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:780,height:440),styleMask:[.closable,.resizable,.titled],backing:.buffered,defer:false)
        window=w
        w.isReleasedWhenClosed=false
        w.delegate=self
        w.title="Pixel · Picture in Picture & AirPlay"
        w.contentView=video
        let route=AVRoutePickerView(frame:NSRect(x:0,y:0,width:32,height:24))
        route.player=p
        let tool=NSTitlebarAccessoryViewController()
        tool.view=route
        tool.layoutAttribute = .right
        w.addTitlebarAccessoryViewController(tool)
        w.center()
        w.makeKeyAndOrderFront(nil)
        observation=p.observe(\.status,options:[.initial,.new]){[weak self] player,_ in
            if player.status == .failed {
                DispatchQueue.main.async{self?.window?.title="Unsupported format · Close this window to return to Pixel"}
            }
        }
        p.seek(to:CMTime(seconds:Double(position),preferredTimescale:600))
        p.play()
    }
    func windowWillClose(_ notification:Notification){
        player?.pause()
        let time=player?.currentTime().seconds ?? 0
        observation=nil
        player=nil
        window=nil
        didClose?(time)
        didClose=nil
    }
}

final class MediaKeys {
    private var handlers=[(MPRemoteCommand,Any)]()
    func start(){
        guard Bundle.main.bundleIdentifier != nil else{return}
        let c=MPRemoteCommandCenter.shared()
        c.skipForwardCommand.preferredIntervals=[10]
        c.skipBackwardCommand.preferredIntervals=[10]
        for (command,key) in [(c.playCommand,"play"),(c.pauseCommand,"pause"),(c.togglePlayPauseCommand,"toggle"),(c.skipBackwardCommand,"back"),(c.skipForwardCommand,"next"),(c.nextTrackCommand,"next"),(c.previousTrackCommand,"back")] {
            let handler=command.addTarget{_ in
                DispatchQueue.main.async{Playback.shared.command(key)}
                return .success
            }
            handlers.append((command,handler))
        }
    }
    func publish(_ title:String,_ elapsed:Int,_ duration:Int,_ speed:Double){
        guard !handlers.isEmpty else{return}
        let center=MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo=[MPMediaItemPropertyTitle:Preferences.privateMode ? "Pixel":title,MPMediaItemPropertyPlaybackDuration:duration,MPNowPlayingInfoPropertyElapsedPlaybackTime:elapsed,MPNowPlayingInfoPropertyPlaybackRate:speed]
        center.playbackState=speed>0 ? .playing:.paused
    }
    func stop(){
        guard !handlers.isEmpty else{return}
        for (command,token) in handlers {command.removeTarget(token)}
        handlers=[]
        MPNowPlayingInfoCenter.default().nowPlayingInfo=nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }
}
