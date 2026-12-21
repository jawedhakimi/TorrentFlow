import Foundation
import AVFoundation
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
        var player:AVPlayer?
        try Playback.shared.start(id:"watch-test",index:Int32(values[0]),length:values[1],ext:"mp4",ready:{url in
            player=AVPlayer(url:url)
            player?.automaticallyWaitsToMinimizeStalling=false
            player?.playImmediately(atRate:1)
        },fail:{fatalError($0)})
        while (player?.currentTime().seconds ?? 0)<0.3 && Date()<timeout {
            RunLoop.main.run(until:Date().addingTimeInterval(0.1))
            if let error=player?.currentItem?.error {print(error);break}
        }
        let result=Stats(data:pollTask("watch-test"))
        print("AVPlayer time",player?.currentTime().seconds ?? 0,"at",result.progress)
        precondition((player?.currentTime().seconds ?? 0)>=0.3 && !result.complete && result.progress>0)
        player?.pause()
        Playback.shared.stop()
        shutdownEngine()
    }
}
