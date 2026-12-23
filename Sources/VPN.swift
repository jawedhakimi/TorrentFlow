import SwiftUI

struct VPNService:Identifiable {
    let id,name,state:String
    static func run(_ args:[String]) throws ->String {
        let p=Process(),pipe=Pipe()
        p.executableURL=URL(filePath:"/usr/sbin/scutil")
        p.arguments=["--nc"]+args
        p.standardOutput=pipe
        p.standardError=pipe
        try p.run()
        let data=pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text=String(decoding:data,as:UTF8.self)
        if p.terminationStatus != 0 {throw NSError(domain:"VPN",code:1,userInfo:[NSLocalizedDescriptionKey:text.isEmpty ? "Use VPN Settings to manage this profile." : text])}
        return text
    }
    static func list() throws ->[Self] {
        try run(["list"]).components(separatedBy:.newlines).compactMap{line in
            let quoted=line.components(separatedBy:"\"")
            guard quoted.count>=3,line.contains("[VPN:") || line.contains("[PPP:L2TP"),
                  let id=line.split(separator:" ").first(where:{UUID(uuidString:String($0)) != nil}),
                  let status=line.split(separator:"(").dropFirst().first?.split(separator:")").first else{return nil}
            return Self(id:String(id),name:quoted[1],state:String(status))
        }
    }
}
struct VPNPanel:View {
    @Environment(\.dismiss) var dismiss
    @ViewState private var services:[VPNService]=[]
    @ViewState private var issue=""
    @ViewState private var busy=false
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Text("macOS VPN profiles").font(.title2.bold())
            Text("Changes affect this Mac. A connected profile can use split tunneling. Check your provider’s routing before streaming. Tailscale needs an exit node for public internet traffic.")
            ForEach(services){service in
                HStack{
                    Text(service.name).bold()
                    Spacer()
                    Text(service.state)
                    Button(service.state=="Connected" ? "Disconnect":"Connect"){
                        refresh([service.state=="Connected" ? "stop":"start",service.id])
                    }.disabled(busy || !["Disconnected","Connected"].contains(service.state))
                }
            }
            if services.isEmpty && !busy {Text("No compatible VPN profiles found. Configure one in System Settings or your VPN app.")}
            if !issue.isEmpty {Text(issue).foregroundStyle(.orange)}
            Text("Choose a required VPN in Settings → Transfers to pause on disconnect. Routing depends on your VPN provider.").font(.caption)
            HStack{
                Link("VPN Settings",destination:URL(string:"x-apple.systempreferences:com.apple.NetworkExtensionSettings-Settings.extension")!)
                Spacer()
                Button("Refresh"){refresh()}.disabled(busy)
                Button("Done"){dismiss()}
            }
        }.padding(24).frame(width:490).onAppear{refresh()}
    }
    func refresh(_ args:[String]=[]){
        busy=true
        issue=""
        Task {
            do {
                services=try await Task.detached {
                    if !args.isEmpty {
                        _=try VPNService.run(args)
                        try await Task.sleep(for:.seconds(1))
                    }
                    return try VPNService.list()
                }.value
            } catch {issue=error.localizedDescription}
            busy=false
        }
    }
}
