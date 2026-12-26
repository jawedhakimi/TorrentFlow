import Foundation

@main struct ResourceCheck {
    static func main() async throws {
        let entries=try JSONDecoder().decode(Catalog.SearchManifest.self,from:Data(#"""
        {"catalogs":[
          {"id":"top","type":"movie","extraSupported":["search"]},
          {"id":"series-search","type":"series","extra":[{"name":"search","isRequired":true}]},
          {"id":"../bad","type":"movie","extraSupported":["search"]},
          {"id":"other","type":"series","extraSupported":["search"],"extraRequired":["genre"]}
        ]}
        """#.utf8))
        precondition(entries.catalogs.filter(\.searchable).map(\.id)==["top","series-search"])
        let shows=try await Catalog.tvMaze("The Office")
        precondition(shows.contains{$0.type=="series" && $0.id=="tt0386676"})
        print("TVmaze search passed")
        let films=try await Catalog.addonSearch(Catalog.base+"/manifest.json","Honey Don't",page:"Movies")
        precondition(films.contains{$0.id=="tt30645201"} && films.allSatisfy{$0.type=="movie"})
        print("Movie catalog search passed")
    }
}
