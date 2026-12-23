import SwiftUI

struct SeasonItem:Identifiable {
    let episode:Episode
    let release:Release?
    var id:String {episode.id}
    static func transfers(_ items:[SeasonItem],film:Film,folder:String)->[Transfer] {
        var jobs=[Transfer]()
        for item in items {
            guard let source=item.release,let link=source.magnet,let index=source.fileIdx,index>=0 else{continue}
            let e=item.episode
            if let i=jobs.firstIndex(where:{$0.source==link}) {
                if jobs[i].pack?.contains(index)==false {jobs[i].pack?.append(index)}
                jobs[i].episodeIDs?[index]=e.id
                jobs[i].displayName=film.name+" · Season \(e.season) · \(jobs[i].pack?.count ?? 0) files"
            }else{
                var j=Transfer(source:link,folder:folder)
                j.pack=[index]
                j.episodeIDs=[index:e.id]
                j.tag="TV Shows"
                j.displayName=film.name+" · "+e.label+" · "+source.quality
                j.film=film
                jobs.append(j)
            }
        }
        return jobs
    }
}
struct SeasonPanel:View {
    let film:Film
    let episodes:[Episode]
    let manifest:String
    let quality:String
    let filter:String
    let englishOnly:Bool
    @ViewState var folder:String
    let submit:([Transfer])->Void
    @ViewState private var found:[SeasonItem]=[]
    @ViewState private var excluded=Set<String>()
    @Environment(\.dismiss) var dismiss
    var selected:[SeasonItem]{found.filter{$0.release != nil && !excluded.contains($0.id)}}
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Text(film.name+" · Season \(episodes.first?.season ?? 0)").font(.title2.bold())
            Text((englishOnly ? "English" : "All languages")+" · \(quality == "All" ? "Any quality" : quality) "+filter)
            if found.count<episodes.count {
                ProgressView("Checking \(found.count) of \(episodes.count) episodes",value:Double(found.count),total:Double(episodes.count))
            }
            List(found){item in
                Toggle(isOn:Binding(get:{item.release != nil && !excluded.contains(item.id)},set:{on in
                    if on {excluded.remove(item.id)} else {excluded.insert(item.id)}
                })){
                    VStack(alignment:.leading){
                        Text(item.episode.label).bold()
                        Text(item.release?.title ?? "No matching indexed source or lookup failed").font(.caption).lineLimit(3)
                    }
                }.disabled(item.release==nil)
            }
            HStack{
                Text(folder).lineLimit(1).truncationMode(.middle)
                Button("Change folder…"){if let path=choose(true){folder=path}}
            }
            Text("Only selected files will be saved. Episodes sharing a torrent are grouped. Downloads continue seeding until paused.").font(.caption)
            HStack{
                Button("Cancel"){dismiss()}
                Spacer()
                Button("Download \(selected.count) of \(episodes.count) episodes"){
                    let jobs=SeasonItem.transfers(selected,film:film,folder:folder)
                    dismiss()
                    submit(jobs)
                }.disabled(selected.isEmpty || found.count<episodes.count).buttonStyle(.borderedProminent)
            }
        }.padding(24).frame(width:610,height:480)
        .task {
            for episode in episodes {
                if Task.isCancelled{return}
                let options=try? await Catalog.releases(manifest,"series",film.id+":"+episode.id)
                if Task.isCancelled{return}
                let best=options?.first{ r in
                    (r.fileIdx ?? -1)>=0 && (!englishOnly || r.rank?.recommended==true) && r.matches(englishOnly:englishOnly,quality:quality,filter:filter)
                }
                found.append(SeasonItem(episode:episode,release:best))
            }
        }
    }
}
