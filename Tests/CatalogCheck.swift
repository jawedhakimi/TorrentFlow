import Foundation
@main struct Check {
 static func main() async throws {
    for kind in ["movie","series"] {
        for query in ["","Nosferatu"] {
            let items=try await Catalog.listing(kind,query)
            print(kind,query,items.count)
        }
    }
    let episodes=try await Catalog.episodes("tt0052520")
    let sources=try await Catalog.releases(Catalog.standard,"movie","tt0013442")
    precondition(!episodes.isEmpty && !sources.isEmpty)
    print(episodes.count,sources.count)
 }
}
