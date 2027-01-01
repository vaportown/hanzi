import Foundation
import AmbientKit

extension ReadingRoom {
    /// Suppress the *target* as well as the exact held-out line when
    /// someone has enrolled in the comparison.
    public static let reservedPracticeWords: Set<String> = Set(passages.filter(\.heldOut).flatMap {
        [$0.focus, $0.related].compactMap { $0 }
    })

    public static let reservedQuizRotations: Set<String> = {
        let spellings = Set(reservedPracticeWords.flatMap { key in
            [key] + (Scripts.entry(key)?.spellings ?? [])
        })
        return Set(PublicQuiz.approved.compactMap { quiz in
            let fields = [quiz.simplified, quiz.traditional, quiz.question, quiz.reply, quiz.english,
                          quiz.why, quiz.lesson ?? ""] + quiz.choices
            guard reservedPracticeWords.contains(quiz.rotation) ||
                  fields.contains(where: { field in spellings.contains(where: { field.contains($0) }) })
            else { return nil }
            return quiz.rotation
        })
    }()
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
