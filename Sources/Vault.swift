import SwiftUI

actor PosterStore {
    static let shared=PosterStore()
    static let directory=storage.appending(path:"OfflinePosters")
    func poster(_ film:Film) async ->Data? {
        guard film.id.range(of:"^tt[0-9]+$",options:.regularExpression) != nil else{
            guard let url=film.poster.flatMap(URL.init(string:)),url.scheme=="https",
                  let (data,_)=try? await URLSession.shared.data(from:url),data.count<=8_000_000 else{return nil}
            return data
        }
        let local=Self.directory.appending(path:film.id+".poster")
        if let data=try? Data(contentsOf:local) {return data}
        guard let url=film.poster.flatMap(URL.init(string:)),url.scheme=="https",
              let (data,response)=try? await URLSession.shared.data(from:url),
              (response as? HTTPURLResponse)?.statusCode==200,data.count<=8_000_000,NSImage(data:data) != nil else{return nil}
        try? FileManager.default.createDirectory(at:Self.directory,withIntermediateDirectories:true)
        try? data.write(to:local,options:.atomic)
        return data
    }
}
struct OfflinePoster:View {
    let film:Film?
    @ViewState private var image:NSImage?
    var body:some View {
        ZStack{
            Color.white.opacity(0.12)
            if let image {Image(nsImage:image).resizable().scaledToFill()}
            else {PixelGlyph("film",size:36).opacity(0.4)}
        }.task(id:film?.id){
            image=nil
            if let film,let data=await PosterStore.shared.poster(film),!Task.isCancelled {image=NSImage(data:data)}
        }
    }
}

struct DiskItem:Identifiable,Equatable {
    let id:String
    let name:String
    let group:String
    let files:[URL]
    let size:Int
    static func safeFile(_ path:String,root:URL)->URL? {
        let base=root.standardizedFileURL.resolvingSymlinksInPath()
        guard base.path != "/",!path.hasPrefix("/"),!path.split(separator:"/").contains("..") else{return nil}
        let url=base.appending(path:path).standardizedFileURL
        guard url.path.hasPrefix(base.path+"/"),url.resolvingSymlinksInPath().path==url.path,
              let info=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),
              info.isRegularFile==true,info.isSymbolicLink != true else{return nil}
        return url
    }
    static func scan(_ jobs:[Transfer],_ snapshots:[String:Stats])->[DiskItem] {
        jobs.compactMap { job in
            guard let stats=snapshots[job.id] else{return nil}
            let root=URL(filePath:job.folder)
            let files=stats.files.compactMap{safeFile($0,root:root)}
            let size=files.reduce(0){sum,file in sum+((try? file.resourceValues(forKeys:[.fileAllocatedSizeKey]).fileAllocatedSize) ?? 0)}
            let group=job.film?.type=="series" ? "TV series":job.film?.type=="movie" ? "Movies":"Other"
            return DiskItem(id:job.id,name:stats.name,group:group,files:files,size:size)
        }.sorted{$0.size>$1.size}
    }
}
struct CachedGroup:Identifiable {
    let url:URL
    let modified:Date
    let size:Int
    let names:[String]
    var id:String {url.lastPathComponent}
    static func scan()->[Self] {
        let fm=FileManager.default
        let keys:[URLResourceKey]=[.isSymbolicLinkKey,.isRegularFileKey,.fileAllocatedSizeKey]
        var result=[Self]()
        for dir in (try? fm.contentsOfDirectory(at:StreamCache.root,includingPropertiesForKeys:nil)) ?? [] {
            guard let date=StreamCache.owned(dir),
                  let files=fm.enumerator(at:dir,includingPropertiesForKeys:keys) else{continue}
            var size=0,names=[String]()
            for case let file as URL in files {
                guard let info=try? file.resourceValues(forKeys:Set(keys)),info.isSymbolicLink==false else{files.skipDescendants();continue}
                guard info.isRegularFile==true else{continue}
                let amount=info.fileAllocatedSize ?? 0
                size+=amount
                if Stats.video(file.path) {names.append(file.lastPathComponent+" · "+bytes(amount))}
            }
            result.append(Self(url:dir,modified:date,size:size,names:names.sorted()))
        }
        return result.sorted{$0.modified<$1.modified}
    }
    func remove(protecting ids:Set<String>)->Bool {
        guard !ids.contains(id),StreamCache.owned(url)==modified else{return false}
        do {try FileManager.default.removeItem(at:url);return true}catch{return false}
    }
}

extension Library {
    var protectedCaches:Set<String> {
        Set([stream,upcoming,saving].compactMap{$0}.map{URL(filePath:$0.folder).lastPathComponent})
    }
    func reclaimSpace(){
        guard Preferences.defaults.object(forKey:"lowSpaceCleanup") as? Bool != false else{return}
        let floor=2_147_483_648
        guard let free=try? StreamCache.root.resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity,free<floor else{return}
        Task { @MainActor in
            let groups=await Task.detached(priority:.utility){CachedGroup.scan()}.value
            for group in groups {
                guard let available=try? StreamCache.root.resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity,available<floor else{break}
                _=group.remove(protecting:protectedCaches)
            }
        }
    }
}

struct StorageManager:View {
    @ObservedObject var lib:Library
    @Environment(\.dismiss) private var dismiss
    @ViewState private var items=[DiskItem]()
    @ViewState private var target:DiskItem?
    @ViewState private var caches=[CachedGroup]()
    @ViewState private var discard:CachedGroup?
    @ViewState private var error=""
    @ViewState private var revision=0
    @ViewState private var working=false
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                PixelHeading("Storage")
                Spacer()
                if working {ProgressView().controlSize(.small)}
                Button("Refresh"){revision+=1}
                Button("Done"){dismiss()}.keyboardShortcut(.cancelAction)
            }
            Text("Allocated space per transfer. Shared files may be counted twice. Only completed, idle videos can be moved to Trash.").font(.caption)
            List {
                Section("Temporary videos · "+bytes(caches.reduce(0){$0+$1.size})){
                    if caches.isEmpty && !working {Text("No cached videos")}
                    ForEach(caches){cache in
                        HStack{
                            VStack(alignment:.leading){
                                Text(cache.names.isEmpty ? "Preparing video":cache.names.joined(separator:"\n")).lineLimit(4)
                                Text(cache.modified.formatted()).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(bytes(cache.size))
                            if lib.protectedCaches.contains(cache.id){Text("Active")}
                            else {Button("Clear…"){discard=cache}}
                        }
                    }
                }
                if items.isEmpty && !working {Text("No saved transfers")}
                ForEach(["Movies","TV series","Other"],id:\.self) { group in
                    let rows=items.filter{$0.group==group}
                    if !rows.isEmpty {
                        Section(group+" · "+bytes(rows.reduce(0){$0+$1.size})){
                            ForEach(rows){item in
                                HStack{
                                    Text(item.name).lineLimit(1)
                                    Spacer()
                                    Text(bytes(item.size))
                                    Button("Review…"){target=item}.disabled(!canRemove(item))
                                }
                            }
                        }
                    }
                }
            }
            if let stream=lib.stream {
                LabeledContent("Temporary stream",value:bytes(lib.snapshots[stream.id]?.value("done") ?? 0))
                Button("Stop and clear stream…"){target=DiskItem(id:stream.id,name:"Temporary stream",group:"Cache",files:[],size:0)}.disabled(lib.saving != nil)
            }
            Button("Clean expired caches"){
                lib.cleanCache();revision+=1;error="Cache check complete."
            }
            if !error.isEmpty {Text(error).font(.caption)}
        }.padding(18).frame(width:580,height:460).background(Color(white:0.09))
        .task(id:revision){
            working=true
            let jobs=lib.jobs,snapshots=lib.snapshots
            let result=await Task.detached{DiskItem.scan(jobs,snapshots)}.value
            let records=await Task.detached{CachedGroup.scan()}.value
            if !Task.isCancelled {items=result;caches=records;working=false}
        }
        .confirmationDialog("Clear this temporary download and any episodes in the same cache?",isPresented:Binding(get:{discard != nil},set:{if !$0 {discard=nil}}),presenting:discard){cache in
            Button("Clear cache",role:.destructive){
                if !cache.remove(protecting:lib.protectedCaches){error="The cache is active or changed."}
                revision+=1
            }
        }
        .sheet(item:$target){item in
            VStack(alignment:.leading,spacing:12) {
                Text(item.name).font(.headline)
                if item.group=="Cache" {Text("Stop playback and discard temporary data?")}
                else {
                    Text("Remove this transfer and move these videos to Trash? Other files stay in place.")
                    List(item.files.filter{Stats.video($0.path)},id:\.self){file in Text(file.path).font(.caption).textSelection(.enabled)}
                }
                HStack{
                    Button("Cancel"){target=nil}.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(item.group=="Cache" ? "Stop and clear":"Move videos to Trash",role:.destructive){
                        target=nil
                        if item.group=="Cache" {
                            if item.id==lib.stream?.id {lib.stopStream(discard:true);revision+=1}
                        } else {remove(item)}
                    }
                }
            }.padding(20).frame(width:500,height:item.group=="Cache" ? 160:320)
        }
    }
    func canRemove(_ item:DiskItem)->Bool {
        !working && lib.snapshots[item.id]?.complete==true && Playback.shared.jobID != item.id && item.files.contains{Stats.video($0.path)}
    }
    func remove(_ item:DiskItem) {
        let current=DiskItem.scan(lib.jobs,lib.snapshots)
        guard canRemove(item),current.first(where:{$0.id==item.id})==item,
              let job=lib.jobs.first(where:{$0.id==item.id}) else{error="Transfer changed. Refresh and review again.";return}
        let videos=Set(item.files.filter{Stats.video($0.path)})
        guard !current.contains(where:{$0.id != item.id && !videos.isDisjoint(with:$0.files)}) else {
            error="Another transfer uses these files.";return
        }
        lib.remove(job)
        do {
            for file in videos {try FileManager.default.trashItem(at:file,resultingItemURL:nil)}
            error="Videos moved to Trash."
        } catch {self.error="Transfer removed. Some files remain on disk. "+error.localizedDescription}
        revision+=1
    }
}
