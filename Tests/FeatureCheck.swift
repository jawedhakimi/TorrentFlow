import SwiftUI
@main struct FeatureCheck {
    @MainActor static func main() async throws {
        setbuf(stdout,nil)
        precondition(storage.lastPathComponent=="session-library")
        let manager=FileManager.default
        try manager.createDirectory(at:storage,withIntermediateDirectories:true)
        let sample=Film(id:"tt1160419",name:"Dune",type:"movie",poster:nil,background:nil,description:nil,releaseInfo:"2021",imdbRating:"8.0",country:"United States",genres:["Drama"])
        var trailerFilm=sample
        precondition(trailerFilm.trailer == nil && TrailerWebView.allowed(trailerFilm.trailerSearch))
        trailerFilm.trailerStreams=[Film.Trailer(ytId:"../invalid/"), Film.Trailer(ytId:"abc12345_-Z")]
        guard let embed=trailerFilm.trailer else {fatalError("Valid trailer missing")}
        precondition(embed.host=="www.youtube-nocookie.com" && embed.path=="/embed/abc12345_-Z")
        precondition(URLComponents(url:embed,resolvingAgainstBaseURL:false)?.queryItems?.contains(URLQueryItem(name:"fs",value:"0")) == true)
        precondition(TrailerViewer.videoSize(in:CGSize(width:1440,height:850)) == CGSize(width:1280,height:720))
        let compact=TrailerViewer.videoSize(in:CGSize(width:1024,height:650))
        precondition(compact.width<=1024 && compact.height+48<=650 && compact.width*9==compact.height*16)
        precondition(TrailerWebView.request(for:embed).value(forHTTPHeaderField:"Referer") != nil)
        precondition(TrailerWebView.allowed(embed))
        precondition(!TrailerWebView.allowed(URL(string:"https://youtube.com.example.org/")))
        precondition(!TrailerWebView.allowed(URL(string:"http://youtube.com/")))
        print("Trailer validation, embedded viewer and search routing passed")
        let filter=DiscoveryFilter(years:2021...2021,country:"United",language:"English",rating:7.5)
        precondition(filter.matches(sample,["English"]) && !filter.matches(sample,["Spanish"]))
        precondition(DiscoveryFilter(years: 2000...2021).matches(sample, []))
        precondition(DiscoveryFilter(years: 2021...2025).matches(sample, []))
        precondition(!DiscoveryFilter(years: 2022...2025).matches(sample, []))
        precondition(!DiscoveryFilter(years: 1990...2020).matches(sample, []))
        let unknown=Film(id:"none",name:"Unknown",type:"movie",poster:nil,background:nil,description:nil,releaseInfo:nil,imdbRating:nil,genres:nil)
        precondition(DiscoveryFilter().matches(unknown, []) && !filter.matches(unknown, ["English"]))
        precondition(!DiscoveryFilter(years: 2000...2021).matches(unknown, []))
        let older=Film(id:"older",name:"Series",type:"series",poster:nil,background:nil,description:nil,releaseInfo:"1991–2004",imdbRating:nil,genres:nil)
        let range=DiscoveryFilter(years:1991...2021)
        let selected=[sample,unknown,older].filter { range.matches($0, []) }
        precondition(CatalogOrder.oldest.sorted(selected).map(\.id)==[older.id,sample.id])
        precondition(CatalogOrder.newest.sorted(selected).map(\.id)==[sample.id,older.id])
        precondition(Preferences.buffer(speed:100,length:1000000000,duration:1000)>Preferences.buffer(speed:2000000,length:1000000000,duration:1000))
        let suite=UserDefaults.standard
        defer{for key in ["profile","privateViewing","quality","organize","keys"]{suite.removeObject(forKey:key)}}
        suite.set("Test",forKey:"profile")
        let shelf=Shelf()
        shelf.viewed(sample)
        precondition(shelf.seen(sample))
        shelf.toggle(sample,group:"Favorites")
        suite.set("Second",forKey:"profile");shelf.reload()
        precondition(!shelf.seen(sample) && shelf.data.favorites.isEmpty)
        suite.set(true,forKey:"privateViewing")
        shelf.viewed(sample)
        precondition(!shelf.seen(sample))
        suite.set("Test",forKey:"profile");shelf.reload()
        precondition(shelf.seen(sample))
        suite.set(true,forKey:"organize")
        precondition(Preferences.folder("/tmp",sample)=="/tmp/Movies/Dune")
        var keys=Hotkeys.originals;keys.swapAt(1,2);Hotkeys.keys=keys
        precondition(Hotkeys.action("z")=="f")
        let hd=Release(name:"1080p",title:"English 👤 110 💾 2 GB",infoHash:String(repeating:"a",count:40),fileIdx:1)
        let sd=Release(name:"720p",title:"English 👤 21 💾 1 GB",infoHash:String(repeating:"b",count:40),fileIdx:2)
        suite.set("720p",forKey:"quality")
        let choices=Release.ranked([hd,sd,hd])
        precondition(choices.first?.quality=="720p")
        precondition(Alternate.options(choices,excluding:sd,title:"test").count==1)
        print("Profiles, filters, privacy, shortcuts, folders, quality, alternatives and buffering passed")
        if ProcessInfo.processInfo.environment["FLOW_LIVE"]=="1" {
            let films=try await Catalog.listing("movie","")
            print("Films",films.count,films.first?.popularity ?? 0)
            let series=try await Catalog.listing("series","")
            print("Shows",series.count)
            let languages=try await DiscoveryAPI.languages([sample])
            print("Languages",languages)
            let air=try await Catalog.fetch("https://api.tvmaze.com/schedule?country=US",as:[AirCalendar.Air].self)
            print("Schedule",air.count)
            print("Upcoming",try await DiscoveryAPI.upcoming().count)
        }
    }
}
