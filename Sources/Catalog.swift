import Foundation
import zlib

struct Film: Codable, Identifiable, Equatable {
    let id, name, type: String
    let poster, background, description, releaseInfo: String?
    var imdbRating: String?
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
    var overview,description:String?
    var thumbnail:String?
    var released:String?
    var id:String { "\(season):\(number)" }
    var label:String { "S\(season) E\(number)   "+(name ?? "") }
}
enum SourceLanguage: String, CaseIterable {
    case preferred="English first", strict="English only", all="All languages"

    func apply(_ ranked:[Release])->[Release] {
        switch self {
        case .preferred:return ranked.filter{$0.english}+ranked.filter{!$0.english}
        case .strict:return ranked.filter{$0.english}
        case .all:return ranked
        }
    }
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
    static let standard=""
    static func fetch<T:Decodable>(_ path:String,as type:T.Type) async throws ->T {
        guard let url=URL(string:path),url.scheme=="https" else{throw URLError(.badURL)}
        let (data,response)=try await URLSession.shared.data(for:URLRequest(url:url,timeoutInterval:22))
        guard let http=response as? HTTPURLResponse,(200..<300).contains(http.statusCode) else{throw URLError(.badServerResponse)}
        try Task.checkCancellation()
        return try JSONDecoder().decode(T.self,from:data)
    }
    static let genres = ["Action","Adventure","Animation","Biography","Comedy","Crime","Documentary","Drama","Family","Fantasy","History","Horror","Mystery","Romance","Sci-Fi","Sport","Thriller","War","Western"]
    static let seriesGenres = ["Reality-TV","Talk-Show","Game-Show"]
    static func latest(_ type:String) async throws ->[Film] {
        struct Page:Decodable {let metas:[Film]}
        let page=try await fetch(base+"/catalog/"+type+"/year.json",as:Page.self)
        return newest(page.metas)
    }
    static func newest(_ films:[Film],now:Date=Date())->[Film] {
        let today=now.ISO8601Format().prefix(10)
        var seen=Set<String>()
        return films.filter { film in
            guard let date=film.released?.prefix(10),date.count==10,date<=today else{return false}
            return seen.insert(film.id).inserted
        }.sorted{($0.released ?? "") > ($1.released ?? "")}
    }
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
        if film.id.hasPrefix("ia-"){return film}
        struct Item:Decodable {let meta:Film}
        var full=try await fetch(base+"/meta/"+film.type+"/"+film.id+".json",as:Item.self).meta
        guard full.id==film.id else{throw URLError(.badServerResponse)}
        if full.rating==nil {full.imdbRating=film.imdbRating}
        return full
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
        guard !sources.isEmpty else{return []}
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


enum OpenLibrary {
    // Official Blender Foundation films listed in WebTorrent's free torrent directory.
    static let shorts:[(id:String,title:String,year:String,slug:String,hash:String)] = [
        ("tt1254207","Big Buck Bunny","2008","big-buck-bunny","dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c"),
        ("tt1727587","Sintel","2010","sintel","08ada5a7a6183aae1e09d831df6748d566095a10"),
        ("tt2285752","Tears of Steel","2012","tears-of-steel","209c8226b299b308beaf2b9cd3fb49212dbd13ec"),
        ("tt4957236","Cosmos Laundromat","2015","cosmos-laundromat","c9e15763f722f23e98a29decdfae341b98d53056")
    ]
    static func local(_ term:String)->[Film] {
        shorts.filter{term.isEmpty || $0.title.localizedCaseInsensitiveContains(term)}.map{
            Film(id:$0.id,name:$0.title,type:"movie",poster:"https://images.metahub.space/poster/medium/"+$0.id+"/img",background:nil,description:"Blender Foundation open movie · WebTorrent",releaseInfo:$0.year,imdbRating:nil,genres:nil)
        }
    }
    static let licenses=["http://creativecommons.org/licenses/publicdomain/","https://creativecommons.org/publicdomain/mark/1.0/","https://creativecommons.org/publicdomain/zero/1.0/"]
    static func archive(_ term:String,series:Bool,page:Int=1) async throws ->[Film] {
        struct Item:Decodable {
            let identifier,title,licenseurl:String?
            let year:Int?
            enum CodingKeys:String,CodingKey {case identifier,title,licenseurl,year}
            init(from decoder:Decoder)throws {
                let box=try decoder.container(keyedBy:CodingKeys.self)
                identifier=try? box.decode(String.self,forKey:.identifier)
                title=try? box.decode(String.self,forKey:.title)
                licenseurl=try? box.decode(String.self,forKey:.licenseurl)
                year=try? box.decode(Int.self,forKey:.year)
            }
        }
        struct Response:Decodable {struct Items:Decodable {let docs:[Item]};let response:Items}
        let collection=series ? "classic_tv":"feature_films"
        let words=term.split{!$0.isLetter && !$0.isNumber}.prefix(12)
        guard term.isEmpty || !words.isEmpty else{return []}
        let title=words.map{" AND title:\""+$0+"\""}.joined()
        let rights=licenses.map{"licenseurl:\""+$0+"\""}.joined(separator:" OR ")
        let query="collection:"+collection+" AND mediatype:movies AND ("+rights+")"+title
        var url=URLComponents(string:"https://archive.org/advancedsearch.php")!
        url.queryItems=["q":query,"fl":"identifier,title,year,licenseurl","rows":"30","page":String(page),"sort":"downloads desc","output":"json"].map{URLQueryItem(name:$0.key,value:$0.value)}
        let response=try await Catalog.fetch(url.url!.absoluteString,as:Response.self)
        return response.response.docs.compactMap{doc in
            guard let key=doc.identifier,key.range(of:"^[A-Za-z0-9_][A-Za-z0-9._-]{0,150}$",options:.regularExpression) != nil,
                  let name=doc.title,licenses.contains(doc.licenseurl ?? "") else{return nil}
            return Film(id:"ia-"+key,name:name,type:series ? "episode":"movie",poster:"https://archive.org/services/img/"+key,
                        background:nil,description:"Internet Archive · "+(series ? "Classic TV":"Feature films")+". The uploader marked this item as public domain or CC0. Check the original listing and rights in your country before sharing.",
                        releaseInfo:doc.year.map(String.init),imdbRating:nil,genres:nil)
        }
    }
}

// Discovery candidates are separate from active providers. Only a user action
// in Settings can copy a result into the playback configuration.
enum SourceDiscovery {
    struct Match:Identifiable,Sendable {
        let id,name:String
        let movies,series:Bool
        var coverage:String {movies && series ? "Movies and TV shows" : movies ? "Movies":"TV shows"}
    }
    private struct Resource:Decodable {
        let name:String
        let types,idPrefixes:[String]?
        enum CodingKeys:String,CodingKey {case name,types,idPrefixes}
        init(from decoder:Decoder)throws {
            if let value=try? decoder.singleValueContainer().decode(String.self) {
                name=value;types=nil;idPrefixes=nil
            }else{
                let fields=try decoder.container(keyedBy:CodingKeys.self)
                name=try fields.decode(String.self,forKey:.name)
                types=try fields.decodeIfPresent([String].self,forKey:.types)
                idPrefixes=try fields.decodeIfPresent([String].self,forKey:.idPrefixes)
            }
        }
    }
    private struct Manifest:Decodable {
        struct Hints:Decodable {let configurationRequired,adult:Bool?}
        let name:String
        let resources:[Resource]
        let types,idPrefixes:[String]?
        let behaviorHints:Hints?
    }
    static func parse(_ data:Data,from link:String)->Match? {
        guard Catalog.validManifest(link),let manifest=try? JSONDecoder().decode(Manifest.self,from:data),
              manifest.behaviorHints?.configurationRequired != true,manifest.behaviorHints?.adult != true else{return nil}
        let streams=manifest.resources.filter{r in
            let prefixes=r.idPrefixes ?? manifest.idPrefixes
            return r.name=="stream" && (prefixes==nil || prefixes?.contains("tt")==true)
        }
        let types=Set(streams.flatMap{$0.types ?? manifest.types ?? []})
        let name=manifest.name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty,types.contains("movie") || types.contains("series") else{return nil}
        return Match(id:link,name:String(name.prefix(80)),movies:types.contains("movie"),series:types.contains("series"))
    }
    static func add(_ link:String,primary:inout String,extra:inout String) {
        guard Catalog.validManifest(link),!Catalog.providers(primary,extra).contains(link) else{return}
        if primary.isEmpty {primary=link}
        else {extra=extra.isEmpty ? link : extra+"\n"+link}
    }
    private static let directory="https://stremio-addons.net"
    private static let official="https://raw.githubusercontent.com/Stremio/stremio-official-addons/master/index.json"

    // Restrict directory imports to public HTTPS DNS names and standard ports.
    static func eligible(_ link:String)->Bool {
        guard Catalog.validManifest(link),let url=URLComponents(string:link),let host=url.host?.lowercased(),
              url.port==nil || url.port==443,link.count<=512,
              host.range(of:#"^(?:[a-z0-9][a-z0-9-]*\.)+[a-z]{2,}$"#,options:.regularExpression) != nil,
              ![".local",".internal",".localhost",".lan",".home",".arpa"].contains(where:{host.hasSuffix($0)}) else{return false}
        return true
    }
    static func slugs(_ html:String,category:Bool)->[String] {
        let marker="href=\"/addons/"
        return html.components(separatedBy:marker).dropFirst().compactMap{section in
            guard let end=section.firstIndex(of:"\"") else{return nil}
            let slug=String(section[..<end])
            guard slug.range(of:"^[a-z0-9-]{1,100}$",options:.regularExpression) != nil else{return nil}
            let card=section.components(separatedBy:"</a>").first ?? ""
            return category || card.range(of:"torrent|p2p|peer-to-peer",options:[.regularExpression,.caseInsensitive]) != nil ? slug:nil
        }
    }

    // Decode the directory's serialized page data as JSON. Never execute scripts.
    static func listing(_ html:String)->Match? {
        var payload=""
        for chunk in html.components(separatedBy:"self.__next_f.push(").dropFirst() {
            guard let end=chunk.range(of:")</script>"),
                  let array=try? JSONSerialization.jsonObject(with:Data(chunk[..<end.lowerBound].utf8)) as? [Any],
                  array.count==2,array.first as? Int==1,let text=array.last as? String else{continue}
            payload+=text
        }
        guard let linkStart=payload.range(of:"\"manifestUrl\":\"")?.upperBound,
              let end=payload[linkStart...].firstIndex(of:"\""),
              let start=payload.range(of:"\"manifest\":{")?.upperBound else{return nil}
        let link=String(payload[linkStart..<end])
        guard eligible(link) else{return nil}
        var depth=1,quoted=false,escaped=false
        for index in payload[start...].indices {
            let char=payload[index]
            if escaped {escaped=false;continue}
            if quoted && char=="\\" {escaped=true;continue}
            if char=="\"" {quoted.toggle();continue}
            if quoted {continue}
            if char=="{" {depth+=1}
            if char=="}" {depth-=1}
            if depth==0 {return parse(Data(("{"+payload[start...index]).utf8),from:link)}
        }
        return nil
    }
    static func officialMatches(_ data:Data)->[Match] {
        guard let items=try? JSONSerialization.jsonObject(with:data) as? [[String:Any]] else{return []}
        return items.compactMap{entry in
            guard let link=entry["transportUrl"] as? String,eligible(link),
                  let manifest=entry["manifest"] as? [String:Any],
                  let summary=manifest["description"] as? String,summary.localizedCaseInsensitiveContains("torrent"),
                  let bytes=try? JSONSerialization.data(withJSONObject:manifest) else{return nil}
            return parse(bytes,from:link)
        }
    }
    private static func read(_ link:String,_ session:URLSession) async ->Data? {
        guard !Task.isCancelled,let url=URL(string:link),
              let (data,response)=try? await session.data(for:URLRequest(url:url,timeoutInterval:10)),
              (response as? HTTPURLResponse)?.statusCode==200,response.url?.scheme=="https",
              response.url?.host==url.host,data.count<=2_000_000 else{return nil}
        return data
    }
    private static func readManifest(_ link:String,_ session:URLSession) async ->Data? {
        let limit=524288
        guard !Task.isCancelled,let url=URL(string:link),
              let (bytes,response)=try? await session.bytes(for:URLRequest(url:url,timeoutInterval:10)),
              (response as? HTTPURLResponse)?.statusCode==200,response.url?.scheme=="https",
              response.url?.host==url.host,response.expectedContentLength<=limit else{return nil}
        do {
            var data=Data()
            for try await byte in bytes {
                guard data.count<limit else{return nil}
                data.append(byte)
            }
            return data
        }catch{return nil}
    }
    static func verify(_ match:Match) async ->Bool {
        let session=URLSession(configuration:.ephemeral)
        defer {session.invalidateAndCancel()}
        guard eligible(match.id),let data=await readManifest(match.id,session) else{return false}
        return parse(data,from:match.id) != nil
    }
    static func search(progress:@MainActor @Sendable ([Match])->Void = {_ in}) async ->[Match] {
        let config=URLSessionConfiguration.ephemeral
        config.httpMaximumConnectionsPerHost=4
        config.timeoutIntervalForResource=15
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session=URLSession(configuration:config)
        defer {session.invalidateAndCancel()}
        async let officialData=read(official,session)
        async let popular=read(directory+"/addons?categories=torrents&sort=popular",session)
        async let newest=read(directory+"/addons?categories=torrents&sort=new",session)
        async let home=read(directory+"/",session)
        let pages=await [popular,newest,home]
        var seen=Set<String>()
        var keys=[String]()
        for (index,page) in pages.enumerated(){
            guard let page else{continue}
            for slug in slugs(String(decoding:page,as:UTF8.self),category:index<2) where seen.insert(slug).inserted {
                keys.append(slug)
            }
        }
        var results=await officialData.map(officialMatches) ?? []
        var unique=Set(results.map(\.id))
        await progress(results)
        await withTaskGroup(of:Match?.self){group in
            for slug in keys.prefix(40) {
                group.addTask {
                    guard let page=await read(directory+"/addons/"+slug,session) else{return nil}
                    return listing(String(decoding:page,as:UTF8.self))
                }
            }
            for await match in group {
                if let match,unique.insert(match.id).inserted {
                    results.append(match)
                    await progress(results)
                }
            }
        }
        return results
    }
}

extension Episode {
    static func browseOrder(_ rows:[Episode])->[Episode] {
        var seen=Set<String>()
        return rows.filter{$0.season>=0 && $0.number>=0 && seen.insert($0.id).inserted}
            .sorted{($0.season==0 ? Int.max:$0.season,$0.number)<($1.season==0 ? Int.max:$1.season,$1.number)}
    }
}

// IMDb publishes a daily compressed table. Lookups stay local, including search results.
actor IMDbRatings {
    static let shared=IMDbRatings()
    private typealias Index=[UInt32:UInt8] // numeric title ID -> tenths
    private let file:URL
    private var index=Index()
    private var refresh=Date.distantPast
    private var pending:Task<Index?,Never>?

    init(file:URL=URL.cachesDirectory.appending(path:"app.torrentflow.mac/title.ratings.tsv.gz")){
        self.file=file
    }

    func filling(_ film:Film) async ->Film {
        guard film.rating==nil,film.imdbURL != nil,let id=UInt32(film.id.dropFirst(2)),
              UserDefaults.standard.object(forKey:"imdbRatings") as? Bool != false else{return film}
        let score:UInt8?
        if let pending {
            score=await pending.value?[id] ?? index[id]
        } else {
            await refreshIfNeeded()
            score=index[id]
        }
        guard let score else{return film}
        var rated=film
        rated.imdbRating="\(score/10).\(score%10)"
        return rated
    }

    private func refreshIfNeeded() async {
        if Date()>=refresh {
            let task=Task.detached(priority:.utility){[file] in await Self.load(file)}
            pending=task
            let result=await task.value
            pending=nil
            if let result {index=result}
            let modified=(try? file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            refresh=max(Date().addingTimeInterval(3600),modified.addingTimeInterval(86400))
        }
    }

    private static func load(_ file:URL) async ->Index? {
        if let date=try? file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
           (-86400...0).contains(date.timeIntervalSinceNow),let cached=read(file){return cached}
        do {
            let url=URL(string:"https://datasets.imdbws.com/title.ratings.tsv.gz")!
            let (tmp,response)=try await URLSession.shared.download(for:URLRequest(url:url,timeoutInterval:60))
            defer {try? FileManager.default.removeItem(at:tmp)}
            guard (response as? HTTPURLResponse)?.statusCode==200,let scores=read(tmp) else{return read(file)}
            try? FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try? Data(contentsOf:tmp).write(to:file,options:.atomic)
            return scores
        } catch {return read(file)}
    }

    private static func read(_ url:URL)->Index? {
        guard let stream=gzopen(url.path,"rb") else{return nil}
        defer {gzclose(stream)}
        let line=UnsafeMutablePointer<CChar>.allocate(capacity:128)
        defer {line.deallocate()}
        guard gzgets(stream,line,128) != nil,String(cString:line)=="tconst\taverageRating\tnumVotes\n" else{return nil}
        var scores=Index(minimumCapacity:1_800_000)
        while gzgets(stream,line,128) != nil {
            guard line[0]==116,line[1]==116 else{return nil}
            var end:UnsafeMutablePointer<CChar>?
            let number=strtoul(line+2,&end,10)
            guard let tab=end,tab.pointee==9,let id=UInt32(exactly:number) else{return nil}
            let whole=strtoul(tab+1,&end,10)
            guard let dot=end,whole<=10,dot[0]==46,(48...57).contains(dot[1]),dot[2]==9 else{return nil}
            let score=UInt8(whole*10)+UInt8(dot[1]-48)
            if (1...100).contains(score){scores[id]=score}
        }
        var error:Int32=0
        gzerror(stream,&error)
        return error==Z_OK && !scores.isEmpty ? scores:nil
    }
}

import NaturalLanguage

// Search locally over summaries. Only Cinemeta receives expanded catalog terms.
struct TopicQuery {
    private static let groups=[
        "cooking chef baking culinary kitchen recipe restaurant chefs bakery recipes cook cuisine",
        "space astronaut galaxy spaceship interstellar astronauts spacecraft nasa",
        "football soccer quarterback touchdown",
        "racing motorsport racecar formula",
        "horror haunted paranormal supernatural haunting",
        "heist robbery thieves robberies",
        "zombie undead zombies",
        "detective investigation sleuth detectives",
        "travel adventure tourism backpacking",
        "robot robotics android robots cyborg",
        "shark sharks jaws",
        "music musician singer band musicians concert",
        "survival wilderness stranded survivor",
        "spy espionage undercover spies"
    ].map{$0.split(separator:" ").map(String.init)}
    static func words(_ text:String)->[String] {
        text.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX"))
            .split{!$0.isLetter && !$0.isNumber}.map(String.init)
    }
    let terms:[String]
    let alternatives:[Set<String>]
    let searches:[String]
    init(_ text:String,embedding:NLEmbedding?=nil){
        let ignored:Set<String>=["a","the","for","about","and","in","on","of","with","movies","films","tv","shows"]
        let tokens=Self.words(text).filter{!ignored.contains($0)}
        terms=tokens
        var variants=[Set<String>]()
        var extra=[String]()
        for token in tokens.prefix(6){
            let group=Self.groups.first{$0.contains(token)} ?? []
            var related=Set(group)
            if tokens.count==1 && !group.isEmpty {extra=Array(group.filter{$0 != token}.prefix(2))}
            if token.count>=4,token.allSatisfy(\.isLetter),let embedding {
                let near=embedding.neighbors(for:token,maximumCount:5).filter{$0.1<0.86 && $0.0.count>=4 && $0.0.allSatisfy(\.isLetter)}.map{$0.0}
                related.formUnion(near)
                if tokens.count==1 && group.isEmpty {extra=Array(near.prefix(1))}
            }
            related.insert(token)
            variants.append(related)
        }
        alternatives=variants
        searches=extra
    }
    var enabled:Bool { !terms.isEmpty && terms.count<=6 && terms.contains{$0.count>=3} }
    func score(_ film:Film)->Int {
        guard enabled else{return 0}
        let title=Set(Self.words(film.name))
        let genres=Set(Self.words((film.genres ?? []).joined(separator:" ")))
        let plot=Self.words(film.description ?? "")
        let body=Set(plot)
        var points=0
        for (term,options) in zip(terms,alternatives){
            if title.contains(term){points+=12}
            else if genres.contains(term){points+=10}
            else if body.contains(term){points+=8}
            else if !title.isDisjoint(with:options){points+=6}
            else if !body.isDisjoint(with:options) || !genres.isDisjoint(with:options){points+=4}
            else{return 0}
        }
        return points+min(5,plot.filter{word in alternatives.contains{$0.contains(word)}}.count)
    }
}

actor TopicSearch {
    static let shared=TopicSearch()
    private lazy var embedding=NLEmbedding.wordEmbedding(for:.english)
    private var pages=[String:[Film]]()
    private var expires=Date.distantPast
    func matches(_ text:String,kinds:[String],known:[Film]) async ->[Film] {
        let query=TopicQuery(text,embedding:embedding)
        guard query.enabled,!Task.isCancelled else{return []}
        if Date()>=expires {pages.removeAll();expires=Date().addingTimeInterval(6*3600)}
        var pool=known.filter{kinds.contains($0.type)}
        for offset in [0,50,100] {
            guard !Task.isCancelled else{return []}
            await withTaskGroup(of:(String,[Film]).self){group in
                for kind in kinds {
                    let key=kind+String(offset)
                    if let cached=pages[key]{pool+=cached;continue}
                    group.addTask{(key,(try? await Catalog.listing(kind,"",skip:offset)) ?? [])}
                }
                for await (key,rows) in group where !rows.isEmpty {pages[key]=rows;pool+=rows}
            }
        }
        await withTaskGroup(of:[Film].self){group in
            for term in query.searches {
                for kind in kinds {
                    group.addTask{(try? await Catalog.listing(kind,term)) ?? []}
                }
            }
            for await rows in group {pool+=rows}
        }
        guard !Task.isCancelled else{return []}
        var ranked=[String:(Film,Int)]()
        for film in pool where kinds.contains(film.type) {
            let score=query.score(film)
            if score>(ranked[film.id]?.1 ?? 0){ranked[film.id]=(film,score)}
        }
        return ranked.values.sorted{a,b in
            if a.1 != b.1 {return a.1>b.1}
            if a.0.popularity != b.0.popularity {return a.0.popularity>b.0.popularity}
            return a.0.id<b.0.id
        }.map{$0.0}
    }
}
