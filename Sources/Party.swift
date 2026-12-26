import SwiftUI

struct PartyState:Codable {
    let seconds:Double
    let duration:Int
    let playing:Bool
    let rate:Double
    var age:Double=0
    func target(localDuration:Int)->Double? {
        guard duration>0,abs(Double(duration)-Double(localDuration))<=3,rate>=0.5,rate<=4,age>=0,age<8,
              seconds>=0,seconds<=Double(duration)+1 else{return nil}
        return min(Double(localDuration),seconds+(playing ? age*rate:0))
    }
}
final class Party:ObservableObject {
    @Published var relay=""
    @Published var room=""
    @Published var status=""
    @Published private(set) var joined=false
    @Published private(set) var hosting=false
    private var loop:Task<Void,Never>?
    private let session=URLSession(configuration:.ephemeral)
    weak var owner:MoviePlayer?
    static func endpoint(_ input:String)->URL? {
        guard let url=URL(string:input),let host=url.host,url.user==nil,url.password==nil,url.query==nil,url.fragment==nil,
              url.scheme=="https" || (url.scheme=="http" && ["127.0.0.1","localhost"].contains(host)) else{return nil}
        return url.appending(path:"party")
    }
    func leave(){
        loop?.cancel()
        loop=nil
        joined=false;hosting=false;status=""
    }
    func connect(host:Bool) {
        guard let url=Self.endpoint(relay) else {status="Enter an HTTPS relay address.";return}
        if host {room=UUID().uuidString}
        guard let code=UUID(uuidString:room.trimmingCharacters(in:.whitespacesAndNewlines)) else{status="Enter the room code.";return}
        leave()
        let key=UUID().uuidString
        joined=true;hosting=host;status="Connecting…"
        loop=Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else{return}
                do {
                    var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:5)
                    request.setValue(code.uuidString,forHTTPHeaderField:"X-Room")
                    if host {
                        guard let state=self.owner?.partySnapshot else {
                            self.status="Waiting for video…"
                            try await Task.sleep(for:.seconds(1));continue
                        }
                        request.httpMethod="POST"
                        request.setValue(key,forHTTPHeaderField:"X-Host")
                        request.httpBody=try JSONEncoder().encode(state)
                    }
                    let (data,response)=try await self.session.data(for:request)
                    try Task.checkCancellation()
                    guard let http=response as? HTTPURLResponse,http.statusCode==200 else{throw URLError(.badServerResponse)}
                    if host {self.status="Hosting · controls shared"}
                    else {
                        let state=try JSONDecoder().decode(PartyState.self,from:data)
                        self.status=self.owner?.applyParty(state) ?? "Waiting for video…"
                    }
                } catch {
                    if Task.isCancelled{return}
                    self.status="Room unavailable · retrying"
                }
                try? await Task.sleep(for:.seconds(1))
            }
        }
    }
}
struct PartyPanel:View {
    @ObservedObject var party:Party
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack { PixelHeading("Watch Party");Spacer();Button("Done"){dismiss()}.keyboardShortcut(.cancelAction) }
            Text("Open the same cut on each Mac. Share the relay address and room code privately. The host controls play, pause, speed and seeking.").fixedSize(horizontal:false,vertical:true)
            TextField("Your relay URL",text:$party.relay).disabled(party.joined)
            HStack {
                TextField("Room code for joining",text:$party.room).disabled(party.joined)
                if party.hosting {Button("Copy code"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(party.room,forType:.string)}}
            }
            HStack {
                if party.joined {Button("Leave"){party.leave()}}
                else {Button("Host"){party.connect(host:true)};Button("Join"){party.connect(host:false)}}
                Text(party.status).font(.caption)
            }
            Text("Requires a trusted Pixel relay. It receives connection addresses, room tokens, duration and playback timing. Video stays on each device. Closing the player leaves the room.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.padding(22).frame(width:470).background(Color(white:0.09))
    }
}
