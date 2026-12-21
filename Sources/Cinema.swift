import SwiftUI

struct Cinema:View {
    let page,query,folder:String
    let watch:(Transfer)->Void
    let season:([Transfer])->Void
    @ViewState private var streaming=false
    @ViewState private var batch=[Transfer]()
    let choose:(Transfer)->Void
    @AppStorage("watchlist2") private var stored=Data()
    @AppStorage("manifest2") private var manifest=Catalog.standard
    @ViewState private var movies:[Film]=[]
    @ViewState private var shows:[Film]=[]
    @ViewState private var selected:Film?
    @ViewState private var pending:Transfer?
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
    var list:[Film] {saved.filter{query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)}}
    var hero:Film? { page=="Watchlist" ? list.first : movies.first ?? shows.first }
    func marked(_ f:Film)->Bool {saved.contains{$0.id==f.id}}
    func toggle(_ f:Film){
        var items=saved
        if marked(f){items.removeAll{$0.id==f.id}}else{items.insert(f,at:0)}
        if let data=try? JSONEncoder().encode(items){stored=data}
    }
    var body:some View {
        ScrollView{
            VStack(alignment:.leading,spacing:26){
                if let hero,query.isEmpty {
                    ZStack(alignment:.bottomLeading){
                        GeometryReader{ geo in
                            AsyncImage(url:URL(string:hero.background ?? "")){image in
                                image.resizable().scaledToFill()
                            } placeholder:{Color.indigo.opacity(0.35)}
                            .frame(width:geo.size.width,height:geo.size.height,alignment:.top).clipped()
                        }
                        LinearGradient(colors:[.black.opacity(0.94),.black.opacity(0.52),.clear],startPoint:.leading,endPoint:.trailing)
                        LinearGradient(colors:[.clear,.black.opacity(0.75)],startPoint:.center,endPoint:.bottom)
                        VStack(alignment:.leading,spacing:11){
                            Text("SPOTLIGHT").tracking(3).font(.caption.bold()).foregroundStyle(.mint)
                            Text(hero.name).font(.system(size:36,weight:.bold)).lineLimit(2)
                            Text((details[hero.id] ?? hero).summary).font(.subheadline.bold())
                            Text(hero.description ?? "").lineLimit(3).foregroundStyle(.white.opacity(0.85))
                            HStack{
                                Button{selected=hero} label:{Label("View details",systemImage:"info.circle.fill")}
                                    .buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black)
                                Button{toggle(hero)} label:{Image(systemName:marked(hero) ? "checkmark":"plus")}
                                    .help("Toggle watchlist")
                            }.controlSize(.large)
                        }.frame(maxWidth:430,alignment:.leading).padding(28)
                    }.frame(height:330).clipShape(RoundedRectangle(cornerRadius:20))
                }
                if busy {ProgressView().frame(maxWidth:.infinity)}
                if !issue.isEmpty {
                    Text(issue)
                    Button("Retry"){retry+=1}
                }
                if page=="Watchlist" { shelf("Saved titles",list) }
                else {
                    shelf(query.isEmpty ? "Popular movies":"Movies",movies)
                    shelf(query.isEmpty ? "Popular TV shows":"TV shows",shows)
                }
                if hero == nil && !busy && issue.isEmpty {
                    ContentUnavailableView(page=="Watchlist" && query.isEmpty ? "Save titles with the + button":"No results",systemImage:"film")
                }
                Button("Sources and privacy…"){settings=true}.buttonStyle(.link)
            }.padding(22).frame(maxWidth:.infinity,alignment:.leading)
        }.background(Color(white:0.065)).environment(\.colorScheme,.dark)
        .task(id:page+"|"+query+String(retry)){await load()}
        .sheet(item:$selected,onDismiss:{
            if !batch.isEmpty {let jobs=batch;batch=[];season(jobs)}
            else if let job=pending {pending=nil;if streaming {watch(job)} else {choose(job)}}
        }){ f in
            SourcePanel(film:details[f.id] ?? f,manifest:manifest,saved:marked(f),bookmark:{toggle(f)},folder:folder,queue:{jobs in batch=jobs;selected=nil}){release,episode,temporary in
                streaming=temporary
                guard let link=release.magnet else{return}
                var j=Transfer(source:link,folder:folder)
                j.sequential=true
                j.film=details[f.id] ?? f
                j.fileIndex=release.fileIdx.flatMap{$0 < 0 ? nil : $0}
                j.displayName=f.name+(episode.map{" · "+$0.label} ?? "")+" · "+release.quality
                j.tag=f.type=="movie" ? "Movies":"TV Shows"
                pending=j
                selected=nil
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
    @ViewBuilder func shelf(_ title:String,_ items:[Film])->some View {
        if !items.isEmpty {
            VStack(alignment:.leading,spacing:14){
                Text(title).font(.title2.bold())
                ScrollView(.horizontal,showsIndicators:false){
                    LazyHStack(alignment:.top,spacing:16){
                        ForEach(items){ f in
                            Button{selected=f} label:{
                                VStack(alignment:.leading,spacing:6){
                                    AsyncImage(url:URL(string:f.poster ?? "")){image in
                                        image.resizable().scaledToFill()
                                    }placeholder:{ZStack{Color.gray.opacity(0.2);Image(systemName:"film")}}
                                    .frame(width:146,height:216).clipShape(RoundedRectangle(cornerRadius:11))
                                    Text(f.name).font(.headline).lineLimit(1)
                                    HStack(spacing:4){
                                        Text(f.releaseInfo ?? "").foregroundStyle(.secondary).lineLimit(1)
                                        Spacer(minLength:0)
                                        if let rating=(details[f.id] ?? f).rating {Text(rating).foregroundStyle(.yellow).fixedSize()}
                                    }.font(.caption).task(id:f.id){await enrich(f)}
                                }.frame(width:146,alignment:.leading).contentShape(Rectangle())
                            }.buttonStyle(.plain).contextMenu{Button(marked(f) ? "Remove from watchlist":"Save to watchlist"){toggle(f)}}
                        }
                    }
                }
            }
        }
    }
    func load() async {
        movies=[];shows=[];issue="";busy=false
        guard page != "Watchlist" else{return}
        busy=true
        do {
            let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
            if !q.isEmpty {try await Task.sleep(for:.milliseconds(400))}
            if page != "TV Shows" {movies=try await Catalog.listing("movie",q)}
            if page != "Movies" {shows=try await Catalog.listing("series",q)}
        } catch {if Task.isCancelled{return};issue="Cinemeta · "+error.localizedDescription}
        if !Task.isCancelled {busy=false}
    }
}

struct SourcePanel:View{
    let film:Film
    let manifest:String
    @ViewState var saved:Bool
    let bookmark:()->Void
    let folder:String
    let queue:([Transfer])->Void
    let select:(Release,Episode?,Bool)->Void
    @ViewState private var seasonSheet=false
    @ViewState private var seasonJobs=[Transfer]()
    @ViewState private var trailer:URL?
    var currentEpisode:Episode? {episodes.first{$0.id==episode}}
    @Environment(\.dismiss) var dismiss
    @ViewState private var episodes:[Episode]=[]
    @ViewState private var episode=""
    @ViewState private var results:[Release]=[]
    @ViewState private var quality="All"
    @ViewState private var filter=""
    @ViewState private var issue=""
    @ViewState private var retry=0
    @ViewState private var busy=true
    var filtered:[Release] {
        results.filter{(quality=="All" || quality==$0.quality) && (filter.isEmpty || ($0.title ?? "").localizedCaseInsensitiveContains(filter))}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack{
                Text(film.name).font(.title.bold()).lineLimit(2)
                Spacer()
                Button(saved ? "Saved ✓":"+ Watchlist"){saved.toggle();bookmark()}
                Button("Close"){dismiss()}.keyboardShortcut(.cancelAction)
            }
            HStack{
                Text(film.summary).foregroundStyle(.secondary).lineLimit(1)
                if let url=trailer ?? film.trailer {Link("▶ Trailer",destination:url)}
                else if let url=film.trailerSearch {Link("Find trailer ↗",destination:url)}
                if let url=film.imdbURL {Link("View on IMDb ↗",destination:url)}
            }
            Text(film.description ?? "").lineLimit(4)
            if !episodes.isEmpty {
                HStack{
                Picker("Episode",selection:$episode){
                    ForEach(episodes){e in Text(e.label).tag(e.id)}
                }
                if let e=currentEpisode {
                    Button("Download season \(e.season)…"){seasonSheet=true}
                }
                }
            }
            Divider()
            HStack{
                Text(URL(string:manifest)?.host ?? "Sources").font(.headline)
                Spacer()
                TextField("Filter releases or languages",text:$filter).frame(width:210)
                Picker("Quality",selection:$quality){
                    ForEach(["All"]+Set(results.map(\.quality)).sorted(),id:\.self){Text($0)}
                }.frame(width:155)
            }
            if busy {ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity)}
            else if !issue.isEmpty {
                Text(issue)
                Button("Retry"){retry+=1}
                Spacer()
            } else if filtered.isEmpty {
                ContentUnavailableView("No matching torrent sources",systemImage:"magnifyingglass")
            } else {
                List(Array(filtered.enumerated()),id:\.offset){_,source in
                    HStack{
                        Text(source.quality).bold().foregroundStyle(.mint).frame(width:72)
                        Text(source.title ?? "Torrent").font(.callout).lineLimit(4)
                        Spacer()
                        Button("Watch"){select(source,currentEpisode,true)}.buttonStyle(.borderedProminent)
                        Button("Download…"){select(source,currentEpisode,false)}.buttonStyle(.bordered)
                    }.padding(.vertical,7)
                }.listStyle(.inset)
            }
            Text("Watch uses a temporary disk cache and shares pieces with peers. Stop streaming in the sidebar to clear it. Choose authorized content.").font(.caption).foregroundStyle(.secondary)
        }.padding(24).frame(width:730,height:530).preferredColorScheme(.dark)
        .task {
            if film.trailer==nil {trailer=(try? await Catalog.details(film))?.trailer}
        }
        .sheet(isPresented:$seasonSheet,onDismiss:{
            if !seasonJobs.isEmpty {queue(seasonJobs)}
        }){
            SeasonPanel(film:film,episodes:episodes.filter{$0.season==currentEpisode?.season},manifest:manifest,quality:quality,filter:filter,folder:folder){seasonJobs=$0}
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
}
