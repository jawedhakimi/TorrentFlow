import SwiftUI

struct PixelSearch:View {
    @Binding var query:String
    @FocusState private var focused:Bool
    var body:some View {
        HStack(spacing:8){
            Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
            TextField("Search",text:$query).textFieldStyle(.plain).focused($focused)
                .onSubmit {focused=false}
                .onExitCommand {if query.isEmpty {focused=false}else{query=""}}
            if !query.isEmpty {
                Button{query="";focused=true}label:{Image(systemName:"xmark.circle.fill")}
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }.padding(.horizontal,12).frame(minWidth:140,idealWidth:320,maxWidth:360).frame(height:32)
        .background(.white.opacity(focused ? 0.13:0.07),in:Capsule())
        .contentShape(Capsule()).onTapGesture{focused=true}
        .background {
            Button("Find"){focused=true}.keyboardShortcut("f",modifiers:.command)
                .frame(width:0,height:0).opacity(0).accessibilityHidden(true)
        }
    }
}

struct Cinema:View {
    let page:String
    @Binding var query:String
    let folder:String
    @Binding var notification:EpisodeAlert?
    let watch:(Transfer,[Alternate])->Void
    let resume:(WatchPoint)->Void
    let season:([Transfer])->Void
    let choose:(Transfer)->Void
    @AppStorage("watchlist2"+Preferences.suffix) private var stored=Data()
    @AppStorage("manifest2") private var manifest=Catalog.standard
    @AppStorage("archiveEnabled") private var archiveEnabled=false
    @AppStorage("shortsEnabled") private var shortsEnabled=false
    @ViewState private var openOnly=false
    @AppStorage("searchWiki") private var wiki=true
    @AppStorage("searchMaze") private var maze=true
    @AppStorage("searchAddon") private var addon=""
    @ViewState private var lookup=[String]()
    @ViewState private var looking=false
    @ViewState private var feedback=""
    @ViewState private var titles=[Film]()
    @AppStorage("smartSearch") private var smartSearch=true
    @ViewState private var relatedTitles=[Film]()
    @ViewState private var searchingTopics=false
    @ViewState private var scope="All"
    @ViewState private var topicKey=[String]()
    private var topicSearch:Bool {
        smartSearch && !openOnly && !personal && page != "Upcoming" && TopicQuery(search).enabled
    }
    private var topicResults:[Film] {
        guard topicSearch,topicKey==key else{return titles}
        if scope=="Titles" {return titles}
        if scope=="Topics" {return relatedTitles}
        var seen=Set<String>()
        var combined=[Film]()
        for i in 0..<max(titles.count,relatedTitles.count) {
            for source in [titles,relatedTitles] where i<source.count {
                if seen.insert(source[i].id).inserted {combined.append(source[i])}
            }
        }
        return combined
    }
    private func searchTopics() async {
        scope="All";relatedTitles=[];topicKey=key;searchingTopics=topicSearch
        guard topicSearch else{return}
        do {try await Task.sleep(for:.milliseconds(650))}catch{return}
        let kinds=page=="Movies" ? ["movie"] : page=="TV Shows" ? ["series"]:["movie","series"]
        var known=latestMovies+latestShows
        if !privacy {known+=shelf.data.favorites+shelf.data.recent+saved}
        let matches=await TopicSearch.shared.matches(search,kinds:kinds,known:known)
        guard !Task.isCancelled,topicKey==key else{return}
        relatedTitles=matches
        searchingTopics=false
    }
    @ViewState private var offsets=[String:Int]()
    @ObservedObject var shelf=Shelf.shared
    @AppStorage("privateViewing") private var privacy=false
    @ViewState private var filters=DiscoveryFilter()
    @ViewState private var filtering=false
    @ViewState private var sorting=false
    @ViewState private var languages=[String:[String]]()
    @ViewState private var languageIssue=""
    @ViewState private var collection="Favorites"
    @ViewState private var collectionName=""
    @ViewState private var genre=""
    var personal:Bool {["Collections","History","Watch Later","Calendar"].contains(page)}

    @AppStorage("catalogOrder") private var order=CatalogOrder.standard
    @ViewState private var selected:Film? { didSet {if selected?.id != episodeLink?.film {episodeLink=nil}} }
    @ViewState private var episodeLink:(film:String,episode:String)?
    private func chooseEpisode(_ film:Film,_ episode:Episode){
        episodeLink=(film.id,episode.id)
        selected=film
    }
    var search:String {query.trimmingCharacters(in:.whitespacesAndNewlines)}
    var genres:[String] {Catalog.genres + (page=="Movies" ? [] : Catalog.seriesGenres)}
    var activeGenre:String {genres.contains(genre) && (search.isEmpty || page=="Watch Later") ? genre : ""}
    var key:[String] {[page,search,activeGenre,String(openOnly),String(archiveEnabled),String(shortsEnabled)]}
    @ViewState private var issue=""
    @ViewState private var busy=false
    @ViewState private var retry=0
    @AppStorage("posterWidth") private var width=146.0
    @AppStorage("hoverTrailers") private var clips=false
    @AppStorage("hoverPreview") private var hover=true
    @ViewState private var hovering:String?
    @ViewState private var preview:String?
    @ViewState private var attempts=0
    @ViewState private var translating=false
    @ObservedObject private var history=ViewingHistory.shared
    @ViewState private var latestMovies:[Film]=[]
    @ViewState private var latestShows:[Film]=[]
    @ViewState private var details:[String:Film]=[:]
    func enrich(_ f:Film) async {
        guard f.rating==nil,details[f.id]==nil,f.imdbURL != nil else{return}
        let full=(try? await Catalog.details(f)) ?? f
        guard !Task.isCancelled else{return}
        let rated=await IMDbRatings.shared.filling(full)
        if !Task.isCancelled {details[f.id]=rated}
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
        guard page=="Watch Later" else{return topicResults}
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
    private var catalogControls:some View {
        HStack(spacing:8){
            PixelSearch(query:$query)
            Button{filtering.toggle()}label:{
                PixelGlyph("filter").frame(width:32,height:32)
                    .background(filters.active || !activeGenre.isEmpty || openOnly ? Color.white:Color.clear,in:PixelFrame())
                    .foregroundStyle(filters.active || !activeGenre.isEmpty || openOnly ? Color.black:Color.white)
            }.buttonStyle(.plain).accessibilityLabel("Filter").help("Filter titles")
            .popover(isPresented:$filtering){
                VStack(spacing:0){
                    VStack(alignment:.leading,spacing:10){
                        if ["Movies","TV Shows","Discover"].contains(page) && (archiveEnabled || (shortsEnabled && page != "TV Shows") || openOnly) {
                            Toggle("Open films & TV only",isOn:$openOnly).onChange(of:openOnly){_,_ in genre=""}
                        }
                        if !openOnly && (search.isEmpty || page=="Watch Later") {
                            Picker("Genre",selection:Binding(get:{activeGenre},set:{genre=$0})){
                                Text("All genres").tag("")
                                ForEach(genres,id:\.self){Text($0)}
                            }
                        }
                    }.padding(.horizontal,18).padding(.top,16)
                    FilterPanel(filter:$filters){genre="";openOnly=false}
                }.frame(width:360)
            }
            Button{sorting.toggle()}label:{
                PixelGlyph("sort").frame(width:32,height:32)
                    .foregroundStyle(sorting ? Color.black:Color.white)
                    .background(sorting ? Color.white:Color.white.opacity(0.10),in:PixelFrame())
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).fixedSize().layoutPriority(1)
            .accessibilityLabel("Sort by").accessibilityValue(order.rawValue).help("Sort by · "+order.rawValue)
            .popover(isPresented:$sorting){
                VStack(alignment:.leading,spacing:4){
                    Text("Sort by").font(.headline).padding(8)
                    ForEach(CatalogOrder.allCases,id:\.self){option in
                        Button{
                            order=option
                            sorting=false
                        }label:{
                            HStack{
                                Text(option.rawValue)
                                Spacer()
                                if order==option {PixelGlyph("checkmark",size:14)}
                            }.padding(8).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .accessibilityAddTraits(order==option ? .isSelected:[])
                    }
                }.padding(8).frame(width:240)
            }
        }
    }

    @ViewBuilder private var catalogPage:some View {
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
            }.padding(.horizontal,22).padding(.vertical,14)
            if topicSearch {
                HStack(spacing:10){
                    Picker("Search results",selection:$scope){
                        Text("All").tag("All")
                        Text("Titles").tag("Titles")
                        Text("Topics").tag("Topics")
                    }.labelsHidden().pickerStyle(.segmented).frame(width:232)
                    if searchingTopics {ProgressView().controlSize(.small)}
                    Text(searchingTopics ? "Finding related titles…" : "\(relatedTitles.count) topic matches · plots, genres and related words")
                        .foregroundStyle(.secondary).font(.caption).lineLimit(1)
                    Spacer()
                }.padding(.horizontal,22).padding(.bottom,10)
            }
            if openOnly && !personal && page != "Upcoming" {
                HStack{
                    Text("Open films & TV · Verify uploader rights before sharing.").font(.caption)
                    Spacer()
                    if filters.active {Button("Clear filters"){filters=DiscoveryFilter()}}
                }.padding(.horizontal,22).padding(.bottom,10)
            }else if !search.isEmpty && !personal && page != "Upcoming" {
                HStack{
                    Group {
                        if archiveEnabled {Button("Archive"){lookup=key+["Archive",UUID().uuidString]}}
                        if wiki {
                            Menu("Search Wikidata"){
                                ForEach(["Wikidata","Actor","Director","Keyword"],id:\.self){mode in
                                    Button(mode=="Wikidata" ? "Title":mode){lookup=key+[mode,UUID().uuidString]}
                                }
                            }.fixedSize()
                        }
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
                    CollectionEditor(collection:$collection)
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
            catalogRows(ordered)
            }
        }
    }
    private var catalogSurface:some View {
        catalogPage.background(Color(white:0.065))
        .toolbar {
            if page != "Calendar" && selected == nil {
                ToolbarItem(placement:.principal){catalogControls}
                    .sharedBackgroundVisibility(.hidden)
            }
        }
        .allowsHitTesting(selected==nil).accessibilityHidden(selected != nil)
        .overlay {detailPanel}
        .environment(\.colorScheme,.dark)
        .onChange(of:notification){_,_ in openNotification()}
    }
    private var searchTaskKey:[String] {key+[String(smartSearch),String(privacy)]}
    private var loadedSurface:some View {
        catalogSurface
        .task(id:searchTaskKey){await searchTopics()}
        .task(id:key+lookup){await searchProvider()}
        .task(id:key+[String(retry)]){await load()}
        .task(id:key+[filters.language,String(unfiltered.count)]){await lookupLanguages()}
    }
    var body:some View {
        loadedSurface
        .task(id:hovering){
            preview=nil
            guard let id=hovering,hover else{return}
            do {try await Task.sleep(for:.milliseconds(420))}catch{return}
            preview=id
        }
        .onChange(of:page){_,_ in openOnly=false}
        .onChange(of:filters){_,_ in attempts=0}
        .onChange(of:key){_,_ in attempts=0;hovering=nil;preview=nil}
    }
    private func catalogRows(_ ordered:[Film])->some View {
        ScrollView{
        VStack(alignment:.leading,spacing:22){
            if page=="Discover",search.isEmpty,!openOnly {
                if !privacy {
                    let hasResume=activeGenre.isEmpty && !filters.active && shelf.data.hidden?.contains(.resume) != true && (shelf.homeRows).contains(.resume)
                    let continuing=hasResume ? Set(shelf.continuingShows(history.items).map(\.id)) : Set<String>()
                    ShowRail(shows:shelf.shows.filter{!continuing.contains($0.id)},removable:true,open:{selected=$0},resume:resume,chooseEpisode:chooseEpisode)
                }
                if activeGenre.isEmpty && !filters.active {
                    ForEach(shelf.homeRows,id:\.self){row in
                        if shelf.data.hidden?.contains(row) != true {home(row,ordered)}
                    }
                } else if let f=ordered.first {spotlight(f)}
            } else if page=="Watch Later" && !privacy {
                ShowRail(shows:ordered.filter{$0.type=="series"},removable:false,open:{selected=$0},resume:resume,chooseEpisode:chooseEpisode)
            } else if page=="Collections",let cover=shelf.data.covers?[collection],let film=ordered.first(where:{$0.id==cover}) {
                spotlight(film)
            } else if let hero=ordered.first,query.isEmpty {spotlight(hero)}
            if page=="Upcoming" {Text("Upcoming films · next 180 days · Wikidata").foregroundStyle(.secondary)}
            if page=="For You" && ordered.isEmpty {Text("Watch titles or add favorites to build personal recommendations.").foregroundStyle(.secondary)}
            grid(ordered)
            if busy {PixelLoading().frame(maxWidth:.infinity)}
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
            } else if list.isEmpty && !searchingTopics {
                ContentUnavailableView(page=="Watch Later" && search.isEmpty && activeGenre.isEmpty ? "Save titles with the + button":"No results",systemImage:"film")
            }
        }.padding(.horizontal,22).padding(.bottom,22)
        }.id(key+[order.rawValue])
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
        }.frame(height:330).clipShape(PixelFrame()).browseKey{selected=hero}
        .task(id:hero.id){await enrich(hero)}

    }
    @ViewBuilder private var detailPanel:some View {
        if let f=selected {
            SourcePanel(film:details[f.id] ?? f,initialEpisode:episodeLink?.film==f.id ? episodeLink?.episode:nil,related:titles+saved,navigate:{selected=$0},manifest:manifest,saved:marked(f),bookmark:{toggle(details[f.id] ?? f)},folder:folder,resume:resume,back:{selected=nil},queue:{jobs in selected=nil;season(jobs)}){release,episode,temporary,alternates in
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
            }.id([f.id,episodeLink?.episode ?? ""])
        }
    }
    private func lookupLanguages() async {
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
    private func searchProvider() async {
        guard Array(lookup.dropLast(2))==key,loadedKey==key,!search.isEmpty,!personal,page != "Upcoming" else{return}
        let provider=lookup[key.count]
        looking=true;feedback=""
        defer {if !Task.isCancelled {looking=false}}
        do {
            let rows:[Film]
            switch provider {
            case "Archive":
                var items=[Film]()
                if page != "TV Shows" {items+=try await OpenLibrary.archive(search,series:false)}
                if page != "Movies" {items+=try await OpenLibrary.archive(search,series:true)}
                rows=items
            case "Actor","Director","Keyword": rows=try await DiscoveryAPI.find(search,mode:provider)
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
    private func homeFilms(_ row:HomeRow,_ items:[Film])->[Film] {
        switch row {
        case .saved:return watchLater.filter{$0.type != "series"}
        case .rated:return CatalogOrder.highest.sorted(items.filter{(details[$0.id] ?? $0).rating != nil},details:details)
        case .because:
            guard !privacy,let film=shelf.data.watched.first else{return []}
            return shelf.similar(film,in:items).filter{!shelf.seen($0)}
        default:return shelf.recommendations(items).filter{!(shelf.data.dismissed ?? []).contains($0.id)}
        }
    }
    @ViewBuilder private func home(_ row:HomeRow,_ items:[Film])->some View {
        switch row {
        case .resume: if !privacy {ContinueWatching(open:{selected=$0},chooseEpisode:chooseEpisode,resume:resume)}
        case .fresh:
            VStack(alignment:.leading,spacing:22){
                homeRail("Latest movies",latestMovies.isEmpty ? Catalog.newest(items.filter{$0.type=="movie"}) : latestMovies,limit:50)
                homeRail("Latest TV shows",latestShows.isEmpty ? Catalog.newest(items.filter{$0.type=="series"}) : latestShows,limit:50)
            }.task {
                async let movies=try? Catalog.latest("movie")
                async let shows=try? Catalog.latest("series")
                let (films,series)=await (movies,shows)
                guard !Task.isCancelled else{return}
                if let films {latestMovies=films}
                if let series {latestShows=series}
            }
        case .spotlight: if let hero=items.first {spotlight(hero)}
        default:
            let films=homeFilms(row,items)
            let heading=row == .because ? "Because you watched "+(shelf.data.watched.first?.name ?? ""):row.rawValue
            homeRail(heading,films,personalized:row == .because)
        }
    }

    @ViewBuilder private func homeRail(_ heading:String,_ films:[Film],personalized:Bool=false,limit:Int=12)->some View {
        if !films.isEmpty {
            if personalized {Text(heading).font(.title3.bold()).lineLimit(1)}else{PixelHeading(heading)}
            ScrollView(.horizontal){
                LazyHStack(spacing:16) {
                    ForEach(films.prefix(limit)){f in
                        Button{selected=f}label:{
                            VStack(alignment:.leading){
                                OfflinePoster(film:f)
                                .frame(width:width,height:width*1.48).clipShape(PixelFrame())
                                Text(f.name).lineLimit(1)
                                Text((details[f.id] ?? f).summary).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }.frame(width:width)
                        }.buttonStyle(.plain).browseKey{selected=f}.task(id:f.id){await enrich(f)}.overlay(alignment:.topLeading){Heart(film:f).padding(5)}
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
                        OfflinePoster(film:f)
                        .frame(width:width,height:width*1.48).clipShape(PixelFrame())
                        Text(f.name).font(.headline).lineLimit(1)
                        HStack(spacing:4){
                            Text(f.releaseInfo ?? "").foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength:0)
                            if let rating=(details[f.id] ?? f).rating {Text(rating).foregroundStyle(.white).fixedSize()}
                        }.font(.caption).task(id:f.id){await enrich(f)}
                    }.frame(width:width,alignment:.leading).contentShape(Rectangle())
                }.buttonStyle(.plain).browseKey{selected=f}
                .overlay(alignment:.top){
                    if hover,preview==f.id {
                        let info=details[f.id] ?? f
                        VStack(alignment:.leading,spacing:6) {
                            Button {selected=f}label:{
                                VStack(alignment:.leading){
                                    Text(info.rating ?? info.releaseInfo ?? "").font(.caption.bold())
                                    if clips && !privacy {HoverClip(film:info).frame(maxWidth:width-18,maxHeight:100).clipped()}
                                    else {Text(info.description ?? "View details").font(.system(size:12)).lineLimit(5)}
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
    private func openNotification(){
        guard let alert=notification,loadedKey==key else{return}
        let film=shelf.data.notificationShows.first{$0.id==alert.show} ??
            Film(id:alert.show,name:alert.title,type:"series",poster:nil,background:nil,description:nil,releaseInfo:nil,imdbRating:nil,genres:nil)
        episodeLink=(film.id,alert.episode)
        selected=film
        notification=nil
    }
    func load() async {
        let first=loadedKey != key
        let warm=page=="Discover" && search.isEmpty && !openOnly && activeGenre.isEmpty && !privacy
        let file=storage.appending(path:"discovery-start.json")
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
        openNotification()
        busy=true;issue=""
        if page=="Upcoming" {
            do {titles=try await DiscoveryAPI.upcoming()}
            catch {if !Task.isCancelled {issue="Upcoming releases unavailable. "+error.localizedDescription}}
            if !Task.isCancelled {busy=false};return
        }
        if first && warm,let cached=await Task.detached(operation:{try? JSONDecoder().decode([Film].self,from:Data(contentsOf:file))}).value,!Task.isCancelled {
            titles=cached
        }
        var seen=Set(first && warm ? []:titles.map(\.id))
        var pages=[[Film]]()
        if !search.isEmpty && titles.isEmpty {try? await Task.sleep(for:.milliseconds(400))}
        guard !Task.isCancelled else{return}
        if openOnly && shortsEnabled && page != "TV Shows" && offsets["movie"]==0 {
            titles+=OpenLibrary.local(search).filter{seen.insert($0.id).inserted}
        }
        for kind in ["movie","series"] {
            guard let start=offsets[kind] else{continue}
            do {
                var rows=[Film]()
                if openOnly {
                    if archiveEnabled {rows=try await OpenLibrary.archive(search,series:kind=="series",page:start+1)}
                }else{rows=try await Catalog.listing(kind,search,genre:activeGenre,skip:start)}
                try Task.checkCancellation()
                let fresh=rows.filter{seen.insert($0.id).inserted}
                offsets[kind]=fresh.isEmpty || (!openOnly && !search.isEmpty) ? nil : start+(openOnly ? 1:rows.count)
                pages.append(fresh)
            } catch {
                if Task.isCancelled{return}
                issue=(openOnly ? "Internet Archive · ":"Cinemeta · ")+error.localizedDescription
            }
        }
        if first && warm && pages.contains(where:{!$0.isEmpty}) {titles=[]}
        for index in 0..<(pages.map(\.count).max() ?? 0) {
            for rows in pages where index<rows.count {titles.append(rows[index])}
        }
        if first && warm && !titles.isEmpty && issue.isEmpty {
            let recent=Array(titles.prefix(48))
            Task.detached(priority:.utility){try? JSONEncoder().encode(recent).write(to:file,options:.atomic)}
        }
        busy=false
    }
}

struct SourcePanel:View{
    let film:Film
    let initialEpisode:String?
    let related:[Film]
    let navigate:(Film)->Void
    @ObservedObject private var shelf=Shelf.shared
    @ViewState private var person=""
    @ViewState private var moreFilms=[Film]()
    @AppStorage("quality") var preferred="Auto"
    @AppStorage("extraManifests") private var extra=""
    @AppStorage("shortsEnabled") private var shortsEnabled=false
    @AppStorage("archiveEnabled") private var archiveEnabled=false
    var archiveItem:Bool {film.id.hasPrefix("ia-")}
    var openMovie:Bool {shortsEnabled && OpenLibrary.shorts.contains{$0.id==film.id}}
    let manifest:String
    @ViewState var saved:Bool
    let bookmark:()->Void
    let folder:String
    let resume:(WatchPoint)->Void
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
    @ViewState private var season=1
    @ObservedObject private var viewing=ViewingHistory.shared
    @AppStorage("privateViewing") private var privateViewing=false
    private var suggestedID:String {
        privateViewing ? "" : shelf.suggested(film,episodes,viewing.items)?.id ?? ""
    }
    @ViewState private var returnTo=""
    @ViewState private var provider=""
    private var browsing:Bool {film.type=="series" && episode.isEmpty}
    @ViewState private var results:[Release]=[]
    @ViewState private var quality="All"
    @ViewState private var filter=""
    @ViewState private var sourceLanguage=SourceLanguage.preferred
    @ViewState private var issue=""
    @ViewState private var retry=0
    @ViewState private var busy=true
    var availableReleases:[Release] {
        Release.ranked(results).filter{(provider.isEmpty || $0.provider==provider) && $0.matches(englishOnly:false,quality:quality,filter:filter)}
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
                            if film.type=="series",film.imdbURL != nil {EpisodeBell(film:film)}
                            Button{if currentEpisode != nil {episode=""}else{back()}}label:{Label(currentEpisode==nil ? "Back":"Episodes",systemImage:"chevron.left")}
                                .keyboardShortcut(.cancelAction).controlSize(.large)
                                .browseKey(.back){if currentEpisode != nil {episode=""}else{back()}}
                        }
                        ScrollView {
                            Group {
                                if let item=currentEpisode {episodeInfo(item)}else{biography}
                            }.frame(minHeight:max(0,geo.size.height-90),alignment:.bottomLeading)
                        }.id(episode)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    Group {
                        if browsing {episodeBrowser}else{sources}
                    }.frame(width:min(460,geo.size.width*0.46))
                }.padding(18)
            }.frame(width:geo.size.width,height:geo.size.height).clipped()
        }
        .task {
            full=(try? await Catalog.details(film)) ?? film
            if let item=full,item.rating==nil {full=await IMDbRatings.shared.filling(item)}
            if let genre=info.genres?.first {moreFilms=(try? await Catalog.listing(film.type,"",genre:genre)) ?? []}
        }
        .sheet(isPresented:Binding(get:{!person.isEmpty},set:{if !$0{person=""}})){
            CreditPage(name:person,known:related+moreFilms+[info]){f in person="";navigate(f)}
        }
        .sheet(isPresented:$seasonSheet,onDismiss:{
            if !seasonJobs.isEmpty {queue(seasonJobs)}
        }){
            SeasonPanel(film:film,episodes:episodes.filter{$0.season==currentEpisode?.season},manifest:manifest,quality:quality,filter:filter,englishOnly:sourceLanguage != .all,folder:Preferences.folder(folder,film)){seasonJobs=$0}
        }
        .task(id:[episode,String(retry),manifest,extra,String(shortsEnabled),String(archiveEnabled)]){
            busy=true;issue="";results=[];quality="All";provider=""
            do{
                if archiveItem || openMovie {
                    sourceLanguage = .all
                    guard !archiveItem || archiveEnabled else {issue="Internet Archive is disabled in Resources.";busy=false;return}
                    let rows=try await OpenLibrary.releases(film)
                    try Task.checkCancellation()
                    results=rows
                }else if browsing {
                    if episodes.isEmpty {
                        let rows=try await Catalog.episodes(film.id)
                        try Task.checkCancellation()
                        episodes=Episode.browseOrder(rows)
                        let points=ViewingHistory.shared.items
                        let suggested=Preferences.privateMode ? nil:shelf.suggested(film,episodes,points)
                        season=suggested?.season ?? episodes.first?.season ?? 1
                        if let target=episodes.first(where:{$0.id==initialEpisode}) {
                            season=target.season
                            returnTo=target.id
                            episode=target.id
                            return
                        }
                        if episodes.isEmpty {issue="No episodes listed."}
                    }
                }else if let e=currentEpisode,(Shelf.date(e.released) ?? .distantPast)>Date(){
                    issue="This episode hasn’t aired yet."
                }else{
                    let id=film.id+(episode.isEmpty ? "" : ":"+episode)
                    let found=try await Catalog.releases(manifest,film.type,id)
                    try Task.checkCancellation()
                    results=found
                }
            }catch{if Task.isCancelled{return};if browsing {issue="Couldn’t load episodes.";busy=false;return};issue=archiveItem || openMovie ? "Torrent unavailable or blocked by file screening. Check the original listing.":"Unable to load sources. "+error.localizedDescription}
            if !Task.isCancelled {busy=false}
        }
    }

    private var seasons:[Int] { Array(Set(episodes.map(\.season))).sorted() }
    private func seasonLabel(_ n:Int)->String { n==0 ? "Specials" : "Season "+String(n) }
    private func changeSeason(_ delta:Int){
        guard let i=seasons.firstIndex(of:season),seasons.indices.contains(i+delta) else{return}
        season=seasons[i+delta];returnTo=""
    }
    private func thumbnail(_ item:Episode,width:CGFloat)->some View {
        AsyncImage(url:item.thumbnail.flatMap(URL.init(string:))){phase in
            if let image=phase.image {image.resizable().scaledToFill()}
            else {ZStack{Color.white.opacity(0.08);Image(systemName:"tv").foregroundStyle(.secondary)}}
        }.frame(width:width,height:width*9/16).clipped().clipShape(PixelFrame())
    }
    private func episodeRow(_ item:Episode,suggestion:String)->some View {
        let key=film.id+":"+item.id
        let progress=viewing.status(key,watched:shelf.data.episodes.contains(key))
        let watched=progress?.completed==true
        let date=Shelf.date(item.released)
        let upcoming=(date ?? .distantPast)>Date()
        let next=item.id==suggestion && !privateViewing
        let showSources:()->Void = {
            returnTo=item.id
            results=[];issue="";busy=true;filter="";quality="All";provider=""
            episode=item.id
        }
        let point=watched || upcoming ? nil:viewing.resumePoint(film,episode:item.id)
        let chooseEpisode:()->Void = {
            if let point {resume(point)} else {showSources()}
        }
        return Button(action:chooseEpisode) {
            HStack(spacing:12){
                thumbnail(item,width:112)
                    .overlay(alignment:.bottom){
                        if let progress,progress.fraction>0 {
                            ProgressView(value:progress.fraction).tint(.white).background(.black.opacity(0.65))
                        }
                    }
                    .overlay(alignment:.topTrailing){
                        if watched {Image(systemName:"checkmark").font(.caption.bold()).padding(4).background(.black.opacity(0.82),in:PixelFrame()).padding(4)}
                    }
                VStack(alignment:.leading,spacing:5){
                    Text("\(item.number). "+(item.name ?? "Episode \(item.number)")).font(.headline).lineLimit(2)
                    if let date {Text(date.formatted(date:.abbreviated,time:.omitted)).foregroundStyle(.secondary).font(.caption)}
                    if let progress {Text(progress.label).font(.caption.bold()).monospacedDigit()}
                    if upcoming {Text("UPCOMING").font(.caption2.bold())}
                    else if point != nil {Text("RESUME").font(.caption2.bold())}
                    else if next {Text("UP NEXT").font(.caption2.bold())}
                }
                Spacer(minLength:0)
                Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
            }.padding(7).background(Color.white.opacity(next ? 0.13:0.035),in:PixelFrame()).contentShape(Rectangle())
        }.buttonStyle(.plain).help(item.overview ?? item.description ?? item.label).browseKey(.detail,action:chooseEpisode)
        .contextMenu {
            if point != nil {Button("Choose another source…",action:showSources)}
            Button(watched ? "Mark episode unwatched":"Mark episode watched"){
                shelf.setWatched(film,episodes:[item],watched:!watched)
            }.disabled(privateViewing || (upcoming && !watched))
        }
    }
    private var episodeBrowser:some View {
        VStack(alignment:.leading,spacing:14){
            HStack{
                PixelHeading("Episodes",unit:1.6)
                Spacer()
                Text(String(episodes.count)).monospacedDigit().foregroundStyle(.secondary)
                if !privateViewing && !episodes.isEmpty {
                    Menu {
                        let rows=episodes.filter{$0.season==season}
                        Button("Mark released episodes watched"){
                            shelf.setWatched(film,episodes:rows.filter{(Shelf.date($0.released) ?? .distantPast)<=Date()},watched:true)
                        }
                        Button("Mark season unwatched"){shelf.setWatched(film,episodes:rows,watched:false)}
                    } label:{Image(systemName:"checkmark.circle")}.fixedSize().help("Season watched status")
                }
            }
            if episodes.isEmpty {
                Spacer()
                if busy {PixelLoading().frame(maxWidth:.infinity)}
                else {
                    Text(issue.isEmpty ? "No episodes listed.":issue)
                    Button("Retry"){retry+=1}
                }
                Spacer()
            }else{
                HStack{
                    Button{changeSeason(-1)}label:{Image(systemName:"chevron.left")}.disabled(season==seasons.first).help("Previous season")
                        .browseKey(.detail){changeSeason(-1)}
                    Picker("Season",selection:$season){
                        ForEach(seasons,id:\.self){n in Text(seasonLabel(n)).tag(n)}
                    }.labelsHidden().frame(maxWidth:.infinity)
                    Button{changeSeason(1)}label:{Image(systemName:"chevron.right")}.disabled(season==seasons.last).help("Next season")
                        .browseKey(.detail){changeSeason(1)}
                }.controlSize(.large)
                ScrollViewReader{proxy in
                    ScrollView{
                        LazyVStack(spacing:8){
                            let suggestion=suggestedID
                            ForEach(episodes.filter{$0.season==season}){item in
                                episodeRow(item,suggestion:suggestion).id(item.id)
                            }
                        }
                    }.id(season)
                    .task(id:season){
                        let target=returnTo.isEmpty ? suggestedID:returnTo
                        if episodes.contains(where:{$0.season==season && $0.id==target}) {
                            await Task.yield()
                            proxy.scrollTo(target,anchor:.center)
                        }
                    }
                }
            }
        }.padding(16).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .background(Color(white:0.07).opacity(0.92),in:PixelFrame())
    }
    private func episodeInfo(_ item:Episode)->some View {
        VStack(alignment:.leading,spacing:13){
            Text(info.name).font(.headline).foregroundStyle(.secondary)
            thumbnail(item,width:200)
            Text(item.name ?? "Episode \(item.number)").font(.system(size:28,weight:.bold))
            HStack{
                Text("S\(item.season) E\(item.number)")
                if let date=Shelf.date(item.released) {Text(date.formatted(date:.abbreviated,time:.omitted))}
                if let runtime=info.runtime {Text(runtime)}
            }.font(.subheadline.bold())
            Text(item.overview ?? item.description ?? "No episode synopsis available.").lineSpacing(5)
            if let url=URL(string:"https://www.justwatch.com/"+(Locale.current.region?.identifier.lowercased() ?? "us")+"/search?q="+(info.name.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? "")){
                Link("Where to watch · JustWatch ↗",destination:url)
            }
            HStack{TrailerButton(film:info);Button("All episodes"){episode=""}}
        }.padding(10).frame(maxWidth:.infinity,alignment:.leading).shadow(color:.black,radius:3)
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
            if archiveItem,let url=URL(string:"https://archive.org/details/"+film.id.dropFirst(3)) {
                Link("Original listing and rights ↗",destination:url)
            }else if openMovie {
                Link("Blender open movies ↗",destination:URL(string:"https://studio.blender.org/films/")!)
            }
            if let query=info.name.addingPercentEncoding(withAllowedCharacters:.alphanumerics),
               let url=URL(string:"https://tv.apple.com/search?term="+query) {
                HStack{
                    Link("Apple TV ↗",destination:url)
                    let country=Locale.current.region?.identifier.lowercased() ?? "us"
                    if let guide=URL(string:"https://www.justwatch.com/"+country+"/search?q="+query) {
                        Link("Where to watch · JustWatch ↗",destination:guide)
                    }
                }
            }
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
            Text(archiveItem ? "Internet Archive" : openMovie ? "WebTorrent · Blender" : sources.isEmpty ? "Playback options" : sources.count==1 ? (URL(string:sources[0])?.host ?? "Sources") : "\(sources.count) source providers").font(.headline)
            if let point=viewing.resumePoint(film,episode:currentEpisode?.id) {
                Button {resume(point)} label:{
                    Label("Resume at "+String(format:"%d:%02d",point.seconds/60,point.seconds%60),systemImage:"play.fill")
                }.controlSize(.large).help("Resume using the last source")
            }
            if let item=currentEpisode {
                Button{episode=""}label:{Label(item.label,systemImage:"chevron.left").font(.headline).lineLimit(2)}.buttonStyle(.plain).help("Back to episodes")
                Button("Download season \(item.season)…"){seasonSheet=true}.disabled(sources.isEmpty)
                let destination=Preferences.folder(folder,film)
                Label(URL(filePath:destination).lastPathComponent,systemImage:"folder").font(.caption).lineLimit(1).help(destination)
            }
            HStack{
                Picker("Language",selection:$sourceLanguage){
                    ForEach(SourceLanguage.allCases,id:\.self){mode in Text(mode.rawValue).tag(mode)}
                }.labelsHidden()
                Picker("Quality",selection:$quality){
                    Text("All qualities").tag("All")
                    ForEach(Set(results.map(\.quality)).sorted(),id:\.self){Text($0)}
                }.labelsHidden()
            }
            let hosts=Set(results.compactMap(\.provider)).sorted()
            if hosts.count>1 {
                Picker("Provider",selection:$provider){
                    Text("All providers").tag("")
                    ForEach(hosts,id:\.self){host in Text(host).tag(host)}
                }.labelsHidden()
            }
            TextField("Filter releases",text:$filter)
            let available=availableReleases
            let matches=sourceLanguage.apply(available)
            let firstOther=sourceLanguage == .preferred ? matches.firstIndex(where:{!$0.english}):nil
            let _=preferred
            if !busy,let pick=matches.first,let rank=pick.rank,rank.recommended {
                VStack(alignment:.leading,spacing:7){
                    Label("Smart Pick · English",systemImage:"sparkles").font(.headline).foregroundStyle(.white)
                    if let host=pick.provider {Text(host).font(.caption).foregroundStyle(.secondary)}
                    Text(rank.health.0+" availability · "+rank.summary).font(.callout).monospacedDigit().fixedSize(horizontal:false,vertical:true)
                    HStack {
                        Button("Watch",systemImage:"play.fill"){select(pick,currentEpisode,true,Alternate.options(matches,excluding:pick,title:film.name))}
                            .buttonStyle(.borderedProminent).tint(Color(white:0.55))
                        Button("Download…",systemImage:"arrow.down.to.line"){select(pick,currentEpisode,false,[])}
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(10)
                .background(.white.opacity(0.12),in:PixelFrame())
                .help(pick.title ?? "Best English match for your filters")
            } else if sourceLanguage != .all && !busy && !matches.isEmpty && firstOther != 0 {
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
                        if sources.isEmpty && !archiveItem && !openMovie {
                            Text("No custom sources configured").font(.headline)
                            SettingsLink{Text("Manage sources")}
                        } else if results.isEmpty {
                            Text("No compatible sources returned").font(.headline)
                            Button("Retry"){retry+=1}
                        } else if !available.isEmpty && sourceLanguage == .strict {
                            Text("None of the \(available.count) results are marked English.")
                            Button("Show all languages"){sourceLanguage = .all}
                        } else {
                            Text("Your filters hide all \(results.count) results.")
                            Button("Clear filters"){filter="";quality="All";provider="";sourceLanguage = .preferred}
                        }
                    } else {
                        ForEach(Array(matches.enumerated()),id:\.offset){index,source in
                            if index==firstOther {
                                VStack(alignment:.leading,spacing:4){
                                    Text("Other or unmarked languages · \(matches.count-index)").font(.headline)
                                    Text("English audio is unconfirmed. Check the audio tracks before choosing.").font(.caption).foregroundStyle(.secondary)
                                }.padding(.vertical,6)
                            }
                            VStack(alignment:.leading,spacing:8){
                                HStack{
                                    if let rank=source.rank {Circle().fill(rank.health.1).frame(width:9,height:9).help("Estimated health · "+rank.health.0)}
                                    Text(source.quality).bold().foregroundStyle(.white)
                                    Spacer()
                                    Button{select(source,currentEpisode,true,[])} label:{PixelGlyph("play.fill",size:14)}
                                        .buttonStyle(.borderedProminent).help("Watch").accessibilityLabel("Watch")
                                        .browseKey(.detail){select(source,currentEpisode,true,[])}
                                    Button{select(source,currentEpisode,false,[])} label:{PixelGlyph("arrow.down.circle",size:14)}
                                        .help("Download…").accessibilityLabel("Download")
                                        .browseKey(.detail){select(source,currentEpisode,false,[])}
                                }
                                if sources.count>1,let provider=source.provider {Text(provider).font(.caption).foregroundStyle(.secondary)}
                                Text(source.title ?? "Torrent").font(.callout).lineLimit(5).foregroundStyle(.white.opacity(0.83))
                            }.padding(12).background(.white.opacity(0.07),in:PixelFrame())
                        }
                    }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
            Text("Watch downloads to a temporary cache. Peers can see your IP and receive pieces while you watch. Only use content you may share.").font(.caption).foregroundStyle(.secondary)
        }.padding(16).background(Color(white:0.09).opacity(0.93),in:PixelFrame())
    }
}

private struct ContinueWatching:View {
    @ObservedObject var shelf=Shelf.shared
    let open:(Film)->Void
    let chooseEpisode:(Film,Episode)->Void
    @ObservedObject var history=ViewingHistory.shared
    let resume:(WatchPoint)->Void

    private func time(_ seconds:Int)->String {
        String(format:"%d:%02d:%02d",seconds/3600,seconds/60%60,seconds%60)
    }

    var body:some View {
        let shows=shelf.continuingShows(history.items)
        let active=Set(history.items.compactMap{$0.film?.id})
        if !shows.isEmpty || history.items.contains(where:{$0.film?.type != "series"}) {
            VStack(alignment:.leading,spacing:12){
                PixelHeading("Continue Watching")
                ScrollView(.horizontal,showsIndicators:false){
                    LazyHStack(spacing:16){
                        ForEach(shows.filter{active.contains($0.id)}){film in
                            ShowCard(film:film,point:shelf.unfinished(film,history.items),removable:true,open:open,resume:resume,chooseEpisode:chooseEpisode)
                        }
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
                            }.buttonStyle(.plain).browseKey{resume(point)}
                            .overlay(alignment:.topTrailing){
                                Button{history.remove(point.id)} label:{
                                    Image(systemName:"xmark").padding(7).background(.black.opacity(0.7),in:Circle())
                                }.buttonStyle(.plain).padding(7).help("Remove from Continue Watching")
                            }
                        }
                        ForEach(shows.filter{!active.contains($0.id)}){film in
                            ShowCard(film:film,point:nil,removable:true,open:open,resume:resume,chooseEpisode:chooseEpisode)
                        }
                    }
                }
            }
        }
    }
}
