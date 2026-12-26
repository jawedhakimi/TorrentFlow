import Foundation

struct Film: Codable, Identifiable, Equatable {
    let id, name, type: String
    let poster, background, description, releaseInfo, imdbRating: String?
    struct Trailer:Codable,Equatable {let ytId:String?}
    var cast, director: [String]?
    var runtime: String?
    var country,language,released:String?
    struct Popularities:Codable,Equatable {let stremio:Double?}
    var popularities:Popularities?
    var popularity:Double {popularities?.stremio ?? 0}
    var trailerStreams:[Trailer]?
    var trailer:URL? {
        guard let id=trailerStreams?.compactMap({$0.ytId}).first(where:{$0.range(of:"^[A-Za-z0-9_-]{11}$",options:.regularExpression) != nil}) else{return nil}
        return URL(string:"https://www.youtube-nocookie.com/embed/"+id+"?autoplay=1&playsinline=1&fs=0&rel=0")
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
    var thumbnail:String?
    var released:String?
    var id:String { "\(season):\(number)" }
    var label:String { "S\(season) E\(number)   "+(name ?? "") }
}
struct Release: Decodable {
    var name,title,infoHash:String?
    let fileIdx:Int?
    struct Hints:Decodable {let videoSize:Double?}
    var provider:String?
    var description:String?
    var seeders:Int?
    var behaviorHints:Hints?
    private(set) var rank:SourceRank?
    enum CodingKeys:String,CodingKey {case name,title,description,infoHash,fileIdx,seeders,behaviorHints}

    static func ranked(_ items:[Release])->[Release] {
        let wanted=UserDefaults.standard.string(forKey:"quality") ?? "Auto"
        return items.compactMap{ item -> Release? in
            guard item.magnet != nil else{return nil}
            var result=item
            if result.rank==nil {result.rank=SourceRank(item)}
            return result
        }.sorted{ left,right in
            guard let a=left.rank,let b=right.rank else{return false}
            if a.recommended != b.recommended {return a.recommended}
            if (a.resolution==wanted) != (b.resolution==wanted) {return a.resolution==wanted}
            if (a.seeds==0) != (b.seeds==0) {return b.seeds==0}
            return a.score>b.score
        }
    }
    static func isEnglish(_ text:String)->Bool {
        text.range(of:"(?i)(?:^|[^a-z0-9])(?:english|eng|en)(?:$|[^a-z0-9])|🇬🇧|🇺🇸|🇦🇺|🇳🇿",options:.regularExpression) != nil
    }
    var english:Bool {Self.isEnglish((title ?? "")+" "+(name ?? ""))}
    func matches(englishOnly:Bool,quality:String,filter:String)->Bool {
        (!englishOnly || english) && (quality=="All" || self.quality==quality) &&
        (filter.isEmpty || (title ?? "").localizedCaseInsensitiveContains(filter))
    }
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
    static let genres = ["Action","Adventure","Animation","Biography","Comedy","Crime","Documentary","Drama","Family","Fantasy","History","Horror","Mystery","Romance","Sci-Fi","Sport","Thriller","War","Western"]
    static let seriesGenres = ["Reality-TV","Talk-Show","Game-Show"]
    static func listing(_ type:String,_ search:String,genre:String="",skip:Int=0) async throws ->[Film] {
        struct Page:Decodable {let metas:[Film]}
        let q=search.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? ""
        var params=[String]()
        if !q.isEmpty {params.append("search="+q)}
        else if !genre.isEmpty {
            params.append("genre="+(genre.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? ""))
        }
        if skip>0 {params.append("skip="+String(skip))}
        let extra=params.isEmpty ? "" : "/"+params.joined(separator:"&")
        return try await fetch(base+"/catalog/"+type+"/top"+extra+".json",as:Page.self).metas
    }
    static func tvMaze(_ term:String) async throws ->[Film] {
        struct Hit:Decodable {
            struct Show:Decodable {
                struct External:Decodable {let imdb:String?}
                struct Image:Decodable {let medium:String?}
                let name:String
                let premiered,language:String?
                let genres:[String]?
                let externals:External?
                let image:Image?
            }
            let show:Show
        }
        let query=term.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? ""
        let hits=try await fetch("https://api.tvmaze.com/search/shows?q="+query,as:[Hit].self)
        return hits.compactMap{hit in
            let show=hit.show
            guard let id=show.externals?.imdb,id.range(of:"^tt[0-9]+$",options:.regularExpression) != nil else{return nil}
            return Film(id:id,name:show.name,type:"series",poster:show.image?.medium,background:nil,
                        description:nil,releaseInfo:show.premiered.map{String($0.prefix(4))},imdbRating:nil,
                        language:show.language,genres:show.genres)
        }
    }

    struct SearchManifest:Decodable {
        struct Entry:Decodable {
            struct Parameter:Decodable {let name:String;let isRequired:Bool?}
            let type,id:String
            let extra:[Parameter]?
            let extraSupported,extraRequired:[String]?
            var searchable:Bool {
                guard ["movie","series"].contains(type),id.range(of:"^[A-Za-z0-9_.:-]+$",options:.regularExpression) != nil,
                      id != ".",id != ".." else{return false}
                let supported=(extra?.map(\.name) ?? [])+(extraSupported ?? [])
                let required=(extra?.filter{$0.isRequired==true}.map(\.name) ?? [])+(extraRequired ?? [])
                return supported.contains("search") && required.allSatisfy{$0=="search"}
            }
        }
        let catalogs:[Entry]
    }
    static func searchEntries(_ manifest:String) async throws ->[SearchManifest.Entry] {
        guard validManifest(manifest) else{throw URLError(.badURL)}
        let response=try await fetch(manifest,as:SearchManifest.self)
        return response.catalogs.filter(\.searchable)
    }
    static func addonSearch(_ manifest:String,_ term:String,page:String) async throws ->[Film] {
        struct Page:Decodable {
            struct Meta:Decodable {
                let id,name,poster,background,description,releaseInfo:String?
                let genres:[String]?
            }
            let metas:[Meta]
        }
        let entries=try await searchEntries(manifest)
        let query=term.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? ""
        let root=String(manifest.dropLast("manifest.json".count))
        var films=[Film](),success=false
        for kind in ["movie","series"] {
            if page=="Movies" && kind=="series" || page=="TV Shows" && kind=="movie" {continue}
            guard let entry=entries.first(where:{$0.type==kind}) else{continue}
            let path=root+"catalog/"+kind+"/"+entry.id+"/search="+query+".json"
            try Task.checkCancellation()
            guard let result=try? await fetch(path,as:Page.self) else{continue}
            success=true
            films+=result.metas.compactMap{item in
                guard let id=item.id,id.range(of:"^tt[0-9]+$",options:.regularExpression) != nil,let name=item.name else{return nil}
                return Film(id:id,name:name,type:kind,poster:item.poster,background:item.background,
                            description:item.description,releaseInfo:item.releaseInfo,imdbRating:nil,genres:item.genres)
            }
        }
        guard success else{throw URLError(.resourceUnavailable)}
        return films
    }
    static func details(_ film:Film) async throws ->Film {
        struct Item:Decodable {let meta:Film}
        return try await fetch(base+"/meta/"+film.type+"/"+film.id+".json",as:Item.self).meta
    }
    static func episodes(_ id:String) async throws ->[Episode] {
        struct Details:Decodable {struct Meta:Decodable{let videos:[Episode]?};let meta:Meta}
        return try await fetch(base+"/meta/series/"+id+".json",as:Details.self).meta.videos ?? []
    }
    static func exactFirst(_ rows:[Film],query:String)->[Film] {
        func key(_ value:String)->String {
            value.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX"))
                .filter{$0.isLetter || $0.isNumber}
        }
        let term=key(query)
        guard !term.isEmpty else{return rows}
        var first=[Film](),others=[Film]()
        for row in rows {
            if key(row.name)==term || row.id==term {first.append(row)}else{others.append(row)}
        }
        return first+others
    }

    static func validManifest(_ value:String)->Bool {
        guard let url=URLComponents(string:value),url.scheme=="https",let host=url.host,!host.isEmpty,
              url.user==nil,url.password==nil,url.query==nil,url.fragment==nil else{return false}
        return value.hasSuffix("/manifest.json")
    }
    static func providers(_ primary:String,_ additional:String)->[String] {
        var seen=Set<String>()
        return ([primary]+additional.components(separatedBy:.newlines)).filter{validManifest($0) && seen.insert($0).inserted}
    }
    static func merged(_ items:[Release])->[Release] {
        var seen=Set<String>()
        return Release.ranked(items).filter{
            seen.insert(($0.infoHash ?? "").lowercased()+":"+String($0.fileIdx ?? -1)).inserted
        }
    }
    static func releases(_ manifest:String,_ type:String,_ id:String) async throws ->[Release] {
        struct Result:Decodable {let streams:[Release]}
        let sources=providers(manifest,UserDefaults.standard.string(forKey:"extraManifests") ?? "")
        guard !sources.isEmpty else{throw URLError(.badURL)}
        return try await withThrowingTaskGroup(of:[Release]?.self){group in
            for source in sources {
                group.addTask {
                    let path=String(source.dropLast("manifest.json".count))+"stream/"+type+"/"+id+".json"
                    guard let page=try? await fetch(path,as:Result.self) else{return nil}
                    return page.streams.map{item in
                        var copy=item
                        copy.provider=URL(string:source)?.host
                        copy.title=item.title ?? item.description
                        return copy
                    }
                }
            }
            var items=[Release](),failed=false
            for try await page in group {
                if let page {items+=page}else{failed=true}
            }
            try Task.checkCancellation()
            let rows=merged(items)
            if rows.isEmpty && failed {throw URLError(.badServerResponse)}
            return rows
        }
    }
}

// Provider counts are estimates. Parse once per result, outside SwiftUI's render loop.
struct SourceRank {
    let seeds:Int?
    let gigabytes:Double?
    let resolution:String
    let score:Double
    let recommended:Bool

    private static let peers=try! NSRegularExpression(pattern:#"(?i)(?:👤|🌱|seed(?:er)?s?\s*[:=]?)\s*([0-9]+(?:,[0-9]{3})*)"#)
    private static let size=try! NSRegularExpression(pattern:#"(?i)(?:💾\s*)?(\d+(?:[.,]\d+)?)\s*([KMGT])i?B\b"#)
    private static let pixels=try! NSRegularExpression(pattern:#"(?i)\b(4320p|8k|2160p|4k|uhd|1080[pi]|720p|576p|480p)\b"#)
    private static let poor=try! NSRegularExpression(pattern:#"(?i)\b(?:hd[ ._-]?)?(?:cam(?:rip)?|telesync|telecine|hdts|tsrip|upscale[d]?)\b"#)
    private static let subtitles=try! NSRegularExpression(pattern:#"(?i)\b(?:multi[ ._-]*)?(?:sub(?:title)?s?|srt|cc)\b"#)
    private static let audioLabel=try! NSRegularExpression(pattern:#"(?i)\b(?:audio|dub(?:bed)?)\b[ :._\-]*(?:\b(?:eng(?:lish)?|en)\b|🇬🇧|🇺🇸|🇦🇺|🇳🇿)|\b(?:eng(?:lish)?|en)\b[ :._\-]*(?:audio|dub(?:bed)?)\b"#)
    private static let beforeSubs=try! NSRegularExpression(pattern:#"(?i)(?:\b(?:eng(?:lish)?|en)\b|🇬🇧|🇺🇸|🇦🇺|🇳🇿)[ ._:\-]*$"#)
    private static func englishAudio(_ text:String)->Bool {
        // Some providers repeat subtitle languages as flags below the file name.
        if match(audioLabel,text,0) != nil {return true}
        guard let marker=subtitles.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),
              let range=Range(marker.range,in:text) else{return Release.isEnglish(text)}
        let prefix=String(text[..<range.lowerBound])
        let audio=beforeSubs.stringByReplacingMatches(in:prefix,range:NSRange(prefix.startIndex...,in:prefix),withTemplate:" ")
        return Release.isEnglish(audio)
    }
    private static func match(_ regex:NSRegularExpression,_ text:String,_ group:Int=1)->String? {
        guard let found=regex.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),
              let range=Range(found.range(at:group),in:text) else{return nil}
        return String(text[range])
    }
    init(_ source:Release){
        let text=(source.name ?? "")+"\n"+(source.title ?? "")
        let count=source.seeders ?? Self.match(Self.peers,text).flatMap{Int($0.replacingOccurrences(of:",",with:""))}
        seeds=count.flatMap{$0>=0 ? $0:nil}
        let detail=text.components(separatedBy:"💾").last ?? text
        if let bytes=source.behaviorHints?.videoSize,bytes>0,bytes.isFinite {
            gigabytes=bytes/1_000_000_000
        } else if let raw=Self.match(Self.size,detail),let number=Double(raw.replacingOccurrences(of:",",with:".")),
                  number>0,number.isFinite,let unit=Self.match(Self.size,detail,2)?.uppercased() {
            gigabytes=number*(["K":0.000001,"M":0.001,"G":1.0,"T":1000.0][unit] ?? 1)
        } else {gigabytes=nil}
        let quality:Double
        switch Self.match(Self.pixels,text)?.lowercased(){
        case "4320p","8k": (resolution,quality)=("8K",40)
        case "2160p","4k","uhd": (resolution,quality)=("4K",40)
        case "1080p","1080i": (resolution,quality)=("1080p",32)
        case "720p": (resolution,quality)=("720p",19)
        case "480p","576p": (resolution,quality)=("SD",8)
        default: (resolution,quality)=("Unknown quality",0)
        }
        // Diminishing returns past a healthy swarm. Each doubling in size
        // costs five points, so large files need better quality or more seeds.
        let availability=seeds.map{8*log2(1+Double(min($0,100)))} ?? 0
        let cost=gigabytes.map{5*log2(1+$0)} ?? 18
        let poor=Self.match(Self.poor,text,0) != nil
        score=quality+availability-cost-(poor ? 45:0)
        recommended=source.magnet != nil && seeds != 0 && !poor && Self.englishAudio(text)
    }
    var summary:String {
        let swarm=seeds.map{"\($0) seeders"} ?? "Seeders unknown"
        let size=gigabytes.map{$0<1 ? String(format:"%.0f MB",$0*1000) : String(format:"%.2f GB",$0)} ?? "Size unknown"
        return [resolution,swarm,size].joined(separator:"  ·  ")
    }
}

extension Film {
    var releaseYear: Int? {
        guard let text = releaseInfo, let year = Int(text.prefix(4)), (1800...2999).contains(year) else { return nil }
        return year
    }
}

enum CatalogOrder:String,CaseIterable {
    case standard="Default order"
    case newest="Year · Newest first"
    case oldest="Year · Oldest first"
    case highest="IMDb · Highest first"
    case lowest="IMDb · Lowest first"

    func sorted(_ films:[Film],details:[String:Film]=[:])->[Film] {
        guard self != .standard else{return films}
        let ascending=self == .oldest || self == .lowest
        func value(_ film:Film)->Double? {
            let full=details[film.id]
            if self == .highest || self == .lowest {
                guard let text=full?.imdbRating ?? film.imdbRating,let n=Double(text),n>0,n<=10 else{return nil}
                return n
            }
            return (film.releaseYear ?? full?.releaseYear).map(Double.init)
        }
        // Keep the provider's order for ties and put missing metadata last either way.
        return films.map{($0,value($0))}.sorted{left,right in
            switch (left.1,right.1) {
            case let (a?,b?):return ascending ? a<b : a>b
            case (_?,nil):return true
            default:return false
            }
        }.map{$0.0}
    }
}
