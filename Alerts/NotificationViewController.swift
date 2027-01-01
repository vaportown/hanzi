import UIKit
import SwiftUI
import UserNotifications
import UserNotificationsUI
import AmbientKit

final class NotificationViewController: UIViewController, UNNotificationContentExtension {
    private var hosted: UIViewController?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        preferredContentSize = CGSize(width: 360, height: 385)
    }

    func didReceive(_ notification: UNNotification) {
        guard let id = Invitation.id(from: notification.request.identifier),
              let ledger = try? PracticeStore.shared?.read(),
              let invite = ledger.active(id), invite.source == .alert, let quiz = invite.quiz else {
            install(VStack(alignment: .leading, spacing: 10) {
                Text("Question unavailable").font(.headline)
                Text("Open Hanzi for a fresh question. Your review dates are unchanged.")
            }.padding())
            preferredContentSize.height = 180
            return
        }
        let prior = ledger.receipts.first { $0.id == id }
        install(EverydayQuiz(quiz: quiz, traditional: invite.traditional, invitation: invite, prior: prior).id(id))
        preferredContentSize.height = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 480 : 385
    }

    private func install<Content: View>(_ content: Content) {
        if let old = hosted {
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
        }
        let host = UIHostingController(rootView: content)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        hosted = host
    }
}
