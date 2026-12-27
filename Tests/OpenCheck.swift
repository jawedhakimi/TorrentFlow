import Foundation
@main struct OpenCheck {
    static func main() async throws {
        precondition(storage.lastPathComponent=="session-library")
        try FileManager.default.createDirectory(at:storage,withIntermediateDirectories:true)
        let movies=try await OpenLibrary.archive("The General",series:false)
        let television=try await OpenLibrary.archive("Lucy",series:true)
        guard let movie=movies.first(where:{$0.id=="ia-TheGeneral"}),!television.isEmpty else{fatalError("Catalog missing")}
        for film in [movie]+OpenLibrary.local("") {
            let sources=try await OpenLibrary.releases(film)
            guard !sources.isEmpty,sources.allSatisfy({$0.fileIdx != nil && $0.magnet != nil}) else{fatalError(film.name)}
            print(film.name,sources.count)
        }
        for item in television.prefix(6){
            if let result=try? await OpenLibrary.releases(item),!result.isEmpty {print(item.name,result.count);return}
        }
        throw URLError(.resourceUnavailable)
    }
}
