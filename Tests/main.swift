import Foundation
bandwidth(0,0)
let magnet = CommandLine.arguments[1]
let dest=FileManager.default.currentDirectoryPath+"/out"
func check(_ s:String){if !s.isEmpty {print(s);exit(1)}}
assert(startTask("bad","bad.torrent",dest,"bad.resume",false,-1).contains("Blocked"))
check(startPack("1",magnet,dest,"resume",true,[1,2],false))
assert(!startTask("2","test.torrent",dest,"other",true,-1).isEmpty)
controlTask("1",false,0,0,true)
for _ in 0..<150 {
    if pollTask("1")["complete"] as? Bool == true {break}
    Thread.sleep(forTimeInterval:0.1)
}
print(pollTask("1"))
assert(pollTask("1")["complete"] as? Bool == true)
check(checkpoint("1","resume"))
shutdownEngine()
bandwidth(0,0)
check(startPack("1","missing",dest,"resume",true,[1,2],false))
for _ in 0..<100 {
    if pollTask("1")["complete"] as? Bool == true {break}
    Thread.sleep(forTimeInterval:0.1)
}
print(pollTask("1"))
assert(pollTask("1")["complete"] as? Bool == true)
shutdownEngine()
