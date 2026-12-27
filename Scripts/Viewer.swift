import AppKit
import AVKit

// Launch Services grants read-only access to the document passed by Pixel.
final class Viewer:NSObject,NSApplicationDelegate,NSWindowDelegate {
    private var window:NSWindow?
    private let view=AVPlayerView()
    func application(_ application:NSApplication,open urls:[URL]){
        guard let url=urls.first,url.isFileURL,["mp4","m4v","mov"].contains(url.pathExtension.lowercased()) else{
            application.terminate(nil);return
        }
        let panel=window ?? NSWindow(contentRect:NSRect(x:0,y:0,width:960,height:540),
            styleMask:[.titled,.resizable,.closable,.miniaturizable],backing:.buffered,defer:false)
        if window==nil {panel.center()}
        window=panel
        panel.delegate=self
        panel.isReleasedWhenClosed=false
        panel.contentView=view
        panel.title="Pixel Viewer · "+url.lastPathComponent
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton=true
        view.player=AVPlayer(url:url)
        panel.makeKeyAndOrderFront(nil)
        application.activate()
        view.player?.play()
    }
    func windowWillClose(_ notification:Notification){view.player?.pause();NSApp.terminate(nil)}
}
let app=NSApplication.shared
let viewer=Viewer()
app.delegate=viewer
app.setActivationPolicy(.regular)
app.run()
