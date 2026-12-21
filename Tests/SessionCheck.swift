import Foundation
@main struct SessionCheck {
    static func main() throws {
        precondition(storage.lastPathComponent=="session-library")
        let lib=Library()
        precondition(lib.jobs.isEmpty)
        let request=Transfer(source:CommandLine.arguments[1],folder:"unused",fileIndex:1)
        lib.watch(request)
        guard let session=lib.stream else{fatalError("Could not start")}
        let limit=Date().addingTimeInterval(15)
        while Date()<limit && lib.snapshots[session.id]?.primary==nil {
            lib.refresh(session)
            RunLoop.main.run(until:Date().addingTimeInterval(0.1))
        }
        let path=session.folder
        precondition(FileManager.default.fileExists(atPath:path))
        precondition(lib.snapshots[session.id]?.primary != nil)
        lib.stopStream()
        shutdownEngine()
        precondition(!FileManager.default.fileExists(atPath:path) && lib.stream==nil && lib.jobs.isEmpty && lib.snapshots.isEmpty)
        precondition(!FileManager.default.fileExists(atPath:session.resume.path))
        print("Temporary session removed, no saved transfer.")
    }
}
