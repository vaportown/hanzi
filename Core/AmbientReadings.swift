import Foundation
import AmbientKit

extension ReadingRoom {
    /// Suppress the *target* as well as the exact held-out line when
    /// someone has enrolled in the comparison.
    public static let reservedPracticeWords: Set<String> = Set(passages.filter(\.heldOut).flatMap {
        [$0.focus, $0.related].compactMap { $0 }
    })
}

extension Notebook {
    /// Schedule only graduated reading cards. The target must occur in an
    /// approved everyday prompt. Clippings, course items and passages cannot
    /// become a presentation template or supply notification text.
    public func ambientReadings(in library: Library, savedOnly: Bool = false) -> [DueReading] {
        guard library.supportsForms else { return [] }
        let allowed = PublicQuiz.byTarget
        var result = [DueReading]()
        var visited = Set<String>()
        for mark in marks.reversed() where mark.action == Skill.read.action {
            let key = mark.text
            guard allowed[key] != nil, visited.insert(key).inserted,
                  library.items[key] != nil, !savedOnly || saved.contains(key),
                  settled(key), lastReview(of: key) == mark.date, let date = nextReview(of: key) else { continue }
            result.append(DueReading(target: key, due: date, grade: mark.id, reviewed: mark.date))
        }
        return result
    }
}
