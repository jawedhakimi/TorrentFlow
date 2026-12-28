import Foundation
import zlib

@main struct SortCheck {
    static func main() async throws {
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
        var releases=movies
        releases[0].released="2025-01-03T00:00:00.000Z"
        releases[1].released="2025-01-05T00:00:00.000Z"
        releases[2].released="2025-01-04T00:00:00.000Z"
        let now=try Date("2025-01-04T12:00:00Z",strategy:.iso8601)
        precondition(Catalog.newest(releases+releases,now:now).map(\.id)==["c","a"])

        let file=URL.temporaryDirectory.appending(path:UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:file)}
        let stream=gzopen(file.path,"wb")!
        gzputs(stream,"tconst\taverageRating\tnumVotes\ntt38973703\t7.5\t26073\n")
        gzclose(stream)
        let json=#"{"id":"tt38973703","name":"Proxies","type":"movie","imdbRating":""}"#
        var film=try JSONDecoder().decode(Film.self,from:Data(json.utf8))
        let ratings=IMDbRatings(file:file)
        let filled=await ratings.filling(film)
        precondition(filled.rating=="IMDb ★ 7.5")
        film.imdbRating="7.6"
        let unchanged=await ratings.filling(film)
        precondition(unchanged==film)
        print("Release rows, IMDb fallback and sorting passed")
    }
}
