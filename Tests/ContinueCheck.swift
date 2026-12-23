import AppKit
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
        func player()->MoviePlayer? {
            app.windows.compactMap{$0.contentViewController as? MoviePlayer}.first{$0.view.window?.isVisible==true}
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
                print("Timeout",lib.message as Any,player()?.engine.state.rawValue as Any,player()?.engine.time.intValue as Any,player()?.countdown as Any)
                fatalError("Timed out waiting for playback")
            }
        }
        let job=Transfer(source:CommandLine.arguments[1],folder:FileManager.default.currentDirectoryPath+"/out",fileIndex:1)
        lib.watch(job)
        wait(30){(player()?.engine.time.intValue ?? 0)>5500}
        playback.stop()
        lib.stopStream()
        let first=ViewingHistory().items.first!
        print("Saved",first.seconds,first.index,first.episode as Any)
        precondition(first.seconds>=5 && first.magnet==job.source && first.episode=="1:1")
        lib.resumeVideo(first)
        wait(15){(player()?.engine.time.intValue ?? 0)>1000}
        wait(3){(player()?.engine.time.intValue ?? 0)>=first.seconds*1000}
        print("Temporary resume",player()!.engine.time.intValue)
        playback.stop()
        lib.stopStream()
        var pack=job
        pack.fileIndex=nil
        let second=Int(CommandLine.arguments[2])!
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
        shutdownEngine()
    }
}
