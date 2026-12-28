import SwiftUI
import UserNotifications

enum HomeRow:String,Codable,CaseIterable {
    case resume="Continue Watching",fresh="Recently released",spotlight="Spotlight",picks="For You",saved="Watch Later"
    case because="Because you watched",rated="Top rated"
}

extension Shelf {
    var homeRows:[HomeRow] {
        var seen=Set<HomeRow>()
        return ((data.layout ?? [])+HomeRow.allCases).filter{seen.insert($0).inserted}
    }
    var shows:[Film] {
        let hidden=Set(data.dismissed ?? [])
        var seen=Set<String>()
        let history=data.recent+data.watched+data.favorites
        return history.filter{$0.type=="series" && !hidden.contains($0.id) && seen.insert($0.id).inserted}
    }
    func continuingShows(_ points:[WatchPoint])->[Film] {
        let hidden=Set(data.dismissed ?? [])
        var seen=Set<String>()
        let candidates=points.compactMap(\.film)+data.recent+data.watched
        return candidates.filter{$0.type=="series" && !hidden.contains($0.id) && seen.insert($0.id).inserted}
    }
    func favorite(_ f:Film)->Bool {data.favorites.contains{$0.id==f.id}}
    func dismissShow(_ film:Film) {
        data.dismissed=Array(Set((data.dismissed ?? [])+[film.id]))
    }
    static func date(_ raw:String?)->Date? {
        guard let raw else{return nil}
        let iso=ISO8601DateFormatter()
        if let d=iso.date(from:raw.count==10 ? raw+"T00:00:00Z":raw){return d}
        iso.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        return iso.date(from:raw)
    }
    static func ordered(_ episodes:[Episode])->[Episode] {
        episodes.filter{$0.season>0 && $0.number>0}.sorted{($0.season,$0.number)<($1.season,$1.number)}
    }
    func suggested(_ film:Film,_ episodes:[Episode],_ points:[WatchPoint])->Episode? {
        let list=Self.ordered(episodes)
        if let point=unfinished(film,points),let e=list.first(where:{$0.id==point.episode}) {return e}
        let completed=data.episodes
        let last=data.lastEpisode?[film.id]
        let index=list.firstIndex{$0.id==last} ?? list.lastIndex{completed.contains(film.id+":"+$0.id)}
        let start=(index ?? -1)+1
        return list.dropFirst(start).first{!completed.contains(film.id+":"+$0.id) && (Self.date($0.released) ?? .distantPast)<=Date()}
    }
    func unfinished(_ film:Film,_ points:[WatchPoint])->WatchPoint? {
        points.first{$0.film?.id==film.id && $0.episode != nil && !data.episodes.contains(film.id+":"+($0.episode ?? ""))}
    }
    @MainActor func poll() async {
        guard data.alerts==true,!Preferences.privateMode,!checking else{return}
        checking=true
        defer{checking=false}
        let profile=Preferences.profile
        for film in data.favorites where film.type=="series" {
            guard Preferences.profile==profile,!Preferences.privateMode,data.alerts==true else{return}
            let now=Date()
            guard let since=data.checked?[film.id] else{var dates=data.checked ?? [:];dates[film.id]=now;data.checked=dates;continue}
            guard let list=try? await Catalog.episodes(film.id),profile==Preferences.profile,!Preferences.privateMode,data.alerts==true,favorite(film),data.checked?[film.id]==since else{continue}
            if let newest=Self.ordered(list).last(where:{guard let date=Self.date($0.released) else{return false};return date>since && date<=now}){
                let content=UNMutableNotificationContent()
                content.title=film.name
                content.body="New episode · "+newest.label
                content.sound = .default
                do {try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:UUID().uuidString,content:content,trigger:nil))}
                catch {continue}
            }
            if profile==Preferences.profile && favorite(film) {data.checked?[film.id]=now}
        }
    }
}

struct Heart:View {
    @ObservedObject var shelf=Shelf.shared
    let film:Film
    var body:some View {
        let saved=shelf.favorite(film)
        Button {shelf.toggle(film,group:"Favorites")} label:{
            Image(systemName:saved ? "heart.fill":"heart").font(.system(size:15,weight:.bold))
                .frame(width:30,height:30).foregroundStyle(saved ? Color.black:Color.white)
                .background(saved ? Color.white:Color.black.opacity(0.82),in:PixelFrame())
        }.buttonStyle(.plain).help(saved ? "Remove from favorites":"Favorite and follow")
    }
}

struct ShowRail:View {
    @ObservedObject var shelf=Shelf.shared
    @ObservedObject var history=ViewingHistory.shared
    let shows:[Film]
    let removable:Bool
    let open:(Film)->Void
    let resume:(WatchPoint)->Void
    let chooseEpisode:(Film,Episode)->Void
    var body:some View {
        if !shows.isEmpty {
            VStack(alignment:.leading,spacing:10) {
                PixelHeading(removable ? "Your shows":"Watch next")
                ScrollView(.horizontal) {
                    LazyHStack(spacing:16) {
                        ForEach(shows){film in
                            ShowCard(film:film,point:shelf.unfinished(film,history.items),removable:removable,open:open,resume:resume,chooseEpisode:chooseEpisode)
                        }
                    }
                }
            }
        }
    }
}

struct ShowCard:View {
    @ObservedObject var shelf=Shelf.shared
    let film:Film
    let point:WatchPoint?
    let removable:Bool
    let open:(Film)->Void
    let resume:(WatchPoint)->Void
    let chooseEpisode:(Film,Episode)->Void
    @ViewState private var episodes:[Episode]?
    var label:String {
        if let p=point,let e=p.episode {return "Resume S"+e.replacingOccurrences(of:":",with:" E")+" · "+String(format:"%d:%02d",p.seconds/60,p.seconds%60)}
        guard let episodes else{return "View episodes"}
        if let e=shelf.suggested(film,episodes,[]) {return "Next · S\(e.season) E\(e.number)"}
        return episodes.isEmpty ? "View episodes":"Caught up"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:6){
            Button {open(film)} label:{
                VStack(alignment:.leading,spacing:6){
                    AsyncImage(url:(film.background ?? film.poster).flatMap(URL.init(string:))){img in
                        img.resizable().scaledToFill()
                    }placeholder:{Color.gray.opacity(0.18)}
                    .frame(width:222,height:122).clipShape(PixelFrame())
                    .overlay(alignment:.bottom){
                        if let p=point {ProgressView(value:min(1,Double(p.seconds)/Double(max(1,p.duration)))).tint(.white).padding(6)}
                    }
                    HStack {
                        Text(film.name).font(.headline).lineLimit(1)
                        Spacer(minLength:4)
                        Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("View series and all episodes").browseKey{open(film)}
            Button {
                if let point {resume(point)}
                else if let episodes,let next=shelf.suggested(film,episodes,[]) {
                    chooseEpisode(film,next)
                } else {open(film)}
            } label:{
                HStack(spacing:6){
                    Image(systemName:point==nil ? "rectangle.stack":"play.fill")
                    Text(label).font(.caption.bold()).lineLimit(1)
                    Spacer(minLength:0)
                }.padding(.horizontal,9).frame(height:28).background(.white.opacity(0.1),in:PixelFrame())
            }.buttonStyle(.plain)
        }.frame(width:222,alignment:.leading)
        .overlay(alignment:.topLeading){Heart(film:film).padding(5)}
        .overlay(alignment:.topTrailing){
            if removable {
                Button {shelf.dismissShow(film)} label:{
                    Image(systemName:"xmark").padding(8).background(.black.opacity(0.8),in:PixelFrame())
                }.buttonStyle(.plain).padding(5).help("Hide on Discover and keep progress")
            }
        }
        .task(id:point?.id){if point==nil {episodes=try? await Catalog.episodes(film.id)}}
    }
}

struct SidebarLayout:Codable,Equatable {
    static let watch=["Discover","Movies","TV Shows","Trending","Upcoming","Calendar","For You","Watch Later","Collections","History","Downloaded"]
    static let library=["All transfers","Downloads","Seeding","Paused","Scheduled"]
    var order=[String]()
    var hidden=Set<String>()
    var showStatus=true
    static func decode(_ data:Data)->Self {(try? JSONDecoder().decode(Self.self,from:data)) ?? Self()}
    func items(_ tags:[String])->[String] {
        let all=Self.watch+Self.library+Set(tags.filter{!$0.isEmpty}).sorted().map{"#"+$0}
        var seen=Set<String>()
        return (order+all).filter{all.contains($0) && seen.insert($0).inserted}
    }
    func visible(_ tags:[String])->[String] {
        let list=items(tags).filter{!hidden.contains($0)}
        return list.isEmpty ? ["Discover"]:list
    }
    static func label(_ key:String)->String {key.hasPrefix("#") ? "Tag · "+key.dropFirst():key}
}

private struct SidebarEditor:View {
    @Binding var draft:SidebarLayout
    let tags:[String]
    var body:some View {
        let rows=draft.items(tags)
        Section("Sidebar"){
            Text("Choose your destinations and move them into order. The first visible item opens at launch.").font(.caption)
            ForEach(rows,id:\.self){key in
                let index=rows.firstIndex(of:key) ?? 0
                HStack{
                    Toggle(SidebarLayout.label(key),isOn:Binding(get:{!draft.hidden.contains(key)},set:{on in
                        if on {draft.hidden.remove(key)}else{draft.hidden.insert(key)}
                    })).disabled(!draft.hidden.contains(key) && draft.visible(tags).count==1)
                    Spacer()
                    ForEach([-1,1],id:\.self){step in
                        let action=step<0 ? "Move up":"Move down"
                        Button{
                            var updated=rows
                            updated.swapAt(index,index+step)
                            draft.order=updated
                        }label:{Image(systemName:step<0 ? "chevron.up":"chevron.down")}
                        .disabled(!rows.indices.contains(index+step)).help(action)
                        .accessibilityLabel(action+" "+SidebarLayout.label(key))
                    }
                }
            }
            Toggle("Show transfer graph and speeds",isOn:$draft.showStatus)
            Button("Restore default sidebar"){draft=SidebarLayout()}
        }
    }
}

struct LayoutSettings:View {
    @Binding var sidebar:SidebarLayout
    let tags:[String]
    @ObservedObject var shelf=Shelf.shared
    @AppStorage("posterWidth") private var width=146.0
    @AppStorage("iconRail") private var compact=false
    @AppStorage("hoverPreview") private var hover=true
    @AppStorage("hoverTrailers") private var clips=false
    @ViewState private var issue=""
    var body:some View {
        Form {
            Section("Appearance"){
                Toggle("Compact sidebar",isOn:$compact)
                Toggle("Show previews on poster hover",isOn:$hover)
                Toggle("Play muted trailer clips on hover",isOn:$clips).disabled(!hover)
                Text("Available trailers load from YouTube after a short hover.").font(.caption)
                Slider(value:$width,in:120...218,step:2){Text("Poster width · \(Int(width))")}
            }
            SidebarEditor(draft:$sidebar,tags:tags)
            Section("Discover"){
                let rows=shelf.homeRows
                ForEach(rows.indices,id:\.self){i in
                    let row=rows[i]
                    HStack{
                        Image(systemName:"line.3.horizontal").foregroundStyle(.secondary).draggable(row.rawValue)
                        Toggle(row.rawValue,isOn:Binding(get:{shelf.data.hidden?.contains(row) != true},set:{ on in
                            var hidden=shelf.data.hidden ?? []
                            hidden.removeAll{$0==row}
                            if !on {hidden.append(row)}
                            shelf.data.hidden=hidden
                        }))
                        Spacer()
                        ForEach([-1,1],id:\.self){step in
                            Button {var changed=rows;changed.swapAt(i,i+step);shelf.data.layout=changed}
                            label:{Image(systemName:step<0 ? "chevron.up":"chevron.down")}
                                .disabled(!rows.indices.contains(i+step)).help(step<0 ? "Move up":"Move down")
                        }
                    }.dropDestination(for:String.self){values,_ in
                        guard let raw=values.first,let source=rows.firstIndex(where:{$0.rawValue==raw}) else{return false}
                        var updated=rows
                        updated.remove(at:source)
                        updated.insert(rows[source],at:i)
                        shelf.data.layout=updated
                        return true
                    }
                }
                .onMove{from,to in var moved=rows;moved.move(fromOffsets:from,toOffset:to);shelf.data.layout=moved}
                Button("Restore hidden shows"){shelf.data.dismissed=[]}.disabled((shelf.data.dismissed ?? []).isEmpty)
            }
            Section("Favorite TV shows"){
                Toggle("Notify me about new episodes",isOn:Binding(get:{shelf.data.alerts==true},set:{on in
                    if !on {shelf.data.alerts=false;return}
                    let profile=Preferences.profile
                    Task { @MainActor in
                        let ok=(try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]))==true
                        guard profile==Preferences.profile else{return}
                        shelf.data.alerts=ok
                        issue=ok ? "":"Check notification permissions in System Settings."
                        await shelf.poll()
                    }
                }))
                Text(issue.isEmpty ? "Checks Cinemeta every 30 minutes while Pixel is open and private viewing is off.":issue).font(.caption)
            }
        }
    }
}
