import CoreGraphics
import Foundation
import Testing
@testable import HanziKit

private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Library")
private let sample = Result { try Library.bundled(at: root) }
private let square = WritingGrid.square

@Test func aRepeatedStrokeCannotFillTwoSlots() throws {
    let brush = try #require(try sample.get().writingModel("木"))
    var strokes = brush.sketch(in: square)
    strokes[3] = strokes[2]
    let result = brush.compare(strokes, in: square)
    #expect(Set(result.matches.compactMap { $0 }).count == result.matches.compactMap { $0 }.count)
    #expect(result.missing == [3])
    #expect(result.suggestion != .good)

    let rice = try #require(try sample.get().writingModel("飯"))
    let left = try #require(rice.parts.first { $0.symbol == "飠" })
    let model = rice.sketch(in: square)
    for offset in [CGPoint.zero, CGPoint(x: 0.004, y: 0.006)] {
        var repeated = model
        repeated[5] = model[4].map { CGPoint(x: $0.x + offset.x, y: $0.y + offset.y) }
        let result = rice.compare(repeated, in: square)
        #expect(result.suggestion != .good)
        #expect(result.missing == [5])
        #expect(result.extra.count == 1)
        #expect(result.found(in: left) == 7)
    }
}

@Test func drawingAcrossInReverseNeedsDirectionFeedback() throws {
    let brush = try #require(try sample.get().writingModel("一"))
    let result = brush.compare([Array(brush.sketch(in: square)[0].reversed())], in: square)
    #expect(result.suggestion == .hard)
    #expect(result.missing.isEmpty)
}

@Test func aCorrectLeftSideKeepsItsPlaceIfTheRightSideIsEmpty() throws {
    let brush = try #require(try sample.get().writingModel("清"))
    let water = Array(brush.sketch(in: square).prefix(3))
    let result = brush.compare(water, in: square)
    #expect(result.matches == [0, 1, 2])
    #expect(result.missing == Array(3..<brush.paths.count))
    #expect(result.suggestion == .again)
}

@Test func roughIndependentFingerDrawingsAllowDifferencesInSizeAndSlant() throws {
    let library = try sample.get()
    let examples: [String: [[[Int]]]] = [
        "木": [[[18,34],[80,32]], [[50,4],[49,93]], [[48,36],[32,61],[6,81]], [[53,37],[73,63],[94,78]]],
        "一": [[[17,52],[34,51],[68,49],[84,49]]],
        "二": [[[26,29],[71,27]], [[9,74],[47,72],[91,69]]],
        "大": [[[18,38],[83,36]], [[51,5],[49,41],[41,65],[27,81],[6,91]], [[51,41],[74,76],[92,86]]],
        "人": [[[53,9],[47,36],[31,67],[5,88]], [[48,38],[67,66],[94,89]]],
        "十": [[[9,42],[89,41]], [[50,6],[49,93]]]
    ]
    for (key, lines) in examples {
        let brush = try #require(library.writingModel(key))
        let drawing = lines.map { line in line.map { CGPoint(x: Double($0[0]) / 100, y: Double($0[1]) / 100) } }
        let result = brush.compare(drawing, in: square)
        #expect(result.suggestion == .good, "\(key) \(result)")
    }
}

/// These points were drawn independently of the font. In both examples
/// the horizontal strokes touch the frame instead of ending in its ink.
@Test func broaderPenStrokesStillBelongToTheirComponents() throws {
    let library = try sample.get()
    let drawings: [String: [[[Int]]]] = [
        "月": [[[27,13],[26,51],[22,74],[12,89]], [[27,14],[75,10],[76,88],[63,78]],
              [[26,37],[66,36]], [[26,59],[68,58]]],
        "車": [[[13,20],[84,18]], [[23,30],[25,61]], [[24,31],[76,28],[74,61]], [[25,45],[74,44]],
              [[25,59],[74,57]], [[10,73],[90,70]], [[50,8],[50,92]]]
    ]
    for (key, points) in drawings {
        let brush = try #require(library.writingModel(key))
        for (size, x, y) in [(1.0, 0.0, 0.0), (0.45, 0.12, 0.4)] {
            let lines = points.map { line in line.map {
                CGPoint(x: x + size * Double($0[0]) / 100, y: y + size * Double($0[1]) / 100)
            } }
            let result = brush.compare(lines, in: square)
            #expect(result.matches == lines.indices.map(Optional.some), "\(key) \(size)")
            #expect(result.suggestion != .again, "\(key) \(size)")
            for part in brush.parts {
                #expect(result.found(in: part) == part.strokes.count)
            }
            var repeated = lines
            repeated[3] = repeated[2]
            #expect(brush.compare(repeated, in: square).suggestion != .good)
        }
    }
}

@Test func smallOpeningsCanChangeWhichCharacterWasWritten() throws {
    let library = try sample.get()
    for (key, other, index) in [("已", "己", 2), ("己", "已", 2), ("入", "八", 0), ("八", "入", 0)] {
        let model = try #require(library.writingModel(key))
        let variant = try #require(library.writingModel(other))
        for size in [1.0, 0.48] {
            let lines = variant.sketch(in: square).map { line in line.map {
                CGPoint(x: size * $0.x + (1 - size) * 0.25, y: size * $0.y + (1 - size) * 0.7)
            } }
            let comparison = model.compare(lines, in: square)
            #expect(comparison.suggestion != .good, "\(other) for \(key)")
            #expect(comparison.feedback[index] != .matched, "\(other) for \(key)")
            #expect(variant.compare(lines, in: square).suggestion == .good)
        }
    }
}

@Test func startingAtTheBarAndCrossingItNeedDifferentRepairs() throws {
    let library = try sample.get()
    for (target, other, cue) in [("已", "己", StrokeFeedback.aboveBar), ("己", "已", .atBar),
                                 ("入", "八", .together), ("八", "入", .apart)] {
        let brush = try #require(library.writingModel(target))
        let mistaken = try #require(library.writingModel(other))
        var turn = WritingRound()
        turn.lines = mistaken.sketch(in: square)
        turn.check(brush)
        let first = try #require(turn.first)
        let index = try #require(turn.repairable)
        #expect(first.feedback[index] == cue)
        #expect(first.suggestion == .hard)
        let prior = turn.lines
        turn.fixStroke()
        let replacement = try #require(turn.guidePath(brush))
        #expect(replacement.index == index)
        turn.lines.append(replacement.points)
        turn.check(brush)
        #expect(turn.lines.count == prior.count)
        for i in prior.indices where i != index { #expect(turn.lines[i] == prior[i]) }
        #expect(turn.first == first)
        #expect(turn.suggestion == .hard)
        #expect(turn.result?.feedback[index] != cue)
        let fixed = try #require(turn.result)
        #expect(fixed.suggestion == .good, "\(target) after replacing stroke \(index + 1) had \(fixed.feedback)")
    }
}

/// Independently plotted strokes. Only the start of the vertical changes.
/// The top line slopes so measuring from its left endpoint is misleading.
@Test func theVerticalSeparatesNoonFromCow() throws {
    let library = try sample.get()
    let noon = try #require(library.writingModel("午"))
    let cow = try #require(library.writingModel("牛"))
    for (size, x, y) in [(1.0, 0.0, 0.0), (0.46, 0.15, 0.37)] {
        for (start, expected, other) in [(0.28, noon, cow), (0.10, cow, noon)] {
            let paths: [[(Double, Double)]] = [
                [(0.31, 0.14), (0.19, 0.39)],
                [(0.31, 0.32), (0.49, 0.28), (0.71, 0.26)],
                [(0.14, 0.57), (0.83, 0.54)],
                [(0.49, start), (0.50, 0.89)]
            ]
            let ink = paths.map { line in line.map { CGPoint(x: x + size * $0.0, y: y + size * $0.1) } }
            let right = expected.compare(ink, in: square)
            #expect(right.suggestion == .good, "Expected a match at \(start), got \(right.feedback)")
            var turn = WritingRound()
            turn.lines = ink
            turn.check(other)
            let first = try #require(turn.first)
            #expect(first.suggestion != .good)
            #expect(first.focus == 3)
            #expect(turn.repairable == 3)
            #expect(first.feedback[3] == (start < 0.2 ? .onTopBar : .throughTopBar))
            turn.fixStroke()
            let guide = try #require(turn.guidePath(other))
            let tip = try #require(guide.points.first)
            let bars = try #require(StrokeLandmark.bars(ink, at: tip.x, scale: size))
            let rise = (bars.top - tip.y) / bars.spacing
            #expect(start < 0.2 ? abs(rise) < 0.01 : rise > 0.5)
            turn.lines.append(guide.points)
            turn.check(other)
            #expect(turn.lines.prefix(3).elementsEqual(ink.prefix(3)))
            #expect(turn.result?.feedback[3] == .matched)
            #expect(turn.first == first)
        }
    }
}

@Test func theTopLineFollowsThePenAndRespectsDirection() throws {
    let library = try sample.get()
    let noon = try #require(library.writingModel("午"))
    let cow = try #require(library.writingModel("牛"))
    for (target, cue) in [(noon, StrokeFeedback.onTopBar), (cow, .throughTopBar)] {
        var lines = target.sketch(in: square)
        let end = try #require(lines[3].last)
        let x = try #require(lines[3].first?.x)
        let bars = try #require(StrokeLandmark.bars(lines, at: x, scale: 1))
        // Keep enough of the vertical to test an intentional miss as
        // well as normal overshoot and a slightly short printed start.
        for (rise, projects) in [(0.22, false), (0.48, true)] {
            let top = CGPoint(x: x, y: bars.top - rise * bars.spacing)
            lines[3] = [top, end]
            let result = target.compare(lines, in: square)
            let needsAdvice = cue == .onTopBar ? projects : !projects
            #expect((result.feedback[3] == cue) == needsAdvice)
            lines[3].reverse()
            #expect(target.compare(lines, in: square).feedback[3] == .backwards)
            lines[3].reverse()
            lines.append(lines[0])
            #expect(!target.compare(lines, in: square).feedback.contains(cue))
            lines.removeLast()
        }
    }

    var lines = noon.sketch(in: square)
    let end = try #require(lines[3].last)
    lines[3] = [CGPoint(x: 0.49, y: 0.09), end]
    var turn = WritingRound()
    turn.lines = lines
    turn.check(noon)
    #expect(turn.suggestion == .hard)
    #expect(turn.first?.feedback[3] == .onTopBar)
    turn.fixStroke()
    let guide = try #require(turn.guidePath(noon))
    turn.lines.append(guide.points)
    turn.check(noon)
    #expect(turn.result?.suggestion == .good)
    #expect(turn.suggestion == .hard)
}

@Test func smallWritingKeepsTheSameTopLine() throws {
    let library = try sample.get()
    for key in ["午", "牛"] {
        let brush = try #require(library.writingModel(key))
        let paths = brush.sketch(in: square)
        let speck = paths.map { line in line.map { CGPoint(x: $0.x * 0.12, y: $0.y * 0.12) } }
        #expect(brush.compare(speck, in: square).suggestion != .good)
        for size in [0.21, 0.36, 0.75] {
            var ink = paths.map { line in line.map { CGPoint(x: $0.x * size + 0.1, y: $0.y * size + 0.17) } }
            #expect(brush.compare(ink, in: square).suggestion == .good, "\(key) at \(size)")
            let end = try #require(ink[3].last)
            let top = try #require(ink[3].first)
            ink[3] = [CGPoint(x: top.x, y: 0.17 + (key == "午" ? 0.04 : 0.28) * size), end]
            var attempt = WritingRound()
            attempt.lines = ink
            attempt.check(brush)
            let cue: StrokeFeedback = key == "午" ? .onTopBar : .throughTopBar
            #expect(attempt.first?.feedback[3] == cue, "\(key) at \(size)")
            attempt.fixStroke()
            let repair = try #require(attempt.guidePath(brush))
            attempt.lines.append(repair.points)
            attempt.check(brush)
            #expect(attempt.result?.suggestion == .good, "\(key) at \(size)")
        }
    }
}

@Test func aVerticalBesideTheTopLineCannotPassForEitherForm() throws {
    let library = try sample.get()
    for key in ["午", "牛"] {
        let target = try #require(library.writingModel(key))
        var lines = target.sketch(in: square)
        let tip = try #require(lines[3].first)
        let top = try #require(lines[1].first)
        let end = try #require(lines[1].last)
        lines[1] = [CGPoint(x: tip.x + 0.02, y: top.y), end]
        let result = target.compare(lines, in: square)
        #expect(result.suggestion != .good)
        #expect(!result.feedback.contains(.onTopBar))
        #expect(!result.feedback.contains(.throughTopBar))
        var turn = WritingRound()
        turn.lines = lines
        turn.check(target)
        let fix = try #require(turn.repairable)
        #expect(fix == 1)
        turn.fixStroke()
        let guide = try #require(turn.guidePath(target))
        turn.lines.append(guide.points)
        turn.check(target)
        #expect(turn.result?.suggestion == .good)
    }
}

@Test func aBentVerticalHasToReachTheBarAndACorrectionMustHelp() throws {
    let cow = try #require(try sample.get().writingModel("牛"))
    var attempt = WritingRound()
    attempt.lines = cow.sketch(in: square)
    attempt.lines[1] = [CGPoint(x: 0.27, y: 0.32), CGPoint(x: 0.57, y: 0.26)]
    attempt.lines[3] = [CGPoint(x: 0.55, y: 0.06), CGPoint(x: 0.66, y: 0.28), CGPoint(x: 0.57, y: 0.92)]
    attempt.check(cow)
    #expect(attempt.first?.suggestion != .good)
    #expect(attempt.repairable == 3)
    attempt.fixStroke()
    let next = try #require(attempt.guidePath(cow))
    attempt.lines.append(next.points)
    attempt.check(cow)
    #expect(attempt.result?.feedback[3] == .matched)
}

@Test func aCorrectionAtTheTopCanUseThePadMargin() throws {
    let cow = try #require(try sample.get().writingModel("牛"))
    let paths = cow.sketch(in: square)
    let first = try #require(paths[3].first)
    let end = try #require(paths[3].last)
    let bars = try #require(StrokeLandmark.bars(paths, at: first.x, scale: 1))
    for offset in [-0.098, -0.12] {
        var lines = paths
        lines[3] = [CGPoint(x: first.x, y: bars.top), end]
        var attempt = WritingRound()
        attempt.lines = lines.map { line in line.map { CGPoint(x: 0.15 + 0.4 * $0.x, y: 0.4 * $0.y + offset) } }
        attempt.check(cow)
        if offset == -0.12 {
            #expect(attempt.first?.needsRoomAbove == true)
            #expect(attempt.repairable == nil)
            attempt.fixStroke(3)
            #expect(attempt.repair == nil)
        } else {
            #expect(attempt.repairable == 3)
            attempt.fixStroke()
            let guide = try #require(attempt.guidePath(cow))
            let start = try #require(guide.points.first)
            #expect(start.y * (520 - 36) + 18 > 9.6)
            attempt.lines.append(guide.points)
            attempt.check(cow)
            #expect(attempt.result?.feedback[3] == .matched)
        }
    }
}

@Test func smallOpeningsSurviveAnUnevenChangeOfSize() throws {
    let library = try sample.get()
    for (key, wrong, size) in [("己", "已", 0.16), ("已", "己", 0.15)] {
        let form = try #require(library.writingModel(key))
        let other = try #require(library.writingModel(wrong))
        let lines = form.sketch(in: square).map { line in line.map {
            CGPoint(x: 0.25 + 0.18 * $0.x, y: 0.40 + size * $0.y)
        } }
        #expect(form.compare(lines, in: square).suggestion == .good)
        var turn = WritingRound()
        turn.lines = lines
        turn.check(other)
        #expect(turn.first?.suggestion != .good)
        #expect(turn.repairable == 2)
        turn.fixStroke()
        if let guide = turn.guidePath(other) {
            turn.lines.append(guide.points)
            turn.check(other)
        }
        #expect(turn.result?.suggestion == .good)
    }
}

@Test func aShortBarCanMissTheMiddleOfACurvedVertical() throws {
    let cow = try #require(try sample.get().writingModel("牛"))
    var turn = WritingRound()
    turn.lines = cow.sketch(in: square)
    turn.lines[1] = [CGPoint(x: 0.225, y: 0.32), CGPoint(x: 0.468, y: 0.30)]
    let original = turn.lines[3]
    turn.check(cow)
    #expect(turn.repairable == 1)
    turn.fixStroke()
    let guide = try #require(turn.guidePath(cow))
    turn.lines.append(guide.points)
    turn.check(cow)
    #expect(turn.lines[3] == original)
    #expect(turn.result?.suggestion == .good)
}

@Test func aMissingOrReversedVerticalStillNeedsRoom() throws {
    let cow = try #require(try sample.get().writingModel("牛"))
    let paths = cow.sketch(in: square)
    let tip = try #require(paths[3].first)
    let end = try #require(paths[3].last)
    let bars = try #require(StrokeLandmark.bars(paths, at: tip.x, scale: 1))
    for missing in [false, true] {
        var lines = Array(paths.prefix(3))
        if !missing { lines.append([end, CGPoint(x: tip.x, y: bars.top)]) }
        var turn = WritingRound()
        turn.lines = lines.map { line in line.map { CGPoint(x: 0.15 + 0.4 * $0.x, y: 0.4 * $0.y - 0.12) } }
        turn.check(cow)
        let first = try #require(turn.first)
        #expect(first.missing == (missing ? [3] : []))
        #expect(first.feedback[3] == (missing ? .missing : .backwards))
        #expect(turn.repairable == nil)
        turn.fixStroke(3)
        #expect(turn.repair == nil)
        #expect(turn.result == first)
        #expect(turn.first == first)
    }
}

@Test func touchingInTheMiddleDoesNotCountAsAnOpening() throws {
    let library = try sample.get()
    let eight = try #require(library.writingModel("八"))
    let cross = [[CGPoint(x: 0.51, y: 0.33), CGPoint(x: 0.35, y: 0.51),
                  CGPoint(x: 0.18, y: 0.70), CGPoint(x: 0.05, y: 0.81)],
                 [CGPoint(x: 0.36, y: 0.18), CGPoint(x: 0.56, y: 0.56),
                  CGPoint(x: 0.74, y: 0.74), CGPoint(x: 0.95, y: 0.80)]]
    let answer = eight.compare(cross, in: square)
    #expect(answer.feedback[0] == .apart)
    #expect(answer.suggestion != .good)
}

@Test func correctionStartsOnTheLineThatStayedOnThePad() throws {
    let library = try sample.get()
    let enter = try #require(library.writingModel("入"))
    let eight = try #require(library.writingModel("八"))
    let selfForm = try #require(library.writingModel("己"))
    let already = try #require(library.writingModel("已"))
    let original = selfForm.sketch(in: square)
    var detached = original
    detached[2] = [CGPoint(x: 0.18, y: 0.56)] + detached[2].dropFirst(3)
    var shifted = original
    shifted[1] = shifted[1].map { CGPoint(x: $0.x, y: $0.y + 0.09) }
    let cases: [(Brush, [[CGPoint]], StrokeFeedback)] = [
        (enter, eight.sketch(in: square), .together),
        (selfForm, already.sketch(in: square), .atBar),
        (selfForm, detached, .atBar), (selfForm, shifted, .atBar),
        (already, original, .aboveBar)
    ]
    for (brush, lines, cue) in cases {
        for size in [1.0, 0.45] {
            var turn = WritingRound()
            turn.lines = lines.map { line in line.map {
                CGPoint(x: size * $0.x + (1 - size) * 0.2, y: size * $0.y + (1 - size) * 0.8)
            } }
            turn.check(brush)
            let first = try #require(turn.first)
            let index = try #require(turn.repairable, "\(cue) at \(size) had \(first.feedback)")
            #expect(first.feedback[index] == cue)
            turn.fixStroke()
            let path = try #require(turn.guidePath(brush))
            let start = try #require(path.points.first)
            if cue == .together {
                let retained = try #require(turn.lines.first)
                let contact = Brush.resample(retained, count: 1024)
                let distance = try #require(contact.map { hypot(start.x - $0.x, start.y - $0.y) }.min())
                #expect(distance < 0.002 * size)
            } else {
                let bar = turn.lines[1][0]
                let height = bar.y - turn.lines[0][0].y
                let rise = (bar.y - start.y) / height
                #expect(abs(rise - (cue == .atBar ? 0 : 0.5)) < 0.05)
                #expect(abs(start.x - bar.x) < 0.02 * size)
            }
            turn.lines.append(path.points)
            turn.check(brush)
            let second = try #require(turn.result)
            #expect(second.feedback[index] == .matched, "\(cue) at \(size) had \(second.feedback)")
            #expect(turn.first == first && turn.suggestion == .hard)
        }
    }
}

@Test func gapsNeedACompleteOrderedDrawingAndAnIdentifiedModel() throws {
    let library = try sample.get()
    let key = try #require(library.writingModel("己"))
    let other = try #require(library.writingModel("已"))
    let lines = other.sketch(in: square)
    for invalid in [Array(lines.prefix(2)), lines + [lines[0]], [lines[1], lines[0], lines[2]],
                    [lines[0].reversed().map { $0 }, lines[1], lines[2]]] {
        #expect(!key.compare(invalid, in: square).feedback.contains(.atBar))
    }
    let changed = try Brush(strokes: key.outlines.map { $0 + " " }, parts: key.parts)
    #expect(changed.guide(in: square) == nil)
    #expect(!changed.compare(lines, in: square).feedback.contains(.atBar))
}

@Test func traditionalDropStartsLikeTheTopOfWang() throws {
    let library = try sample.get()
    let traditional = try #require(library.writingModel("丟"))
    let simplified = try #require(library.writingModel("丢"))
    let first = try #require(traditional.guide(in: square)?.first)
    let mainland = try #require(simplified.guide(in: square)?.first)
    #expect(first.last!.x > first.first!.x + 0.35)
    #expect(mainland.last!.x < mainland.first!.x)
    #expect(traditional.parts.first?.symbol == "王")
    #expect(traditional.compare(simplified.sketch(in: square), in: square).feedback.first == .backwards)
    #expect(simplified.compare(traditional.sketch(in: square), in: square).feedback.first == .backwards)
}

@Test func householdStartsWithTwoLeftFallingStrokesInTaiwan() throws {
    let library = try sample.get()
    let traditional = try #require(library.writingModel("戶"))
    let simplified = try #require(library.writingModel("户"))
    let lines = try #require(traditional.guide(in: square))
    let mainland = try #require(simplified.guide(in: square))
    #expect(lines.count == 4 && mainland.count == 4)
    #expect(lines[0].first!.x > lines[0].last!.x + 0.15)
    #expect(lines[0].first!.y < lines[0].last!.y)
    #expect(lines[1].last!.x < lines[1].first!.x)
    #expect(lines[1].last!.y > lines[1].first!.y + 0.5)
    #expect(lines[2].last!.x > lines[2].first!.x)
    #expect(lines[3].last!.x > lines[3].first!.x)
    #expect(mainland[0].last!.x > mainland[0].first!.x)
    #expect(traditional.compare(mainland, in: square).suggestion != .good)
    #expect(simplified.compare(lines, in: square).suggestion != .good)
    #expect(traditional.parts.flatMap(\.strokes).sorted() == [0, 1, 2, 3])
}

@Test func similarSilhouettesWithDifferentProportionsGetFeedback() throws {
    let library = try sample.get()
    for (a, b) in [("土", "士"), ("士", "土"), ("木", "大"), ("人", "入"), ("日", "口"), ("牛", "午"),
                   ("干", "于"), ("风", "凤"), ("几", "儿")] {
        let target = try #require(library.writingModel(a))
        let given = try #require(library.writingModel(b))
        let result = target.compare(given.sketch(in: square), in: square)
        #expect(result.suggestion != .good, "\(a) vs \(b) \(result)")
    }
}

@Test func theWaterStrokesAndBlueSideReceiveSeparateFeedback() throws {
    let brush = try #require(try sample.get().writingModel("清"))
    let water = try #require(brush.parts.first { $0.symbol == "氵" })
    let blue = try #require(brush.parts.first { $0.symbol == "青" })
    var ink = brush.sketch(in: square)
    ink.remove(at: 1)
    let result = brush.compare(ink, in: square)
    #expect(result.missing == [1])
    #expect(result.focus == 1)
    #expect(result.found(in: water) == 2)
    #expect(result.found(in: blue) == blue.strokes.count)
    #expect(result.suggestion == .hard)
}

@Test func inkChecksIgnoreInvalidGeometryWithoutClaimingSuccess() throws {
    let brush = try #require(try sample.get().writingModel("木"))
    let lines = brush.sketch(in: square)
    for attempt in [lines + [[CGPoint(x: CGFloat.nan, y: 0)]],
                    [[CGPoint(x: 1, y: CGFloat.infinity)]], Array(repeating: lines[0], count: 75)] {
        let result = brush.compare(attempt, in: square)
        #expect(result.suggestion == .again)
        #expect(result.score == 0)
        #expect(result.missing == Array(lines.indices))
    }
    #expect(brush.compare(lines, in: .zero).suggestion == .again)
}

@Test func eachInkModelHasMatchingPathsAndStrokeNumbers() throws {
    let library = try sample.get()
    let models = try #require(TaiwanFiles.resource("Models", type: "json"))
    let extra = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: models)) as? [String: Any])
    let glyphs = try #require(extra["glyphs"] as? [String: Any])
    let keys = Set(library.characters).union(glyphs.keys)
    let verify = ProcessInfo.processInfo.environment["HANZI_CHECK_INK"] == "1"
    var total = 0, omissions = 0, good = 0, direction = 0, rough = 0, reversed = 0
    for key in keys.sorted() {
        let brush = try #require(library.writingModel(key))
        let guides = try #require(brush.guide(in: square), "\(key)")
        #expect(guides.count == brush.paths.count)
        total += guides.count
        if !verify { continue }
        let exact = brush.compare(guides, in: square)
        #expect(exact.matches == Array(guides.indices).map(Optional.some), "\(key) \(exact.matches)")
        #expect(exact.suggestion == .good)
        var lines = guides
        let position = guides.count / 2
        lines.remove(at: position)
        let gap = brush.compare(lines, in: square)
        if gap.missing == [position] { omissions += 1 }
        #expect(gap.suggestion != .good)
        lines = guides
        for i in lines.indices {
            for j in lines[i].indices {
                let point = lines[i][j]
                let x = point.x + 0.05 * (point.y - 0.5) + sin(Double(j + i)) * 0.012
                let y = 0.96 * point.y + cos(Double(j * 2 + i)) * 0.012
                lines[i][j] = CGPoint(x: x * 0.67 + 0.22, y: y * 0.67 + 0.07)
            }
        }
        let changed = brush.compare(lines, in: square)
        if changed.suggestion == .good { good += 1 }
        if changed.matches == exact.matches { rough += 1 }
        if let i = guides.indices.first(where: {
            let a = guides[$0].first!, b = guides[$0].last!
            return hypot(a.x - b.x, a.y - b.y) > 0.25
        }) {
            lines = guides
            lines[i].reverse()
            reversed += 1
            let result = brush.compare(lines, in: square)
            if result.feedback[i] == .backwards { direction += 1 }
            #expect(result.suggestion != .good, "\(key) \(i)")
        }
    }
    if verify {
        print("Synthetic checks on \(keys.count) forms, \(total) strokes. Correct gap \(omissions), rough assignment \(rough), rough Good \(good), direction \(direction)/\(reversed).")
        #expect(omissions == keys.count)
        #expect(rough >= keys.count * 98 / 100)
        #expect(good >= keys.count * 95 / 100)
        #expect(direction == reversed)
    }
}

@Test func firstDayWritingFitsInsideTheDailyBudgetAndFollowsItsReading() throws {
    let library = try sample.get()
    let mixed = DeckOptions(skills: [.read, .listen, .write])
    let deck = Deck.fresh(Notebook(), in: library, options: mixed)
    #expect(deck.count == 8)
    #expect(deck[0] == Flashcard("米", .read, isNew: true))
    #expect(deck[3] == Flashcard("米", .write, isNew: true))
    let writing = DeckOptions(skills: [.write])
    let first = Deck.fresh(Notebook(), in: library, options: writing)
    #expect(first.count == 8)
    #expect(first.map(\.text).prefix(4) == ["一", "二", "人", "大"])
    #expect(Set(first.map(\.id)).count == 8)
    #expect(Deck.fresh(Notebook(), in: library, options: .init(skills: [.write], source: .saved)).isEmpty)
    #expect(Deck.fresh(Notebook(), in: library, options: .init(newPerDay: 0, skills: [.write])).isEmpty)
    #expect(Deck.fresh(Notebook(), in: library, options: .init(skills: [.read])).allSatisfy { $0.skill == .read })
}

@Test func changedHandwritingFormsReviewIndependentlyAndSurviveBackup() throws {
    let library = try sample.get()
    let now = Date(timeIntervalSince1970: 1_780_000_000)
    var book = Notebook()
    let simple = DeckOptions(skills: [.write], source: .saved)
    let local = DeckOptions(skills: [.write], source: .saved, writeTraditional: true)
    try book.apply(Mark("饭", "save", at: now))
    try book.apply(Mark("饭", "rate", value: Recall.easy.rawValue, at: now))
    let reading = book.nextReview(of: "饭")
    #expect(Deck.queue(book, in: library, options: local, at: now) == [Flashcard("饭", .writeTraditional, isNew: true)])
    try book.apply(Mark("饭", "rate.write", value: Recall.hard.rawValue, at: now))
    let prior = book.nextReview(of: "饭", skill: .write)
    let new = try #require(Deck.queue(book, in: library, options: local, at: now).first)
    let prompt = StudyPrompt(new, in: library, notebook: book)
    #expect(prompt.lastReview == nil)
    #expect(prompt.traditional == "飯")
    #expect(prompt.context == nil)
    try book.apply(Mark("饭", new.skill.action, value: Recall.again.rawValue, at: now))
    let restored = try Notebook().merging(book.backup())
    let due = try #require(restored.nextReview(of: "饭", skill: .writeTraditional))
    #expect(restored.nextReview(of: "饭", skill: .write) == prior)
    #expect(restored.nextReview(of: "饭") == reading)
    #expect(restored.introducedToday(.writeTraditional, at: now) == 1)
    #expect(Deck.queue(restored, in: library, options: simple, at: due).isEmpty)
    #expect(Deck.queue(restored, in: library, options: local, at: due) == [Flashcard("饭", .writeTraditional)])
    #expect(Deck.remaining([new], notebook: restored, options: local, at: due).isEmpty)
    #expect(local.writingSkill(for: "木", in: library) == .write)
    #expect(restored.saved == ["饭"])
    #expect(restored.practicing(.listen).isEmpty)
    #expect(restored.reviewed == 1)
}

@Test func writingNeedsInkAndRepairKeepsFirstAttemptAndCorrectParts() throws {
    let brush = try #require(try sample.get().writingModel("清"))
    let reference = brush.sketch(in: square)
    var round = WritingRound()
    round.check(brush)
    #expect(!round.permits(.good))
    round.lines = [[.zero]]
    #expect(!round.canCheck)
    round.lines = reference
    round.lines.remove(at: 1)
    round.check(brush)
    #expect(round.first?.missing == [1])
    #expect(round.permits(.hard))
    let partial = round.lines
    round.fixStroke()
    #expect(!round.canCheck)
    #expect(round.repair == 1)
    #expect(round.lines == partial)
    #expect(round.protectedPrefix == partial.count)
    round.lines.append([.zero])
    #expect(!round.canCheck)
    round.check(brush)
    #expect(round.result == nil)
    _ = round.lines.popLast()
    round.lines.append(reference[1])
    #expect(round.repairComplete)
    round.check(brush)
    #expect(round.lines == reference)
    #expect(round.result?.suggestion == .good)
    #expect(round.first?.suggestion == .hard)
    #expect(round.suggestion == .hard)
    round.restart()
    #expect(!round.canCheck)
    #expect(!round.permits(.good))
    round.requestHint(directed: true)
    round.lines = reference
    round.check(brush)
    #expect(round.first?.suggestion == .hard)
    #expect(round.permits(.hard))
}

@Test func aGuidedCopyNeverBecomesIndependentByClearingOrRetrying() throws {
    let brush = try #require(try sample.get().writingModel("飯"))
    let sample = brush.sketch(in: square)
    var turn = WritingRound()
    #expect(turn.nextStroke(brush) == nil)
    turn.requestHint(directed: true)
    #expect(turn.hint == .count)
    #expect(turn.nextStroke(brush) == nil)
    turn.requestHint(directed: true)
    #expect(turn.hint == .start)
    #expect(turn.nextStroke(brush) == 0)
    turn.lines.append(sample[0])
    turn.requestHint(directed: true)
    #expect(turn.hint == .stroke)
    #expect(turn.nextStroke(brush) == 1)
    turn.requestHint(directed: true)
    #expect(turn.hint == .outline)
    turn.hideGuide()
    #expect(turn.lines == [sample[0]])
    turn.restart()
    turn.lines = sample
    turn.check(brush)
    #expect(turn.result?.suggestion == .good)
    #expect(turn.suggestion == .again)
    #expect(turn.permits(.again))
    #expect(!turn.permits(.easy))
    #expect(!turn.permits(.good))
    #expect(!turn.permits(.hard))
    turn.restart()
    turn.lines = sample
    turn.check(brush)
    #expect(!turn.permits(.good))
}

@Test func swipesRespectTheCardSideAndLeaveInkAndScrollingAlone() throws {
    let swipe = try #require(CardSwipe(skill: .read, answered: false, canGrade: true, canMove: true))
    let right = CGSize(width: 129, height: -4), left = CGSize(width: -129, height: 1)
    #expect(swipe.action(for: right, width: 320) == .reveal)
    #expect(swipe.action(for: left, width: 320) == .later)
    #expect(swipe.action(for: CGSize(width: -52, height: 2), width: 320) == nil)
    #expect(swipe.action(for: CGSize(width: 150, height: 130), width: 320) == nil)
    #expect(swipe.action(for: right, width: 0) == nil)
    #expect(swipe.action(for: CGSize(width: CGFloat.nan, height: 2), width: 320) == nil)
    let back = try #require(CardSwipe(skill: .listen, answered: true, canGrade: true, canMove: false))
    #expect(back.action(for: left, width: 320) == .again)
    #expect(back.action(for: right, width: 320) == .good)
    #expect(CardSwipe(skill: .read, answered: true, canGrade: false, canMove: true) == nil)
    #expect(CardSwipe(skill: .listen, answered: false, canGrade: true, canMove: false)?.left == nil)
    for skill in [Skill.write, .writeTraditional] {
        for back in [true, false] {
            #expect(CardSwipe(skill: skill, answered: back, canGrade: true, canMove: true) == nil)
        }
    }
}

@Test func characterCountsSeparateReadingFromWritingAndExcludeWholeWords() throws {
    let library = try sample.get()
    var book = Notebook()
    try book.apply(Mark("你好", "rate", value: Recall.easy.rawValue))
    try book.apply(Mark("好", "reveal"))
    try book.apply(Mark("清", "rate", value: Recall.again.rawValue))
    for key in ["饭", "木"] {
        try book.apply(Mark(key, "rate", value: Recall.easy.rawValue))
        try book.apply(Mark(key, "rate.write", value: Recall.easy.rawValue))
    }
    try book.apply(Mark("饭", "rate.write.traditional", value: Recall.again.rawValue))
    let simple = CharacterProgress(book, in: library, traditional: false)
    let other = CharacterProgress(book, in: library, traditional: true)
    #expect(simple.reading == other.reading)
    #expect(simple.reading.started == 3)
    #expect(simple.reading.inReview == 2)
    #expect(simple.writing.started == 2)
    #expect(simple.writing.inReview == 2)
    #expect(simple.both == 2)
    #expect(simple.readingOnly == 0)
    #expect(other.writing.started == 2)
    #expect(other.writing.inReview == 1)
    #expect(other.both == 1)
    #expect(other.readingOnly == 1)
}

@Test func selectionAndExtraInkRepairsNeverEraseAMatchedStroke() throws {
    let brush = try #require(try sample.get().writingModel("清"))
    let sample = brush.sketch(in: square)
    var ink = WritingRound()
    ink.lines = sample
    ink.lines.remove(at: 6)
    ink.lines.remove(at: 1)
    ink.check(brush)
    let first = try #require(ink.first)
    #expect(first.missing == [1, 6])
    ink.fixStroke(0)
    ink.fixStroke(-1)
    #expect(ink.result == first)
    ink.fixStroke(6)
    #expect(ink.repair == 6)
    ink.lines.append(sample[6])
    ink.check(brush)
    #expect(ink.result?.missing == [1])
    #expect(ink.first == first)
    ink.restart()
    ink.lines = sample + [sample[1]]
    ink.check(brush)
    let tooMany = try #require(ink.result)
    #expect(tooMany.extra.count == 1)
    ink.removeExtra(0, comparing: brush)
    #expect(ink.result == tooMany)
    ink.removeExtra(try #require(tooMany.extra.first), comparing: brush)
    #expect(ink.lines == sample)
    #expect(ink.result?.suggestion == .good)
    #expect(ink.first == first)
}

@Test func aCompleteDrawingCanPointToTheOtherScriptWithoutAwardingGood() throws {
    let library = try sample.get()
    #expect(library.alternateModel(for: "木", printed: "木") == nil)
    #expect(library.alternateModel(for: "发", printed: "髮") == nil)
    for key in ["饭", "门", "丢", "车", "内"] {
        for printed in [key, Scripts.traditional(key)] {
            let target = try #require(library.writingModel(printed))
            let other = try #require(library.alternateModel(for: key, printed: printed))
            var turn = WritingRound()
            turn.lines = other.brush.sketch(in: square)
            turn.check(target, contrasting: other)
            #expect(turn.result?.closerForm == other.glyph, "\(printed) compared with \(other.glyph)")
            #expect(turn.suggestion != .good)
            turn.restart()
            turn.lines = target.sketch(in: square)
            turn.check(target, contrasting: other)
            #expect(turn.result?.closerForm == nil)
            #expect(turn.result?.suggestion == .good)
            #expect(turn.suggestion != .good)
            let part = Array(other.brush.sketch(in: square).prefix(1))
            #expect(target.compare(part, in: square, contrasting: other).closerForm == nil)
        }
    }
}

@Test func traditionalInsideHasTheLongRightFallingStrokeOfEnter() throws {
    let library = try sample.get()
    for key in ["內", "内"] {
        let brush = try #require(library.writingModel(key))
        let lines = try #require(brush.guide(in: square))
        try #require(lines.count == 4)
        let left = try #require(lines[2].first), leftEnd = try #require(lines[2].last)
        let right = try #require(lines[3].first), rightEnd = try #require(lines[3].last)
        #expect(left.x > leftEnd.x && right.x < rightEnd.x)
        // The longer stroke begins above the frame.
        let top = try #require(lines[1].first)
        if key == "內" {
            #expect(brush.parts.last?.symbol == "入")
            #expect(right.y < top.y && right.y < left.y)
            #expect(rightEnd.y > top.y)
        } else {
            #expect(left.y < top.y && right.y > top.y)
        }
    }
}

@Test func correctionGuideTracksSmallOffCenterInk() throws {
    let brush = try #require(try sample.get().writingModel("清"))
    let model = brush.sketch(in: square)
    let transform = CGAffineTransform(a: 0.67, b: 0, c: 0, d: 0.67, tx: 0.22, ty: 0.07)
    let shifted = model.map { line in line.map { $0.applying(transform) } }
    var attempt = WritingRound()
    attempt.lines = shifted
    attempt.lines.remove(at: 1)
    attempt.check(brush)
    let first = try #require(attempt.result)
    #expect(first.missing == [1])
    attempt.fixStroke()
    let path = try #require(attempt.guidePath(brush))
    #expect(path.index == 1)
    let start = try #require(path.points.first)
    #expect(hypot(start.x - shifted[1][0].x, start.y - shifted[1][0].y) < 0.015)
    attempt.requestHint(directed: true)
    #expect(attempt.hint == .outline)
    attempt.hideGuide()
    #expect(attempt.guidePath(brush) == nil)
    #expect(attempt.nextStroke(brush) == nil)
    attempt.requestHint(directed: true)
    #expect(attempt.guidePath(brush) == nil)
    attempt.lines.append(path.points)
    attempt.check(brush)
    #expect(attempt.result?.feedback.allSatisfy { $0 == .matched } == true)
    #expect(attempt.result?.suggestion == .good)
    #expect(attempt.first == first)
    #expect(attempt.suggestion == .hard)
    attempt.restart()
    #expect(attempt.guideTransform == .identity)
}

@Test func aSupersededDrawingKeepsItsInkWithoutAnyRatings() throws {
    let brush = try #require(try sample.get().writingModel("木"))
    var round = WritingRound()
    #expect(!round.inProgress)
    let lines = brush.sketch(in: square)
    round.lines = lines
    #expect(round.inProgress)
    round.continueAsPractice()
    round.check(brush)
    #expect(round.lines == lines)
    #expect(round.result?.suggestion == .good)
    #expect(round.suggestion == nil)
    #expect(Recall.allCases.allSatisfy { !round.permits($0) })
    round.restart()
    #expect(round.inProgress)
    round.requestHint(directed: true)
    round.lines = lines
    round.check(brush)
    #expect(Recall.allCases.allSatisfy { !round.permits($0) })
}

/// Compare alternate and unrelated shapes of the same stroke count as a
/// separate negative control. These are reference paths, not human samples.
@Test func similarLookingModelsRemainDistinct() throws {
    guard ProcessInfo.processInfo.environment["HANZI_CHECK_INK"] == "1" else { return }
    let library = try sample.get()
    var spelling = [String: String]()
    var groups = [Int: [String]]()
    var forms = [String: Brush]()
    var paired = 0, identified = 0, checks = 0
    var accepted = [String]()
    for key in library.characters {
        for printed in Set([key, Scripts.traditional(key)]).sorted() {
            let target = try #require(library.writingModel(printed))
            if forms[printed] == nil {
                forms[printed] = target
                spelling[printed] = key
                groups[target.paths.count, default: []].append(printed)
            }
            guard key != Scripts.traditional(key) else { continue }
            let other = try #require(library.alternateModel(for: key, printed: printed))
            paired += 1
            let result = target.compare(other.brush.sketch(in: square), in: square, contrasting: other)
            if result.closerForm == other.glyph { identified += 1 }
            else { print("No distinction for \(printed) and \(other.glyph) · \(result.suggestion)") }
            let original = target.compare(target.sketch(in: square), in: square, contrasting: other)
            #expect(original.closerForm == nil && original.suggestion == .good)
        }
    }
    let related = "大土士木千干用日口人入牛午王目好太白山小清林飯米可車門問言已己八丟丢"
    var targets = Set(Deck.everydayCharacters + related.map(String.init))
    if ProcessInfo.processInfo.environment["HANZI_ALL_PAIRS"] == "1" {
        let url = try #require(TaiwanFiles.resource("Models", type: "json"))
        let model = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let extras = try #require(model["glyphs"] as? [String: Any])
        for key in extras.keys.sorted() where forms[key] == nil {
            let brush = try #require(library.writingModel(key))
            forms[key] = brush
            spelling[key] = key
            groups[brush.paths.count, default: []].append(key)
        }
        targets = Set(forms.keys)
        #expect(targets.count >= 1_821)
    }
    for key in targets.sorted() {
        guard let target = forms[key], let base = spelling[key] else { continue }
        let contrast = library.alternateModel(for: base, printed: key)
        for other in groups[target.paths.count, default: []] where key != other {
            let ink = try #require(forms[other]).sketch(in: square)
            let result = target.compare(ink, in: square, contrasting: contrast)
            checks += 1
            if result.suggestion == .good { accepted.append(key + " and " + other) }
        }
    }
    print("Script cues \(identified)/\(paired). Same-count comparisons \(checks), Good \(accepted.count): \(accepted).")
    #expect(paired >= 700 && identified == paired)
    #expect(checks >= 18_000 && accepted.isEmpty)
}

@Test func aShortStrokeCanBeRepairedAtTheSizeOfTheLearnersWriting() throws {
    let library = try sample.get()
    let samples: [(String, Int, CGFloat)] = [("飯", 4, 0.30), ("麵", 3, 0.55), ("鹽", 17, 0.55)]
    for (key, index, scale) in samples {
        let brush = try #require(library.writingModel(key))
        let offset = (1 - scale) / 2
        let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: offset, ty: offset)
        var attempt = WritingRound()
        attempt.lines = brush.sketch(in: square).map { line in line.map { $0.applying(transform) } }
        attempt.lines.remove(at: index)
        attempt.check(brush)
        #expect(attempt.first?.missing == [index])
        attempt.fixStroke(index)
        let guide = try #require(attempt.guidePath(brush))
        let start = try #require(guide.points.first)
        #expect(guide.points.allSatisfy { hypot($0.x - start.x, $0.y - start.y) < 0.035 })
        attempt.lines.append([start, start])
        #expect(!attempt.canCheck)
        _ = attempt.lines.popLast()
        attempt.lines.append(guide.points)
        #expect(attempt.canCheck)
        attempt.check(brush)
        #expect(attempt.result?.suggestion == .good)
        #expect(attempt.first?.missing == [index])
        #expect(attempt.suggestion != .good)
    }
}
