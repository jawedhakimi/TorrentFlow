import Foundation
@main struct SessionCheck {
    static func main() throws {
        precondition(storage.lastPathComponent=="session-library")
        let lib=Library()
        precondition(lib.jobs.isEmpty)
        let request=Transfer(source:CommandLine.arguments[1],folder:"unused",fileIndex:1)
        let stalled=Transfer(source:"magnet:?xt=urn:btih:1111111111111111111111111111111111111111",folder:"unused")
        lib.watch(stalled,alternates:[Alternate(source:request.source,index:1,name:"Local fixture")])
        guard let original=lib.stream else{fatalError("Missing initial stream")}
        lib.fallbackFrom(original.id,seconds:7)
        precondition(lib.pendingPosition==7 && lib.stream?.source==request.source && lib.alternatives.isEmpty)
        precondition(!FileManager.default.fileExists(atPath:original.folder))
        print("Source replacement retained the playback position and removed the old cache")
        guard let session=lib.stream else{fatalError("Could not start")}
        let limit=Date().addingTimeInterval(15)
        while Date()<limit && lib.snapshots[session.id]?.primary==nil {
            lib.refresh(session)
            RunLoop.main.run(until:Date().addingTimeInterval(0.1))
        }
        let path=session.folder
        precondition(FileManager.default.fileExists(atPath:path))
        precondition(lib.snapshots[session.id]?.primary != nil)
        if ProcessInfo.processInfo.environment["FLOW_KEEP_TEST"] != nil {
            while Date()<limit && videoChunk(session.id,1,0,1)?.isEmpty == true {
                Thread.sleep(forTimeInterval:0.1)
            }
            precondition(videoChunk(session.id,1,0,1)?.count==1)
            lib.keep(session.id,index:1,folder:URL(filePath:FileManager.default.currentDirectoryPath+"/out"))
            while Date()<limit && lib.saving != nil {
                lib.finishMove()
                Thread.sleep(forTimeInterval:0.1)
            }
            precondition(lib.jobs.count==1 && lib.stream==nil,lib.saveError)
            while Date()<limit && lib.snapshots[session.id]?.complete != true {
                lib.refresh(lib.jobs[0])
                Thread.sleep(forTimeInterval:0.1)
            }
            precondition(lib.snapshots[session.id]?.complete==true)
            lib.save(true)
            shutdownEngine()
            print("Temporary stream converted to a saved download.")
            return
        }
        lib.stopStream()
        shutdownEngine()
        precondition(!FileManager.default.fileExists(atPath:path) && lib.stream==nil && lib.jobs.isEmpty && lib.snapshots.isEmpty)
        precondition(!FileManager.default.fileExists(atPath:session.resume.path))
        print("Temporary session removed, no saved transfer.")
    }
}
