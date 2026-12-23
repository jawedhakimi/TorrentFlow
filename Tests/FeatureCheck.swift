import SwiftUI
@main struct FeatureCheck {
    @MainActor static func main() async throws {
        setbuf(stdout,nil)
        precondition(storage.lastPathComponent=="session-library")
        let manager=FileManager.default
        try manager.createDirectory(at:storage,withIntermediateDirectories:true)
        let sample=Film(id:"tt1160419",name:"Dune",type:"movie",poster:nil,background:nil,description:nil,releaseInfo:"2021",imdbRating:"8.0",country:"United States",genres:["Drama"])
        let filter=DiscoveryFilter(year:"2021",country:"United",language:"English",rating:7.5)
        precondition(filter.matches(sample,["English"]) && !filter.matches(sample,["Spanish"]))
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
