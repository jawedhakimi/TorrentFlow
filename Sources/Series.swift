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
        if checking {pollAgain=true;return}
        checking=true
        defer {
            checking=false
            if pollAgain {pollAgain=false;Task {await self.poll()}}
        }
        let profile=Preferences.profile
        let shows=Preferences.privateMode ? []:data.notificationShows
        let center=UNUserNotificationCenter.current()
        let pending=await center.pendingNotificationRequests().filter{$0.identifier.hasPrefix("episode.")}
        guard profile==Preferences.profile,!pollAgain else{return}
        let active=Set(shows.map(\.id))
        let retired=pending.filter{request in
            guard let route=EpisodeAlert(request.content.userInfo) else{return true}
            return route.profile != profile || !active.contains(route.show)
        }
        center.removePendingNotificationRequests(withIdentifiers:retired.map(\.identifier))
        let cacheKey="scheduledEpisodes"
        var scheduled=UserDefaults.standard.object(forKey:cacheKey) as? [String:Date] ?? [:]
        for request in retired {scheduled[request.identifier]=nil}
        UserDefaults.standard.set(scheduled,forKey:cacheKey)
        guard !shows.isEmpty,!Preferences.privateMode else{return}
        var upcoming=[String:EpisodeAlert]()
        var refreshed=Set<String>()
        for film in shows {
            guard profile==Preferences.profile,!Preferences.privateMode,!pollAgain else{return}
            let now=Date()
            let since=data.checked?[film.id] ?? now
            guard let list=try? await Catalog.episodes(film.id),!list.isEmpty,
                  profile==Preferences.profile,!Preferences.privateMode,data.notifies(film),!pollAgain else{continue}
            refreshed.insert(film.id)
            var released=[EpisodeAlert]()
            for episode in Self.ordered(list) {
                guard let alert=EpisodeAlert(film,episode,profile) else{continue}
                if alert.date>now {upcoming[alert.id]=alert}
                else if alert.date>since && scheduled[alert.id] != alert.date {released.append(alert)}
            }
            if let newest=released.last {
                do {try await center.add(newest.request(delayed:false,count:released.count))}
                catch {continue}
            }
            if profile==Preferences.profile && data.notifies(film) && !Preferences.privateMode && !pollAgain {
                var checked=data.checked ?? [:];checked[film.id]=now;data.checked=checked
            }
        }
        guard profile==Preferences.profile,!Preferences.privateMode,!pollAgain else{return}
        // Retain already queued alerts if Cinemeta was unreachable for a show.
        for request in pending {
            if let alert=EpisodeAlert(request.content.userInfo),alert.profile==profile,
               active.contains(alert.show),!refreshed.contains(alert.show),alert.date>Date() {
                upcoming[alert.id]=alert
            }
        }
        let queue=upcoming.values.sorted{($0.date,$0.id)<($1.date,$1.id)}.prefix(48)
        let wanted=Set(queue.map(\.id))
        let existing=Set(pending.map(\.identifier))
        let removed=existing.subtracting(wanted)
        center.removePendingNotificationRequests(withIdentifiers:Array(removed))
        scheduled=scheduled.filter{wanted.contains($0.key) || $0.value<=Date() && $0.value>Date().addingTimeInterval(-604800)}
        for alert in queue {
            guard profile==Preferences.profile,!Preferences.privateMode,!pollAgain else{break}
            if existing.contains(alert.id),scheduled[alert.id]==alert.date {continue}
            do {
                try await center.add(alert.request(delayed:true))
                scheduled[alert.id]=alert.date
                UserDefaults.standard.set(scheduled,forKey:cacheKey)
            } catch {continue}
        }
        UserDefaults.standard.set(scheduled,forKey:cacheKey)
    }
}

struct EpisodeAlert:Equatable {
    let profile,show,title,episode,label:String
    let date:Date
    var id:String {"episode.\(profile).\(show).\(episode)"}
    init?(_ film:Film,_ item:Episode,_ profile:String){
        guard let date=Shelf.date(item.released) else{return nil}
        self.profile=profile;show=film.id;title=film.name;episode=item.id;label=item.label;self.date=date
    }
    init?(_ info:[AnyHashable:Any]){
        guard let owner=info["profile"] as? String,let series=info["show"] as? String,
              let name=info["title"] as? String,let key=info["episode"] as? String,
              let description=info["label"] as? String,let time=info["release"] as? Double else{return nil}
        profile=owner;show=series;title=name;episode=key;label=description;date=Date(timeIntervalSince1970:time)
    }
    func request(delayed:Bool,count:Int=1)->UNNotificationRequest {
        let content=UNMutableNotificationContent()
        content.title=title
        content.body=count==1 ? "New episode · "+label : "\(count) new episodes · Latest · "+label
        content.sound = .default
        content.userInfo=["profile":profile,"show":show,"title":title,"episode":episode,"label":label,"release":date.timeIntervalSince1970]
        let trigger=delayed ? UNTimeIntervalNotificationTrigger(timeInterval:max(1,date.timeIntervalSinceNow),repeats:false):nil
        return UNNotificationRequest(identifier:id,content:content,trigger:trigger)
    }
}

final class EpisodeNotifications:NSObject,UNUserNotificationCenterDelegate,ObservableObject {
    static let shared=EpisodeNotifications()
    @Published var destination:EpisodeAlert?
    func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse,
                                withCompletionHandler completionHandler:@escaping ()->Void){
        guard response.actionIdentifier==UNNotificationDefaultActionIdentifier,
              let alert=EpisodeAlert(response.notification.request.content.userInfo) else{completionHandler();return}
        DispatchQueue.main.async {
            self.destination=alert
            NSApp.activate(ignoringOtherApps:true)
            completionHandler()
        }
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,
                                withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void){
        let episode=notification.request.identifier.hasPrefix("episode.")
        completionHandler(episode && !Preferences.privateMode ? [.banner,.list,.sound]:[])
    }
}

struct EpisodeBell:View {
    @ObservedObject private var shelf=Shelf.shared
    @ViewState private var requesting=false
    @ViewState private var denied=false
    let film:Film
    var body:some View {
        let on=shelf.data.notifies(film)
        let label=on ? "Turn off new episode alerts":"Notify me about new episodes"
        Button {
            if on {shelf.data.setBell(film,on:false);return}
            requesting=true
            let profile=Preferences.profile
            Task { @MainActor in
                defer {requesting=false}
                let allowed=(try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]))==true
                guard Preferences.profile==profile else{return}
                if allowed {shelf.data.setBell(film,on:true)} else {denied=true}
            }
        } label:{
            Image(systemName:on ? "bell.fill":"bell").font(.system(size:15,weight:.bold))
                .frame(width:30,height:30).foregroundStyle(on ? Color.black:Color.white)
                .background(on ? Color.white:Color.black.opacity(0.82),in:PixelFrame())
        }.buttonStyle(.plain).disabled(requesting).help(label).accessibilityLabel(label)
        .alert("Allow notifications for Pixel",isPresented:$denied){
            Button("OK",role:.cancel){}
        } message:{Text("Open System Settings → Notifications → Pixel, allow notifications, then click the bell again.")}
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
        }.buttonStyle(.plain).help(saved ? "Remove from favorites":"Add to favorites")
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
                Toggle("New episode alerts for favorite shows",isOn:Binding(get:{shelf.data.alerts==true},set:{on in
                    if !on {shelf.data.setFavoriteAlerts(false);return}
                    let profile=Preferences.profile
                    Task { @MainActor in
                        let ok=(try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]))==true
                        guard profile==Preferences.profile else{return}
                        shelf.data.setFavoriteAlerts(ok)
                        issue=ok ? "":"Check notification permissions in System Settings."
                        await shelf.poll()
                    }
                }))
                Text("Use the bell on a show to override this setting. Shows you follow individually keep their alerts when this switch is off.").font(.caption)
                if !(shelf.data.followedSeries ?? []).isEmpty || !(shelf.data.mutedSeries ?? []).isEmpty {
                    Button("Reset individual alerts to the favorites setting"){
                        var next=shelf.data
                        next.followedSeries=nil
                        next.mutedSeries=nil
                        shelf.data=next
                    }
                }
                Text(issue.isEmpty ? "Pixel checks Cinemeta every 30 minutes while open and schedules up to 48 upcoming episodes with macOS, even if you quit. Private viewing pauses alerts.":issue).font(.caption)
            }
        }
    }
}
