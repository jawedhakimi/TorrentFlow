import Foundation

@main struct SortCheck {
    static func main() throws {
        let data=Data(#"""
        [
          {"id":"a","name":"First","type":"series","releaseInfo":"2016–2020","imdbRating":"8.4"},
          {"id":"b","name":"Unknown","type":"movie","releaseInfo":"TBA","imdbRating":"0"},
          {"id":"c","name":"Third","type":"movie","releaseInfo":"2024","imdbRating":"10"},
          {"id":"d","name":"Fourth","type":"movie","releaseInfo":"1998","imdbRating":"8.4"}
        ]
        """#.utf8)
        let movies=try JSONDecoder().decode([Film].self,from:data)
        precondition(CatalogOrder.standard.sorted(movies)==movies)
        precondition(CatalogOrder.newest.sorted(movies).map(\.id)==["c","a","d","b"])
        precondition(CatalogOrder.oldest.sorted(movies).map(\.id)==["d","a","c","b"])
        precondition(CatalogOrder.highest.sorted(movies).map(\.id)==["c","a","d","b"])
        precondition(CatalogOrder.lowest.sorted(movies).map(\.id)==["a","d","c","b"])
        print("Year and IMDb sorting passed")
    }
}
