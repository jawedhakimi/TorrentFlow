import SwiftUI
import Network

final class Connectivity:ObservableObject {
    static let shared=Connectivity()
    private let monitor=NWPathMonitor()
    @Published var offline=false
    private init(){
        monitor.pathUpdateHandler={ [weak self] path in
            DispatchQueue.main.async{self?.offline=path.status == .unsatisfied}
        }
        monitor.start(queue:DispatchQueue(label:"Pixel connectivity"))
    }
}

struct PixelLoading:View {
    @Environment(\.accessibilityReduceMotion) var still
    var body:some View {
        TimelineView(.periodic(from:.now,by:0.18)){time in
            HStack(spacing:4){
                ForEach(0..<5,id:\.self){index in
                    Rectangle().fill(.white).frame(width:6,height:6)
                        .opacity(still || Int(time.date.timeIntervalSince1970*5)%5==index ? 1:0.27)
                }
            }.frame(height:20)
        }.accessibilityLabel("Loading")
    }
}

struct HoverClip:View {
    let film:Film
    @ViewState private var url:URL?
    @ViewState private var failed=false
    @ViewState private var loading=true
    var body:some View {
        Group {
            if let url,!failed {
                TrailerWebView(url:url,loading:$loading,failed:$failed)
                    .frame(width:320,height:180).scaleEffect(0.55).frame(width:176,height:99)
            } else {Text(film.description ?? "View details").font(.caption).lineLimit(4)}
        }.clipped().allowsHitTesting(false)
        .task(id:film.id){
            try? await Task.sleep(for:.milliseconds(600))
            guard !Task.isCancelled else{return}
            var trailer=film.trailer
            if trailer==nil {trailer=try? await Catalog.details(film).trailer}
            guard let trailer,!Task.isCancelled else{return}
            url=URL(string:trailer.absoluteString+"&mute=1&controls=0&end=15")
            try? await Task.sleep(for:.seconds(16))
            if !Task.isCancelled {url=nil}
        }
    }
}

struct CollectionEditor:View {
    @ObservedObject var shelf=Shelf.shared
    @Binding var collection:String
    @ViewState private var draft=""
    @ViewState private var editing=false
    var body:some View {
        if collection != "Favorites" {
            Button("Edit collection…"){draft=collection;editing=true}
                .popover(isPresented:$editing){
                    VStack(alignment:.leading,spacing:12){
                        TextField("Collection name",text:$draft)
                        let name=draft.trimmingCharacters(in:.whitespacesAndNewlines)
                        Button("Rename"){
                            var copy=shelf.data
                            copy.groups[name]=copy.groups.removeValue(forKey:collection)
                            let cover=copy.covers?.removeValue(forKey:collection)
                            copy.covers?[name]=cover
                            shelf.data=copy;collection=name;editing=false
                        }.disabled(name.isEmpty || name=="Favorites" || shelf.data.groups[name] != nil)
                        Text("Choose a cover").font(.headline)
                        let entries=shelf.data.groups[collection] ?? []
                        if entries.isEmpty {Text("Add a title to choose its artwork.")}
                        ScrollView(.horizontal){
                            LazyHStack{
                                ForEach(entries){film in
                                    Button{
                                        var covers=shelf.data.covers ?? [:]
                                        covers[collection]=film.id;shelf.data.covers=covers;editing=false
                                    } label:{OfflinePoster(film:film).frame(width:72,height:108).clipped()}
                                    .buttonStyle(.plain).help(film.name)
                                }
                            }
                        }
                    }.frame(width:330).padding()
                }
        }
    }
}

extension DiscoveryAPI {
    static func find(_ term:String,mode:String) async throws->[Film] {
        let safe=String(term.prefix(100)).replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"\"",with:"\\\"").replacingOccurrences(of:"\n",with:" ").replacingOccurrences(of:"\r",with:" ")
        let role=mode=="Director" ? "P57":"P161"
        let filter=mode=="Keyword" ? """
        SERVICE wikibase:mwapi {
            bd:serviceParam wikibase:endpoint "www.wikidata.org"; wikibase:api "EntitySearch";
                mwapi:search "\(safe)"; mwapi:language "en"; wikibase:limit "6".
            ?topic wikibase:apiOutputItem mwapi:item.
        }
        ?film (wdt:P921|wdt:P136) ?topic.
        """ : """
        ?person rdfs:label "\(safe)"@en; wdt:P31 wd:Q5.
        ?film wdt:\(role) ?person.
        """
        let data=try await query("""
        SELECT DISTINCT ?id ?title ?kind WHERE {
        \(filter)
        VALUES ?kind {wd:Q11424 wd:Q5398426 wd:Q506240}
        ?film wdt:P31 ?kind; wdt:P345 ?id; rdfs:label ?title.
        FILTER(lang(?title)="en")
        } LIMIT 100
        """)
        var seen=Set<String>()
        return data.compactMap{row in
            guard let id=row["id"]?.value,id.range(of:"^tt[0-9]+$",options:.regularExpression) != nil,
                  let name=row["title"]?.value,seen.insert(id).inserted else{return nil}
            let type=row["kind"]?.value.hasSuffix("Q11424")==true ? "movie":"series"
            return Film(id:id,name:name,type:type,poster:"https://images.metahub.space/poster/medium/"+id+"/img",background:nil,description:nil,releaseInfo:nil,imdbRating:nil,genres:nil)
        }
    }
}
