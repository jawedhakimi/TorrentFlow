import AppKit
import UniformTypeIdentifiers
import VLCKit

// Scale the video surface independently of the controls and clip only in Fill.
private final class VideoViewport:NSView {
    let surface=VLCVideoView(frame:.zero)
    var sourceSize=NSSize.zero {didSet {if sourceSize != oldValue {needsLayout=true}}}
    var fill=false {didSet {needsLayout=true}}
    override init(frame:NSRect){
        super.init(frame:frame)
        wantsLayer=true
        layer?.masksToBounds=true
        layer?.backgroundColor=NSColor.black.cgColor
        surface.fillScreen=false
        addSubview(surface)
    }
    required init?(coder:NSCoder){fatalError("Use init(frame:)")}
    override func layout(){
        super.layout()
        var rect=bounds
        if fill && sourceSize.width>0 && sourceSize.height>0 {
            let ratio=max(bounds.width/sourceSize.width,bounds.height/sourceSize.height)
            let width=sourceSize.width*ratio, height=sourceSize.height*ratio
            rect=NSRect(x:bounds.midX-width/2,y:bounds.midY-height/2,width:width,height:height).integral
        }
        if surface.frame != rect {surface.frame=rect}
    }
}

enum SubtitleSize {
    static let key="subtitleSizePercent"
    static let standard=75
    static func clamp(_ value:Int)->Int {min(200,max(50,value))}
    static var saved:Int {clamp(UserDefaults.standard.object(forKey:key) as? Int ?? standard)}
    // VLC uses a divisor of the video height. Larger divisors give smaller text.
    static func divisor(_ percent:Int)->Int {Int((2400.0/Double(clamp(percent))).rounded())}
}

final class MoviePlayer: NSViewController {
    weak var library:Library?
    var transferID=""
    var fileIndex:Int32=0
    var fileSize=0
    private var source:URL?
    private var started=false
    private var lastTime:Int32=0
    private var changed=Date()
    private var choseAudio=false
    private var choseSub=false
    private let native=SystemVideo()
    private let keys=MediaKeys()
    private var prepared:NextVideo?
    private var preloading:Task<Void,Never>?
    private var didRemember=false
    private var previousSecond = -1
    private let detector=SegmentDetector()
    private var countedAt:TimeInterval?
    private var unsavedSeconds=0.0
    private var settings:ShowSettings {
        guard !Preferences.privateMode,Preferences.defaults.object(forKey:"rememberShow") as? Bool != false,
              let film=currentPoint?.film,film.type=="series" else{return ShowSettings()}
        return Shelf.shared.data.showSettings?[film.id] ?? ShowSettings()
    }
    private func remember(_ update:(inout ShowSettings)->Void){
        guard !Preferences.privateMode,Preferences.defaults.object(forKey:"rememberShow") as? Bool != false,
              let film=currentPoint?.film,film.type=="series" else{return}
        var all=Shelf.shared.data.showSettings ?? [:]
        var value=all[film.id] ?? ShowSettings()
        update(&value)
        all[film.id]=value
        Shelf.shared.data.showSettings=all
    }
    func dock(_ value:Bool){
        Playback.shared.docked=value
        controls.panel=nil;controls.mini=value;controls.reveal()
    }
    private func countTime(flush:Bool=false){
        let now=ProcessInfo.processInfo.systemUptime
        let tick=countedAt
        countedAt=engine.isPlaying && !Preferences.privateMode && !flush ? now:nil
        guard !Preferences.privateMode else{unsavedSeconds=0;return}
        if let tick {unsavedSeconds+=min(1,now-tick)}
        if unsavedSeconds>=30 || flush {
            let total=Int(unsavedSeconds)
            if total>0 {Shelf.shared.data.watchSeconds=(Shelf.shared.data.watchSeconds ?? 0)+total}
            unsavedSeconds-=Double(total)
        }
    }
    private var originalFrame:NSRect?
    private var originalMinimum=NSSize.zero
    private let controls=Controls()
    private var cues=[Cue]()
    private var captionTimer:Timer?
    private var monitor:Any?
    private let viewport=VideoViewport(frame:.zero)
    private var video:VLCVideoView {viewport.surface}
    let engine = VLCMediaPlayer(options:["--no-play-and-pause","--no-snapshot-preview","--no-osd",
        "--freetype-rel-fontsize=\(SubtitleSize.divisor(SubtitleSize.saved))"])

    func setSubtitleSize(_ percent:Int){
        let size=SubtitleSize.clamp(percent)
        controls.scale=size
        remember{$0.size=size}
        UserDefaults.standard.set(size,forKey:SubtitleSize.key)
        applySubtitleSize()
    }

    private func applySubtitleSize(){
        // VLCKit 3.7.3 exposes the NSNumber setter at runtime on macOS.
        let setter=NSSelectorFromString("setTextRendererFontSize:")
        if engine.responds(to:setter) {
            _=engine.perform(setter,with:NSNumber(value:SubtitleSize.divisor(controls.scale)))
        }
    }
    private var timer: Timer?
    private var history:ViewingHistory?
    private var currentPoint:WatchPoint?
    var resumeSeconds=0
    private var lastPlayed=0
    private var finished=false
    private var nextVideo:NextVideo?
    private var nextTask:Task<Void,Never>?
    private var displayActivity:NSObjectProtocol?
    var keepingDisplayAwake:Bool {displayActivity != nil}
    private(set) var cursorHidden=false

    private func keepDisplayAwake(_ active:Bool){
        if active && displayActivity == nil {
            displayActivity=ProcessInfo.processInfo.beginActivity(options:.idleDisplaySleepDisabled,reason:"Playing video in Pixel")
        } else if !active,let activity=displayActivity {
            ProcessInfo.processInfo.endActivity(activity)
            displayActivity=nil
        }
    }

    private func hideCursor(_ hidden:Bool){
        guard cursorHidden != hidden else{return}
        cursorHidden=hidden
        NSCursor.setHiddenUntilMouseMoves(hidden)
    }

    @objc private func restoreCursor(){
        hideCursor(false)
        controls.reveal()
    }

    private func updateCursor(){
        guard controls.hidden,let window=view.window,window.isKeyWindow,
              NSApp.isActive,window.attachedSheet==nil,
              window.occlusionState.contains(.visible) else{hideCursor(false);return}
        let point=view.convert(window.mouseLocationOutsideOfEventStream,from:nil)
        hideCursor(view.visibleRect.contains(point))
    }

    override func loadView() {
        let root=NSView()
        root.wantsLayer=true
        root.layer?.backgroundColor=NSColor.black.cgColor
        controls.owner=self
        let overlay=NSHostingView(rootView:PlayerOverlay(model:controls))
        overlay.sizingOptions=[]
        for item in [viewport as NSView,overlay] {
            item.translatesAutoresizingMaskIntoConstraints=false
            root.addSubview(item)
            NSLayoutConstraint.activate([
                item.leadingAnchor.constraint(equalTo:root.leadingAnchor),
                item.trailingAnchor.constraint(equalTo:root.trailingAnchor),
                item.topAnchor.constraint(equalTo:root.topAnchor),
                item.bottomAnchor.constraint(equalTo:root.bottomAnchor)
            ])
        }
        view=root
    }

    override func viewDidAppear(){
        super.viewDidAppear()
        view.window?.makeFirstResponder(nil)
        view.window?.acceptsMouseMovedEvents=true
        NotificationCenter.default.removeObserver(self,name:NSWindow.willCloseNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(hostClosing),name:NSWindow.willCloseNotification,object:view.window)
        syncWindow()
        let center=NotificationCenter.default
        for name in [NSWindow.didEnterFullScreenNotification,NSWindow.didExitFullScreenNotification] {
            center.removeObserver(self,name:name,object:nil)
            center.addObserver(self,selector:#selector(syncWindow),name:name,object:view.window)
        }
        center.removeObserver(self,name:NSWindow.didResignKeyNotification,object:nil)
        center.addObserver(self,selector:#selector(restoreCursor),name:NSWindow.didResignKeyNotification,object:view.window)
        if let monitor {NSEvent.removeMonitor(monitor)}
        monitor=NSEvent.addLocalMonitorForEvents(matching:[.mouseMoved,.leftMouseDown,.leftMouseDragged,.rightMouseDown,.scrollWheel,.keyDown]){ [weak self] event in
            guard let self,let window=self.view.window,event.window===window else{return event}
            if Playback.shared.docked && !self.view.bounds.contains(self.view.convert(event.locationInWindow,from:nil)){return event}
            self.restoreCursor()
            if (event.type == .leftMouseDown || event.type == .rightMouseDown),window.attachedSheet==nil,
               let content=window.contentView,
               let surface=content.hitTest(content.superview?.convert(event.locationInWindow,from:nil) ?? event.locationInWindow) as? VideoClickSurface.ClickView {
                if event.type == .rightMouseDown {surface.rightMouseDown(with:event)}
                else {surface.mouseDown(with:event)}
                return nil
            }
            if event.type == .keyDown,window.isKeyWindow,window.attachedSheet==nil,
               !(window.firstResponder is NSTextView),self.handleShortcut(event) {return nil}
            return event
        }
    }

    @objc private func hostClosing(){
        if Playback.shared.player === self {Playback.shared.returnToLibrary()}
    }

    func handleShortcut(_ event:NSEvent)->Bool {
        guard event.modifierFlags.intersection([.command,.control,.option]).isEmpty else{return false}
        switch event.keyCode {
        case 123:back()
        case 124:forward()
        case 125:changeVolume(max(0,controls.volume-0.05))
        case 126:changeVolume(min(1,controls.volume+0.05))
        case 51,53:
            if event.isARepeat {return true}
            if nextVideo != nil {cancelNext()}
            else if controls.panel != nil {controls.panel=nil}
            else if isFullScreen {fullScreen()}
            else if Playback.shared.player === self {Playback.shared.returnToLibrary()}
            else {return false}
        default:
            let key=Hotkeys.action(event.charactersIgnoringModifiers?.lowercased() ?? "")
            if event.isARepeat {return [" ","f","z","m","s","a","e","i","?","/"].contains(key)}
            switch key {
            case " ":toggle()
            case "f":fullScreen()
            case "z":toggleFit()
            case "m":mute()
            case "s":controls.show(.subtitles)
            case "a":controls.show(.audio)
            case "e":controls.show(.episodes)
            case "i":controls.show(.network)
            case "[":setRate(max(0.5,controls.speed-0.25))
            case "]":setRate(min(4,controls.speed+0.25))
            case "0":setRate(1)
            case "?","/":controls.show(.shortcuts)
            default:
                if event.characters=="?" {controls.show(.shortcuts)} else {return false}
            }
        }
        return true
    }

    override func viewWillDisappear(){
        super.viewWillDisappear()
        restoreCursor()
        if let monitor {NSEvent.removeMonitor(monitor);self.monitor=nil}
    }

    func open(_ url: URL) {
        keys.start()
        source=url
        controls.streamURL=url.absoluteString
        captionTimer=Timer.scheduledTimer(withTimeInterval:0.1,repeats:true){[weak self] _ in
            if let self,!self.cues.isEmpty {self.currentCue()}
        }
        changed=Date()
        engine.drawable=video
        engine.scaleFactor=0
        timer = Timer.scheduledTimer(withTimeInterval:0.5,repeats:true){ [weak self] _ in self?.refresh() }
        refresh()
    }

    private func startIfReady(){
        guard !started,!controls.asking,let url=source else{return}
        if fileSize>0 {
            // Request headers and tail metadata before starting VLC's HTTP timeout.
            guard let first=videoChunk(transferID,fileIndex,0,1) else {
                controls.message="Cannot read video";return
            }
            if first.isEmpty {return}
            _=videoChunk(transferID,fileIndex,Int64(fileSize-1),1)
        }
        started=true
        changed=Date()
        let media=VLCMedia(url:url)
        if (UserDefaults.standard.string(forKey:"audioLanguage") ?? "English")=="English" {
            media.addOption(":audio-language=eng,en,English")
        }
        media.addOption(":network-caching=1500")
        engine.media=media
        applySubtitleSize()
        engine.play()
        engine.rate=Float(controls.speed)
        changeVolume(controls.volume)
    }

    fileprivate func retry(){
        cancelNext()
        finished=false
        lastPlayed=0
        engine.stop()
        started=false
        lastTime=0
        changed=Date()
        startIfReady()
    }
    fileprivate func saveVideo(){
        guard let library else{return}
        if let job=library.jobs.first(where:{$0.id==transferID}){
            if controls.stats.complete {
                controls.stats.revealDownload(job,index:Int(fileIndex))
            } else {
                NSWorkspace.shared.open(URL(filePath:job.folder))
            }
            return
        }
        guard let window=view.window else{return}
        let panel=NSOpenPanel()
        panel.canChooseDirectories=true
        panel.canChooseFiles=false
        panel.canCreateDirectories=true
        panel.prompt="Download here"
        panel.message="Keep the buffered video and download the remaining pieces. The seeding limit in Security applies."
        panel.directoryURL=URL(filePath:UserDefaults.standard.string(forKey:"destination") ?? URL.downloadsDirectory.path)
        panel.beginSheetModal(for:window){[weak self] result in
            guard let self,result == .OK,let url=panel.url else{return}
            self.library?.keep(self.transferID,index:self.fileIndex,folder:url)
            self.refresh()
        }
    }

    private func updateStatus(){
        let c=controls
        let actual=view.window?.styleMask.contains(.fullScreen) ?? false
        if actual != c.fullScreen {syncWindow()}
        if engine.videoSize.width>0 {viewport.sourceSize=engine.videoSize}
        let stalled=Date().timeIntervalSince(changed)>8 && engine.state != .paused
        c.playing=engine.isPlaying
        c.seekable=engine.isSeekable
        c.elapsed=max(0,Int(engine.time.intValue)/1000)
        c.duration=max(0,Int(engine.media?.length.intValue ?? 0)/1000)
        c.position=max(0,Double(engine.position))
        if finished {c.retry=false;c.message="Playback finished";c.hidden=false;return}
        if c.asking {c.hidden=false;c.retry=false;c.message="";return}
        c.retry=stalled || engine.state == .error
        c.hidden=c.playing && !c.retry && c.elapsed>0 && c.panel==nil && c.drag==nil && !c.previewing && Date().timeIntervalSince(c.lastInput)>(c.cinema ? 1:3)
        let job=library?.jobs.first{$0.id==transferID}
        let s=library?.snapshots[transferID] ?? Stats()
        c.stats=s
        c.hash=s.data["hash"] as? String ?? ""
        if !c.hash.isEmpty {c.magnet=c.hash.count==40 ? "magnet:?xt=urn:btih:"+c.hash : "magnet:?xt=urn:btmh:1220"+c.hash}
        if let path=s.files.first(where:{s.media[$0]?.first==Int(fileIndex)}),fileSize>0,
           let amounts=s.data["verified"] as? [String:Int]{
            c.completed=min(1,Double(amounts[path] ?? 0)/Double(fileSize))
        }
        c.saved=job != nil
        c.moving=library?.saving?.id==transferID
        if let job {c.download=s.state(job)+" · "+bytes(s.value("done"))+" / "+bytes(s.value("size"))}
        else if c.moving {c.download="Moving buffered data…"}
        else if let error=library?.saveError,!error.isEmpty {c.download=error}
        else {c.download="Temporary stream · "+bytes(fileSize)}
        let peers=s.value("peers"),speed=s.value("down")
        if !s.error.isEmpty {c.message=s.error}
        else if job?.paused==true && !s.complete {c.message="Download paused · Resume in Downloads";c.hidden=false}
        else if engine.state == .error {c.message="Playback failed · Retry or change source"}
        else if engine.state == .paused {c.message=""}
        else if !started || stalled || engine.time.intValue<=0 {
            if peers==0 && !s.complete && library != nil {c.message="No peers connected · Try another source"}
            else if speed==0 && !s.complete {c.message="Waiting for video pieces · "+String(peers)+" peers"}
            else if s.complete && job != nil {c.message="Video saved · Waiting for decoder"}
            else {c.message="Buffering · "+bytes(speed)+"/s · "+String(peers)+" peers"}
        } else {c.message=""}
    }

    func stop() {
        detector.finish()
        countTime(flush:true)
        if originalFrame != nil {miniPlayer()}
        NotificationCenter.default.removeObserver(self,name:NSWindow.willCloseNotification,object:nil)
        controls.party.leave()
        keys.stop()
        native.window?.close()
        preloading?.cancel()
        cancelNext()
        savePosition(force:true)
        if let monitor {NSEvent.removeMonitor(monitor);self.monitor=nil}
        keepDisplayAwake(false)
        restoreCursor()
        captionTimer?.invalidate()
        timer?.invalidate()
        timer=nil
        engine.stop()
        engine.drawable=nil
    }

    @objc private func refresh() {
        startIfReady()
        if engine.time.intValue != lastTime {lastTime=engine.time.intValue;changed=Date()}
        updateStatus()
        countTime()
        updateHistory()
        enhancements()
        guard timer != nil else{return}
        keepDisplayAwake(controls.playing && !controls.retry && engine.videoSize.width>0)
        updateCursor()
        if controls.mini && controls.panel != nil {miniPlayer()}
        if controls.panel == .audio || controls.panel == .subtitles {
            readTracks(audio:controls.panel == .audio)
        }
        guard started else {return}
        if !choseAudio && engine.isPlaying {
            if settings.audio=="Off" {engine.currentAudioTrackIndex = -1;choseAudio=true;return}
            for (name,id) in zip(engine.audioTrackNames,engine.audioTrackIndexes) {
                if let number=id as? NSNumber,number.intValue>=0,matchesTrack(String(describing:name),key:"audioLanguage"){
                    if engine.currentAudioTrackIndex != number.int32Value {engine.currentAudioTrackIndex=number.int32Value}
                    choseAudio=true
                    break
                }
            }
        }
    }
    func toggle(){
        guard started else{return}
        if finished {retry();return}
        if engine.isPlaying {engine.pause()} else {engine.play()}
    }
    fileprivate func seek(_ value:Double){if engine.isSeekable {engine.position=Float(value);controls.position=value}}
    func back(){engine.jumpBackward(10)}
    func forward(){engine.jumpForward(10)}
    fileprivate func changeVolume(_ value:Double){
        controls.volume=value
        controls.muted=false
        engine.audio?.isMuted=false
        engine.audio?.volume=Int32(value*100)
    }
    fileprivate func mute(){
        controls.muted.toggle()
        engine.audio?.isMuted=controls.muted
    }
    @objc private func syncWindow(){
        controls.fullScreen=view.window?.styleMask.contains(.fullScreen) ?? false
        if !controls.fullScreen {controls.cinema=false}
        controls.reveal()
        viewport.needsLayout=true
    }
    var isFullScreen:Bool {controls.fullScreen}
    var videoFrame:NSRect {video.frame}
    func fullScreen(){
        if controls.mini {miniPlayer()}
        controls.panel=nil
        view.window?.toggleFullScreen(nil)
    }
    func toggleFit(){
        controls.fill.toggle()
        controls.panel=nil
        controls.reveal()
        viewport.sourceSize=engine.videoSize
        viewport.fill=controls.fill
        viewport.layoutSubtreeIfNeeded()
    }
    fileprivate func readTracks(audio:Bool){
        let names=audio ? engine.audioTrackNames : engine.videoSubTitlesNames
        let ids=audio ? engine.audioTrackIndexes : engine.videoSubTitlesIndexes
        controls.selected=audio ? engine.currentAudioTrackIndex : engine.currentVideoSubTitleIndex
        var values=zip(names,ids).compactMap{ name,id -> Track? in
            guard let number=id as? NSNumber,number.int32Value>=0 else{return nil}
            return Track(String(describing:name),id:number.int32Value)
        }
        if !audio || !values.isEmpty {values.insert(Track("Off",id:-1),at:0)}
        // Keep the active track in view even in a short player window.
        if let index=values.firstIndex(where:{$0.id==controls.selected}),index>1 {
            let active=values.remove(at:index)
            values.insert(active,at:1)
        }
        if controls.tracks != values {controls.tracks=values}
        if !audio && controls.language.isEmpty {controls.language=controls.languages.first ?? ""}
    }
    fileprivate func select(_ id:Int32,audio:Bool){
        let name=controls.tracks.first{$0.id==id}?.label
        remember{if audio {$0.audio=name}else{$0.captions=name}}
        if audio {choseAudio=true;engine.currentAudioTrackIndex=id}

        else {
            choseSub=true
            cues=[]
            controls.caption=""
            controls.textName=""
            engine.currentVideoSubTitleIndex=id
            applySubtitleSize()
        }
        controls.panel=nil
        controls.reveal()
    }
}

import SwiftUI

fileprivate enum PlayerPanel:String {
    case network="Statistics", speed="Playback speed",subtitles="Subtitles",audio="Audio tracks",episodes="Now playing",more="More",shortcuts="Keyboard shortcuts"
    var width:CGFloat {
        switch self {
        case .network,.speed,.shortcuts:return 452
        case .subtitles:return 592
        case .episodes:return 366
        default:return 266
        }
    }
}
fileprivate struct Track: Identifiable,Equatable {
    let id:Int32
    let label:String
    let detail:String
    init(_ raw:String,id:Int32) {
        self.id=id
        if id<0 {label="Off";detail="";return}
        let parts=raw.components(separatedBy:" - [")
        if parts.count==2,parts[1].hasSuffix("]") {
            label=String(parts[1].dropLast())
            detail=parts[0]==label ? "" : parts[0]
        } else {label=raw;detail=""}
    }
}

fileprivate final class Controls: ObservableObject {
    weak var owner:MoviePlayer?
    @Published var panel:PlayerPanel?
    @Published var mini=false
    @Published var showParty=false
    let party=Party()
    @Published var hidden=false
    @Published var fullScreen=false
    @Published var cinema=false
    @Published var fill=false
    @Published var playing=false
    @Published var muted=false
    @Published var volume=0.9
    @Published var position=0.0
    @Published var drag:Double?
    @Published var duration=0
    @Published var elapsed=0
    @Published var seekable=false
    @Published var sleepUntil:Date?=Playback.shared.sleepUntil {
        didSet {Playback.shared.sleepUntil=sleepUntil}
    }
    @Published var chapterEnd:Int?
    @Published var chapterName=""
    @Published var nextTitle:String?
    @Published var countdown=0
    @Published var asking=false
    @Published var episodic=false
    @Published var lookingAhead=false
    @Published var message="Preparing video…"
    @Published var retry=false
    @Published var stats=Stats()
    @Published var download="Temporary stream"
    @Published var saved=false
    @Published var moving=false
    @Published var tracks=[Track]()
    @Published var selected:Int32 = -1
    @Published var language=""
    @Published var online=[OnlineTrack]()
    @Published var caption=""
    @Published var  textName=""
    @Published var notice=""
    @Published var scale=SubtitleSize.saved
    @Published var lift=5
    @Published var subDelay=0
    @Published var audioDelay=0
    @Published var speed=1.0
    @Published var completed=0.0
    @Published var rows=[EpisodeRow]()
    @Published var film:Film?
    var hash="",streamURL="",magnet=""
    var languages:[String] {
        let all=Set(tracks.filter{$0.id>=0}.map{$0.label}+online.map{$0.language})
        return all.sorted{($0=="English" ? "":$0)<($1=="English" ? "":$1)}
    }
    var previewing=false
    var lastInput=Date()
    func reveal(){
        lastInput=Date()
        if hidden { hidden=false }
    }
    func show(_ next:PlayerPanel){
        reveal()
        if panel==next {panel=nil;return}
        if next == .audio || next == .subtitles {owner?.readTracks(audio:next == .audio)}
        notice=""
        if next == .episodes {owner?.presentEpisodes()}
        if next == .subtitles {language=tracks.first{$0.id==selected && selected>=0}?.label ?? languages.first ?? ""}
        panel=next
    }
}

fileprivate let highlightInk=Color.white
fileprivate struct IconStyle:ButtonStyle {
    let active:Bool
    func makeBody(configuration:Configuration)->some View {
        configuration.label
            .foregroundStyle(active ? Color.black : Color.white)
            .frame(width:36,height:38)
            .background(PixelFrame().fill(.white.opacity(active ? 1 : configuration.isPressed ? 0.22 : 0)))
            .contentShape(Rectangle())
    }
}

struct PlayerShortcutList:View {
    @Environment(\.colorScheme) private var scheme
    @AppStorage("hotkeyRevision") private var revision=0
    private var shortcuts:[(String,String)] {
        _=revision
        return zip(Hotkeys.keys,Hotkeys.titles).map{(Hotkeys.label($0.0),$0.1)} + [

        ("←  /  →","Skip back or forward 10 seconds"),("↑  /  ↓","Raise or lower volume"),
        ("Esc","Cancel countdown, close panel, exit full screen or return"),("?","Show or hide shortcuts")
    ]}
    var body:some View {
        Grid(alignment:.leading,horizontalSpacing:22,verticalSpacing:9){
            ForEach(shortcuts.indices,id:\.self){index in
                GridRow {
                    Text(shortcuts[index].0).monospaced().foregroundStyle(scheme == .dark ? highlightInk : Color.black)
                    Text(shortcuts[index].1)
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

// Keep the hit surface underneath the controls and active while the HUD fades.
private struct VideoClickSurface:NSViewRepresentable {
    let model:Controls
    func makeNSView(context:Context)->ClickView {ClickView()}
    func updateNSView(_ view:ClickView,context:Context){view.model=model}

    final class ClickView:NSView {
        weak var model:Controls?
        private var pending:DispatchWorkItem?
        override func viewWillMove(toWindow window:NSWindow?){
            pending?.cancel()
            super.viewWillMove(toWindow:window)
        }
        override func mouseDown(with event:NSEvent){
            pending?.cancel()
            guard let model else{return}
            model.reveal()
            if event.modifierFlags.contains(.control){rightMouseDown(with:event);return}
            guard !model.asking else{return}
            if event.clickCount==2 {
                let x=convert(event.locationInWindow,from:nil).x
                if x<bounds.width*0.30 {model.owner?.back()}
                else if x>bounds.width*0.70 {model.owner?.forward()}
                else {model.owner?.fullScreen()}
            } else if event.clickCount==1 {
                if model.panel != nil {model.panel=nil;return}
                let click=DispatchWorkItem{[weak self] in self?.model?.owner?.toggle()}
                pending=click
                DispatchQueue.main.asyncAfter(deadline:.now()+NSEvent.doubleClickInterval,execute:click)
            }
        }
        override func rightMouseDown(with event:NSEvent){
            pending?.cancel()
            guard let model else{return}
            model.reveal()
            NSMenu.popUpContextMenu(options(model),with:event,for:self)
        }
        func options(_ model:Controls)->NSMenu {
            let menu=NSMenu()
            func add(_ title:String,_ action:@escaping ()->Void){
                let item=NSMenuItem(title:title,action:#selector(runOption(_:)),keyEquivalent:"")
                item.target=self
                item.representedObject=action
                menu.addItem(item)
            }
            if !model.asking {add(model.playing ? "Pause":"Play"){model.owner?.toggle()}}
            add(model.muted ? "Unmute":"Mute"){model.owner?.mute()}
            menu.addItem(.separator())
            add("Playback speed…"){model.show(.speed)}
            add("Audio tracks…"){model.show(.audio)}
            add("Subtitles…"){model.show(.subtitles)}
            add("Load subtitle file…"){model.owner?.importSubtitles()}
            menu.addItem(.separator())
            add(model.fill ? "Fit entire video":"Fill window"){model.owner?.toggleFit()}
            add(model.fullScreen ? "Exit full screen":"Enter full screen"){model.owner?.fullScreen()}
            add(Playback.shared.docked ? "Restore player":"Picture in picture"){model.owner?.dock(!Playback.shared.docked)}
            menu.addItem(.separator())
            if model.episodic {add("Episodes…"){model.show(.episodes)}}
            add("Stream statistics…"){model.show(.network)}
            add("More options…"){model.show(.more)}
            return menu
        }
        @objc private func runOption(_ sender:NSMenuItem){
            (sender.representedObject as? ()->Void)?()
        }
    }
}

fileprivate struct PlayerOverlay:View {
    @ObservedObject var model:Controls
    @StateObject private var frames=TimelineFrames()
    @ViewState private var hovered:Double?
    @ViewState private var previewWidth:CGFloat=1
    @AppStorage("captionFont") private var fontName="System"
    @AppStorage("captionColor") private var tint="White"
    @AppStorage("captionBackground") private var opacity=0.25
    private func icon(_ symbol:String,_ title:String,_ active:Bool=false,_ tap:@escaping()->Void)->some View {
        Button(action:tap){PixelGlyph(symbol,size:21)}
            .buttonStyle(IconStyle(active:active)).help(title).accessibilityLabel(title)
    }
    private func time(_ seconds:Int)->String{
        String(format:"%02d:%02d:%02d",seconds/3600,(seconds/60)%60,seconds%60)
    }
    private func slider(_ fraction:Double,volume:Bool)->some View {
        GeometryReader{geo in
            let width=max(1,geo.size.width)
            let x=min(1,max(0,fraction))*width
            ZStack(alignment:.leading){
                Rectangle().fill(.white.opacity(0.25)).frame(height:volume ? 4:6)
                Rectangle().fill(.white).frame(width:x,height:volume ? 4:6)
                Rectangle().fill(.white).overlay(Rectangle().strokeBorder(.black,lineWidth:volume ? 0:3))
                    .frame(width:volume ? 10:17).offset(x:x-(volume ? 5:8.5))
            }.frame(maxHeight:.infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged{value in
                model.reveal()
                let p=min(1,max(0,value.location.x/width))
                if volume {model.owner?.changeVolume(p)}
                else if model.seekable {model.drag=p}
            }.onEnded{value in
                if !volume,model.seekable {model.owner?.seek(min(1,max(0,value.location.x/width)))}
                model.drag=nil
            })
        }.frame(height:26)
        .accessibilityElement().accessibilityLabel(volume ? "Volume":"Playback position")
        .accessibilityValue("\(Int(fraction*100)) percent")
        .accessibilityAdjustableAction{direction in
            let step=direction == .increment ? 0.05 : -0.05
            let p=min(1,max(0,fraction+step))
            if volume {model.owner?.changeVolume(p)}else{model.owner?.seek(p)}
        }
    }
    private var timeline:some View {
        HStack(spacing:18){
            Text(time(model.drag.map{Int($0*Double(model.duration))} ?? model.elapsed))
            slider(model.drag ?? model.position,volume:false)
                .overlay{GeometryReader{geo in
                    Color.clear.contentShape(Rectangle()).allowsHitTesting(false)
                    if let hovered=model.drag ?? hovered,let url=URL(string:model.streamURL),model.duration>0,!model.hidden {
                        FramePreview(frames:frames,url:url,seconds:min(model.duration-1,Int(Double(model.duration)*hovered)),duration:model.duration)
                            .fixedSize().position(x:min(geo.size.width-90,max(90,geo.size.width*hovered)),y:-75)
                            .allowsHitTesting(false)
                    }
                }.allowsHitTesting(false)}
                .onContinuousHover{phase in
                    if case .active(let point)=phase {
                        model.reveal()
                        model.previewing=true
                        hovered=min(1,max(0,point.x/max(1,previewWidth)))
                    }else{hovered=nil;model.previewing=false}
                }
                .onDisappear{model.previewing=false;hovered=nil}
                .onGeometryChange(for:CGFloat.self){$0.size.width} action:{previewWidth=$0}
            Text(model.duration>0 ? time(model.duration):"--:--:--")
        }.monospacedDigit().font(.system(size:14)).foregroundStyle(.white.opacity(0.86))
    }
    private var navigation:some View {
        HStack(spacing:10){
            Button {Playback.shared.returnToLibrary()} label:{
                Label("Back",systemImage:"chevron.left")
            }.help("Return to Pixel (Esc)")
            Spacer(minLength:4)
        }.buttonStyle(.bordered).controlSize(model.mini ? .small:.large)
        .font(.system(size:model.mini ? 11:13,weight:.semibold))
        .padding(model.mini ? 6:20)
        .background(LinearGradient(colors:[.black.opacity(0.82),.clear],startPoint:.top,endPoint:.bottom))
        .frame(maxHeight:.infinity,alignment:.top)
    }
    private var episodeButtons:some View {
        HStack(spacing:model.mini ? 6:10){
            Button {model.owner?.skipEpisode(previous:true)} label:{
                Label("Previous episode",systemImage:"backward.end.fill")
            }
            Button {model.owner?.skipEpisode()} label:{
                Label("Next episode",systemImage:"forward.end.fill")
            }
        }
        .buttonStyle(.bordered).controlSize(model.mini ? .small:.large)
        .font(.system(size:model.mini ? 11:13,weight:.semibold))
        .disabled(model.lookingAhead)
    }
    private var buttons:some View {
        HStack(spacing:6){
            icon(model.playing ? "pause.fill":"play.fill",model.playing ? "Pause (Space)":"Play (Space)"){model.owner?.toggle()}
            icon("gobackward.10","Back 10 seconds (←)"){model.owner?.back()}
            icon("goforward.10","Forward 10 seconds (→)"){model.owner?.forward()}
            icon(model.muted || model.volume==0 ? "speaker.slash.fill":"speaker.wave.2.fill",model.muted ? "Unmute (M)":"Mute (M)"){model.owner?.mute()}
            slider(model.muted ? 0:model.volume,volume:true).frame(width:68).padding(.horizontal,6)
            Spacer(minLength:8)
            icon("globe","Statistics",model.panel == .network){model.show(.network)}
            icon("speedometer","Playback speed",model.panel == .speed){model.show(.speed)}
            icon("captions.bubble","Subtitles",model.panel == .subtitles){model.show(.subtitles)}
            icon("waveform","Audio",model.panel == .audio){model.show(.audio)}
            icon("rectangle.stack","Now playing",model.panel == .episodes){model.show(.episodes)}
            icon(model.fill ? "rectangle.compress.vertical":"rectangle.expand.vertical",
                 model.fill ? "Fit entire video (Z)":"Fill window and crop edges (Z)",model.fill){model.owner?.toggleFit()}
            icon(model.fullScreen ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right",
                 model.fullScreen ? "Exit full screen (Esc)":"Enter full screen (F)"){model.owner?.fullScreen()}
            icon("ellipsis","More",model.panel == .more){model.show(.more)}
        }
    }
    private func metric(_ label:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:4){
            Text(label).foregroundStyle(.secondary)
            Text(value).monospacedDigit().font(.headline)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func adjustment(_ title:String,_ value:String,step:@escaping(Int)->Void)->some View {
        VStack(alignment:.leading,spacing:3){
            Text(title).foregroundStyle(.secondary).font(.caption)
            HStack{
                Button{step(-1)}label:{Image(systemName:"minus").frame(width:30,height:28)}.accessibilityLabel("Decrease "+title)
                Spacer()
                Text(value).monospacedDigit()
                Spacer()
                Button{step(1)}label:{Image(systemName:"plus").frame(width:30,height:28)}.accessibilityLabel("Increase "+title)
            }.buttonStyle(.plain).background(.white.opacity(0.08),in:PixelFrame())
        }
    }
    private func delayControl(_ audio:Bool)->some View {
        adjustment("Delay",String(format:"%.1f s",Double(audio ? model.audioDelay:model.subDelay)/10)){model.owner?.delay(audio:audio,step:$0)}
    }
    private func choice(_ label:String,_ detail:String="",_ selected:Bool,_ tap:@escaping()->Void)->some View {
        Button(action:tap){
            HStack{
                VStack(alignment:.leading,spacing:3){
                    Text(label).lineLimit(1)
                    if !detail.isEmpty {Text(detail).lineLimit(1).font(.caption).foregroundStyle(.secondary)}
                }
                Spacer(minLength:4)
                if selected {Circle().fill(Color.white).frame(width:8,height:8)}
            }.padding(9).background(.white.opacity(selected ? 0.09:0),in:PixelFrame()).contentShape(Rectangle())
        }.buttonStyle(.plain).help(label)
    }
    private var subtitles:some View {
        HStack(alignment:.top,spacing:16){
            VStack(alignment:.leading){
                Text("Language").font(.headline)
                ScrollView{
                    LazyVStack(spacing:3){
                        choice("Off","",model.selected<0 && model.textName.isEmpty){model.owner?.select(-1,audio:false)}
                        ForEach(model.languages,id:\.self){name in
                            choice(name,"",model.language==name){model.language=name}
                        }
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
            VStack(alignment:.leading){
                Text("Variants").font(.headline)
                ScrollView{
                    LazyVStack(spacing:3){
                        ForEach(model.tracks.filter{$0.id>=0 && $0.label==model.language}){track in
                            choice(track.detail.isEmpty ? track.label:track.detail,"Embedded",model.selected==track.id){model.owner?.select(track.id,audio:false)}
                        }
                        ForEach(model.online.filter{$0.language==model.language}){item in
                            choice(item.movieReleaseName ?? item.subtitleFileName ?? item.language,"OpenSubtitles",model.textName==item.url){Task{await model.owner?.fetchText(item)}}
                        }
                        if model.tracks.count<=1 && model.online.isEmpty {Text("No embedded subtitles").foregroundStyle(.secondary)}
                    }
                }
                Button("Find online"){Task{await model.owner?.searchSubtitles()}}.help("Search OpenSubtitles using the IMDb and episode IDs")
                Button("Import SRT…"){model.owner?.importSubtitles()}
            }.frame(maxWidth:.infinity,alignment:.leading)
            VStack(alignment:.leading,spacing:8){
                Text("Settings").font(.headline)
                ScrollView{
                    VStack(alignment:.leading,spacing:8){
                        adjustment("Subtitle size","\(model.scale)%"){model.owner?.setSubtitleSize(model.scale+$0*5)}
                        Slider(value:Binding(get:{Double(model.scale)},set:{model.owner?.setSubtitleSize(Int($0))}),in:50...200,step:5)
                            .tint(highlightInk).accessibilityLabel("Subtitle size")
                        Button("Reset to 75%"){model.owner?.setSubtitleSize(SubtitleSize.standard)}
                            .buttonStyle(.plain).foregroundStyle(highlightInk)
                        delayControl(false)
                        Button("Auto-sync with SRT…"){model.owner?.alignText()}.disabled(model.textName.isEmpty)
                        Button("Reset delay"){model.owner?.delay(audio:false,step: -model.subDelay)}
                        adjustment("Vertical position","\(model.lift)%"){model.lift=min(80,max(0,model.lift+$0*5))}
                            .disabled(model.textName.isEmpty)
                        Text(model.textName.isEmpty ? "Bitmap or styled subtitles may use fixed sizes. Position applies to imported and online text.":"Text subtitles active").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.frame(idealHeight:250,maxHeight:300)
    }
    private func more(_ symbol:String,_ title:String,_ tap:@escaping()->Void)->some View {
        Button(action:tap){Label(title,systemImage:symbol).frame(maxWidth:.infinity,alignment:.leading).padding(5).contentShape(Rectangle())}.buttonStyle(.plain)
    }
    @ViewBuilder private func contents(_ panel:PlayerPanel)->some View {
        switch panel {
        case .network:
            HStack{
                metric("Peers",String(model.stats.value("peers")))
                metric("Speed",bytes(model.stats.value("down"))+"/s")
                metric("Completed",String(format:"%.2f%%",model.completed*100))
            }
            Text("Seeds \(model.stats.value("seeds"))    ↑ "+bytes(model.stats.value("up"))+"/s").foregroundStyle(.secondary)
            if let player=model.owner,model.duration>0 {
                let need=Int(Double(player.fileSize)*model.speed/Double(model.duration))
                Text("Playback needs about "+bytes(need)+"/s · "+(model.completed>=1 ? "Fully cached":model.stats.value("down")<need ? "Below playback rate":"Keeping up"))
                Text("Read-ahead · "+String(Preferences.buffer(speed:model.stats.value("down"),length:player.fileSize,duration:model.duration))+" MiB")
                if !model.message.isEmpty {Text(model.message).font(.caption)}
            }
            Text("Info hash").foregroundStyle(.secondary)
            HStack{
                Text(model.hash).font(.system(size:12,design:.monospaced)).textSelection(.enabled).lineLimit(2)
                Spacer()
                Button("Copy"){model.owner?.copyText(model.hash)}.disabled(model.hash.isEmpty)
            }
        case .speed:
            Text(String(format:"%.3g×",model.speed)).font(.title3.bold()).frame(maxWidth:.infinity)
            Slider(value:Binding(get:{model.speed},set:{model.owner?.setRate($0)}),in:0.5...4,step:0.05).tint(highlightInk).accessibilityLabel("Playback speed")
            HStack{
                ForEach([0.5,1,1.25,1.5,1.75,2,4],id:\.self){speed in
                    Button{model.owner?.setRate(speed)} label:{
                        Text(String(format:"%g×",speed)).frame(maxWidth:.infinity).padding(.vertical,6)
                            .foregroundStyle(abs(model.speed-speed)<0.001 ? highlightInk : Color.gray)
                            .background(.white.opacity(abs(model.speed-speed)<0.001 ? 0.1:0),in:PixelFrame())
                    }.buttonStyle(.plain)
                }
            }
        case .shortcuts:
            ScrollView {
                PlayerShortcutList()
            }.frame(idealHeight:270,maxHeight:282)
        case .more:
            ScrollView {
            VStack(alignment:.leading,spacing:9){
            more("pip.enter","Picture in picture · Browse Pixel"){model.owner?.dock(true)}
            more("moon",model.cinema ? "Leave cinema mode":"Cinema mode"){
                model.panel=nil;model.cinema.toggle()
                if model.fullScreen != model.cinema {model.owner?.fullScreen()}
                model.lastInput=Date.distantPast
            }
            more("rectangle.inset.bottomright.filled","Floating mini player"){model.owner?.miniPlayer()}.disabled(model.fullScreen)
            more("person.2","Watch Party…"){
                model.party.owner=model.owner
                model.panel=nil
                model.showParty=true
            }
            more("pip","Picture in Picture & AirPlay"){model.owner?.openNative()}
            Menu(model.sleepUntil.map{"Sleep at "+$0.formatted(date:.omitted,time:.shortened)} ?? "Sleep timer"){
                ForEach([15,30,45,60,90],id:\.self){minutes in
                    Button("\(minutes) minutes"){model.sleepUntil=Date().addingTimeInterval(Double(minutes*60))}
                }
                Button("Off"){model.sleepUntil=nil}
            }
            more("keyboard","Keyboard shortcuts  (?)"){model.show(.shortcuts)}
            more("link","Copy stream link"){model.owner?.copyText(model.streamURL)}
                .help("Local link valid while this player stays open")
            more("link.circle","Copy magnet link"){model.owner?.copyText(model.magnet)}.disabled(model.magnet.isEmpty)
            more(model.saved ? "folder":"arrow.down.to.line",model.saved ? (model.stats.complete ? "Go to file":"Show download folder"):"Download this video"){model.owner?.saveVideo()}.disabled(model.moving)
            more("play.rectangle","Play in VLC"){model.owner?.external()}
            Text(model.download).foregroundStyle(.secondary).font(.caption).lineLimit(2)
            }}.frame(idealHeight:270,maxHeight:310)
        case .audio:
            ScrollView{
                VStack(spacing:3){
                    ForEach(model.tracks){track in
                        choice(track.label,track.detail,model.selected==track.id){model.owner?.select(track.id,audio:true)}
                    }
                }
            }.frame(idealHeight:135,maxHeight:220)
            delayControl(true)
        case .subtitles:subtitles
        case .episodes:EpisodeBrowser(model:model)
        }
    }
    private func card(_ panel:PlayerPanel)->some View {
        VStack(alignment:.leading,spacing:10){
            HStack{
                Text(panel.rawValue).font(.headline)
                Spacer()
                Button{model.panel=nil}label:{Image(systemName:"xmark").frame(width:22,height:22)}.buttonStyle(.plain).accessibilityLabel("Close")
            }
            contents(panel)
            if !model.notice.isEmpty {Text(model.notice).foregroundStyle(highlightInk).font(.caption)}
        }.padding(18).frame(width:panel.width)
        .background(Color(white:0.08).opacity(0.98),in:PixelFrame())
        .shadow(color:.black.opacity(0.38),radius:12,y:4)
    }
    var body:some View {
        ZStack(alignment:.bottomTrailing){
            if !model.caption.isEmpty {
                GeometryReader{geo in
                    let size=max(14,geo.size.width*0.031)*Double(model.scale)/100
                    Text(model.caption).font(fontName=="System" ? .system(size:size,weight:.semibold):.custom(fontName,size:size))
                        .foregroundStyle(CaptionStyle.colors[tint] ?? Color.white)
                        .padding(4).background(.black.opacity(opacity),in:PixelFrame())
                        .multilineTextAlignment(.center).shadow(color:.black,radius:2).shadow(color:.black,radius:2)
                        .padding(.horizontal,18).padding(.bottom,max(model.hidden ? 0:(model.episodic ? 152:108),geo.size.height*Double(model.lift)/100))
                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottom)
                }.allowsHitTesting(false)
            }
            if let end=model.chapterEnd,!model.mini,!model.cinema || !model.hidden {
                Button("Skip "+model.chapterName){model.owner?.seek(Double(end)/Double(max(1,model.duration)))}
                    .controlSize(.large).padding(.bottom,model.episodic && !model.hidden ? 164:120).padding(.trailing,24).zIndex(2)
            }
            VideoClickSurface(model:model)
            Group{
            navigation
            LinearGradient(colors:[.clear,.black.opacity(0.84),.black.opacity(0.98)],startPoint:.top,endPoint:.bottom)
                .frame(height:158).allowsHitTesting(false)
            VStack(alignment:.trailing,spacing:7){
                if model.asking {
                    HStack {
                        Button("Start over"){model.owner?.confirmResume(false)}
                        Button("Resume at "+time(model.owner?.resumeSeconds ?? 0)){model.owner?.confirmResume(true)}.buttonStyle(.borderedProminent)
                    }.padding().background(.black.opacity(0.85),in:PixelFrame())
                } else if let title=model.nextTitle {
                    HStack(spacing:14){
                        VStack(alignment:.leading,spacing:4){
                            Text("Up next in \(model.countdown)s").foregroundStyle(highlightInk).font(.headline).monospacedDigit()
                            Text(title).lineLimit(2)
                        }
                        Spacer()
                        Button("Cancel"){model.owner?.cancelNext()}.buttonStyle(.bordered)
                        Button("Play Now"){model.owner?.playNext()}.buttonStyle(.borderedProminent).tint(Color(white:0.55))
                    }.padding(16).frame(maxWidth:510)
                    .background(Color(white:0.08),in:PixelFrame())
                } else if let panel=model.panel {card(panel).padding(.bottom,5)}
                else if !model.message.isEmpty {
                    HStack{
                        Text(model.message).lineLimit(1)
                        if model.retry {Button("Retry"){model.owner?.retry()}.buttonStyle(.bordered)}
                    }.padding(.horizontal,12).padding(.vertical,7).background(.black.opacity(0.68),in:PixelFrame())
                }
                if model.episodic {episodeButtons}
                timeline.fixedSize(horizontal:false,vertical:true)
                if model.mini {
                    HStack {
                        icon(model.playing ? "pause.fill":"play.fill","Play / pause"){model.owner?.toggle()}
                        icon("gobackward.10","Back 10 seconds"){model.owner?.back()}
                        icon("goforward.10","Forward 10 seconds"){model.owner?.forward()}
                        Spacer()
                        Button("Restore"){model.owner?.miniPlayer()}
                    }
                } else {buttons.fixedSize(horizontal:false,vertical:true)}
            }.padding(.horizontal,24).padding(.vertical,16)
            }.opacity(model.hidden ? 0:1).allowsHitTesting(!model.hidden).animation(.easeInOut(duration:0.18),value:model.hidden)
        }.pixelTheme().foregroundStyle(.white)
            .sheet(isPresented:$model.showParty){PartyPanel(party:model.party).pixelTheme()}
    }
}

struct Cue {
    let start:Int,end:Int,text:String
    static func parse(_ data:Data)throws->[Cue] {
        guard data.count<=5_000_000,let raw=String(data:data,encoding:.utf8) else{throw CocoaError(.fileReadCorruptFile)}
        func ms(_ s:String)->Int? {
            let fields=s.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:",",with:".").split(separator:":")
            guard fields.count==3,let h=Int(fields[0]),let m=Int(fields[1]),let t=Double(fields[2]),(0..<1000).contains(h),(0..<60).contains(m),t>=0,t<61 else{return nil}
            return (h*3600+m*60)*1000+Int(t*1000)
        }
        let cues:[Cue]=raw.replacingOccurrences(of:"\r",with:"").components(separatedBy:"\n\n").compactMap{block in
            let lines=block.components(separatedBy:"\n")
            guard let i=lines.firstIndex(where:{$0.contains("-->")}) else{return nil}
            let times=lines[i].components(separatedBy:"-->")
            guard times.count==2,let a=ms(times[0]),let b=ms(times[1]),b>a else{return nil}
            let text=lines.dropFirst(i+1).joined(separator:"\n").replacingOccurrences(of:"<[^>]+>",with:"",options:.regularExpression)
            return Cue(start:a,end:b,text:text)
        }
        guard !cues.isEmpty else{throw CocoaError(.fileReadCorruptFile)}
        return cues.sorted{$0.start<$1.start}
    }
}
fileprivate struct OnlineTrack:Decodable,Identifiable {
    let id,lang,url:String
    let movieReleaseName,subtitleFileName:String?
    var language:String { Locale(identifier:"en").localizedString(forLanguageCode:lang) ?? lang }
}
fileprivate struct EpisodeRow:Identifiable {
    var id:String {job.id+path}
    let job:Transfer
    let path:String
    let title:String
    let active:Bool
    let available:Bool
    var mappedEpisode:String?
    var episodeID:String? {
        return mappedEpisode ?? WatchPoint.parseEpisode(title+" "+path)
    }
}

extension MoviePlayer {
    fileprivate func setRate(_ rate:Double){
        controls.speed=rate
        remember{$0.speed=rate}
        engine.rate=Float(rate)
    }
    fileprivate func delay(audio:Bool,step:Int){
        if audio {
            controls.audioDelay=min(300,max(-300,controls.audioDelay+step))
            engine.currentAudioPlaybackDelay=controls.audioDelay*100000
        }else{
            controls.subDelay=min(300,max(-300,controls.subDelay+step))
            engine.currentVideoSubTitleDelay=controls.subDelay*100000
        }
    }
    fileprivate func presentEpisodes(){
        guard let lib=library else{return}
        let current=lib.jobs.first{$0.id==transferID} ?? lib.stream
        let all=lib.jobs + (lib.stream.map{[$0]} ?? [])
        var rows=[EpisodeRow]()
        for job in all where job.id==transferID || (current?.film != nil && job.film?.id==current?.film?.id) {
            guard let stats=lib.snapshots[job.id] else{continue}
            let files=stats.files.filter(Stats.video)
            for path in files {
                let active=job.id==transferID && stats.media[path]?.first==Int(fileIndex)
                let title=files.count>1 ? URL(filePath:path).deletingPathExtension().lastPathComponent : stats.name
                rows.append(EpisodeRow(job:job,path:path,title:title,active:active,available:stats.complete || (!job.paused && !job.waiting),mappedEpisode:stats.media[path]?.first.flatMap{job.episodeIDs?[$0]}))
            }
        }
        controls.rows=rows.sorted{($0.episodeID ?? $0.title).localizedStandardCompare($1.episodeID ?? $1.title) == .orderedAscending}
        controls.film=current?.film
    }
    fileprivate func playRow(_ row:EpisodeRow){
        controls.panel=nil
        guard !row.active,let lib=library,let s=lib.snapshots[row.job.id] else{return}
        Playback.shared.play(row.job,s,row.path){[weak lib] in lib?.message=$0}
    }
    fileprivate func copyText(_ value:String){
        guard !value.isEmpty else{return}
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value,forType:.string)
        controls.notice="Copied"
    }
    fileprivate func external(){
        guard let url=source,let vlc=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"org.videolan.vlc") else{controls.notice="VLC is not installed.";return}
        NSWorkspace.shared.open([url],withApplicationAt:vlc,configuration:.init()){[weak self] _,err in
            DispatchQueue.main.async{
                guard let self else{return}
                if let err {self.controls.notice=err.localizedDescription;return}
                if self.engine.isPlaying {self.engine.pause()}
                self.controls.notice="Keep this window open for VLC."
            }
        }
    }
    fileprivate func loadText(_ data:Data,name:String) throws {
        cues=try Cue.parse(data)
        delay(audio:false,step: -controls.subDelay)
        choseSub=true
        controls.textName=name
        engine.currentVideoSubTitleIndex = -1
        controls.panel=nil
        controls.notice=""
    }
    fileprivate func importSubtitles(){
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.init(filenameExtension:"srt") ?? .plainText]
        guard let window=view.window else{return}
        panel.beginSheetModal(for:window){[weak self] result in
            guard let self,result == .OK,let url=panel.url else{return}
            do {try self.loadText(Data(contentsOf:url,options:.mappedIfSafe),name:url.lastPathComponent)}
            catch {self.controls.notice="Choose a UTF-8 SRT subtitle file."}
        }
    }
    fileprivate func currentCue(){
        let ms=Int(engine.time.intValue)-controls.subDelay*100
        var low=0,high=cues.count
        while low<high {
            let mid=(low+high)/2
            if cues[mid].start<=ms {low=mid+1}else{high=mid}
        }
        let text=low>0 && ms<cues[low-1].end ? cues[low-1].text : ""
        if controls.caption != text {controls.caption=text}
    }
    @MainActor fileprivate func searchSubtitles() async {
        presentEpisodes()
        guard let film=controls.film,film.imdbURL != nil else{controls.notice="Match an IMDb title first.";return}
        var id=film.id
        if film.type=="series" {
            guard let code=controls.rows.first(where:{$0.active})?.episodeID else{controls.notice="Episode number unavailable. Import SRT instead.";return}
            id+=":"+code
        }
        struct Response:Decodable {let subtitles:[OnlineTrack]}
        controls.notice="Searching…"
        do {
            let response=try await Catalog.fetch("https://opensubtitles-v3.strem.io/subtitles/"+film.type+"/"+id+".json",as:Response.self)
            controls.online=response.subtitles
            controls.notice=response.subtitles.isEmpty ? "No subtitles found." : ""
            if controls.languages.contains("English"){controls.language="English"}
        } catch {controls.notice="Subtitle search unavailable."}
    }
    @MainActor fileprivate func fetchText(_ track:OnlineTrack) async {
        guard let url=URL(string:track.url),url.scheme=="https",url.host?.hasSuffix(".strem.io")==true else{controls.notice="Unsupported subtitle link.";return}
        controls.notice="Loading…"
        do {
            let (data,_)=try await URLSession.shared.data(from:url)
            try loadText(data,name:track.url)
        }catch{controls.notice="Could not load this variant. Try another."}
    }
}
fileprivate struct EpisodeBrowser:View {
    @ObservedObject var model:Controls
    @StateObject private var catalog=SeriesBrowser()
    @ObservedObject private var history=ViewingHistory.shared
    @ObservedObject private var shelf=Shelf.shared
    private func progress(_ row:EpisodeRow?,_ episode:Episode?)->WatchProgress? {
        if let film=model.film,let id=episode?.id ?? row?.episodeID {
            let key=film.id+":"+id
            return history.status(key,watched:shelf.data.episodes.contains(key))
        }
        guard let row,let stats=model.owner?.library?.snapshots[row.job.id],let index=stats.media[row.path]?.first else{return nil}
        let point=WatchPoint(job:row.job,stats:stats,path:row.path,index:index,temporary:false)
        return history.status(point.historyKey)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:9){
            if let film=model.film {
                HStack{
                    Text(film.name).font(.title2.bold()).lineLimit(1)
                    Spacer()
                    if model.duration>0 {Text("\(model.duration/60) min").foregroundStyle(.secondary)}
                }
                Text(film.summary).foregroundStyle(.secondary).lineLimit(1)
                if let text=film.description {Text(text).font(.callout).lineLimit(2)}
            }
            if let episode=catalog.choice {
                Button("‹  Episodes"){catalog.choice=nil}.buttonStyle(.plain)
                Text(episode.label).lineLimit(1)
                Toggle("English only",isOn:$catalog.english)
                let sources=catalog.options.filter{!catalog.english || $0.english}
                if catalog.fetching {ProgressView()}
                else if sources.isEmpty {Text("No matching sources.").foregroundStyle(.secondary)}
                ScrollView {
                    LazyVStack{
                        ForEach(Array(sources.enumerated()),id:\.offset){index,source in
                            Button{
                                guard let film=model.film,let link=source.magnet else{return}
                                var job=Transfer(source:link,folder:"")
                                job.film=film
                                job.tag="TV Shows"
                                job.sequential=true
                                job.fileIndex=source.fileIdx.flatMap{$0>=0 ? $0:nil}
                                if let index=job.fileIndex {job.episodeIDs=[index:episode.id]}
                                job.displayName=film.name+" · "+episode.label+" · "+source.quality
                                model.panel=nil
                                model.owner?.library?.watch(job)
                            }label:{
                                HStack{
                                    Image(systemName:"play.fill").foregroundStyle(highlightInk)
                                    if index==0 && source.rank?.recommended==true {
                                        Image(systemName:"sparkles").foregroundStyle(highlightInk).help("Smart Pick · English")
                                    }
                                    Text(source.quality).bold()
                                    Text(source.title ?? "").lineLimit(3).font(.caption)
                                }.padding(7).frame(maxWidth:.infinity,alignment:.leading).background(.white.opacity(0.06),in:PixelFrame())
                            }.buttonStyle(.plain)
                        }
                    }
                }
            } else {
                if catalog.seasons.count>1 {
                    Picker("Season",selection:$catalog.season){
                        ForEach(catalog.seasons,id:\.self){Text(String($0)).tag($0)}
                    }
                }
                ScrollViewReader{reader in
                    ScrollView{
                        LazyVStack(spacing:4){
                            ForEach(model.rows.filter{row in !catalog.episodes.contains{$0.id==row.episodeID}}){row in
                                entry(row,nil)
                            }
                            ForEach(catalog.episodes.filter{$0.season==catalog.season}){episode in
                                entry(model.rows.first{$0.episodeID==episode.id},episode).id(episode.id)
                            }
                        }
                    }.onChange(of:catalog.episodes.count){_,_ in
                        if let id=model.rows.first(where:{$0.active})?.episodeID {reader.scrollTo(id,anchor:.center)}
                    }
                }
            }
        }.frame(idealHeight:340,maxHeight:580)
        .task {
            guard let film=model.film,film.type=="series" else{return}
            let current=model.rows.first{$0.active}?.episodeID
            let list=(try? await Catalog.episodes(film.id)) ?? []
            catalog.season=list.first{$0.id==current}?.season ?? list.first{$0.season>0}?.season ?? 0
            catalog.episodes=list
        }
        .task(id:catalog.choice?.id){
            guard let choice=catalog.choice,let film=model.film else{return}
            let manifest=UserDefaults.standard.string(forKey:"manifest2") ?? Catalog.standard
            let items=try? await Catalog.releases(manifest,"series",film.id+":"+choice.id)
            guard !Task.isCancelled else{return}
            catalog.options=items ?? []
            catalog.fetching=false
        }
    }
    private func entry(_ row:EpisodeRow?,_ episode:Episode?)->some View {
        let active=row?.active==true
        let saved=progress(row,episode)
        return Button{
            if !active,let film=model.film,let episode,
               let point=history.resumePoint(film,episode:episode.id),let library=model.owner?.library {
                model.panel=nil
                library.resumeVideo(point)
            } else if let row {model.owner?.playRow(row)}
            else {catalog.fetching=true;catalog.options=[];catalog.choice=episode}
        }label:{
            HStack{
                AsyncImage(url:URL(string:episode?.thumbnail ?? model.film?.background ?? "")){img in img.resizable().scaledToFill()}placeholder:{Color.white.opacity(0.07)}
                    .frame(width:88,height:50).clipped().overlay(alignment:.bottomLeading){
                        if active || saved != nil {
                            ProgressView(value:active ? model.position : saved?.fraction ?? 0).tint(highlightInk).padding(5)
                        }
                    }.clipShape(PixelFrame())
                VStack(alignment:.leading){
                    Text(episode?.label ?? row?.title ?? "").lineLimit(2).truncationMode(.middle)
                    if active {Text(String(Int(model.position*100))+"% · Playing").font(.caption.bold())}
                    else if let saved {Text(saved.label).font(.caption.bold())}
                    if let date=episode?.released {Text(String(date.prefix(10))).font(.caption).foregroundStyle(.secondary)}
                }
                Spacer()
                if active {Image(systemName:"play.fill").foregroundStyle(highlightInk)}
            }.padding(5).background(.white.opacity(active ? 0.1:0),in:PixelFrame())
        }.buttonStyle(.plain).disabled(row?.available==false)
        .contextMenu {
            if let episode {
                Button("Choose another source…"){catalog.fetching=true;catalog.options=[];catalog.choice=episode}
            }
        }
    }
}
fileprivate final class SeriesBrowser:ObservableObject {
    @Published var episodes=[Episode]()
    @Published var season=0
    @Published var choice:Episode?
    @Published var fetching=false
    @Published var english=true
    @Published var options=[Release]()
    var seasons:[Int]{Set(episodes.map(\.season)).sorted()}
}

extension MoviePlayer {
    func configureHistory(_ point:WatchPoint,history:ViewingHistory = .shared) {
        self.history=history
        currentPoint=point
        controls.episodic=point.episode != nil && point.film?.type != "movie"
        if Preferences.privateMode {return}
        if let film=point.film,let episode=point.episode {detector.start(film:film,episode:episode)}
        if let speed=settings.speed {controls.speed=max(0.5,min(4,speed))}
        if let size=settings.size {controls.scale=SubtitleSize.clamp(size)}
        resumeSeconds=history.items.first{$0.id==point.id}?.seconds ?? 0
        if resumeSeconds==0 {
            resumeSeconds=history.items.first{$0.historyKey==point.historyKey}?.seconds ?? 0
        }
        if resumeSeconds==0,let saved=history.status(point.historyKey),!saved.completed {resumeSeconds=saved.seconds}
        controls.asking=resumeSeconds>0 && Preferences.defaults.bool(forKey:"askResume")
    }

    func automaticResume(_ seconds:Int){
        controls.asking=false;resumeSeconds=seconds
    }
    var isAwaitingResume:Bool {controls.asking}
    func confirmResume(_ resume:Bool){
        if !resume {resumeSeconds=0}
        controls.asking=false
        changed=Date()
        startIfReady()
    }
    private func savePosition(force:Bool=false){
        guard var point=currentPoint,!finished,resumeSeconds==0 else{return}
        let elapsed=Int(engine.time.intValue)/1000
        guard elapsed>0 else{return}
        if !force && abs(point.seconds-elapsed)<5 {return}
        point.seconds=elapsed
        point.duration=max(controls.duration,point.duration)
        currentPoint=point
        history?.record(point)
    }

    private func updateHistory(){
        guard started,let point=currentPoint,!finished else{return}
        if resumeSeconds>0,controls.playing,controls.seekable,controls.duration>0 {
            let target=min(resumeSeconds,max(0,controls.duration-1))
            engine.position=Float(target)/Float(controls.duration)
            resumeSeconds=0
            return
        }
        // VLCKit can pass through .ended between ticks and retain the last
        // pre-buffer timestamp. Manual stop invalidates this timer first.
        if engine.state == .error {lastPlayed=0;return}
        let ended=engine.state == .ended || (engine.state == .stopped && lastPlayed>0 && controls.stats.error.isEmpty)
        if ended {
            cancelNext()
            markFinished(point)
            guard point.film?.type != "movie",let episode=point.episode else{return}
            if let prepared {beginCountdown(prepared);return}
            presentEpisodes()
            let rows=controls.rows.filter{!$0.active && $0.available}
            nextTask=Task { @MainActor [weak self] in
                let choice=await MoviePlayer.nextEpisode(point,episode,rows)
                guard !Task.isCancelled,let choice,let self else{return}
                self.beginCountdown(choice)
            }
        } else if controls.playing || engine.state == .paused {
            lastPlayed=controls.elapsed
            savePosition(force:engine.state == .paused)
        }
    }

    private func markFinished(_ point:WatchPoint){
        finished=true
        controls.party.leave()
        preloading?.cancel()
        if let film=point.film {Shelf.shared.viewed(film,episode:point.episode)}
        history?.complete(point,duration:controls.duration)
        library?.finishedCache(transferID)
        controls.panel=nil
        restoreCursor()
    }

    func skipEpisode(previous:Bool=false){
        guard let point=currentPoint,let episode=point.episode,controls.episodic,!controls.lookingAhead else{return}
        if !previous,nextVideo != nil {playNext();return}
        cancelNext()
        presentEpisodes()
        let rows=controls.rows.filter{!$0.active && $0.available}
        controls.lookingAhead=true
        let cached=previous ? nil:prepared
        nextTask=Task { @MainActor [weak self] in
            var choice=cached
            if choice==nil {choice=await MoviePlayer.nextEpisode(point,episode,rows,manual:true,previous:previous)}
            guard !Task.isCancelled,let self else{return}
            self.controls.lookingAhead=false
            guard let choice else{
                if self.controls.panel != .episodes {self.controls.show(.episodes)}
                self.controls.notice=previous ? "No playable previous episode found." : "No playable next episode found."
                self.controls.hidden=false
                return
            }
            if !self.finished {
                if self.engine.isPlaying {self.engine.pause()}
                if previous {self.savePosition(force:true)} else {self.markFinished(point)}
            }
            self.nextVideo=choice
            self.playNext()
        }
    }

    fileprivate enum NextVideo {
        case local(EpisodeRow)
        case stream(Transfer,[Alternate])
        var title:String {
            switch self {
            case .local(let row):return row.title
            case .stream(let job,_):return job.displayName ?? "Next episode"
            }
        }
    }

    @MainActor private static func nextEpisode(_ point:WatchPoint,_ episode:String,_ rows:[EpisodeRow],manual:Bool=false,previous:Bool=false) async ->NextVideo? {
        let parts=episode.split(separator:":").compactMap{Int($0)}
        guard parts.count==2,parts[0]>0 else{return nil}
        let step=previous ? -1:1
        let following="\(parts[0]):\(parts[1]+step)"
        if let row=rows.first(where:{$0.episodeID==following}) {return .local(row)}
        guard let film=point.film,film.type=="series",
              let episodes=try? await Catalog.episodes(film.id),!Task.isCancelled else{return nil}
        let ordered=episodes.filter{$0.season>0 && $0.number>0}.sorted{($0.season,$0.number)<($1.season,$1.number)}
        guard let current=ordered.firstIndex(where:{$0.id==episode}),ordered.indices.contains(current+step) else{return nil}
        let next=ordered[current+step]
        if let row=rows.first(where:{$0.episodeID==next.id}) {return .local(row)}
        guard (Shelf.date(next.released) ?? .distantPast)<=Date(),
              manual || point.magnet != nil || Preferences.prefetch else{return nil}
        let manifest=UserDefaults.standard.string(forKey:"manifest2") ?? Catalog.standard
        guard let sources=try? await Catalog.releases(manifest,"series",film.id+":"+next.id),!Task.isCancelled else{return nil}
        guard let release=sources.first(where:{ source in
            source.rank?.recommended==true && (source.magnet != point.magnet ||
                ((source.fileIdx ?? -1)>=0 && source.fileIdx != point.index))
        }),
              let magnet=release.magnet else{return nil}
        var job=Transfer(source:magnet,folder:"",sequential:true,tag:"TV Shows")
        job.film=film
        job.fileIndex=release.fileIdx.flatMap{$0>=0 ? $0:nil}
        if let index=job.fileIndex {job.episodeIDs=[index:next.id]}
        job.displayName=film.name+" · "+next.label
        return .stream(job,Alternate.options(sources.filter{$0.magnet != point.magnet},excluding:release,title:job.displayName ?? film.name))
    }

    fileprivate func beginCountdown(_ choice:NextVideo) {
        nextVideo=choice
        controls.nextTitle=choice.title
        controls.countdown=10
        controls.panel=nil
        restoreCursor()
        nextTask=Task { @MainActor [weak self] in
            for remaining in (0..<10).reversed() {
                do {try await Task.sleep(for:.seconds(1))} catch {return}
                guard !Task.isCancelled,let self else{return}
                self.controls.countdown=remaining
                if remaining==0 {self.playNext()}
            }
        }
    }

    var countdown:Int {controls.countdown}
    func cancelNext(){
        nextTask?.cancel()
        nextTask=nil
        controls.lookingAhead=false
        nextVideo=nil
        controls.nextTitle=nil
        controls.countdown=0
    }

    fileprivate func playNext(){
        guard let choice=nextVideo else{return}
        cancelNext()
        switch choice {
        case .local(let row):playRow(row)
        case .stream(let job,let options):library?.watch(job,alternates:options)
        }
    }
}

extension MoviePlayer {
    private func matchesTrack(_ name:String,key:String)->Bool {
        let preferred=key=="audioLanguage" ? settings.audio:settings.captions
        if let preferred,preferred==name || preferred==Track(name,id:0).label {return true}
        if let preferred,preferred != "Off" {
            let names=key=="audioLanguage" ? engine.audioTrackNames:engine.videoSubTitlesNames
            if names.contains(where:{Track(String(describing:$0),id:0).label==preferred}) {return false}
        }
        let lang=UserDefaults.standard.string(forKey:key) ?? "English"
        if lang=="English" {return Release.isEnglish(name)}
        return name.localizedCaseInsensitiveContains(lang)
    }
    fileprivate func openNative(){
        guard let source else{return}
        if engine.isPlaying {engine.pause()}
        controls.panel=nil
        native.open(source,position:controls.elapsed){[weak self] value in
            guard let self,value.isFinite,value>0,self.controls.duration>0 else{return}
            self.seek(min(1,value/Double(self.controls.duration)))
        }
    }
    private func enhancements(){
        let c=controls
        if c.asking {return}
        if let end=c.sleepUntil,end<=Date(){
            c.sleepUntil=nil
            c.party.leave()
            cancelNext()
            native.player?.pause()
            if engine.isPlaying {engine.pause()}
            restoreCursor()
        }
        if !finished && engine.state != .paused && (engine.state == .error || Date().timeIntervalSince(changed)>22) {
            library?.fallbackFrom(transferID,seconds:max(resumeSeconds,max(lastPlayed,c.elapsed)))
        }
        if !choseSub && engine.isPlaying {
            let language=settings.captions ?? UserDefaults.standard.string(forKey:"subtitleLanguage") ?? "English"
            if language=="Off" {engine.currentVideoSubTitleIndex = -1;choseSub=true}
            else if language != "Source default" {
                for (name,id) in zip(engine.videoSubTitlesNames,engine.videoSubTitlesIndexes) {
                    if let number=id as? NSNumber,number.intValue>=0,matchesTrack(String(describing:name),key:"subtitleLanguage"){
                        engine.currentVideoSubTitleIndex=number.int32Value
                        applySubtitleSize()
                        choseSub=true;break
                    }
                }
            }
        }
        let title=currentPoint?.title ?? "Pixel"
        keys.publish(title,c.elapsed,c.duration,c.playing ? c.speed:0)
        guard !finished,c.playing,c.elapsed != previousSecond else{return}
        previousSecond=c.elapsed
        if !didRemember,c.elapsed>=3,let film=currentPoint?.film {Shelf.shared.remember(film);didRemember=true}
        if library?.stream?.id==transferID {
            readAheadMB(Int32(Preferences.buffer(speed:c.stats.value("down"),length:fileSize,duration:c.duration)))
        }
        c.chapterEnd=nil
        detector.sample(engine,time:c.elapsed,duration:c.duration)
        if detector.skipUntil>c.elapsed {
            c.chapterEnd=detector.skipUntil;c.chapterName=c.elapsed<240 ? "intro":"credits"
        }
        if let chapters=engine.chapterDescriptions(ofTitle:-1) as? [[String:Any]] {
            for chapter in chapters {
                guard let name=chapter[VLCChapterDescriptionName] as? String,
                      let start=chapter[VLCChapterDescriptionTimeOffset] as? NSNumber,
                      let length=chapter[VLCChapterDescriptionDuration] as? NSNumber,
                      name.range(of:"(?i)^(intro|opening|end credits|credits|outro|closing)( |$)",options:.regularExpression) != nil else{continue}
                let end=(start.intValue+length.intValue)/1000
                if start.intValue/1000<=c.elapsed && end>c.elapsed && end<=c.duration {
                    c.chapterName=name;c.chapterEnd=end
                }
            }
        }
        library?.beginCache(transferID,index:fileIndex)
        if Preferences.prefetch,preloading==nil,
           let point=currentPoint,let episode=point.episode,point.film?.type != "movie" {
            presentEpisodes()
            let rows=c.rows.filter{!$0.active && $0.available}
            preloading=Task { @MainActor [weak self] in
                let choice=await MoviePlayer.nextEpisode(point,episode,rows)
                guard !Task.isCancelled else{return}
                self?.prepared=choice
                if case .stream(let request,_)=choice,let self {
                    self.library?.prepareNext(request,from:self.transferID)
                }
                if case .local(let row)=choice,let stats=self?.library?.snapshots[row.job.id],let index=stats.media[row.path]?.first {
                    if let self,row.job.id==self.transferID {
                        var request=row.job
                        request.fileIndex=index
                        self.library?.prepareNext(request,from:self.transferID)
                    }
                }
            }
        }
    }
}

extension MoviePlayer {
    var partySnapshot:PartyState? {
        guard controls.duration>0,started,!finished else{return nil}
        return PartyState(seconds:max(0,Double(engine.time.intValue)/1000),duration:controls.duration,playing:engine.isPlaying,rate:controls.speed)
    }
    func applyParty(_ state:PartyState)->String {
        guard let local=partySnapshot else{return "Waiting for video…"}
        guard let target=state.target(localDuration:local.duration) else{return "Different duration or stale host"}
        if abs(local.rate-state.rate)>0.01 {setRate(state.rate)}
        if abs(target-local.seconds)>(state.playing ? 1.4:0.5) {
            guard engine.isSeekable else{return "Waiting for seekable video"}
            seek(min(1,target/Double(local.duration)))
        }
        if state.playing && engine.state == .paused {engine.play()}
        if !state.playing && engine.isPlaying {engine.pause()}
        return "Following host"
    }
    func miniPlayer() {
        if Playback.shared.docked {dock(false);return}
        guard let window=view.window,!window.styleMask.contains(.fullScreen) else{return}
        controls.panel=nil
        controls.reveal()
        if let frame=originalFrame {
            window.level = .normal
            window.contentMinSize=originalMinimum
            window.setFrame(frame,display:true)
            controls.mini=false
            originalFrame=nil
        } else {
            originalFrame=window.frame
            originalMinimum=window.contentMinSize
            controls.mini=true
            window.level = .floating
            window.contentMinSize=NSSize(width:340,height:200)
            window.setContentSize(NSSize(width:440,height:248))
            if let screen=window.screen {
                let edge=screen.visibleFrame
                window.setFrameOrigin(NSPoint(x:edge.maxX-window.frame.width-18,y:edge.minY+18))
            }
        }
    }
    fileprivate func alignText() {
        guard let window=view.window,!cues.isEmpty else{return}
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.init(filenameExtension:"srt") ?? .plainText]
        panel.message="Choose a correctly timed SRT with matching dialogue."
        panel.beginSheetModal(for:window){[weak self] result in
            guard let self,result == .OK,let url=panel.url else{return}
            guard let data=try? Data(contentsOf:url),let reference=try? Cue.parse(data),
                  let offset=Cue.offset(self.cues,reference) else {
                self.controls.notice="No consistent match. Timing unchanged."
                return
            }
            self.delay(audio:false,step:offset-self.controls.subDelay)
            self.controls.notice="Aligned to reference · "+String(format:"%+.1f s",Double(offset)/10)
        }
    }
}
extension Cue {
    static func offset(_ source:[Cue],_ reference:[Cue])->Int? {
        func unique(_ rows:[Cue])->[String:Int] {
            var result=[String:Int]()
            for cue in rows {
                let line=cue.text.lowercased().filter{$0.isLetter || $0.isNumber}
                if line.count>=8 {result[line] = result[line]==nil ? cue.start : -1}
            }
            return result
        }
        let targets=unique(reference)
        var offsets=[Int]()
        for (line,start) in unique(source) where start>=0 {
            if let target=targets[line],target>=0 {offsets.append(target-start)}
        }
        guard offsets.count>=4 else{return nil}
        offsets.sort()
        let median=offsets[offsets.count/2]
        guard abs(median)<=30000,offsets.filter({abs($0-median)<=350}).count*4>=offsets.count*3 else{return nil}
        return Int((Double(median)/100).rounded())
    }
}
