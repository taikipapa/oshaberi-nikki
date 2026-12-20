import Flutter
import StoreKit
import UIKit
import UserNotifications

final class DiaryPrompts: NSObject, UNUserNotificationCenterDelegate {
  static let shared = DiaryPrompts()
  private let center = UNUserNotificationCenter.current()
  private let prefix = "diary.daily."
  private var channel: FlutterMethodChannel?
  private var ready = false
  private var pending = false
  private var lastTap: String?

  func install(_ messenger: FlutterBinaryMessenger) {
    ready = false
    let bridge = FlutterMethodChannel(name: "com.daitaina.oshaberi/prompts", binaryMessenger: messenger)
    channel = bridge
    bridge.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(false); return }
      switch call.method {
      case "ready":
        self.ready = true
        result(self.pending)
        self.pending = false
      case "authorized":
        self.authorized { result($0) }
      case "authorize":
        self.center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
          DispatchQueue.main.async { result(granted) }
        }
      case "schedule":
        guard let plan = call.arguments as? [String: Any] else { result(false); return }
        self.schedule(plan, result: result)
      case "reviewAvailable":
        result(self.reviewScene() != nil)
      case "review":
        bridge.invokeMethod("canReview", arguments: nil) { allowed in
          DispatchQueue.main.async {
            guard allowed as? Bool == true, let scene = self.reviewScene() else {
              result(false)
              return
            }
            if #available(iOS 16.0, *) { AppStore.requestReview(in: scene) }
            else { SKStoreReviewController.requestReview(in: scene) }
            result(true)
          }
        }
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private func reviewScene() -> UIWindowScene? {
    guard UIApplication.shared.applicationState == .active,
          let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .filter({ $0.activationState == .foregroundActive })
            .flatMap({ $0.windows }).first(where: { $0.isKeyWindow }),
          let root = window.rootViewController, root.viewIfLoaded?.window != nil,
          root.presentedViewController == nil, !root.isBeingDismissed, !root.isBeingPresented
    else { return nil }
    return window.windowScene
  }

  private func authorized(_ completion: @escaping (Bool) -> Void) {
    center.getNotificationSettings { settings in
      let ok = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
      DispatchQueue.main.async { completion(ok) }
    }
  }

  private func schedule(_ plan: [String: Any], result: @escaping FlutterResult) {
    let ids = (0..<63).map { prefix + String($0) }
    center.removePendingNotificationRequests(withIdentifiers: ids)
    let enabled = plan["enabled"] as? Bool == true
    let skip = plan["skip"] as? String ?? ""
    if !enabled || !skip.isEmpty { center.removeDeliveredNotifications(withIdentifiers: ids) }
    guard enabled else { result(true); return }
    guard let minute = plan["minute"] as? Int, (0..<1440).contains(minute),
          let body = plan["body"] as? String else { result(false); return }
    authorized { allowed in
      guard allowed else { result(false); return }
      let now = Date()
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = .autoupdatingCurrent
      let until = (plan["until"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
      let fallback = plan["fallback"] as? String ?? body
      let group = DispatchGroup()
      var count = 0
      var failed = false
      func add(_ parts: DateComponents, repeating: Bool, text: String) {
        let content = UNMutableNotificationContent()
        content.title = "おしゃべり日記"
        content.body = text
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: repeating)
        let request = UNNotificationRequest(identifier: ids[count], content: content, trigger: trigger)
        count += 1
        group.enter()
        self.center.add(request) { error in
          DispatchQueue.main.async {
            if error != nil { failed = true }
            group.leave()
          }
        }
      }
      ReminderDates.plan(now: now, calendar: calendar, minute: minute, skip: skip,
                         until: until, body: body, fallback: fallback, capacity: ids.count) {
        add($0, repeating: $1, text: $2)
      }
      group.notify(queue: .main) { result(!failed && count > 0) }
    }
  }

  func tapped(_ response: UNNotificationResponse) {
    let notice = response.notification
    guard notice.request.identifier.hasPrefix(prefix),
          response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
    let event = notice.request.identifier + String(notice.date.timeIntervalSince1970)
    guard event != lastTap else { return }
    lastTap = event
    if ready { channel?.invokeMethod("home", arguments: nil) }
    else { pending = true }
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                              withCompletionHandler completionHandler: @escaping () -> Void) {
    DispatchQueue.main.async { self.tapped(response); completionHandler() }
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                              withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    completionHandler([.banner, .sound])
  }
}

enum ReminderDates {
  static func plan(now: Date, calendar: Calendar, minute: Int, skip: String, until: Date?,
                   body: String, fallback: String, capacity: Int,
                   emit: (DateComponents, Bool, String) -> Void) {
    let start = calendar.startOfDay(for: now)
    var count = 0
    // A repeating calendar trigger cannot exclude a single date. Repeat
    // unaffected weekdays indefinitely. Fill exceptional weekdays in date
    // order using the remaining pending slots, refreshed on each resume.
    var repeatDays = Set<Int>()
    var exceptional = Set<Int>()
    let fmt = DateFormatter()
    fmt.calendar = calendar
    fmt.locale = Locale(identifier: "en_US_POSIX")
    fmt.timeZone = calendar.timeZone
    fmt.dateFormat = "yyyy-MM-dd"
    for offset in 0...441 {
      guard count < capacity, repeatDays.count < 7 else { break }
      guard let day = calendar.date(byAdding: .day, value: offset, to: start),
            let fire = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day),
            fire > now else { continue }
      let weekday = calendar.component(.weekday, from: day)
      if repeatDays.contains(weekday) { continue }
      if fmt.string(from: day) == skip { exceptional.insert(weekday); continue }
      let expired = until.map { fire >= $0 } ?? false
      if until != nil && !expired { exceptional.insert(weekday) }
      let repeats = !exceptional.contains(weekday)
      var parts = repeats ? DateComponents() : calendar.dateComponents([.year, .month, .day], from: day)
      if repeats { parts.weekday = weekday; repeatDays.insert(weekday) }
      parts.hour = minute / 60
      parts.minute = minute % 60
      parts.second = 0
      emit(parts, repeats, expired ? fallback : body)
      count += 1
    }
  }
}
