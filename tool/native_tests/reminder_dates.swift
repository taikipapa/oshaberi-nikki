// Prepend the production ReminderDates enum and import Foundation to run.
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
let today = calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 19))!
let expiry = calendar.date(byAdding: .day, value: 3, to: today)!
for skip in ["", "2026-12-31"] {
  for until in [nil, expiry] as [Date?] {
    var requests: [(DateComponents, Bool, String)] = []
    ReminderDates.plan(now: today, calendar: calendar, minute: 1260, skip: skip, until: until,
                       body: "selected", fallback: "fallback", capacity: 63) {
      requests.append(($0, $1, $2))
    }
    precondition(requests.count <= 63)
    for offset in 0..<63 {
      let date = calendar.date(byAdding: .day, value: offset, to: today)!
      let key = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
      let matches = requests.filter { item in
        let parts = item.0
        precondition(parts.hour == 21 && parts.minute == 0)
        return item.1 ? parts.weekday == key.weekday :
          (parts.year == key.year && parts.month == key.month && parts.day == key.day)
      }
      let omitted = offset == 0 && !skip.isEmpty
      precondition(matches.count == (omitted ? 0 : 1))
      if !omitted { precondition(matches.first!.2 == (until != nil && offset >= 3 ? "fallback" : "selected")) }
    }
  }
}
print("Swift: 4 plans x 63 days, year rollover, skip, expiry and no duplicates passed")
