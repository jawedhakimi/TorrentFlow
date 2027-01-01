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
// Keep one spare decoder for pointer movement. Never queue intermediate positions.
final class TimelineFrames:ObservableObject {
    @Published private(set) var image:NSImage?
    @Published private(set) var approximate=false
    @Published private(set) var unavailable=false
    private let cache=NSCache<NSNumber,NSImage>()
    private var decoders=[FrameDecoder]()
    private var requested:Int?
    private var duration=0
    private var url:URL?

    init(){cache.countLimit=96;cache.totalCostLimit=20*1024*1024}

    func request(_ stream:URL,seconds:Int,duration:Int){
        guard duration>0 else{leave();return}
        let source=stream.isFileURL ? stream:stream.appending(queryItems:[URLQueryItem(name:"preview",value:"1")])
        if url != source {
            decoders=[FrameDecoder(),FrameDecoder()]
            cache.removeAllObjects()
            url=source
        }
        self.duration=duration
        requested=min(duration-1,max(0,seconds))
        unavailable=false
        load()
    }

    func leave(){requested=nil;image=nil;approximate=false;unavailable=false}

    private func load(){
        guard let seconds=requested,let url,!unavailable else{return}
        // A nearby cached frame can fill the gap while the exact second is decoded.
        if let exact=cache.object(forKey:NSNumber(value:seconds)){
            image=exact;approximate=false
            return
        }
        let nearby=[-1,1,-2,2].lazy.compactMap { offset in
            self.cache.object(forKey:NSNumber(value:seconds+offset))
        }.first
        image=nearby
        approximate=nearby != nil
        guard !decoders.contains(where:{$0.active==seconds}),
              let decoder=decoders.first(where:{$0.active==nil}) else{return}
        decoder.decode(url,seconds,duration,needed:{[weak self] in self?.requested==seconds}){[weak self] frame in
            guard let self,self.url==url else{return}
            if let frame {
                cache.setObject(NSImage(cgImage:frame,size:.zero),forKey:NSNumber(value:seconds),cost:frame.bytesPerRow*frame.height)
            } else if requested==seconds {
                image=nil;approximate=false;unavailable=true
                return
            }
            load()
        }
    }
}

private final class FrameDecoder:NSObject,VLCMediaThumbnailerDelegate {
    private(set) var active:Int?
    private var duration=0
    private var generator:AVAssetImageGenerator?
    private var thumbnailer:VLCMediaThumbnailer?
    private var work:Task<Void,Never>?
    private var completion:((CGImage?)->Void)?

    deinit {work?.cancel();generator?.cancelAllCGImageGeneration();thumbnailer?.delegate=nil}

    func decode(_ url:URL,_ seconds:Int,_ duration:Int,needed:@escaping ()->Bool,completion:@escaping (CGImage?)->Void){
        self.completion=completion
        self.duration=duration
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
            else if needed() {vlc(url,seconds)}
            else {finish(nil)}
        }
    }
    private func vlc(_ url:URL,_ seconds:Int){
        let media=VLCMedia(url:url)
        media.addOption(":no-audio")
        media.addOption(":no-spu")
        media.addOption(":network-caching=40")
        let t=VLCMediaThumbnailer(media:media,andDelegate:self)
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
        active=nil
        let callback=completion
        completion=nil
        callback?(frame)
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
            Text((frames.approximate ? "≈ " : "") + String(format:"%d:%02d:%02d",seconds/3600,seconds/60%60,seconds%60)).font(.caption.bold()).monospacedDigit()
        }.padding(6).background(.black.opacity(0.95),in:PixelFrame())
        .onChange(of:seconds,initial:true){_,value in frames.request(url,seconds:value,duration:duration)}
        .onChange(of:url){_,value in frames.request(value,seconds:seconds,duration:duration)}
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
