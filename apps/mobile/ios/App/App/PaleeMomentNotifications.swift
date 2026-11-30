import Capacitor
import Foundation
import UserNotifications

/// ADR-850 «Πριν & μετά το τμήμα» on iOS: the buttons of the class pushes
/// («Check-in», «Αργώ λίγο», 😕 🙂 🔥, «Γράψε πώς πήγε»).
///
/// A push names its category (`palee.` + its actions, from the server). The
/// categories are registered at launch with the words the web app last gave
/// (`PaleeNotifications.setActionTitles`, in the person's language). A button
/// is answered here, without opening Palee: the push's token goes to
/// `/api/public/class-moments/actions` and the answer replaces the push.
/// Everything else (taps, other pushes) goes on to Capacitor's router.
final class PaleeMomentNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PaleeMomentNotifications()

    private static let titlesKey = "palee.moment.actionTitles"
    private static let endpoint = "/api/public/class-moments/actions"
    private static let followUpKey = "palee_follow_up"
    private static let tokenKey = "palee_action_token"

    /// The sets of buttons the server sends; a follow-up may offer one more.
    private static let categories: [[String]] = [
        ["check_in", "late"],
        ["feel:1", "feel:2", "feel:3"],
        ["check_in"],
        ["write"],
    ]

    /// Capacitor's router, once the web view's bridge exists.
    private weak var router: NotificationRouter?
    /// Taps that came before the bridge (a cold start from a notification).
    private var waiting: [(UNUserNotificationCenter, UNNotificationResponse, () -> Void)] = []

    /// From launch, so a button pressed while Palee is closed is answered.
    func install() {
        UNUserNotificationCenter.current().delegate = self
        registerCategories()
    }

    /// Called once the bridge exists: Capacitor made its router the delegate; this one wraps it.
    func attach(router: NotificationRouter) {
        self.router = router
        UNUserNotificationCenter.current().delegate = self
        let pending = waiting
        waiting = []
        for (center, response, done) in pending {
            forward(center, response, done)
        }
    }

    /// The buttons' words, by action (`check_in`, `late`, `feel:1`…, `write`).
    func setActionTitles(_ titles: [String: String]) {
        UserDefaults.standard.set(titles, forKey: Self.titlesKey)
        registerCategories()
    }

    private func registerCategories() {
        let titles = UserDefaults.standard.dictionary(forKey: Self.titlesKey) as? [String: String] ?? [:]
        let categories = Self.categories.compactMap { actions -> UNNotificationCategory? in
            let buttons = actions.compactMap { action -> UNNotificationAction? in
                guard let title = titles[action], !title.isEmpty else { return nil }
                // «Γράψε πώς πήγε» opens Palee; the others are answered in the background.
                let options: UNNotificationActionOptions = action == "write" ? [.foreground] : []
                return UNNotificationAction(identifier: action, title: title, options: options)
            }
            guard buttons.count == actions.count else { return nil }
            return UNNotificationCategory(identifier: Self.category(actions), actions: buttons, intentIdentifiers: [], options: [])
        }
        UNUserNotificationCenter.current().setNotificationCategories(Set(categories))
    }

    private static func category(_ actions: [String]) -> String {
        "palee." + actions.joined(separator: "+")
    }

    // MARK: UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        if notification.request.content.userInfo[Self.followUpKey] != nil {
            completionHandler([.banner, .list])
        } else if let router = router {
            router.userNotificationCenter(center, willPresent: notification, withCompletionHandler: completionHandler)
        } else {
            completionHandler([.banner, .list, .sound])
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content
        let action = response.actionIdentifier
        let isButton = action != UNNotificationDefaultActionIdentifier
            && action != UNNotificationDismissActionIdentifier
            && action != "write"

        if isButton, content.categoryIdentifier.hasPrefix("palee."),
           let token = content.userInfo[Self.tokenKey] as? String, !token.isEmpty {
            answer(response: response, action: action, token: token, done: completionHandler)
        } else if router == nil {
            waiting.append((center, response, completionHandler))
        } else {
            forward(center, response, completionHandler)
        }
    }

    private func forward(_ center: UNUserNotificationCenter, _ response: UNNotificationResponse, _ done: @escaping () -> Void) {
        guard let router = router else {
            done()
            return
        }
        // A follow-up is a local notification; Capacitor would hand its tap to the
        // (absent) local-notifications plugin, so it goes to the push handler,
        // which opens its link like any push.
        if response.notification.request.content.userInfo[Self.followUpKey] != nil {
            router.pushNotificationHandler?.didReceive(response: response)
            done()
        } else {
            router.userNotificationCenter(center, didReceive: response, withCompletionHandler: done)
        }
    }

    // MARK: Answering a button

    private func answer(response: UNNotificationResponse, action: String, token: String, done: @escaping () -> Void) {
        let request = response.notification.request
        let userInfo = request.content.userInfo
        let notificationId = userInfo["notification_id"] as? String

        guard let url = Self.serverURL()?.appendingPathComponent(String(Self.endpoint.dropFirst())) else {
            showAgain(request: request, done: done)
            return
        }

        var call = URLRequest(url: url, timeoutInterval: 15)
        call.httpMethod = "POST"
        call.setValue("application/json", forHTTPHeaderField: "Content-Type")
        call.setValue("application/json", forHTTPHeaderField: "Accept")
        var body: [String: Any] = ["token": token, "action": action]
        body["notification_id"] = notificationId ?? NSNull()
        call.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: call) { data, reply, _ in
            guard let http = reply as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let data = data,
                  let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else {
                self.showAgain(request: request, done: done)
                return
            }

            let actions = (answer["actions"] as? [[String: Any]] ?? []).compactMap { $0["action"] as? String }
            let content = UNMutableNotificationContent()
            content.title = answer["title"] as? String ?? request.content.title
            content.body = answer["body"] as? String ?? ""
            content.threadIdentifier = request.content.threadIdentifier
            if !actions.isEmpty { content.categoryIdentifier = Self.category(actions) }
            content.userInfo = [
                Self.followUpKey: true,
                Self.tokenKey: token,
                "url": answer["url"] as? String ?? userInfo["url"] as? String ?? "/",
                "notification_id": notificationId ?? "",
            ]
            self.post(UNNotificationRequest(identifier: request.identifier, content: content, trigger: nil), done: done)
        }.resume()
    }

    /// Without an answer the push comes back without buttons: a tap opens Palee.
    private func showAgain(request: UNNotificationRequest, done: @escaping () -> Void) {
        let content = UNMutableNotificationContent()
        content.title = request.content.title
        content.body = request.content.body
        content.threadIdentifier = request.content.threadIdentifier
        var userInfo = request.content.userInfo
        userInfo[Self.followUpKey] = true
        content.userInfo = userInfo
        post(UNNotificationRequest(identifier: request.identifier, content: content, trigger: nil), done: done)
    }

    private func post(_ request: UNNotificationRequest, done: @escaping () -> Void) {
        UNUserNotificationCenter.current().add(request) { _ in done() }
    }

    /// The deployed web app the shell loads (`server.url` in capacitor.config.json).
    private static func serverURL() -> URL? {
        guard let file = Bundle.main.url(forResource: "capacitor.config", withExtension: "json"),
              let data = try? Data(contentsOf: file),
              let config = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let server = config["server"] as? [String: Any],
              let url = server["url"] as? String
        else { return nil }
        return URL(string: url)
    }
}

/// The web app's side (`PaleeNotifications`): the buttons' words in the person's language.
@objc(PaleeNotificationsPlugin)
public class PaleeNotificationsPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "PaleeNotificationsPlugin"
    public let jsName = "PaleeNotifications"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "setActionTitles", returnType: CAPPluginReturnPromise),
    ]

    @objc func setActionTitles(_ call: CAPPluginCall) {
        let titles = (call.getObject("titles") ?? [:]).compactMapValues { $0 as? String }
        PaleeMomentNotifications.shared.setActionTitles(titles)
        call.resolve()
    }
}
