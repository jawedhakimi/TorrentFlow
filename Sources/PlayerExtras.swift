import SwiftUI
import AVKit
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
struct FramePreview:View {
    let url:URL
    let seconds:Int
    @ViewState private var image:NSImage?
    var body:some View {
        VStack(spacing:4){
            if let image {Image(nsImage:image).resizable().scaledToFit().frame(width:156,height:88)}
            Text(String(format:"%d:%02d:%02d",seconds/3600,seconds/60%60,seconds%60)).monospacedDigit()
        }.padding(6).background(.black.opacity(0.9),in:RoundedRectangle(cornerRadius:8))
        .task(id:seconds){
            do {
                try await Task.sleep(for:.milliseconds(220))
                let g=AVAssetImageGenerator(asset:AVURLAsset(url:url))
                g.maximumSize=CGSize(width:320,height:180)
                g.appliesPreferredTrackTransform=true
                let result=try await g.image(at:CMTime(seconds:Double(seconds),preferredTimescale:600))
                if !Task.isCancelled {image=NSImage(cgImage:result.image,size:.zero)}
            }catch{if !Task.isCancelled {image=nil}}
        }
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
        w.title="TorrentFlow · Picture in Picture & AirPlay"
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
                DispatchQueue.main.async{self?.window?.title="Unsupported format · Close this window to return to TorrentFlow"}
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
        center.nowPlayingInfo=[MPMediaItemPropertyTitle:Preferences.privateMode ? "TorrentFlow":title,MPMediaItemPropertyPlaybackDuration:duration,MPNowPlayingInfoPropertyElapsedPlaybackTime:elapsed,MPNowPlayingInfoPropertyPlaybackRate:speed]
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
