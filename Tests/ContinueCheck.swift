import AppKit
import SwiftUI
import VLCKit
@main struct ContinueCheck {
    static func main() throws {
        setbuf(stdout,nil)
        let app=NSApplication.shared
        app.setActivationPolicy(.regular)
        app.activate(ignoringOtherApps:true)
        app.finishLaunching()
        let lib=Library()
        let playback=Playback.shared
        precondition(storage.lastPathComponent=="session-library")
        let host=NSHostingController(rootView:PlaybackSurface {NavigationSplitView {Text("Sidebar")} detail:{Text("Dashboard").navigationTitle("Pixel")}})
        let window=NSWindow(contentViewController:host)
        window.makeKeyAndOrderFront(nil)
        func player()->MoviePlayer? {
            guard let current=playback.player,current.view.window === window else{return nil}
            return current
        }
        func wait(_ seconds:Double,_ done:()->Bool){
            let limit=Date().addingTimeInterval(seconds)
            var tick=Date()
            while Date()<limit && !done(){
                if let event=app.nextEvent(matching:.any,until:Date().addingTimeInterval(0.03),inMode:.default,dequeue:true){app.sendEvent(event)}
                app.updateWindows()
                if Date()>tick {lib.tick();tick=Date().addingTimeInterval(0.25)}
            }
            if !done(){
                print(lib.stream.flatMap{lib.snapshots[$0.id]?.data} as Any)
                print("Timeout",lib.message as Any,player()?.engine.state.rawValue as Any,player()?.engine.time.intValue as Any,player()?.countdown as Any)
                fatalError("Timed out waiting for playback")
            }
        }
        let job=Transfer(source:CommandLine.arguments[1],folder:FileManager.default.currentDirectoryPath+"/out",fileIndex:1)
        lib.watch(job)
        wait(30){(player()?.engine.time.intValue ?? 0)>5500}
        let embedded=player()!
        embedded.dock(true)
        wait(4){playback.docked && embedded.view.bounds.width<450}
        embedded.dock(false)
        wait(4){!playback.docked && embedded.view.bounds.width>600}
        print("Picture in picture and full player share the dashboard")
        let original=window.frame
        embedded.miniPlayer()
        wait(4){window.level == .floating && embedded.view.bounds.width<500 && embedded.view.bounds.width>300}
        embedded.miniPlayer()
        wait(4){window.level == .normal && window.frame.size==original.size && embedded.view.bounds.width>600}
        print("Embedded mini player resized and restored")
        let second=Int(CommandLine.arguments[2])!
        let cache=lib.stream!.folder
        var adjacent=job
        adjacent.fileIndex=second
        lib.prepareNext(adjacent,from:lib.stream!.id)
        wait(15){lib.snapshots[lib.stream!.id]?.files.count==2}
        print("Same-pack next episode selected")
        wait(15){lib.snapshots[lib.stream!.id]?.complete==true}
        let previews=TimelineFrames()
        let url=embedded.engine.media!.url!
        previews.request(url,seconds:3,duration:22)
        wait(10){previews.image != nil}
        let cachedFrame=previews.image
        previews.leave()
        precondition(previews.image==nil)
        previews.request(url,seconds:3,duration:22)
        precondition(previews.image===cachedFrame && embedded.engine.isPlaying)
        previews.request(url,seconds:4,duration:22)
        precondition(previews.approximate && previews.image===cachedFrame)
        previews.request(url,seconds:12,duration:22)
        precondition(!previews.approximate && previews.image==nil)
        wait(10){previews.image != nil && !previews.approximate}
        precondition(previews.image !== cachedFrame && embedded.engine.isPlaying)
        print("Timeline frame reused nearby and replaced after a jump during playback")
        playback.stop()
        lib.stopStream()
        precondition(FileManager.default.fileExists(atPath:cache))
        let first=ViewingHistory().items.first!
        print("Saved",first.seconds,first.index,first.episode as Any)
        precondition(first.seconds>=5 && first.magnet==job.source && first.episode=="1:1")
        UserDefaults.standard.set(true,forKey:"askResume")
        lib.resumeVideo(first)
        wait(10){player()?.isAwaitingResume==true}
        player()!.confirmResume(true)
        UserDefaults.standard.removeObject(forKey:"askResume")
        wait(15){(player()?.engine.time.intValue ?? 0)>1000}
        wait(3){(player()?.engine.time.intValue ?? 0)>=first.seconds*1000}
        precondition(lib.stream?.folder==cache)
        print("Full stream cached and reused",player()!.engine.time.intValue)
        let other=Transfer(source:CommandLine.arguments[3],folder:"",fileIndex:0)
        lib.prepareNext(other,from:lib.stream!.id)
        let warm=lib.upcoming!
        wait(20){lib.snapshots[warm.id]?.complete==true}
        lib.finishedCache(lib.stream!.id)
        lib.watch(other)
        precondition(lib.stream?.id==warm.id)
        lib.finishedCache(warm.id)
        precondition(!FileManager.default.fileExists(atPath:warm.folder))
        print("Separate next episode downloaded and promoted")
        precondition(!FileManager.default.fileExists(atPath:cache))
        playback.stop()
        lib.stopStream()
        var pack=job
        pack.fileIndex=nil
        print("Episode file indices",1,second)
        pack.pack=[1,second]
        precondition(lib.add(pack))
        wait(30){lib.snapshots[pack.id]?.complete==true}
        print("Pack files",lib.snapshots[pack.id]!.files)
        lib.resumeVideo(first)
        wait(8){(player()?.engine.time.intValue ?? 0)>=first.seconds*1000}
        print("Saved resume",player()!.engine.time.intValue)
        wait(30){(player()?.countdown ?? 0)>0}
        let current=player()!
        print("Countdown",current.countdown)
        precondition(ViewingHistory().items.isEmpty)
        current.cancelNext()
        let until=Date().addingTimeInterval(11)
        wait(12){Date()>until}
        precondition(player()===current && current.countdown==0)
        print("Cancelled")
        playback.stop()
        print("Pack files",lib.snapshots[pack.id]!.files)
        lib.resumeVideo(first)
        wait(8){(player()?.engine.time.intValue ?? 0)>500}
        wait(30){(player()?.countdown ?? 0)>0}
        wait(17){player()?.fileIndex==Int32(second) && (player()?.engine.time.intValue ?? 0)>500}
        print("Next episode playing")
        playback.stop()
        lib.resumeVideo(first)
        wait(10){player()?.fileIndex==1 && (player()?.engine.time.intValue ?? 0)>500}
        ViewingHistory.shared.clear()
        player()!.skipEpisode()
        wait(10){player()?.fileIndex==Int32(second) && (player()?.engine.time.intValue ?? 0)>500}
        let saved=ViewingHistory()
        precondition(saved.status(first.historyKey)?.completed==true)
        precondition(!saved.items.contains{$0.id==first.id})
        player()!.skipEpisode()
        let deadline=Date().addingTimeInterval(1)
        wait(3){Date()>deadline}
        precondition(player()?.fileIndex==Int32(second))
        precondition(ViewingHistory().progress.values.filter{$0.completed}.count==1)
        print("Manual skip, persisted completion and final episode checks passed")
        player()!.skipEpisode(previous:true)
        wait(10){player()?.fileIndex==1 && (player()?.engine.time.intValue ?? 0)>500}
        precondition(ViewingHistory().progress.values.filter{$0.completed}.count==1)
        precondition(ViewingHistory().items.contains{$0.episode=="1:2"})
        let previous=player()!
        playback.returnToLibrary()
        wait(3){previous.view.window==nil}
        precondition(playback.player==nil && window.isVisible && window.contentViewController===host)
        print("Previous episode, partial progress and single-window return passed")
        shutdownEngine()
    }
}
