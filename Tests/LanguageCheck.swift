import Foundation
@main struct LanguageCheck {
    static func main() {
        for title in ["Film [ENG]", "Title 🇬🇧", "Movie.English.1080p", "EN / FR"] {
            let item=Release(name:"Torrentio\n1080p",title:title,infoHash:nil,fileIdx:0)
            precondition(item.matches(englishOnly:true,quality:"1080p",filter:""))
            precondition(!item.matches(englishOnly:true,quality:"720p",filter:""))
        }
        for title in ["French 🇫🇷","The Engineer","unlabelled"] {
            let item=Release(name:nil,title:title,infoHash:nil,fileIdx:0)
            precondition(!item.matches(englishOnly:true,quality:"All",filter:""))
            precondition(item.matches(englishOnly:false,quality:"All",filter:""))
        }
        let hash=String(repeating:"a",count:40)
        func source(_ label:String,_ title:String)->Release {
            Release(name:"Torrentio\n"+label,title:title,infoHash:hash,fileIdx:1)
        }
        let hd=source("1080p","Movie ENG\n👤 80 💾 2.4 GB")
        let unknown=source("1080p","Unlabelled release")
        let foreign=source("720p","French 🇫🇷")
        let mixed=[foreign,hd,unknown]
        precondition(SourceLanguage.preferred.apply(mixed).map(\.title)==[hd.title,foreign.title,unknown.title])
        precondition(SourceLanguage.preferred.apply([unknown]).count==1)
        precondition(SourceLanguage.strict.apply([unknown]).isEmpty)
        precondition(SourceLanguage.strict.apply(mixed).count==1)
        precondition(SourceLanguage.all.apply(mixed).map(\.title)==mixed.map(\.title))
        precondition(!SourceRank(unknown).recommended)
        let large=source("4K HDR","Movie ENG\n👤 2 💾 63 GB")
        let uhd=source("4K","Movie 🇬🇧\n👤 90 💾 5.2 GB")
        let compact=source("1080p","Movie ENG\n👤 80 💾 800 MB")
        let sparse=source("1080p","Movie ENG\n👤 7 💾 2.4 GB")
        let low=source("720p","Movie ENG\n👤 80 💾 2.4 GB")
        for other in [large,sparse,low,source("1080p","Movie ENG")] {
            precondition(Release.ranked([other,hd]).first?.title==hd.title && Release.ranked([other,hd]).first?.quality==hd.quality)
        }
        precondition(Release.ranked([hd,uhd]).first?.quality=="4K")
        precondition(Release.ranked([hd,compact]).first?.rank?.gigabytes==0.8)
        let parsed=SourceRank(source("2160p","🇺🇸 👤 1,405 💾 3,25 GiB"))
        precondition(parsed.seeds==1405 && parsed.gigabytes==3.25 && parsed.resolution=="4K")
        for bad in ["FR 🇫🇷","English subs","subtitles: ENG","🇬🇧 CAMRip","ENG 👤 0","No labels","English subtitles only","Sub Ita Eng\n👤 7 💾 2.21 GB\n🇬🇧 / 🇮🇹","Eng Subs\n🇬🇧"] {
            precondition(!SourceRank(source("4K",bad)).recommended,bad)
        }
        precondition(Release.ranked([hd]).filter{$0.matches(englishOnly:true,quality:"720p",filter:"")}.isEmpty)
        precondition(SourceRank(source("1080p","English audio · Multi Subs")).recommended)
        print("Source ranking and language checks passed")
    }
}
