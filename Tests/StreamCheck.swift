import Foundation
import AppKit
import VLCKit
@main struct StreamCheck {
    static func main() throws {
        bandwidth(0,0)
        let dest=FileManager.default.currentDirectoryPath+"/out"
        let err=startPack("watch-test",CommandLine.arguments[1],dest,"missing",false,[1],true)
        precondition(err.isEmpty,err)
        controlTask("watch-test",false,512000,0,true)
        let timeout=Date().addingTimeInterval(35)
        while pollTask("watch-test")["files"] as? [String] == [] && Date()<timeout {Thread.sleep(forTimeInterval:0.1)}
        let s=Stats(data:pollTask("watch-test"))
        guard let file=s.primary,let values=s.media[file] else{fatalError("No media")}
        setbuf(stdout,nil)
        let app=NSApplication.shared
        app.setActivationPolicy(.regular)
        app.finishLaunching()
        app.activate(ignoringOtherApps:true)
        let controller=MoviePlayer()
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:800,height:450),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.contentViewController=controller
        window.setContentSize(NSSize(width:800,height:450))
        window.makeKeyAndOrderFront(nil)
        let ext=URL(filePath:file).pathExtension
        try Playback.shared.start(id:"watch-test",index:Int32(values[0]),length:values[1],ext:ext,ready:{url in
            controller.transferID="watch-test"
            controller.fileIndex=Int32(values[0])
            controller.fileSize=values[1]
            controller.open(url)
        },fail:{fatalError($0)})
        let engine=controller.engine
        while engine.time.intValue<500 && Date()<timeout {
            RunLoop.main.run(until:Date().addingTimeInterval(0.1))
            if engine.state == .error {break}
        }
        let result=Stats(data:pollTask("watch-test"))
        print(ext,"player time",engine.time.intValue,"ms at",result.progress,"size",engine.videoSize)
        precondition(engine.time.intValue>=500 && engine.videoSize.width>0 && !result.complete && result.progress>0)
        func settle(_ seconds:Double=0.4) {
            let deadline=Date().addingTimeInterval(seconds)
            while Date()<deadline {
                if let event=app.nextEvent(matching:.any,until:Date().addingTimeInterval(0.03),inMode:.default,dequeue:true){
                    app.sendEvent(event)
                }
                app.updateWindows()
            }
            controller.view.layoutSubtreeIfNeeded()
        }
        settle(0.7)
        precondition(controller.keepingDisplayAwake)
        if ProcessInfo.processInfo.environment["FLOW_CURSOR_TEST"]=="1" {
            let mouse=NSEvent.mouseLocation
            window.setFrameOrigin(NSPoint(x:mouse.x-400,y:mouse.y-225))
            settle(4.5)
            print("Cursor idle",controller.cursorHidden,window.isKeyWindow,window.mouseLocationOutsideOfEventStream)
            precondition(controller.cursorHidden)
            if let move=NSEvent.mouseEvent(with:.mouseMoved,location:window.mouseLocationOutsideOfEventStream,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:0,pressure:0){
                app.sendEvent(move)
            }
            settle(0.2)
            precondition(!controller.cursorHidden)
            print("Cursor restored")
        }
        let direct=ProcessInfo.processInfo.environment["FLOW_DIRECT_KEYS"]=="1"
        func press(_ key:String,_ code:UInt16) {
            let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,characters:key,charactersIgnoringModifiers:key,isARepeat:false,keyCode:code)!
            if direct {precondition(controller.handleShortcut(event))}
            else {app.sendEvent(event)}
        }
        if !direct && !window.isKeyWindow {
            app.activate(ignoringOtherApps:true)
            window.makeKeyAndOrderFront(nil)
            settle(0.5)
        }
        precondition(direct || window.isKeyWindow,"Keyboard test requires a focused player")
        press("m",46)
        precondition(engine.audio?.isMuted==true)
        press("m",46)
        press("\u{f701}",125)
        precondition(engine.audio?.volume==85)
        press("\u{f700}",126)
        precondition(engine.audio?.volume==90)
        press("]",30)
        settle(0.25)
        precondition(abs(engine.rate-1.25)<0.01)
        press("0",29)
        print("Mute, volume and speed keys passed")
        press(" ",49)
        settle(1)
        precondition(!controller.keepingDisplayAwake)
        press(" ",49)
        settle(1)
        precondition(controller.keepingDisplayAwake)
        let pack=Stats(data:["complete":true,"files":["Show/E1.mp4","Show/E2.mp4"],"video":["Show/E1.mp4":[1,500],"Show/E2.mp4":[2,800]]])
        let job=Transfer(source:"",folder:dest)
        precondition(pack.downloadURL(job)?.path==dest+"/Show/E2.mp4")
        precondition(pack.downloadURL(job,index:1)?.path==dest+"/Show/E1.mp4")
        precondition(result.downloadURL(job)==nil)
        print("Display activity and episode paths passed")
        window.setContentSize(NSSize(width:700,height:540))
        settle()
        let normal=controller.videoFrame
        press("z",6)
        settle()
        let filled=controller.videoFrame
        print("Fit",normal,"Fill",filled)
        precondition(filled.width>normal.width && filled.minX<0)
        press("z",6)
        settle()
        precondition(controller.videoFrame==normal)
        window.setContentSize(NSSize(width:960,height:540))
        settle()
        precondition(controller.videoFrame.width>normal.width)
        if ProcessInfo.processInfo.environment["FLOW_FULLSCREEN_TEST"]=="1" {
            press("f",3)
            settle(3)
            let expanded=controller.isFullScreen && window.styleMask.contains(.fullScreen)
            print("Fullscreen",window.styleMask.contains(.fullScreen),expanded,controller.videoFrame)
            if window.styleMask.contains(.fullScreen) {press("\u{1b}",53)}
            settle(3)
            print("Restored",!window.styleMask.contains(.fullScreen),!controller.isFullScreen,controller.videoFrame)
            precondition(expanded && !controller.isFullScreen && !window.styleMask.contains(.fullScreen))
        }
        let beforeMini=window.frame
        controller.miniPlayer()
        settle(0.3)
        precondition(window.level == .floating && window.frame.width<beforeMini.width)
        controller.miniPlayer()
        settle(0.3)
        precondition(window.level == .normal && window.frame.size==beforeMini.size)
        print("Floating player and restoration passed")
        Playback.shared.stop()
        controller.stop()
        precondition(!controller.keepingDisplayAwake)
        shutdownEngine()
    }
}
