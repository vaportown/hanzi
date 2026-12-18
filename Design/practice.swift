// Render the synthetic photo-reading samples with macOS system type.
// xcrun swift Design/practice.swift Docs/Practice
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 2 else {
    fatalError("Give a folder for the six pictures and the printable guide.")
}
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let medium = "PingFangSC-Medium"
let heavy = "PingFangSC-Semibold"
let song = "STSongti-SC-Bold"
let paper = 0xfff9eb, ink = 0x162f2d, red = 0xbb3423, white = 0xffffff
let width = 1080, height = 1350
let space = CGColorSpace(name: CGColorSpace.sRGB)!
var isSheet = false
var page = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                     space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
page.translateBy(x: 0, y: CGFloat(height))
page.scaleBy(x: 1, y: -1)
page.setLineJoin(.round)
page.setLineCap(.round)

func rgb(_ value: Int) -> CGColor {
    let components = [16, 8, 0].map { CGFloat((value >> $0) & 255) / 255 } + [1]
    return CGColor(colorSpace: space, components: components)!
}

func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Int, _ r: CGFloat = 0) {
    page.setFillColor(rgb(color))
    page.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
                        cornerWidth: r, cornerHeight: r, transform: nil))
    page.fillPath()
}

func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Int) {
    page.setFillColor(rgb(color))
    page.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
}

func stroke(_ color: Int, _ weight: CGFloat, _ points: (CGFloat, CGFloat)...) {
    page.setStrokeColor(rgb(color))
    page.setLineWidth(weight)
    page.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
    page.strokePath()
}

func text(_ label: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: Int,
          _ name: String = heavy, align: CGFloat = 0.5, tracking: CGFloat = 0) {
    let attributes = [
        NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(name as CFString, size, nil),
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): rgb(color),
        NSAttributedString.Key(kCTKernAttributeName as String): tracking as NSNumber
    ] as [NSAttributedString.Key: Any]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: attributes))
    let bounds = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
    page.saveGState()
    page.translateBy(x: x - bounds.minX - bounds.width * align, y: y + bounds.midY)
    page.scaleBy(x: 1, y: -1)
    page.textMatrix = .identity
    page.textPosition = .zero
    CTLineDraw(line, page)
    page.restoreGState()
}

func arrow(_ x: CGFloat, _ y: CGFloat, _ radians: CGFloat, _ color: Int) {
    page.saveGState()
    page.translateBy(x: x, y: y)
    page.rotate(by: radians)
    stroke(color, 13, (-33, 0), (33, 0))
    stroke(color, 13, (5, -29), (34, 0), (5, 29))
    page.restoreGState()
}

func save(_ name: String) {
    guard !isSheet else { return }
    let url = directory.appendingPathComponent(name + ".png")
    let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(output, page.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(output))
}

func wash(_ color: Int) { rect(0, 0, 1080, 1350, color) }

// Keep each dish and price on the same text line, as on a lunch menu.
func menu() {
    wash(0xfff6de)
    rect(0, 0, 1080, 264, red)
    rect(0, 276, 1080, 5, red)
    // White rice bowl and chopsticks.
    dot(195, 148, 79, paper)
    rect(110, 63, 172, 81, red)
    rect(102, 136, 184, 8, paper, 4)
    rect(156, 222, 78, 8, paper, 4)
    for i in [0, 20] {
        stroke(paper, 8, (CGFloat(i+181), 116), (CGFloat(i+278), 42))
    }
    text("川菜馆", 602, 140, 145, paper, song, tracking: 22)
    for i in [0,1] {
        let x = CGFloat(i) * 740 + 55
        rect(x, 360, 230, 3, red)
        rect(x, 371, 230, 3, red)
    }
    text("招牌菜", 540, 360, 71, red, song, tracking: 13)
    let specials = ["回锅肉 28元", "水煮鱼 38元", "鱼香茄子 22元", "干锅花菜 26元", "拍黄瓜 12元", "蛋花汤 8元"]
    for (i, title) in specials.enumerated() {
        let y = CGFloat(i) * 124 + 479
        dot(108, y, 9, red)
        text(title, 203, y, 78, 0x31231c, medium, align: 0, tracking: 3)
        if i < specials.count - 1 { rect(94, y + 61, 892, 2, 0xddcba5) }
    }
    rect(53, 1196, 974, 7, red)
    text("堂食", 305, 1274, 51, red, tracking: 10)
    dot(540, 1274, 8, red)
    text("外卖", 775, 1274, 51, red, tracking: 10)
    save("menu")
}
menu()


// The line number, direction and transfer answer different questions.
func metro() {
    let blue = 0x006499, navy = 0x102c40, hues = 0xe8f0f2
    wash(white)
    rect(0, 0, 1080, 308, blue)
    rect(60, 62, 353, 180, white, 18)
    text("二号线", 236, 152, 86, blue, tracking: 8)
    text("机场方向", 708, 152, 83, white, tracking: 7)
    text("下一站", 541, 435, 66, blue, medium, tracking: 11)
    text("人民路", 541, 606, 162, navy, tracking: 18)
    rect(0, 812, 1080, 28, hues)
    rect(538, 812, 542, 28, blue)
    for (i, name) in ["中山路", "人民路", "机场"].enumerated() {
        let x = 182 + CGFloat(i) * 358
        let current = i == 1
        let c = i == 0 ? 0x627986 : navy
        dot(x, 826, current ? 54 : 38, current ? blue : c)
        dot(x, 826, current ? 33 : 24, white)
        text(name, x, 947, 59, current ? blue : c, current ? heavy : medium)
    }
    rect(58, 1066, 964, 214, navy, 18)
    text("换乘", 247, 1173, 93, white, medium, tracking: 8)
    rect(426, 1102, 335, 142, 0xc04035, 14)
    text("一号线", 593, 1173, 78, white)
    arrow(907, 1173, 0, white)
    save("metro")
}
metro()


// Projecting signs down a neighborhood street.
func shops() {
    let sky = 0xeff3ed, green = 0x195545
    wash(sky)
    rect(0, 0, 1080, 225, green)
    text("中山路", 540, 104, 106, white, tracking: 14)
    rect(34, 198, 1012, 4, white)
    let stalls = [("面包店", 0x923922, "营业中"), ("理发店", 0x184970, "暂停营业"),
                  ("药店", 0x19735d, "营业中"), ("便利店", 0x493474, "二十四小时营业")]
    for (index, info) in stalls.enumerated() {
        let (title, c, status) = info
        let y = 268 + CGFloat(index) * 263
        rect(60, y + 9, 972, 222, 0xd0dcd5, 12)
        rect(54, y, 972, 222, white, 12)
        for k in 0..<20 {
            let x = 65 + CGFloat(k) * 50
            rect(x, y + 9, 25, 13, c, 1)
        }
        text(title, 296, y + 125, 93, c, tracking: 7)
        rect(538, y + 67, 3, 118, 0xd0dcd5)
        if status.count > 4 {
            text(status, 776, y + 125, 55, ink, medium)
        } else {
            let stopped = index == 1
            rect(594, y + 67, 364, 119, stopped ? 0xfbe6d8 : 0xe6f5ed, 8)
            text(status, 776, y + 125, 64, stopped ? 0xaa3725 : green)
        }
    }
    save("shops")
}
shops()


// Rail departure board with a single gate change.
func rail() {
    let black = 0x111e2b, gold = 0xffc94d, mint = 0x7bf4bd
    wash(black)
    text("火车站", 231, 124, 88, white, tracking: 12)
    dot(615, 124, 46, gold)
    dot(615, 124, 39, black)
    stroke(gold, 6, (592, 110), (615, 124), (637, 105))
    text("10:08", 853, 124, 88, gold, "Menlo-Bold")
    rect(61, 224, 958, 5, gold)
    for (i, label) in ["车次", "到达站", "时间", "检票口"].enumerated() {
        let x: [CGFloat] = [155, 411, 675, 924]
        text(label, x[i], 296, 54, 0xb9d3e2, medium)
    }
    let departures = [("G62", "广州南", "10:21", "5A"), ("D213", "重庆西", "10:32", "3B"),
                      ("G59", "西安", "10:50", "2A"), ("D74", "成都", "11:16", "1B")]
    for (i, train) in departures.enumerated() {
        let center = 439 + CGFloat(i) * 154
        if i % 2 == 0 { rect(48, center - 75, 984, 150, 0x1e3040, 12) }
        let c = i == 1 ? gold : white
        text(train.0, 155, center, 62, c, "Menlo-Bold")
        text(train.1, 411, center, 65, c)
        text(train.2, 675, center, 63, c, "Menlo-Bold")
        text(train.3, 924, center, 67, i == 1 ? gold : mint, "Menlo-Bold")
    }
    rect(51, 1040, 978, 250, gold, 16)
    text("检票口变更了", 540, 1115, 63, black, tracking: 6)
    text("D213", 244, 1223, 72, black, "Menlo-Bold")
    text("2B", 533, 1223, 72, black, "Menlo-Bold")
    arrow(693, 1223, 0, black)
    text("3B", 854, 1223, 72, black, "Menlo-Bold")
    save("rail")
}
rail()


// Airport wayfinding, grouping directions by the traveler's next action.
func airport() {
    let navy = 0x101e32, yellow = 0xffd34a
    wash(navy)
    for index in 0..<6 {
        let names = ["国内出发", "国际到达", "行李提取", "登机口", "机场大巴", "地铁"]
        let y = 150 + CGFloat(index) * 210
        let color = index == 2 || index == 1 ? yellow : white
        if index != 0 { rect(69, y - 106, 942, 3, 0x657180) }
        rect(86, y - 61, 122, 122, color, 16)
        arrow(147, y, [-.pi/2, .pi, .pi, -.pi/2, 0, 0][index], navy)
        let gate = index == 3
        text(names[index], 295, y, gate ? 89 : 88, color, gate ? medium : heavy,
             align: 0, tracking: gate ? 4 : 8)
        if index == 0 || index == 1 {
            page.saveGState()
            page.translateBy(x: 925, y: y)
            page.rotate(by: index == 0 ? -0.46 : 0.46)
            rect(-65, -8, 134, 16, color, 8)
            stroke(color, 14, (-31, -48), (13, 0), (-31, 48))
            stroke(color, 12, (-69, -24), (-52, 0), (-69, 24))
            page.restoreGState()
            rect(852, y + 61, 146, 7, color, 3)
        } else if index == 2 {
            rect(876, y - 52, 42, 40, color, 9)
            rect(885, y - 43, 24, 23, navy, 3)
            rect(848, y - 30, 98, 75, color, 9)
            for x in [869, 925] as [CGFloat] {
                rect(x - 3, y - 30, 6, 75, navy)
                dot(x, y + 48, 6, color)
            }
        } else if index == 3 {
            text("A1–A8", 875, y, 56, white, "Menlo-Bold")
        } else {
            rect(845, y - 54, 104, 94, color, 16)
            rect(857, y - 38, 80, 43, navy, 6)
            for x in [869, 925] as [CGFloat] {
                dot(x, y + 23, 8, navy)
                rect(x - 9, y + 37, 18, 16, color, 4)
            }
            if index == 5 { rect(834, y + 61, 126, 7, color) }
        }
    }
    save("airport")
}
airport()


// A fictional conversation with no real names, accounts or photographs.
func family() {
    wash(0xf5f0e6)
    rect(0, 0, 1080, 210, 0x174e45)
    // A simple flower avatar.
    dot(156, 105, 68, 0xf3dcc3)
    for i in 0..<5 {
        let angle = CGFloat(i) * .pi * 2 / 5 - .pi/2
        dot(156 + 26*cos(angle), 105 + 26*sin(angle), 20, 0xc44732)
    }
    dot(156, 105, 15, 0xffcf56)
    text("妈妈", 364, 105, 72, white, tracking: 8)
    text("19:36", 872, 105, 46, 0xe7f1ea, "Menlo")
    let lines = ["你吃了吗", "还没吃", "我想吃你做的菜", "想家了", "我也想你", "早点休息"]
    for (i, message) in lines.enumerated() {
        let right = (1...3).contains(i)
        let w = 130 + 74 * CGFloat(message.count)
        let x: CGFloat = right ? 1008 - w : 72
        let y: CGFloat = 295 + CGFloat(i) * 170
        let c = right ? 0xbbe6d2 : white
        rect(x, y, w, 139, c, 37)
        rect(right ? x+w-36 : x, y+91, 36, 48, c, 5)
        text(message, x + w/2, y + 69, 67, 0x102b24, heavy, tracking: 8)
    }
    save("family")
}
family()


// Draw the same signs a second time as vectors for the two printable pages.
struct Stop {
    let paint: () -> Void
    let title, phrase, sound, gist: String
    let lines: [String]
    let follow: String
}

let street = [
    Stop(paint: menu, title: "Read the last two characters", phrase: "鱼香茄子",
         sound: "yú xiāng qié zi", gist: "eggplant in fish-fragrant sauce",
         lines: ["The last two characters name the eggplant. The first",
                 "two describe a seasoning style. Look for the same",
                 "pair at the start of 鱼香肉丝, shredded pork."],
         follow: "Try ordering both dishes aloud."),
    Stop(paint: shops, title: "Find the shop that’s closed", phrase: "暂停营业",
         sound: "zàn tíng yíng yè", gist: "temporarily closed",
         lines: ["Look for 店 at the end of every shop name. The hair",
                 "salon says 暂停, “pause.” The bakery and pharmacy",
                 "both say 营业中. They’re open for business."],
         follow: "Find the place that’s open all night."),
    Stop(paint: metro, title: "Listen for the change of line", phrase: "换乘",
         sound: "huàn chéng", gist: "transfer",
         lines: ["You’re on Line 2 toward the airport. The next stop",
                 "is 人民路. Here you can change to Line 1. Look for",
                 "the hand 扌 in 换. Find it again in 打 and 拍."],
         follow: "Try 可以换房吗, “Can I change rooms?”")
]
let home = [
    Stop(paint: airport, title: "Follow your suitcase", phrase: "行李提取",
         sound: "xíng li tí qǔ", gist: "baggage claim",
         lines: ["Start with 行李, the bag you checked. 提取 is what",
                 "you do when you collect it. The arrow beside 行李提取",
                 "points left. Look for the same hand 扌 in 提."],
         follow: "Compare 行 in 行李 and 银行, a bank."),
    Stop(paint: rail, title: "Catch the gate change", phrase: "检票口变更了",
         sound: "jiǎn piào kǒu biàn gēng le", gist: "the ticket gate has changed",
         lines: ["Find D213 to 重庆西. The notice changes its gate",
                 "from 2B to 3B. In 变更, 更 means change. Listen",
                 "to the same character in 更早, even earlier."],
         follow: "What does 口 mean in 登机口 and 出口?"),
    Stop(paint: family, title: "Read a message from home", phrase: "我想吃你做的菜",
         sound: "wǒ xiǎng chī nǐ zuò de cài", gist: "I’d love to have your cooking.",
         lines: ["Read the green messages together. In 想吃, you",
                 "want to eat. In 想家了, you miss home. In her reply",
                 "我也想你, Mom says she misses you too."],
         follow: "Look up 饮水思源, remembering your roots.")
]

func printGuide() {
    let title = "Hanzi · Six things to read"
    var bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
    let info = [kCGPDFContextTitle: title, kCGPDFContextAuthor: "Hanzi"] as CFDictionary
    let file = directory.appendingPathComponent("Hanzi.pdf")
    isSheet = true
    page = CGContext(file as CFURL, mediaBox: &bounds, info)!
    let sans = "HelveticaNeue", bold = "HelveticaNeue-Bold", jade = 0x0a645b
    for (index, stops) in [street, home].enumerated() {
        page.beginPDFPage(nil)
        page.saveGState()
        page.translateBy(x: 0, y: 792)
        page.scaleBy(x: 1, y: -1)
        rect(0, 0, 612, 792, 0xfffcf5)
        text("HANZI    /    SIX THINGS TO READ", 32, 30, 9, red, bold, align: 0, tracking: 1.0)
        text("0\(index+1)   /   02", 580, 30, 9, red, bold, align: 1, tracking: 1)
        text(index == 0 ? "An afternoon in town" : "The long way home",
             32, 64, 30, ink, "Georgia-Bold", align: 0)
        for (row, stop) in stops.enumerated() {
            let y = CGFloat(row) * 216 + 104
            rect(32, y - 12, 548, 0.7, 0xd6d4c6)
            page.saveGState()
            page.translateBy(x: 32, y: y)
            page.scaleBy(x: 154/1080, y: 154/1080)
            stop.paint()
            page.restoreGState()
            text(stop.title, 210, y+13, 17, ink, "Georgia-Bold", align: 0)
            text(stop.phrase, 210, y+49, 24, red, heavy, align: 0, tracking: 2)
            text(stop.sound, 210, y+75, 12, jade, sans, align: 0)
            text(stop.gist, 210, y+94, 13, ink, bold, align: 0)
            for (i, line) in stop.lines.enumerated() {
                text(line, 210, y+119+CGFloat(i)*17, 12, ink, sans, align: 0)
            }
            text(stop.follow, 210, y+181, 11, jade, bold, align: 0)
        }
        rect(32, 740, 548, 0.7, 0xd6d4c6)
        text("Try a picture in Places → Read a sign. All names, prices and journeys are practice examples.",
             32, 763, 10, 0x505f5c, sans, align: 0)
        page.restoreGState()
        page.endPDFPage()
    }
    page.closePDF()
    let document = PDFDocument(url: file)!
    precondition(document.pageCount == 2)
    let copy = document.string ?? ""
    for stop in street + home {
        precondition(copy.contains(stop.phrase), "Check PDF text for \(stop.phrase)")
    }
}
printGuide()
