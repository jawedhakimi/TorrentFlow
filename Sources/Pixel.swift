import SwiftUI

// Draw interface glyphs on an integer grid. Artwork and video never pass through this renderer.
struct PixelGlyph: View {
    let name: String
    let size: CGFloat
    init(_ name: String, size: CGFloat = 18) { self.name = name; self.size = size }

    private static let patterns: [String: [Int]] = [
        "pixelP":[252,254,198,198,254,252,192,192,192],
        "sparkles.tv":[16,84,56,511,273,313,273,511,56],
        "film":[511,325,455,325,511,325,455,325,511],
        "tv":[0,511,257,257,257,257,511,16,124],
        "chart.line.uptrend.xyaxis":[256,271,259,293,329,401,257,256,511],
        "clock":[124,146,273,273,285,257,257,130,124],
        "calendar":[68,511,325,511,257,341,257,341,511],
        "sparkles":[32,34,114,250,114,36,46,4,0],
        "bookmark":[254,130,130,130,130,146,170,198,130],
        "heart":[0,198,297,257,257,130,68,40,16],
        "clock.arrow.circlepath":[60,194,337,465,285,1,257,130,124],
        "externaldrive":[124,130,130,257,511,257,269,257,511],
        "tray.full":[124,68,130,130,455,325,313,257,511],
        "arrow.down.circle":[16,16,16,84,56,16,0,257,511],
        "arrow.up.circle":[16,56,84,16,16,16,0,257,511],
        "pause.fill":[0,198,198,198,198,198,198,198,0],
        "play.fill":[128,192,240,252,255,252,240,192,128],
        "plus":[0,16,16,16,254,16,16,16,0],
        "minus.circle":[124,130,257,257,381,257,257,130,124],
        "folder.badge.plus":[224,272,511,257,273,313,273,257,511],
        "tag":[480,272,328,260,258,129,66,36,24],
        "user":[56,68,68,56,0,124,130,257,257],
        "filter":[0,511,130,68,40,40,40,32,0],
        "gear":[16,214,124,238,455,238,124,214,16],
        "waveform":[16,16,84,341,341,341,84,16,16],
        "captions.bubble":[511,257,257,257,365,257,511,48,32],
        "globe":[124,170,297,297,511,297,297,170,124],
        "speedometer":[0,124,130,261,265,273,313,257,387],
        "rectangle.stack":[127,1,509,5,497,273,273,273,496],
        "ellipsis":[0,0,0,0,438,438,0,0,0],
        "speaker.wave.2.fill":[16,50,113,245,245,245,113,50,16],
        "speaker.slash.fill":[16,48,112,245,242,245,112,48,16],
        "gobackward.10":[0,17,51,119,255,119,51,17,0],
        "goforward.10":[0,272,408,476,510,476,408,272,0],
        "arrow.up.left.and.arrow.down.right":[455,257,257,0,0,0,257,257,455],
        "arrow.down.right.and.arrow.up.left":[68,68,455,0,0,0,455,68,68],
        "rectangle.compress.vertical":[16,56,84,0,511,0,84,56,16],
        "rectangle.expand.vertical":[511,257,273,313,341,313,273,257,511],
        "unwatched":[124,130,257,257,257,257,257,130,124],
        "checkmark":[0,0,1,2,260,136,80,32,0]
    ]

    @ViewBuilder var body: some View {
        if let rows = Self.patterns[name == "pause.circle" ? "pause.fill" : name] {
            PixelGrid(rows: rows, columns: 9).frame(width: size, height: size)
        } else {
            Image(systemName: name).frame(width: size, height: size)
        }
    }
}

private struct PixelGrid: Shape {
    let rows: [Int]
    let columns: Int
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width / CGFloat(columns), h = rect.height / CGFloat(rows.count)
        for (y, row) in rows.enumerated() {
            for x in 0..<columns where row & (1 << (columns - 1 - x)) != 0 {
                path.addRect(CGRect(x: CGFloat(x)*w, y: CGFloat(y)*h, width: w, height: h))
            }
        }
        return path
    }
}

struct PixelHeading: View {
    let title: String
    let unit: CGFloat
    init(_ title: String, unit: CGFloat = 2) { self.title = title; self.unit = unit }
    private static let letters: [Character: [Int]] = [
        "A":[14,17,17,31,17,17,17], "B":[30,17,17,30,17,17,30],
        "C":[15,16,16,16,16,16,15], "D":[30,17,17,17,17,17,30],
        "E":[31,16,16,30,16,16,31], "F":[31,16,16,30,16,16,16],
        "G":[15,16,16,23,17,17,15], "H":[17,17,17,31,17,17,17],
        "I":[31,4,4,4,4,4,31], "J":[7,2,2,2,2,18,12],
        "K":[17,18,20,24,20,18,17], "L":[16,16,16,16,16,16,31],
        "M":[17,27,21,21,17,17,17], "N":[17,25,25,21,19,19,17],
        "O":[14,17,17,17,17,17,14], "P":[30,17,17,30,16,16,16],
        "Q":[14,17,17,17,21,18,13], "R":[30,17,17,30,20,18,17],
        "S":[15,16,16,14,1,1,30], "T":[31,4,4,4,4,4,4],
        "U":[17,17,17,17,17,17,14], "V":[17,17,17,17,17,10,4],
        "W":[17,17,17,21,21,21,10], "X":[17,17,10,4,10,17,17],
        "Y":[17,17,10,4,4,4,4], "Z":[31,1,2,4,8,16,31]
    ]
    var body: some View {
        let characters = Array(title.uppercased())
        HStack(spacing: unit) {
            ForEach(characters.indices, id: \.self) { i in
                if let rows = Self.letters[characters[i]] {
                    PixelGrid(rows: rows, columns: 5).frame(width: unit*5, height: unit*7)
                } else {
                    Color.clear.frame(width: unit*3, height: unit*7)
                }
            }
        }.fixedSize().accessibilityElement(children: .ignore).accessibilityLabel(title)
    }
}

struct PixelFrame: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, p = min(3, min(w,h)/6)
        var path = Path()
        path.addLines([CGPoint(x:2*p,y:0),CGPoint(x:w-2*p,y:0),CGPoint(x:w-2*p,y:p),
            CGPoint(x:w-p,y:p),CGPoint(x:w-p,y:2*p),CGPoint(x:w,y:2*p),
            CGPoint(x:w,y:h-2*p),CGPoint(x:w-p,y:h-2*p),CGPoint(x:w-p,y:h-p),
            CGPoint(x:w-2*p,y:h-p),CGPoint(x:w-2*p,y:h),CGPoint(x:2*p,y:h),
            CGPoint(x:2*p,y:h-p),CGPoint(x:p,y:h-p),CGPoint(x:p,y:h-2*p),
            CGPoint(x:0,y:h-2*p),CGPoint(x:0,y:2*p),CGPoint(x:p,y:2*p),
            CGPoint(x:p,y:p),CGPoint(x:2*p,y:p)])
        path.closeSubpath()
        return path
    }
}

extension View {
    func pixelTheme() -> some View {
        self.preferredColorScheme(.dark).tint(Color(white: 0.69))
            .fontDesign(.monospaced).buttonBorderShape(.roundedRectangle(radius: 2))
    }
}
