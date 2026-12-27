import AppKit
import CryptoKit
import VLCKit

// Learn boundaries from two different episodes before suggesting skips on later ones.
struct SegmentSamples:Codable {
    var episode:String
    var hashes=[Int:UInt64]()
    var learned=[Int:Int]()
    static func match(_ first:[Int:UInt64],_ second:[Int:UInt64])->[Int:Int] {
        var votes=[Int:[Int]]()
        for (t,a) in first {
            for (u,b) in second where (t<0)==(u<0) && (a^b).nonzeroBitCount<=8 {
                votes[u-t,default:[]].append(t)
            }
        }
        var result=[Int:Int]()
        for (_,times) in votes {
            var run=[Int]()
            for t in times.sorted() {
                if let last=run.last,t-last>4 {run=[]}
                run.append(t)
                guard run.count>=6,let start=run.first,t-start>=12,Set(run.compactMap{first[$0]}).count>=5 else{continue}
                for n in run {result[n]=max(result[n] ?? t,t)}
            }
        }
        return result
    }
}

final class SegmentDetector {
    private var reference:SegmentSamples?
    private var current=SegmentSamples(episode:"")
    private var file:URL?
    private var pending:(URL,Int)?
    private var hits=[Int]()
    private var lastTime=0
    var skipUntil=0
    static var directory:URL {
        let suffix=SHA256.hash(data:Data(Preferences.profile.utf8)).prefix(12).map{String(format:"%02x",$0)}.joined()
        return storage.appending(path:"Segments-"+suffix)
    }
    func start(film:Film,episode:String){
        guard enabled,film.type=="series" else{return}
        let name=SHA256.hash(data:Data(film.id.utf8)).map{String(format:"%02x",$0)}.joined()
        let url=Self.directory.appending(path:name+".json")
        file=url
        current.episode=episode
        if let data=try? Data(contentsOf:url),let saved=try? JSONDecoder().decode(SegmentSamples.self,from:data),saved.episode != episode {reference=saved}
    }
    private var enabled:Bool {!Preferences.privateMode && Preferences.defaults.object(forKey:"detectSegments") as? Bool != false}
    func sample(_ player:VLCMediaPlayer,time:Int,duration:Int){
        guard enabled,file != nil,duration>480 else{return}
        if abs(lastTime-time)>5 {hits=[];skipUntil=0}
        lastTime=time
        collect(duration)
        guard pending==nil,time>0,time%2==0,time<240 || time>duration-150 else{return}
        let temp=FileManager.default.temporaryDirectory.appending(path:"Pixel-frame-"+UUID().uuidString+".png")
        pending=(temp,time<240 ? time:time-duration)
        player.saveVideoSnapshot(at:temp.path,withWidth:9,andHeight:8)
    }
    private func collect(_ duration:Int){
        guard let (url,t)=pending else{return}
        pending=nil
        defer{try? FileManager.default.removeItem(at:url)}
        guard let data=try? Data(contentsOf:url),let image=NSBitmapImageRep(data:data),image.pixelsWide==9,image.pixelsHigh==8 else{return}
        var hash:UInt64=0
        for y in 0..<8 {
            var last:CGFloat=0
            for x in 0..<9 {
                let value=image.colorAt(x:x,y:y)?.usingColorSpace(.deviceGray)?.whiteComponent ?? 0
                if x>0 {hash=(hash<<1) | (value>last ? 1:0)}
                last=value
            }
        }
        guard (8...56).contains(hash.nonzeroBitCount) else{return}
        current.hashes[t]=hash
        guard let reference else{return}
        let candidates=reference.learned.keys.filter{reference.hashes[$0] != nil && ($0<0)==(t<0) && abs($0-t)<100}
        guard let n=candidates.min(by:{(reference.hashes[$0]! ^ hash).nonzeroBitCount < (reference.hashes[$1]! ^ hash).nonzeroBitCount}),
              let original=reference.hashes[n],(original ^ hash).nonzeroBitCount<=8,let end=reference.learned[n] else{hits=[];return}
        hits.append(n-t)
        hits=Array(hits.suffix(3))
        if hits.count==3,Set(hits).count==1,end-n>=6 {skipUntil=min(duration-1,lastTime+end-n)}
    }
    func finish(){
        if let url=pending?.0 {try? FileManager.default.removeItem(at:url)}
        guard enabled,let file,current.hashes.count>=6 else{return}
        if let reference {
            current.learned=SegmentSamples.match(current.hashes,reference.hashes)
            if current.learned.isEmpty && !reference.learned.isEmpty {return}
        }
        try? FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try? JSONEncoder().encode(current).write(to:file,options:.atomic)
    }
}
