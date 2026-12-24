import SwiftUI

struct Cinema:View {
    let page,query,folder:String
    let watch:(Transfer,[Alternate])->Void
    let resume:(WatchPoint)->Void
    let season:([Transfer])->Void
    let choose:(Transfer)->Void
    @AppStorage("watchlist2"+Preferences.suffix) private var stored=Data()
    @AppStorage("manifest2") private var manifest=Catalog.standard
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
    var personal:Bool {["Collections","History","Watchlist","Calendar"].contains(page)}

    @AppStorage("catalogOrder") private var order=CatalogOrder.standard
    @ViewState private var selected:Film?
    var search:String {query.trimmingCharacters(in:.whitespacesAndNewlines)}
    var genres:[String] {Catalog.genres + (page=="Movies" ? [] : Catalog.seriesGenres)}
    var activeGenre:String {genres.contains(genre) && (search.isEmpty || page=="Watchlist") ? genre : ""}
    var key:[String] {[page,search,activeGenre]}
    @ViewState private var issue=""
    @ViewState private var busy=false
    @ViewState private var retry=0
    @ViewState private var settings=false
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
        guard page=="Watchlist" else{return titles}
        return saved.filter{ (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) &&
            (activeGenre.isEmpty || $0.genres?.contains(activeGenre)==true) }
    }
    func marked(_ f:Film)->Bool {saved.contains{$0.id==f.id}}
    func toggle(_ f:Film){
        var items=saved
        if marked(f){items.removeAll{$0.id==f.id}}else{items.insert(f,at:0)}
        if let data=try? JSONEncoder().encode(items){stored=data}
    }
    var body:some View {
        let ordered=order.sorted(list,details:details)
        VStack(spacing:0){
            if page=="Calendar" {
                AirCalendar(shows:saved,select:{selected=$0})
            }else{
            HStack{
                Text(search.isEmpty ? page : "Search results").font(.title2.bold())
                Spacer()
                if search.isEmpty || page=="Watchlist" {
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
                Button{filtering.toggle()}label:{Image(systemName:"line.3.horizontal.decrease.circle"+(filters.active ? ".fill":""))}
                    .help("Advanced filters").popover(isPresented:$filtering){FilterPanel(filter:$filters)}
                Button{settings=true} label:{Image(systemName:"gearshape")}.help("Sources and privacy")
            }.padding(.horizontal,22).padding(.vertical,14)
            if order == .newest || order == .oldest || filters.years != DiscoveryFilter.allYears {
                YearRangeSlider(years: $filters.years)
                    .padding(.horizontal, 22).padding(.bottom, 12)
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
                if page=="Discover" && !privacy && search.isEmpty && activeGenre.isEmpty {
                    ContinueWatching(resume:resume)
                }
                if let hero=ordered.first,query.isEmpty {
                    ZStack(alignment:.bottomLeading){
                        GeometryReader{ geo in
                            AsyncImage(url:URL(string:hero.background ?? "")){image in
                                image.resizable().scaledToFill()
                            } placeholder:{Color.indigo.opacity(0.35)}
                            .frame(width:geo.size.width,height:geo.size.height,alignment:.top).clipped()
                        }
                        LinearGradient(colors:[.black.opacity(0.94),.black.opacity(0.52),.clear],startPoint:.leading,endPoint:.trailing)
                        LinearGradient(colors:[.clear,.black.opacity(0.75)],startPoint:.center,endPoint:.bottom)
                            .contentShape(Rectangle()).onTapGesture{selected=hero}
                        VStack(alignment:.leading,spacing:11){
                            Text("SPOTLIGHT").tracking(3).font(.caption.bold()).foregroundStyle(.mint)
                            Text(hero.name).font(.system(size:36,weight:.bold)).lineLimit(2).onTapGesture{selected=hero}
                            Text((details[hero.id] ?? hero).summary).font(.subheadline.bold())
                            Text(hero.description ?? "").lineLimit(3).foregroundStyle(.white.opacity(0.85))
                                .onTapGesture{selected=hero}
                            HStack{
                                Button{selected=hero} label:{Label("View details",systemImage:"info.circle.fill")}
                                    .buttonStyle(.plain).padding(.horizontal,15).padding(.vertical,8)
                                    .foregroundStyle(.black).background(.white,in:Capsule())
                                Button{toggle(hero)} label:{Image(systemName:marked(hero) ? "checkmark":"plus")}
                                    .help("Toggle watchlist")
                            }.controlSize(.large)
                        }.frame(maxWidth:430,alignment:.leading).padding(28)
                    }.frame(height:330).clipShape(RoundedRectangle(cornerRadius:20))

                }
                if page=="Upcoming" {Text("Upcoming films · next 180 days · Wikidata").foregroundStyle(.secondary)}
                if page=="For You" && ordered.isEmpty {Text("Watch titles or add favorites to build personal recommendations.").foregroundStyle(.secondary)}
                grid(ordered)
                if busy {ProgressView().frame(maxWidth:.infinity)}
                else if !issue.isEmpty {
                    Text(issue)
                    Button("Retry"){advance()}
                } else if !offsets.isEmpty {
                    Button("Load more"){advance()}.frame(maxWidth:.infinity)
                        .onScrollVisibilityChange(threshold:0.1){visible in
                            if visible && !filters.active && page != "For You" && !busy && issue.isEmpty && !offsets.isEmpty {advance()}
                        }
                } else if list.isEmpty {
                    ContentUnavailableView(page=="Watchlist" && search.isEmpty && activeGenre.isEmpty ? "Save titles with the + button":"No results",systemImage:"film")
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
                    j.sequential=true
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
        .task(id:key+[String(retry)]){await load()}
        .task(id:key+[filters.language,String(unfiltered.count)]){
            languageIssue=""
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
        .sheet(isPresented:$settings){
            VStack(alignment:.leading,spacing:16){
                Text("Sources and privacy").font(.title2.bold())
                Text("Cinemeta receives searches and supplies artwork and metadata. Opening a title sends its ID to the configured provider. Torrent downloads expose your IP to peers.")
                Text("Stremio provider · HTTPS manifest URL").bold()
                TextField("Manifest URL",text:$manifest)
                Text("Use a trusted public provider without credentials. Only BitTorrent sources are supported. Settings are stored locally.")
                HStack{Button("Reset to Torrentio"){manifest=Catalog.standard};Spacer();Button("Done"){settings=false}}
            }.padding(24).frame(width:480)
        }
    }
    func grid(_ items:[Film])->some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:146),spacing:14)],alignment:.leading,spacing:20){
            ForEach(items){ f in
                Button{selected=f} label:{
                    VStack(alignment:.leading,spacing:6){
                        AsyncImage(url:URL(string:f.poster ?? "")){image in
                            image.resizable().scaledToFill()
                        }placeholder:{ZStack{Color.gray.opacity(0.2);Image(systemName:"film")}}
                        .frame(width:146,height:216).clipShape(RoundedRectangle(cornerRadius:11))
                        .overlay(alignment:.topTrailing){
                            if !privacy {Image(systemName:shelf.seen(f) ? "checkmark.circle.fill":"circle")
                                .foregroundStyle(shelf.seen(f) ? Color.mint:Color.white)
                                .background(.black.opacity(0.6),in:Circle()).padding(7).help(shelf.seen(f) ? "Watched":"Unwatched")}
                        }
                        Text(f.name).font(.headline).lineLimit(1)
                        HStack(spacing:4){
                            Text(f.releaseInfo ?? "").foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength:0)
                            if let rating=(details[f.id] ?? f).rating {Text(rating).foregroundStyle(.yellow).fixedSize()}
                        }.font(.caption).task(id:f.id){await enrich(f)}
                    }.frame(width:146,alignment:.leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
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
    @ViewState private var person=""
    @ViewState private var moreFilms=[Film]()
    @AppStorage("quality") var preferred="Auto"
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
                LinearGradient(colors:[.black.opacity(0.6),.black.opacity(0.2),Color(red:0.02,green:0.09,blue:0.09).opacity(0.99)],startPoint:.top,endPoint:.bottom)
                HStack(spacing:16) {
                    VStack(alignment:.leading){
                        Button(action:back){Label("Back",systemImage:"chevron.left")}
                            .keyboardShortcut(.cancelAction).controlSize(.large)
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
        .task(id:episode+"|"+String(retry)){
            busy=true;issue="";results=[];quality="All"
            do{
                if film.type=="series" && episode.isEmpty {
                    episodes=try await Catalog.episodes(film.id)
                    if let first=episodes.first(where:{$0.season>0}) ?? episodes.first {episode=first.id;return}
                    issue="No episodes listed."
                }else{
                    let id=film.id+(episode.isEmpty ? "" : ":"+episode)
                    results=try await Catalog.releases(manifest,film.type,id)
                }
            }catch{if Task.isCancelled{return};issue="Unable to load sources. "+error.localizedDescription}
            if !Task.isCancelled {busy=false}
        }
    }

    var biography:some View {
        VStack(alignment:.leading,spacing:15){
            Text(info.type=="movie" ? "MOVIE":"TV SERIES").tracking(2).font(.caption.bold()).foregroundStyle(.mint)
            Text(info.name).font(.system(size:36,weight:.bold)).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:12){
                Text([info.releaseInfo,info.runtime].compactMap{$0}.joined(separator:"   "))
                if let url=info.imdbURL {Link(info.rating ?? "IMDb ↗",destination:url).foregroundStyle(.yellow)}
            }.font(.headline)
            Text(info.description ?? film.description ?? "No synopsis available.").lineSpacing(5).fixedSize(horizontal:false,vertical:true)
            credits("Genres",info.genres)
            credits("Cast",info.cast)
            credits("Directed by",info.director)
            HStack {
                if let url=info.trailer ?? info.trailerSearch {
                    Link(destination:url){Label(info.trailer==nil ? "Find trailer":"Trailer",systemImage:"film")}
                        .padding(.horizontal,12).padding(.vertical,9).background(.white,in:Capsule()).foregroundStyle(.black)
                }
                Button{saved.toggle();bookmark()} label:{
                    Label(saved ? "Saved":"Watchlist",systemImage:saved ? "checkmark":"plus")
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
                else {ForEach(Array(values.prefix(6)),id:\.self){name in Button(name){person=name}.buttonStyle(.link).tint(.mint)}}
            }
        }
    }
    var sources:some View {
        VStack(alignment:.leading,spacing:12){
            Text(URL(string:manifest)?.host ?? "Sources").font(.headline)
            if !episodes.isEmpty {
                Picker("Episode",selection:$episode){
                    ForEach(episodes){e in Text(e.label).tag(e.id)}
                }.labelsHidden().frame(maxWidth:.infinity)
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
                    Label("Smart Pick · English",systemImage:"sparkles").font(.headline).foregroundStyle(.mint)
                    Text(rank.summary).font(.callout).monospacedDigit().fixedSize(horizontal:false,vertical:true)
                    HStack {
                        Button("Watch",systemImage:"play.fill"){select(pick,currentEpisode,true,Alternate.options(matches,excluding:pick,title:film.name))}
                            .buttonStyle(.borderedProminent).tint(.teal)
                        Button("Download…",systemImage:"arrow.down.to.line"){select(pick,currentEpisode,false,[])}
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(10)
                .background(.mint.opacity(0.12),in:RoundedRectangle(cornerRadius:12))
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
                                    Text(source.quality).bold().foregroundStyle(.mint)
                                    Spacer()
                                    Button{select(source,currentEpisode,true,[])} label:{Image(systemName:"play.fill")}
                                        .buttonStyle(.borderedProminent).help("Watch").accessibilityLabel("Watch")
                                    Button{select(source,currentEpisode,false,[])} label:{Image(systemName:"arrow.down.to.line")}
                                        .help("Download…").accessibilityLabel("Download")
                                }
                                Text(source.title ?? "Torrent").font(.callout).lineLimit(5).foregroundStyle(.white.opacity(0.83))
                            }.padding(12).background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:12))
                        }
                    }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
            Text("Watch uses a temporary disk cache and shares pieces with peers. Stop streaming in the sidebar to clear it. Choose authorized content.").font(.caption).foregroundStyle(.secondary)
        }.padding(16).background(Color(red:0.03,green:0.12,blue:0.12).opacity(0.93),in:RoundedRectangle(cornerRadius:22))
    }
}

private struct ContinueWatching:View {
    @ObservedObject var history=ViewingHistory.shared
    let resume:(WatchPoint)->Void

    private func time(_ seconds:Int)->String {
        String(format:"%d:%02d:%02d",seconds/3600,seconds/60%60,seconds%60)
    }

    var body:some View {
        if !history.items.isEmpty {
            VStack(alignment:.leading,spacing:12){
                Text("Continue Watching").font(.title2.bold())
                ScrollView(.horizontal,showsIndicators:false){
                    LazyHStack(spacing:16){
                        ForEach(history.items){point in
                            Button{resume(point)} label:{
                                VStack(alignment:.leading,spacing:6){
                                    ZStack(alignment:.bottomLeading){
                                        AsyncImage(url:URL(string:point.film?.background ?? point.film?.poster ?? "")){image in
                                            image.resizable().scaledToFill()
                                        } placeholder:{Color.teal.opacity(0.26)}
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
                                            .tint(.mint).frame(height:5)
                                    }.frame(width:228,height:124).clipShape(RoundedRectangle(cornerRadius:12))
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
