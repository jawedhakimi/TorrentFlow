import SwiftUI

struct Cinema:View {
    let page,query,folder:String
    let watch:(Transfer,[Alternate])->Void
    let resume:(WatchPoint)->Void
    let season:([Transfer])->Void
    let choose:(Transfer)->Void
    @AppStorage("watchlist2"+Preferences.suffix) private var stored=Data()
    @AppStorage("manifest2") private var manifest=Catalog.standard
    @AppStorage("searchWiki") private var wiki=true
    @AppStorage("searchMaze") private var maze=true
    @AppStorage("searchAddon") private var addon=""
    @ViewState private var lookup=[String]()
    @ViewState private var looking=false
    @ViewState private var feedback=""
    @ViewState private var titles=[Film]()
    @ViewState private var offsets=[String:Int]()
    @ObservedObject var shelf=Shelf.shared
    @AppStorage("privateViewing") private var privacy=false
    @ViewState private var filters=DiscoveryFilter()
    @ViewState private var filtering=false
    @ViewState private var languages=[String:[String]]()
    @ViewState private var languageIssue=""
    @ViewState private var collection="Favorites"
    @ViewState private var collectionName=""
    @ViewState private var genre=""
    var personal:Bool {["Collections","History","Watch Later","Calendar"].contains(page)}

    @AppStorage("catalogOrder") private var order=CatalogOrder.standard
    @ViewState private var selected:Film?
    var search:String {query.trimmingCharacters(in:.whitespacesAndNewlines)}
    var genres:[String] {Catalog.genres + (page=="Movies" ? [] : Catalog.seriesGenres)}
    var activeGenre:String {genres.contains(genre) && (search.isEmpty || page=="Watch Later") ? genre : ""}
    var key:[String] {[page,search,activeGenre]}
    @ViewState private var issue=""
    @ViewState private var busy=false
    @ViewState private var retry=0
    @AppStorage("posterWidth") private var width=146.0
    @AppStorage("hoverPreview") private var hover=true
    @ViewState private var hovering:String?
    @ViewState private var preview:String?
    @ViewState private var attempts=0
    @ViewState private var translating=false
    @ObservedObject private var history=ViewingHistory.shared
    @ViewState private var details:[String:Film]=[:]
    func enrich(_ f:Film) async {
        guard f.rating==nil,details[f.id]==nil,f.imdbURL != nil else{return}
        if let full=try? await Catalog.details(f),full.id==f.id {details[f.id]=full}
    }
    var saved:[Film] { (try? JSONDecoder().decode([Film].self,from:stored)) ?? [] }
    var list:[Film] {
        var base=unfiltered
        if page=="For You" {base=privacy ? [] : shelf.recommendations(base)}
        if page=="Trending" {base.sort{$0.popularity>$1.popularity}}
        if personal || page=="Upcoming" {
            base=base.filter{(search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) && (activeGenre.isEmpty || $0.genres?.contains(activeGenre)==true)}
        }
        guard filters.active else{return base}
        return base.filter{filters.matches(details[$0.id] ?? $0,languages[$0.id] ?? [])}
    }
    var unfiltered:[Film] {
        if page=="Collections" {return collection=="Favorites" ? shelf.data.favorites:shelf.data.groups[collection] ?? []}
        if page=="History" {
            if privacy {return []}
            var seen=Set<String>()
            return (shelf.data.recent+shelf.data.watched).filter{seen.insert($0.id).inserted}
        }
        guard page=="Watch Later" else{return titles}
        return watchLater.filter{ (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) &&
            (activeGenre.isEmpty || $0.genres?.contains(activeGenre)==true) }
    }
    var watchLater:[Film] {
        var seen=Set<String>()
        return (saved+shelf.data.favorites).filter{seen.insert($0.id).inserted}
    }
    func marked(_ f:Film)->Bool {saved.contains{$0.id==f.id}}
    func toggle(_ f:Film){
        var items=saved
        if marked(f){items.removeAll{$0.id==f.id}}else{items.insert(f,at:0)}
        if let data=try? JSONEncoder().encode(items){stored=data}
    }
    var body:some View {
        let ordered=Catalog.exactFirst(order.sorted(list,details:details),query:search)
        VStack(spacing:0){
            if page=="Calendar" {
                AirCalendar(shows:saved,select:{selected=$0})
            }else{
            HStack{
                ViewThatFits(in:.horizontal) {
                    PixelHeading(search.isEmpty ? page : "Search results")
                    Text(search.isEmpty ? page : "Search results").lineLimit(1)
                }
                Spacer()
                if search.isEmpty || page=="Watch Later" {
                    Picker("Genre",selection:Binding(get:{activeGenre},set:{genre=$0})){
                        Text("All genres").tag("")
                        ForEach(genres,id:\.self){Text($0)}
                    }.labelsHidden().frame(width:138)
                }
                Picker("Sort by",selection:$order){
                    ForEach(CatalogOrder.allCases,id:\.self){option in
                        Text(option.rawValue).tag(option)
                    }
                }.labelsHidden().frame(width:177).help("Sort loaded titles. New pages are merged into this order.")
                Button{filtering.toggle()}label:{PixelGlyph("filter").padding(2).background(filters.active ? Color.white:Color.clear).foregroundStyle(filters.active ? Color.black:Color.white)}
                    .help("Advanced filters").popover(isPresented:$filtering){FilterPanel(filter:$filters)}
                SettingsLink {PixelGlyph("gear")}.help("Settings")
            }.padding(.horizontal,22).padding(.vertical,14)
            if !search.isEmpty && !personal && page != "Upcoming" {
                HStack{
                    Group {
                        if wiki {Button("Search Wikidata"){lookup=key+["Wikidata",UUID().uuidString]}}
                        if maze && page != "Movies" {Button("Search TVmaze"){lookup=key+["TVmaze",UUID().uuidString]}}
                        if !addon.isEmpty {Button("Search catalog"){lookup=key+["Catalog",UUID().uuidString]}.help(addon)}
                    }.disabled(looking || busy)
                    if looking {ProgressView().controlSize(.small)}
                    Text(feedback).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if filters.active {Button("Clear filters"){filters=DiscoveryFilter()}}
                }.padding(.horizontal,22).padding(.bottom,10)
            }
            if !languageIssue.isEmpty {Text(languageIssue).font(.caption)}
            if page=="Collections" {
                HStack{
                    Picker("Collection",selection:$collection){
                        ForEach(["Favorites"]+shelf.data.groups.keys.sorted(),id:\.self){Text($0)}
                    }
                    TextField("New collection",text:$collectionName)
                    Button("Create"){
                        shelf.data.groups[collectionName]=[]
                        collection=collectionName
                        collectionName=""
                    }.disabled(collectionName.trimmingCharacters(in:.whitespaces).isEmpty || collectionName=="Favorites" || shelf.data.groups[collectionName] != nil)
                }.padding(.horizontal)
            }
            ScrollView{
            VStack(alignment:.leading,spacing:22){
                if page=="Discover",search.isEmpty {
                    if !privacy {
                        ShowRail(shows:shelf.shows,removable:true,open:{selected=$0},resume:resume)
                    }
                    if activeGenre.isEmpty && !filters.active {
                        ForEach(shelf.data.layout ?? HomeRow.allCases,id:\.self){row in
                            if shelf.data.hidden?.contains(row) != true {home(row,ordered)}
                        }
                    } else if let f=ordered.first {spotlight(f)}
                } else if page=="Watch Later" && !privacy {
                    ShowRail(shows:ordered.filter{$0.type=="series"},removable:false,open:{selected=$0},resume:resume)
                } else if let hero=ordered.first,query.isEmpty {spotlight(hero)}
                if page=="Upcoming" {Text("Upcoming films · next 180 days · Wikidata").foregroundStyle(.secondary)}
                if page=="For You" && ordered.isEmpty {Text("Watch titles or add favorites to build personal recommendations.").foregroundStyle(.secondary)}
                grid(ordered)
                if busy {ProgressView().frame(maxWidth:.infinity)}
                else if !issue.isEmpty {
                    Text(issue)
                    Button("Retry"){advance()}
                } else if !offsets.isEmpty {
                    if translating {ProgressView().controlSize(.small)}
                    Button("Load more"){attempts=0;advance()}.frame(maxWidth:.infinity)
                        .id(String(titles.count)+"-"+String(ordered.count)+"-"+String(translating))
                        .onScrollVisibilityChange(threshold:0.1){visible in
                            guard visible,!translating,!busy,issue.isEmpty,!offsets.isEmpty,languageIssue.isEmpty else{return}
                            if !filters.language.isEmpty && unfiltered.contains(where:{languages[$0.id]==nil}) {return}
                            if ordered.isEmpty && attempts>=4 {return}
                            attempts=ordered.isEmpty ? attempts+1:0
                            advance()
                        }
                } else if list.isEmpty {
                    ContentUnavailableView(page=="Watch Later" && search.isEmpty && activeGenre.isEmpty ? "Save titles with the + button":"No results",systemImage:"film")
                }
            }.padding(.horizontal,22).padding(.bottom,22)
            }.id(key+[order.rawValue])
            }
        }
        .background(Color(white:0.065))
        .allowsHitTesting(selected==nil).accessibilityHidden(selected != nil)
        .overlay {
            if let f=selected {
                SourcePanel(film:details[f.id] ?? f,related:titles+saved,navigate:{selected=$0},manifest:manifest,saved:marked(f),bookmark:{toggle(details[f.id] ?? f)},folder:folder,back:{selected=nil},queue:{jobs in selected=nil;season(jobs)}){release,episode,temporary,alternates in
                    guard let link=release.magnet else{return}
                    var j=Transfer(source:link,folder:folder)
                    j.sequential=temporary
                    j.film=details[f.id] ?? f
                    j.fileIndex=release.fileIdx.flatMap{$0 < 0 ? nil : $0}
                    if let episode,let index=j.fileIndex {j.episodeIDs=[index:episode.id]}
                    j.displayName=f.name+(episode.map{" · "+$0.label} ?? "")+" · "+release.quality
                    j.tag=f.type=="movie" ? "Movies":"TV Shows"
                    selected=nil
                    if temporary {watch(j,alternates)} else {j.folder=Preferences.folder(folder,f);choose(j)}
                }.id(f.id)
            }
        }
        .environment(\.colorScheme,.dark)
        .task(id:key+lookup){
            guard Array(lookup.dropLast(2))==key,loadedKey==key,!search.isEmpty,!personal,page != "Upcoming" else{return}
            let provider=lookup[key.count]
            looking=true;feedback=""
            defer {if !Task.isCancelled {looking=false}}
            do {
                let rows:[Film]
                switch provider {
                case "TVmaze": rows=try await Catalog.tvMaze(search)
                case "Catalog": rows=try await Catalog.addonSearch(addon,search,page:page)
                default: rows=try await DiscoveryAPI.searchTitles(search)
                }
                try Task.checkCancellation()
                var seen=Set(titles.map(\.id))
                let fresh=rows.filter{(page != "Movies" || $0.type=="movie") && (page != "TV Shows" || $0.type=="series") && seen.insert($0.id).inserted}
                titles+=fresh
                feedback=fresh.isEmpty ? "No additional titles found.":"Added \(fresh.count) from \(provider)."
            }catch{if !Task.isCancelled {feedback="\(provider) unavailable for this search."}}
        }
        .task(id:key+[String(retry)]){await load()}
        .task(id:key+[filters.language,String(unfiltered.count)]){
            languageIssue=""
            translating = !filters.language.isEmpty
            defer {if !Task.isCancelled {translating=false}}
            guard !filters.language.isEmpty else{return}
            let films=unfiltered.filter{languages[$0.id]==nil}
            for i in stride(from:0,to:films.count,by:50){
                let batch=Array(films.dropFirst(i).prefix(50))
                do {
                    let result=try await DiscoveryAPI.languages(batch)
                    try Task.checkCancellation()
                    for film in batch {languages[film.id]=result[film.id] ?? []}
                }catch{if !Task.isCancelled {languageIssue="Language lookup unavailable."};return}
            }
        }
        .task(id:hovering){
            preview=nil
            guard let id=hovering,hover else{return}
            do {try await Task.sleep(for:.milliseconds(420))}catch{return}
            preview=id
        }
        .onChange(of:filters){_,_ in attempts=0}
        .onChange(of:key){_,_ in attempts=0;hovering=nil;preview=nil}
    }
    private func spotlight(_ hero:Film)->some View {
        ZStack(alignment:.bottomLeading){
            GeometryReader{ geo in
                AsyncImage(url:URL(string:hero.background ?? "")){image in
                    image.resizable().scaledToFill()
                } placeholder:{Color.white.opacity(0.35)}
                .frame(width:geo.size.width,height:geo.size.height,alignment:.top).clipped()
            }
            LinearGradient(colors:[.black.opacity(0.94),.black.opacity(0.52),.clear],startPoint:.leading,endPoint:.trailing)
            LinearGradient(colors:[.clear,.black.opacity(0.75)],startPoint:.center,endPoint:.bottom)
                .contentShape(Rectangle()).onTapGesture{selected=hero}
            VStack(alignment:.leading,spacing:11){
                PixelHeading("Spotlight",unit:1.5).foregroundStyle(.black).padding(7).background(.white, in:PixelFrame())
                Text(hero.name).font(.system(size:34,weight:.bold,design:.default)).lineLimit(2).onTapGesture{selected=hero}
                Text((details[hero.id] ?? hero).summary).font(.subheadline.bold())
                Text(hero.description ?? "").font(.system(size:13,design:.default)).lineLimit(3).foregroundStyle(.white.opacity(0.85))
                    .onTapGesture{selected=hero}
                HStack{
                    Button{selected=hero} label:{HStack{PixelGlyph("play.fill",size:12);Text("View details").font(.system(size:13,weight:.bold,design:.monospaced))}}
                        .buttonStyle(.plain).padding(.horizontal,15).padding(.vertical,8)
                        .foregroundStyle(.black).background(.white,in:PixelFrame())
                    Button{toggle(hero)} label:{PixelGlyph(marked(hero) ? "checkmark":"plus")}
                        .help("Toggle watchlist")
                }.controlSize(.large)
            }.frame(maxWidth:430,alignment:.leading).padding(28)
        }.frame(height:330).clipShape(PixelFrame())

    }
    @ViewBuilder private func home(_ row:HomeRow,_ items:[Film])->some View {
        switch row {
        case .resume: if !privacy {ContinueWatching(resume:resume)}
        case .spotlight: if let hero=items.first {spotlight(hero)}
        default:
            let films=row == .saved ? watchLater.filter{$0.type != "series"}:shelf.recommendations(items).filter{!(shelf.data.dismissed ?? []).contains($0.id)}
            if !films.isEmpty {
                PixelHeading(row.rawValue)
                ScrollView(.horizontal){
                    LazyHStack(spacing:16) {
                        ForEach(films.prefix(12)){f in
                            Button{selected=f}label:{
                                VStack(alignment:.leading){
                                    AsyncImage(url:f.poster.flatMap(URL.init(string:))){img in
                                        img.resizable().scaledToFill()
                                    }placeholder:{Color.gray.opacity(0.25)}
                                    .frame(width:width,height:width*1.48).clipShape(PixelFrame())
                                    Text(f.name).lineLimit(1)
                                }.frame(width:width)
                            }.buttonStyle(.plain).overlay(alignment:.topLeading){Heart(film:f).padding(5)}
                        }
                    }
                }
            }
        }
    }

    func grid(_ items:[Film])->some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:width),spacing:14)],alignment:.leading,spacing:20){
            ForEach(items){ f in
                Button{selected=f} label:{
                    VStack(alignment:.leading,spacing:6){
                        AsyncImage(url:URL(string:f.poster ?? "")){image in
                            image.resizable().scaledToFill()
                        }placeholder:{ZStack{Color.gray.opacity(0.2);Image(systemName:"film")}}
                        .frame(width:width,height:width*1.48).clipShape(PixelFrame())
                        Text(f.name).font(.headline).lineLimit(1)
                        HStack(spacing:4){
                            Text(f.releaseInfo ?? "").foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength:0)
                            if let rating=(details[f.id] ?? f).rating {Text(rating).foregroundStyle(.white).fixedSize()}
                        }.font(.caption).task(id:f.id){await enrich(f)}
                    }.frame(width:width,alignment:.leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                .overlay(alignment:.top){
                    if hover,preview==f.id {
                        let info=details[f.id] ?? f
                        VStack(alignment:.leading,spacing:6) {
                            Button {selected=f}label:{
                                VStack(alignment:.leading){
                                    Text(info.rating ?? info.releaseInfo ?? "").font(.caption.bold())
                                    Text(info.description ?? "View details").font(.system(size:12)).lineLimit(5)
                                }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Button(marked(f) ? "− Watch Later":"+ Watch Later"){toggle(info)}.buttonStyle(.plain).font(.caption.bold())
                            Button("▶ Trailer"){TrailerWindow.shared.open(info)}.buttonStyle(.plain)
                        }.padding(9).padding(.top,30).frame(width:width,height:width*1.48).background(.black.opacity(0.9),in:PixelFrame())
                    }
                }
                .overlay(alignment:.topLeading){Heart(film:details[f.id] ?? f).padding(5)}
                .onHover {inside in if inside {hovering=f.id} else if hovering==f.id {hovering=nil;preview=nil}}
                .onDisappear{if hovering==f.id {hovering=nil;preview=nil}}
                .contextMenu{
                    LibraryActions(film:details[f.id] ?? f)
                    Button(marked(f) ? "Remove from watchlist":"Save to watchlist"){toggle(details[f.id] ?? f)}}
            }
        }
    }

    @ViewState private var loadedKey=[String]()
    func advance(){
        guard !busy else{return}
        busy=true
        retry+=1
    }
    func load() async {
        if loadedKey != key {
            loadedKey=key
            lookup=[];feedback="";looking=false
            selected=nil
            titles=[];details=[:];offsets=[:]
            if !personal && page != "Upcoming" {
                if page != "TV Shows" && !Catalog.seriesGenres.contains(activeGenre) {offsets["movie"]=0}
                if page != "Movies" {offsets["series"]=0}
            }
        }
        busy=true;issue=""
        if page=="Upcoming" {
            do {titles=try await DiscoveryAPI.upcoming()}
            catch {if !Task.isCancelled {issue="Upcoming releases unavailable. "+error.localizedDescription}}
            if !Task.isCancelled {busy=false};return
        }
        var seen=Set(titles.map(\.id))
        var pages=[[Film]]()
        if !search.isEmpty && titles.isEmpty {try? await Task.sleep(for:.milliseconds(400))}
        guard !Task.isCancelled else{return}
        for kind in ["movie","series"] {
            guard let start=offsets[kind] else{continue}
            do {
                let rows=try await Catalog.listing(kind,search,genre:activeGenre,skip:start)
                try Task.checkCancellation()
                let fresh=rows.filter{seen.insert($0.id).inserted}
                offsets[kind]=fresh.isEmpty || !search.isEmpty ? nil : start+rows.count
                pages.append(fresh)
            } catch {
                if Task.isCancelled{return}
                issue="Cinemeta · "+error.localizedDescription
            }
        }
        for index in 0..<(pages.map(\.count).max() ?? 0) {
            for rows in pages where index<rows.count {titles.append(rows[index])}
        }
        busy=false
    }
}

struct SourcePanel:View{
    let film:Film
    let related:[Film]
    let navigate:(Film)->Void
    @ObservedObject private var shelf=Shelf.shared
    @ViewState private var person=""
    @ViewState private var moreFilms=[Film]()
    @AppStorage("quality") var preferred="Auto"
    @AppStorage("extraManifests") private var extra=""
    let manifest:String
    @ViewState var saved:Bool
    let bookmark:()->Void
    let folder:String
    let back:()->Void
    let queue:([Transfer])->Void
    let select:(Release,Episode?,Bool,[Alternate])->Void
    @ViewState private var seasonSheet=false
    @ViewState private var seasonJobs=[Transfer]()
    @ViewState private var full:Film?
    var info:Film {full ?? film}
    var currentEpisode:Episode? {episodes.first{$0.id==episode}}
    @ViewState private var episodes:[Episode]=[]
    @ViewState private var episode=""
    @ViewState private var results:[Release]=[]
    @ViewState private var quality="All"
    @ViewState private var filter=""
    @ViewState private var englishOnly=true
    @ViewState private var issue=""
    @ViewState private var retry=0
    @ViewState private var busy=true
    var filtered:[Release] {
        Release.ranked(results).filter{$0.matches(englishOnly:englishOnly,quality:quality,filter:filter)}
    }
    var body:some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                AsyncImage(url:URL(string:info.background ?? film.poster ?? "")){image in
                    image.resizable().scaledToFill()
                } placeholder:{Color.clear}
                .frame(width:geo.size.width,height:geo.size.height).clipped()
                LinearGradient(colors:[.black.opacity(0.6),.black.opacity(0.2),Color(white:0.065).opacity(0.99)],startPoint:.top,endPoint:.bottom)
                HStack(spacing:16) {
                    VStack(alignment:.leading){
                        HStack{
                            Heart(film:info)
                            Button(action:back){Label("Back",systemImage:"chevron.left")}
                                .keyboardShortcut(.cancelAction).controlSize(.large)
                        }
                        ScrollView {
                            biography.frame(minHeight:max(0,geo.size.height-90),alignment:.bottomLeading)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    sources.frame(width:min(460,geo.size.width*0.46))
                }.padding(18)
            }.frame(width:geo.size.width,height:geo.size.height).clipped()
        }
        .task {
            full=try? await Catalog.details(film)
            if let genre=info.genres?.first {moreFilms=(try? await Catalog.listing(film.type,"",genre:genre)) ?? []}
        }
        .sheet(isPresented:Binding(get:{!person.isEmpty},set:{if !$0{person=""}})){
            CreditPage(name:person,known:related+moreFilms+[info]){f in person="";navigate(f)}
        }
        .sheet(isPresented:$seasonSheet,onDismiss:{
            if !seasonJobs.isEmpty {queue(seasonJobs)}
        }){
            SeasonPanel(film:film,episodes:episodes.filter{$0.season==currentEpisode?.season},manifest:manifest,quality:quality,filter:filter,englishOnly:englishOnly,folder:Preferences.folder(folder,film)){seasonJobs=$0}
        }
        .task(id:[episode,String(retry),manifest,extra]){
            busy=true;issue="";results=[];quality="All"
            do{
                if film.type=="series" && episode.isEmpty {
                    episodes=Shelf.ordered(try await Catalog.episodes(film.id))
                    let suggested=Preferences.privateMode ? nil:shelf.suggested(film,episodes,ViewingHistory.shared.items)
                    if let first=suggested ?? episodes.first {episode=first.id;return}
                    issue="No episodes listed."
                }else{
                    let id=film.id+(episode.isEmpty ? "" : ":"+episode)
                    let found=try await Catalog.releases(manifest,film.type,id)
                    try Task.checkCancellation()
                    results=found
                }
            }catch{if Task.isCancelled{return};issue="Unable to load sources. "+error.localizedDescription}
            if !Task.isCancelled {busy=false}
        }
    }

    var biography:some View {
        VStack(alignment:.leading,spacing:15){
            PixelHeading(info.type=="movie" ? "Movie":"TV series")
            Text(info.name).font(.system(size:34,weight:.bold,design:.default)).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:12){
                Text([info.releaseInfo,info.runtime].compactMap{$0}.joined(separator:"   "))
                if let url=info.imdbURL {Link(info.rating ?? "IMDb ↗",destination:url).foregroundStyle(.white)}
            }.font(.headline)
            Text(info.description ?? film.description ?? "No synopsis available.").lineSpacing(5).fixedSize(horizontal:false,vertical:true)
            credits("Genres",info.genres)
            credits("Cast",info.cast)
            credits("Directed by",info.director)
            HStack {
                TrailerButton(film:info)
                Button{saved.toggle();bookmark()} label:{
                    Label(saved ? "Saved":"Watch Later",systemImage:saved ? "checkmark":"plus")
                }.controlSize(.large)
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(10)
        .background(LinearGradient(colors:[.clear,.black.opacity(0.52),.clear],startPoint:.top,endPoint:.bottom))
        .shadow(color:.black.opacity(0.75),radius:3)
    }
    @ViewBuilder func credits(_ label:String,_ values:[String]?)->some View {
        if let values,!values.isEmpty {
            VStack(alignment:.leading,spacing:4){
                Text(label.uppercased()).tracking(1).font(.caption.bold()).foregroundStyle(.secondary)
                if label=="Genres" {Text(values.prefix(6).joined(separator:"   ·   ")).fixedSize(horizontal:false,vertical:true)}
                else {ForEach(Array(values.prefix(6)),id:\.self){name in Button(name){person=name}.buttonStyle(.link).tint(Color(white:0.55))}}
            }
        }
    }
    var sources:some View {
        VStack(alignment:.leading,spacing:12){
            let sources=Catalog.providers(manifest,extra)
            Text(sources.count==1 ? (URL(string:sources[0])?.host ?? "Sources") : "\(sources.count) source providers").font(.headline)
            if !episodes.isEmpty {
                let season=currentEpisode?.season ?? episodes[0].season
                Picker("Season",selection:Binding(get:{season},set:{ value in
                    if let first=episodes.first(where:{$0.season==value}) {episode=first.id}
                })){
                    ForEach(Set(episodes.map(\.season)).sorted(),id:\.self){n in Text("Season "+String(n)).tag(n)}
                }
                Picker("Episode",selection:$episode){
                    ForEach(episodes.filter{$0.season==season}){e in
                        let seen = !Preferences.privateMode && shelf.data.episodes.contains(film.id+":"+e.id)
                        Text((seen ? "✓ ":"")+String(e.number)+". "+(e.name ?? "Episode")).tag(e.id)
                    }
                }
                if !Preferences.privateMode,let point=shelf.unfinished(film,ViewingHistory.shared.items),point.episode==episode {
                    Text("Resume at "+String(format:"%d:%02d",point.seconds/60,point.seconds%60)).font(.caption)
                }
                if let e=currentEpisode {Button("Download season \(e.season)…"){seasonSheet=true}}
            }
            HStack{
                Picker("Language",selection:$englishOnly){
                    Text("English").tag(true)
                    Text("All languages").tag(false)
                }.labelsHidden()
                Picker("Quality",selection:$quality){
                    Text("All qualities").tag("All")
                    ForEach(Set(results.map(\.quality)).sorted(),id:\.self){Text($0)}
                }.labelsHidden()
            }
            TextField("Filter releases",text:$filter)
            let matches=filtered
            let _=preferred
            if !busy,let pick=matches.first,let rank=pick.rank,rank.recommended {
                VStack(alignment:.leading,spacing:7){
                    Label("Smart Pick · English",systemImage:"sparkles").font(.headline).foregroundStyle(.white)
                    Text(rank.summary).font(.callout).monospacedDigit().fixedSize(horizontal:false,vertical:true)
                    HStack {
                        Button("Watch",systemImage:"play.fill"){select(pick,currentEpisode,true,Alternate.options(matches,excluding:pick,title:film.name))}
                            .buttonStyle(.borderedProminent).tint(Color(white:0.55))
                        Button("Download…",systemImage:"arrow.down.to.line"){select(pick,currentEpisode,false,[])}
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(10)
                .background(.white.opacity(0.12),in:PixelFrame())
                .help(pick.title ?? "Best English match for your filters")
            } else if englishOnly && !busy && !matches.isEmpty {
                Text("No confident English pick. Check the audio labels before choosing a source.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:10){
                    if busy {ProgressView().frame(maxWidth:.infinity).padding()}
                    else if !issue.isEmpty {
                        Text(issue)
                        Button("Retry"){retry+=1}
                    } else if matches.isEmpty {
                        Text("No matching torrent sources").font(.headline)
                        if englishOnly {
                            Text("Unmarked sources may also contain English audio.")
                            Button("Show all languages"){englishOnly=false}
                        }
                    } else {
                        ForEach(Array(matches.enumerated()),id:\.offset){_,source in
                            VStack(alignment:.leading,spacing:8){
                                HStack{
                                    if let rank=source.rank {Circle().fill(rank.health.1).frame(width:9,height:9).help("Estimated health · "+rank.health.0)}
                                    Text(source.quality).bold().foregroundStyle(.white)
                                    Spacer()
                                    Button{select(source,currentEpisode,true,[])} label:{PixelGlyph("play.fill",size:14)}
                                        .buttonStyle(.borderedProminent).help("Watch").accessibilityLabel("Watch")
                                    Button{select(source,currentEpisode,false,[])} label:{PixelGlyph("arrow.down.circle",size:14)}
                                        .help("Download…").accessibilityLabel("Download")
                                }
                                if sources.count>1,let provider=source.provider {Text(provider).font(.caption).foregroundStyle(.secondary)}
                                Text(source.title ?? "Torrent").font(.callout).lineLimit(5).foregroundStyle(.white.opacity(0.83))
                            }.padding(12).background(.white.opacity(0.07),in:PixelFrame())
                        }
                    }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
            Text("Watch uses a temporary disk cache and shares pieces with peers. Stop streaming in the sidebar to clear it. Choose authorized content.").font(.caption).foregroundStyle(.secondary)
        }.padding(16).background(Color(white:0.09).opacity(0.93),in:PixelFrame())
    }
}

private struct ContinueWatching:View {
    @ObservedObject var history=ViewingHistory.shared
    let resume:(WatchPoint)->Void

    private func time(_ seconds:Int)->String {
        String(format:"%d:%02d:%02d",seconds/3600,seconds/60%60,seconds%60)
    }

    var body:some View {
        if history.items.contains(where:{$0.film?.type != "series"}) {
            VStack(alignment:.leading,spacing:12){
                PixelHeading("Continue Watching")
                ScrollView(.horizontal,showsIndicators:false){
                    LazyHStack(spacing:16){
                        ForEach(history.items.filter{$0.film?.type != "series"}){point in
                            Button{resume(point)} label:{
                                VStack(alignment:.leading,spacing:6){
                                    ZStack(alignment:.bottomLeading){
                                        AsyncImage(url:URL(string:point.film?.background ?? point.film?.poster ?? "")){image in
                                            image.resizable().scaledToFill()
                                        } placeholder:{Color.white.opacity(0.26)}
                                        .frame(width:228,height:124).clipped()
                                        LinearGradient(colors:[.clear,.black.opacity(0.86)],startPoint:.center,endPoint:.bottom)
                                        HStack {
                                            Image(systemName:"play.circle.fill").font(.title)
                                            Spacer()
                                            if let episode=point.episode {
                                                Text("S"+episode.replacingOccurrences(of:":",with:" E")).bold()
                                            }
                                        }.padding(12)
                                        ProgressView(value:min(1,Double(point.seconds)/Double(max(1,point.duration))))
                                            .tint(Color(white:0.55)).frame(height:5)
                                    }.frame(width:228,height:124).clipShape(PixelFrame())
                                    Text(point.title).font(.headline).lineLimit(1)
                                    Text("Resume at "+time(point.seconds)).monospacedDigit().foregroundStyle(.secondary)
                                }.frame(width:228,alignment:.leading).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            .overlay(alignment:.topTrailing){
                                Button{history.remove(point.id)} label:{
                                    Image(systemName:"xmark").padding(7).background(.black.opacity(0.7),in:Circle())
                                }.buttonStyle(.plain).padding(7).help("Remove from Continue Watching")
                            }
                        }
                    }
                }
            }
        }
    }
}
