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
        for q in ["Honey don't","Honey Don’t","honey dont!"] {
            precondition(Catalog.exactFirst(CatalogOrder.highest.sorted(rows),query:q).first?.id=="tt30645201")
        }
        precondition(!Catalog.validManifest("https://user:pass@example.org/manifest.json"))
        precondition(!Catalog.validManifest("http://example.org/manifest.json"))
        let primary="https://first.invalid/manifest.json"
        let second="https://second.invalid/manifest.json"
        let down="https://down.invalid/manifest.json"
        precondition(Catalog.providers(primary,primary+"\n"+second)==[primary,second])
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
