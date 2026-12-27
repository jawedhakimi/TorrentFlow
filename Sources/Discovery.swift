import SwiftUI

struct TransferMini:View {
    @ObservedObject var lib:Library
    @Environment(\.openWindow) var openWindow
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack{
                PixelHeading("Pixel",unit:1.5)
                Spacer()
                Button("Open"){openWindow(id:"main");NSApp.activate(ignoringOtherApps:true)}
            }
            let current=Playback.shared.jobID
            Text(Preferences.privateMode ? "Private viewing":lib.snapshots[current]?.name ?? "Nothing playing").lineLimit(2)
            HStack{
                Button{Playback.shared.command("back")}label:{PixelGlyph("gobackward.10")}
                Button{Playback.shared.command("toggle")}label:{Image(systemName:"playpause.fill")}
                Button{Playback.shared.command("next")}label:{PixelGlyph("goforward.10")}
                Spacer()
                Button("Player"){Playback.shared.command("show")}
            }.disabled(current.isEmpty)
            Divider()
            HStack{
                Text("↓ "+bytes(lib.total("down"))+"/s")
                Spacer()
                Text("↑ "+bytes(lib.total("up"))+"/s")
            }.monospacedDigit()
            if !lib.blocked.isEmpty {Text(lib.blocked).foregroundStyle(.white)}
            ForEach(lib.jobs.filter{lib.snapshots[$0.id]?.complete==false}.prefix(4)){job in
                if let s=lib.snapshots[job.id] {
                    Text(s.name).lineLimit(1)
                    ProgressView(value:s.progress)
                }
            }
            SettingsLink{Label("Settings",systemImage:"gearshape")}
        }.padding(16).frame(width:310)
    }
}

struct DownloadedLibrary:View {
    @ObservedObject var lib:Library
    let query:String
    @AppStorage("posterWidth") private var width=146.0
    var body:some View {
        let jobs=lib.jobs.filter{job in
            guard let s=lib.snapshots[job.id],s.complete,s.primary != nil else{return false}
            return query.isEmpty || s.name.localizedCaseInsensitiveContains(query)
        }
        ScrollView{
            LazyVGrid(columns:[GridItem(.adaptive(minimum:width))],spacing:22){
                ForEach(jobs){job in
                    if let s=lib.snapshots[job.id],let path=s.primary {
                        VStack(alignment:.leading){
                            Button{play(job,s,path)}label:{
                                ZStack{
                                    OfflinePoster(film:job.film).frame(width:width,height:width*1.48).clipped()
                                    Image(systemName:"play.circle.fill").font(.largeTitle).shadow(radius:6)
                                }.clipShape(PixelFrame())
                            }.buttonStyle(.plain)
                            Text(s.name).lineLimit(1).help(s.name)
                            if let film=job.film {
                                Text(film.summary).font(.caption).lineLimit(2)
                                Text(film.description ?? "").font(.caption).lineLimit(3).help(film.description ?? "")
                            }
                            HStack{
                                Button("Go to file"){s.revealDownload(job)}
                                Menu("Files"){
                                    ForEach(s.files.filter(Stats.video),id:\.self){file in
                                        Button(URL(filePath:file).lastPathComponent){play(job,s,file)}
                                    }
                                }
                            }.controlSize(.mini)
                        }.frame(width:width)
                    }
                }
            }.padding()
        }.overlay{if jobs.isEmpty {ContentUnavailableView("No downloaded videos",systemImage:"film")}}
    }
    func play(_ job:Transfer,_ s:Stats,_ path:String){Playback.shared.play(job,s,path){lib.message=$0}}
}

struct DiscoveryFilter:Equatable {
    static let allYears = 1888...(Calendar(identifier: .gregorian).component(.year, from: Date()) + 5)
    var years = allYears
    var country="",language=""
    var rating=0.0
    var active:Bool {self != DiscoveryFilter()}
    func matches(_ film:Film,_ languages:[String])->Bool {
        (years == Self.allYears || film.releaseYear.map(years.contains) == true) &&
        (country.isEmpty || film.country?.localizedCaseInsensitiveContains(country)==true) &&
        (language.isEmpty || (languages+[film.language ?? ""]).contains{$0.localizedCaseInsensitiveContains(language)}) &&
        (Double(film.imdbRating ?? "") ?? 0)>=rating
    }
}
struct YearRangeSlider: View {
    @Binding var years: ClosedRange<Int>
    @ViewState private var drag: (start: Bool, grabOffset: CGFloat)?

    private var bounds: ClosedRange<Int> { DiscoveryFilter.allYears }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text("Release years").font(.subheadline.bold())
                Spacer()
                Button("All years") { years = bounds }
                    .buttonStyle(.link).disabled(years == bounds)
            }
            HStack(spacing: 8) {
                endpoint(start: true)
                GeometryReader { geo in
                    let width = max(1, geo.size.width - 36)
                    let scale = width / CGFloat(bounds.upperBound - bounds.lowerBound)
                    let left = 9 + CGFloat(years.lowerBound - bounds.lowerBound) * scale
                    let right = 27 + CGFloat(years.upperBound - bounds.lowerBound) * scale
                    ZStack(alignment: .leading) {
                        Rectangle().fill(.secondary.opacity(0.3)).frame(height: 4)
                        Rectangle().fill(Color.white).frame(width: right - left, height: 4).offset(x: left)
                        thumb(active: drag?.start == true).offset(x: left - 8)
                        thumb(active: drag?.start == false).offset(x: right - 8)
                    }
                    .frame(height: 28)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                        let start = drag?.start ?? (event.startLocation.x < (left + right) / 2)
                        let delta = event.startLocation.x - (start ? left : right)
                        let grabOffset = drag?.grabOffset ?? (abs(delta) <= 9 ? delta : 0)
                        if drag == nil { drag = (start, grabOffset) }
                        let offset: CGFloat = start ? 9 : 27
                        let value = bounds.lowerBound + Int(((event.location.x - grabOffset - offset) / scale).rounded())
                        if start {
                            years = min(years.upperBound, max(bounds.lowerBound, value))...years.upperBound
                        } else {
                            years = years.lowerBound...max(years.lowerBound, min(bounds.upperBound, value))
                        }
                    }.onEnded { _ in drag = nil })
                }.frame(height: 28).accessibilityHidden(true)
                endpoint(start: false)
            }
        }
    }

    private func endpoint(start: Bool) -> some View {
        let year = start ? years.lowerBound : years.upperBound
        let range = start ? bounds.lowerBound...years.upperBound : years.lowerBound...bounds.upperBound
        return Stepper(value: Binding(get: { year }, set: { value in
            years = start ? value...years.upperBound : years.lowerBound...value
        }), in: range) {
            Text(String(year)).monospacedDigit()
        }
        .fixedSize()
        .accessibilityLabel(start ? "Start year" : "End year")
        .accessibilityValue(String(year))
    }

    private func thumb(active: Bool) -> some View {
        Rectangle().fill(.white).frame(width: 16, height: 16)
            .overlay(Rectangle().strokeBorder(Color.black, lineWidth: active ? 4 : 2))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
    }
}

struct FilterPanel:View {
    @Binding var filter:DiscoveryFilter
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            Text("Filter loaded titles").font(.headline)
            YearRangeSlider(years: $filter.years)
            TextField("Country",text:$filter.country)
            Picker("Original language",selection:$filter.language){
                Text("Any").tag("")
                ForEach(Preferences.languages,id:\.self){Text($0)}
            }
            Text("Minimum IMDb rating · "+String(format:"%.1f",filter.rating))
            Slider(value:$filter.rating,in:0...10,step:0.5)
            Text("Language lookup sends loaded IMDb IDs to Wikidata. Missing values are excluded when a filter is active.").font(.caption).foregroundStyle(.secondary)
            Button("Reset filters"){filter=DiscoveryFilter()}
        }.padding(18).frame(width:360)
    }
}
enum DiscoveryAPI {
    struct Field:Decodable{let value:String}
    struct DataSet:Decodable {
        struct Rows:Decodable{let bindings:[[String:Field]]}
        let results:Rows
    }
    static func query(_ text:String) async throws ->[[String:Field]]{
        var parts=URLComponents(string:"https://query.wikidata.org/sparql")!
        parts.queryItems=[URLQueryItem(name:"format",value:"json"),URLQueryItem(name:"query",value:text)]
        var request=URLRequest(url:parts.url!,timeoutInterval:18)
        request.setValue("Pixel/2.3 (https://github.com/jawedhakimi/TorrentFlow)",forHTTPHeaderField:"User-Agent")
        let (data,_)=try await URLSession.shared.data(for:request)
        return try JSONDecoder().decode(DataSet.self,from:data).results.bindings
    }
    static func searchTitles(_ term:String) async throws ->[Film] {
        struct Entity:Decodable {let id:String;let label:String?}
        struct Results:Decodable {let search:[Entity]}
        var parts=URLComponents(string:"https://www.wikidata.org/w/api.php")!
        parts.queryItems=["action":"wbsearchentities","language":"en","format":"json","limit":"20",
                          "search":term.replacingOccurrences(of:"’",with:"'")].map{URLQueryItem(name:$0.key,value:$0.value)}
        var request=URLRequest(url:parts.url!,timeoutInterval:12)
        request.setValue("Pixel/2.3 (https://github.com/jawedhakimi/TorrentFlow)",forHTTPHeaderField:"User-Agent")
        let (data,_)=try await URLSession.shared.data(for:request)
        let entities=try JSONDecoder().decode(Results.self,from:data).search.filter{
            $0.id.range(of:"^Q[0-9]+$",options:.regularExpression) != nil
        }
        guard !entities.isEmpty else{return []}
        let ids=entities.map{"wd:"+$0.id}.joined(separator:" ")
        let rows=try await query("""
        SELECT ?item ?kind ?id ?date WHERE {
          VALUES ?item { \(ids) }
          VALUES ?kind { wd:Q11424 wd:Q5398426 wd:Q506240 wd:Q24869 }
          ?item wdt:P31 ?kind; wdt:P345 ?id.
          OPTIONAL { ?item wdt:P577 ?date }
        } ORDER BY ?date
        """)
        return entities.compactMap{entity in
            guard let name=entity.label,let row=rows.first(where:{$0["item"]?.value.hasSuffix("/"+entity.id)==true}),
                  let id=row["id"]?.value,id.range(of:"^tt[0-9]+$",options:.regularExpression) != nil else{return nil}
            let series=["Q5398426","Q506240"].contains(row["kind"]?.value.components(separatedBy:"/").last ?? "")
            return Film(id:id,name:name,type:series ? "series":"movie",poster:"https://images.metahub.space/poster/medium/"+id+"/img",
                        background:nil,description:nil,releaseInfo:row["date"].map{String($0.value.prefix(4))},imdbRating:nil,genres:nil)
        }
    }
    static func languages(_ films:[Film]) async throws ->[String:[String]]{
        let ids=films.filter{$0.imdbURL != nil}.map{"\"\($0.id)\""}.joined(separator:" ")
        guard !ids.isEmpty else{return [:]}
        let rows=try await query("SELECT ?id ?language WHERE {VALUES ?id {"+ids+"} ?item wdt:P345 ?id; wdt:P364 ?lang. ?lang rdfs:label ?language FILTER(lang(?language)=\"en\")}")
        var result=[String:[String]]()
        for row in rows {if let id=row["id"],let lang=row["language"] {result[id.value,default:[]].append(lang.value)}}
        return result
    }
    static func upcoming() async throws ->[Film] {
        let iso=ISO8601DateFormatter()
        let from=iso.string(from:Date()),to=iso.string(from:Date().addingTimeInterval(180*86400))
        let rows=try await query("""
        SELECT ?id ?name (MIN(?d) AS ?date) WHERE {
        ?item wdt:P577 ?d. hint:Prior hint:rangeSafe true. FILTER(?d > "\(from)"^^xsd:dateTime && ?d < "\(to)"^^xsd:dateTime)
        ?item wdt:P31 wd:Q11424; wdt:P345 ?id; rdfs:label ?name. FILTER(lang(?name)="en")
        FILTER NOT EXISTS { ?item wdt:P577 ?earlier FILTER(?earlier < "\(from)"^^xsd:dateTime) }
        } GROUP BY ?id ?name ORDER BY ?date LIMIT 80
        """)
        return rows.compactMap{row in
            guard let id=row["id"]?.value,let title=row["name"]?.value,let date=row["date"]?.value else{return nil}
            return Film(id:id,name:title,type:"movie",poster:"https://images.metahub.space/poster/medium/"+id+"/img",background:nil,description:nil,releaseInfo:String(date.prefix(10)),imdbRating:nil,genres:nil)
        }
    }
}

struct AirCalendar:View {
    let shows:[Film]
    let select:(Film)->Void
    @ViewState private var date=Date()
    @ViewState private var rows=[Listing]()
    @ViewState private var savedOnly=false
    @ViewState private var loading=false
    @ViewState private var issue=""
    struct Listing:Identifiable {
        let id:String
        let date,title:String
        let film:Film
    }
    struct Air:Decodable {
        struct Show:Decodable{
            struct External:Decodable{let imdb:String?}
            struct Artwork:Decodable{let medium:String?}
            let name:String
            let externals:External?
            let image:Artwork?
            let genres:[String]?
        }
        let name,airdate,airtime:String
        let id:Int
        let show:Show?
    }
    var body:some View {
        VStack(alignment:.leading){
            HStack{
                Picker("Calendar",selection:$savedOnly){
                    Text("US schedule").tag(false);Text("Watchlist · next 90 days").tag(true)
                }.pickerStyle(.segmented).labelsHidden()
                if !savedOnly {DatePicker("Date",selection:$date,displayedComponents:.date).labelsHidden()}
            }
            if loading {ProgressView()}
            if !issue.isEmpty {Text(issue)}
            if rows.isEmpty && !loading && issue.isEmpty {Text("No scheduled episodes found.").foregroundStyle(.secondary)}
            List(rows){item in
                Button{select(item.film)}label:{
                    HStack{
                        Text(item.date).monospacedDigit().foregroundStyle(.white)
                        Text(item.film.name).bold()
                        Text(item.title).foregroundStyle(.secondary)
                    }.padding(.vertical,6)
                }.buttonStyle(.plain)
            }
            Link("US schedule from TVmaze",destination:URL(string:"https://www.tvmaze.com/schedule")!)
        }.padding().task(id:String(savedOnly)+date.description){await load()}
    }
    func load() async {
        loading=true;rows=[];issue=""
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.dateFormat="yyyy-MM-dd"
        do {
            if savedOnly {
                let start=formatter.string(from:Date()),end=formatter.string(from:Date().addingTimeInterval(90*86400))
                for show in shows where show.type=="series" {
                    try Task.checkCancellation()
                    for episode in (try? await Catalog.episodes(show.id)) ?? [] {
                        guard let release=episode.released else{continue}
                        let day=String(release.prefix(10))
                        if day>=start && day<=end {rows.append(Listing(id:show.id+episode.id,date:day,title:episode.label,film:show))}
                    }
                }
                rows.sort{$0.date<$1.date}
            }else{
                let items=try await Catalog.fetch("https://api.tvmaze.com/schedule?country=US&date="+formatter.string(from:date),as:[Air].self)
                rows=items.compactMap{a in
                    guard let show=a.show,let id=show.externals?.imdb else{return nil}
                    let f=Film(id:id,name:show.name,type:"series",poster:show.image?.medium,background:nil,description:nil,releaseInfo:nil,imdbRating:nil,genres:show.genres)
                    return Listing(id:String(a.id),date:a.airtime,title:a.name,film:f)
                }
            }
        }catch{if Task.isCancelled{return};issue=error.localizedDescription}
        loading=false
    }
}

struct LibraryActions:View {
    @ObservedObject var shelf=Shelf.shared
    let film:Film
    var body:some View {
        Button(shelf.seen(film) ? "Mark unwatched":"Mark watched"){
            if shelf.seen(film){
                ViewingHistory.shared.unmark(film)
                shelf.data.lastEpisode?[film.id]=nil
                shelf.data.watched.removeAll{$0.id==film.id}
                shelf.data.episodes=shelf.data.episodes.filter{!$0.hasPrefix(film.id+":")}
            }else{shelf.viewed(film)}
        }.disabled(Preferences.privateMode)
        ForEach(["Favorites"]+shelf.data.groups.keys.sorted(),id:\.self){name in
            let items=name=="Favorites" ? shelf.data.favorites:shelf.data.groups[name] ?? []
            Button((items.contains{$0.id==film.id} ? "Remove from ":"Add to ")+name){shelf.toggle(film,group:name)}
        }
    }
}
struct SimilarTitles:View {
    let film:Film
    let titles:[Film]
    let navigate:(Film)->Void
    var matches:[Film] {
        let genres=Set(film.genres ?? [])
        var seen=Set([film.id])
        return titles.filter{seen.insert($0.id).inserted}
            .map{($0,genres.intersection($0.genres ?? []).count)}
            .filter{$0.1>0}.sorted{$0.1>$1.1}.prefix(10).map{$0.0}
    }
    var body:some View {
        if !matches.isEmpty {
            Text("Similar titles").font(.headline)
            ScrollView(.horizontal){
                HStack{
                    ForEach(matches){movie in
                        Button{navigate(movie)} label:{
                            VStack{
                                AsyncImage(url:movie.poster.flatMap(URL.init(string:))){img in
                                    img.resizable().scaledToFill()
                                }placeholder:{Color.gray}
                                .frame(width:90,height:130).clipShape(PixelFrame())
                                Text(movie.name).lineLimit(1).font(.caption)
                            }.frame(width:90)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct CreditPage:View {
    let name:String
    let known:[Film]
    let choose:(Film)->Void
    @Environment(\.dismiss) var dismiss
    @ViewState private var found=[Film]()
    @ViewState private var working=true
    var body:some View {
        VStack(alignment:.leading){
            HStack{
                Text(name).font(.title)
                Spacer()
                Button("Close"){dismiss()}
            }
            if working {ProgressView()}
            List(found){movie in
                Button{choose(movie)}label:{
                    VStack(alignment:.leading){
                        Text(movie.name).font(.headline)
                        Text(movie.summary).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
            }
        }.frame(width:440,height:420).padding().task{
            var seen=Set<String>()
            found=known.filter{(($0.cast ?? [])+($0.director ?? [])).contains(name) && seen.insert($0.id).inserted}
            let escaped=name.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"\"",with:"\\\"").replacingOccurrences(of:"\n",with:" ")
            let query="""
            SELECT DISTINCT ?id ?title WHERE {
            ?person rdfs:label "\(escaped)"@en; wdt:P31 wd:Q5.
            VALUES ?role {wdt:P161 wdt:P57}
            ?film ?role ?person; wdt:P31 wd:Q11424; wdt:P345 ?id; rdfs:label ?title.
            FILTER(lang(?title)="en")
            } LIMIT 60
            """
            for row in (try? await DiscoveryAPI.query(query)) ?? [] {
                guard let id=row["id"]?.value,let title=row["title"]?.value,seen.insert(id).inserted else{continue}
                found.append(Film(id:id,name:title,type:"movie",poster:nil,background:nil,description:nil,releaseInfo:nil,imdbRating:nil,genres:nil))
            }
            working=false
        }
    }
}

extension OpenLibrary {
    static func releases(_ film:Film) async throws ->[Release] {
        let path:String,provider:String
        let short=shorts.first{$0.id==film.id}
        if let short {
            provider="WebTorrent"
            path="https://webtorrent.io/torrents/"+short.slug+".torrent"
        } else {
            guard film.id.range(of:"^ia-[A-Za-z0-9_][A-Za-z0-9._-]{0,150}$",options:.regularExpression) != nil else{return []}
            let key=String(film.id.dropFirst(3))
            provider="Internet Archive"
            path="https://archive.org/download/"+key+"/"+key+"_archive.torrent"
        }
        let request=URLRequest(url:URL(string:path)!,timeoutInterval:15)
        let (bytes,response)=try await URLSession.shared.bytes(for:request)
        guard (response as? HTTPURLResponse)?.statusCode==200,response.url?.scheme=="https" else{throw URLError(.badServerResponse)}
        var data=Data()
        for try await byte in bytes {
            guard data.count<4*1024*1024 else{throw URLError(.dataLengthExceedsMaximum)}
            data.append(byte)
        }
        try Task.checkCancellation()
        let temp=storage.appending(path:UUID().uuidString+".metadata")
        try data.write(to:temp,options:.atomic)
        defer {try? FileManager.default.removeItem(at:temp)}
        let metadata=inspectMediaTorrent(temp.path)
        guard let hash=metadata["hash"] as? String,short==nil || short?.hash==hash,
              let files=metadata["files"] as? [[String:Any]] else{throw URLError(.cannotDecodeContentData)}
        let cache=storage.appending(path:hash+".torrent")
        let rows=files.compactMap{file -> Release? in
            guard let name=file["name"] as? String,Stats.video(name),let index=file["index"] as? Int,
                  let size=file["bytes"] as? Int,size>0 else{return nil}
            var result=Release(name:provider+"\n"+URL(filePath:name).pathExtension.uppercased(),title:name,infoHash:hash,fileIdx:index)
            result.provider=provider
            result.behaviorHints=Release.Hints(videoSize:Double(size))
            return result
        }
        if !rows.isEmpty {try data.write(to:cache,options:.atomic)}
        return rows
    }
}
