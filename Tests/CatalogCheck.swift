import Foundation
@main struct Check {
 static func main() async throws {
    for kind in ["movie","series"] {
        let genre=kind=="movie" ? "Action":"Drama"
        for filter in ["",genre] {
            let first=try await Catalog.listing(kind,"",genre:filter)
            let next=try await Catalog.listing(kind,"",genre:filter,skip:first.count)
            precondition(!first.isEmpty && next.contains{item in !first.contains{$0.id==item.id}})
            if !filter.isEmpty {precondition(next.contains{$0.genres?.contains(filter)==true})}
            print(kind,filter,first.count,next.count)
        }
        for query in ["","Nosferatu"] {
            let items=try await Catalog.listing(kind,query)
            print(kind,query,items.count)
            if let film=items.first {
                let full=try await Catalog.details(film)
                print(full.name,full.summary,full.imdbURL as Any)
                precondition(film.id==full.id && full.imdbURL != nil)
            }
        }
    }
    let episodes=try await Catalog.episodes("tt0052520")
    let film=try await Catalog.listing("movie","Nosferatu")[0]
    let full=try await Catalog.details(film)
    precondition(full.trailer != nil)
    print("Trailer",full.trailer!)
    let sources=try await Catalog.releases(Catalog.standard,"movie","tt0013442")
    precondition(!episodes.isEmpty && !sources.isEmpty)
    print(episodes.count,sources.count)
 }
}
