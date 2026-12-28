import Foundation

private final class Fixture:URLProtocol {
    override class func canInit(with request:URLRequest)->Bool {request.url?.host?.hasSuffix(".invalid")==true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func stopLoading(){}
    override func startLoading(){
        let url=request.url!
        precondition(url.path=="/stream/movie/tt30645201.json")
        if url.host=="down.invalid" {
            client?.urlProtocol(self,didFailWithError:URLError(.cannotConnectToHost))
            return
        }
        let hash=String(repeating:"a",count:40)
        let streams=(0...(url.host=="second.invalid" ? 1:0)).map{
            ["infoHash":hash,"fileIdx":$0,"description":"English"] as [String:Any]
        }
        client?.urlProtocol(self,didReceive:HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:try! JSONSerialization.data(withJSONObject:["streams":streams]))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main struct SearchCheck {
    static func main() async throws {
        let data=Data(#"""
        [{"id":"tt0000001","name":"Honey","type":"movie","imdbRating":"9"},
         {"id":"tt30645201","name":"Honey Don't!","type":"movie","imdbRating":"6"}]
        """#.utf8)
        let rows=try JSONDecoder().decode([Film].self,from:data)
        let fixtures=try JSONDecoder().decode([Film].self,from:Data(#"""
        [
          {"id":"tt001","type":"series","name":"The Bear","description":"A chef returns to run a family restaurant."},
          {"id":"tt002","type":"movie","name":"Kitchen Stories","description":"A family tries baking bread."},
          {"id":"tt003","type":"movie","name":"Home","description":"An astronaut travels to Mars.","genres":["Adventure"]},
          {"id":"tt004","type":"movie","name":"Cookies","description":"An expert deletes browser cookies."}
        ]
        """#.utf8))
        let food=TopicQuery("movies about COOKING")
        precondition(fixtures.filter{food.score($0)>0}.map(\.id)==["tt001","tt002"])
        precondition(TopicQuery("chef restaurant").score(fixtures[0])>0)
        precondition(TopicQuery("cooking astronaut").score(fixtures[0])==0)
        precondition(TopicQuery("adventure").score(fixtures[2])>0)
        precondition(TopicQuery("Mars").score(fixtures[2])>0)
        precondition(!TopicQuery("  ").enabled)
        print("Plot, genre, related terms and multi-word topic checks passed")
        for q in ["Honey don't","Honey Don’t","honey dont!"] {
            precondition(Catalog.exactFirst(CatalogOrder.highest.sorted(rows),query:q).first?.id=="tt30645201")
        }
        precondition(!Catalog.validManifest("https://user:pass@example.org/manifest.json"))
        precondition(!Catalog.validManifest("http://example.org/manifest.json"))
        let primary="https://first.invalid/manifest.json"
        let second="https://second.invalid/manifest.json"
        let down="https://down.invalid/manifest.json"
        precondition(Catalog.providers(primary,primary+"\n"+second)==[primary,second])
        var first="",others=""
        precondition(Catalog.standard.isEmpty)
        let json=#"{"name":"Sample","resources":[{"name":"stream","types":["movie"],"idPrefixes":["tt"]}]}"#
        let page=#"<a href="/addons/sample">Torrent search</a><a href="/addons/other">Metadata</a>"#
        precondition(SourceDiscovery.slugs(page,category:false)==["sample"])
        precondition(SourceDiscovery.slugs(page,category:true)==["sample","other"])
        let payload="{\"manifest\":"+json+",\"manifestUrl\":\""+primary+"\"}"
        let encoded=try JSONSerialization.data(withJSONObject:[1,payload])
        let detail="<script>self.__next_f.push("+String(decoding:encoded,as:UTF8.self)+")</script>"
        precondition(SourceDiscovery.listing(detail)?.id==primary)
        precondition(SourceDiscovery.listing("invalid")==nil)
        for url in ["https://127.0.0.1/manifest.json","https://localhost/manifest.json","https://example.net:8484/manifest.json","https://host.local/manifest.json"] {
            precondition(!SourceDiscovery.eligible(url))
        }
        let unreachable=SourceDiscovery.Match(id:"https://localhost/manifest.json",name:"Test",movies:true,series:false)
        let verified=await SourceDiscovery.verify(unreachable)
        precondition(!verified && first.isEmpty && others.isEmpty)
        let match=SourceDiscovery.parse(Data(json.utf8),from:primary)
        precondition(match?.movies==true && match?.series==false)
        let simple=#"{"name":"Simple","resources":["stream"],"types":["series"]}"#
        precondition(SourceDiscovery.parse(Data(simple.utf8),from:second)?.series==true)
        for invalid in [json.replacingOccurrences(of:"stream",with:"catalog"),json.replacingOccurrences(of:"tt",with:"tmdb:"),String(simple.dropLast())+#", "behaviorHints":{"configurationRequired":true}}"#] {
            precondition(SourceDiscovery.parse(Data(invalid.utf8),from:primary)==nil)
        }
        for link in [primary,primary,second,second]{SourceDiscovery.add(link,primary:&first,extra:&others)}
        precondition(first==primary && others==second)
        print("Source discovery, opt-in and duplicate checks passed")
        let old=UserDefaults.standard.object(forKey:"extraManifests")
        defer {UserDefaults.standard.set(old,forKey:"extraManifests");URLProtocol.unregisterClass(Fixture.self)}
        URLProtocol.registerClass(Fixture.self)
        UserDefaults.standard.set(second+"\n"+down,forKey:"extraManifests")
        let streams=try await Catalog.releases(primary,"movie","tt30645201")
        precondition(streams.count==2 && streams.allSatisfy{$0.english})
        precondition(streams.first{$0.fileIdx==1}?.provider=="second.invalid")
        print("Exact titles, provider validation, duplicate files, different indices and partial outage passed")
    }
}
