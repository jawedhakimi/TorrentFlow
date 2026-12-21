import Foundation

struct Film: Codable, Identifiable, Equatable {
    let id, name, type: String
    let poster, background, description, releaseInfo, imdbRating: String?
    struct Trailer:Codable,Equatable {let ytId:String?}
    var trailerStreams:[Trailer]?
    var trailer:URL? {
        guard let id=trailerStreams?.compactMap({$0.ytId}).first(where:{$0.range(of:"^[A-Za-z0-9_-]{11}$",options:.regularExpression) != nil}) else{return nil}
        return URL(string:"https://www.youtube.com/watch?v="+id)
    }
    var trailerSearch:URL? {
        var url=URLComponents(string:"https://www.youtube.com/results")
        url?.queryItems=[URLQueryItem(name:"search_query",value:name+" "+(releaseInfo ?? "")+" official trailer")]
        return url?.url
    }
    let genres: [String]?
    var rating:String? {
        guard let imdbRating,let n=Double(imdbRating),n>0,n<=10 else{return nil}
        return "IMDb ★ "+imdbRating
    }
    var imdbURL:URL? {
        guard id.hasPrefix("tt"),id.count>2,id.dropFirst(2).allSatisfy({$0.isNumber}) else{return nil}
        return URL(string:"https://www.imdb.com/title/"+id+"/")
    }
    var summary: String {
        [releaseInfo, genres?.prefix(2).joined(separator:" · "), rating]
            .compactMap{$0}.filter{!$0.isEmpty}.joined(separator:"    ")
    }
}
struct Episode: Decodable, Identifiable {
    let season, number: Int
    let name:String?
    var id:String { "\(season):\(number)" }
    var label:String { "S\(season) E\(number)   "+(name ?? "") }
}
struct Release: Decodable {
    let name,title,infoHash:String?
    let fileIdx:Int?
    var quality:String { name?.components(separatedBy:"\n").last ?? "Other" }
    var magnet:String? {
        guard let hash=infoHash,hash.count==40,hash.allSatisfy({$0.isHexDigit}),
              (-1...100000).contains(fileIdx ?? -1) else{return nil}
        return "magnet:?xt=urn:btih:"+hash
    }
}
enum Catalog {
    static let base="https://v3-cinemeta.strem.io"
    static let standard="https://torrentio.strem.fun/manifest.json"
    static func fetch<T:Decodable>(_ path:String,as type:T.Type) async throws ->T {
        guard let url=URL(string:path),url.scheme=="https" else{throw URLError(.badURL)}
        let (data,response)=try await URLSession.shared.data(for:URLRequest(url:url,timeoutInterval:22))
        guard let http=response as? HTTPURLResponse,(200..<300).contains(http.statusCode) else{throw URLError(.badServerResponse)}
        try Task.checkCancellation()
        return try JSONDecoder().decode(T.self,from:data)
    }
    static func listing(_ type:String,_ search:String) async throws ->[Film] {
        struct Page:Decodable {let metas:[Film]}
        let q=search.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? ""
        let extra=q.isEmpty ? "" : "/search="+q
        return try await fetch(base+"/catalog/"+type+"/top"+extra+".json",as:Page.self).metas
    }
    static func details(_ film:Film) async throws ->Film {
        struct Item:Decodable {let meta:Film}
        return try await fetch(base+"/meta/"+film.type+"/"+film.id+".json",as:Item.self).meta
    }
    static func episodes(_ id:String) async throws ->[Episode] {
        struct Details:Decodable {struct Meta:Decodable{let videos:[Episode]?};let meta:Meta}
        return try await fetch(base+"/meta/series/"+id+".json",as:Details.self).meta.videos ?? []
    }
    static func releases(_ manifest:String,_ type:String,_ id:String) async throws ->[Release] {
        struct Result:Decodable {let streams:[Release]}
        guard manifest.hasSuffix("/manifest.json"),let url=URL(string:manifest),url.host != nil,url.scheme=="https" else{throw URLError(.badURL)}
        let path=String(manifest.dropLast("manifest.json".count))+"stream/"+type+"/"+id+".json"
        return try await fetch(path,as:Result.self).streams.filter{$0.magnet != nil}
    }
}
