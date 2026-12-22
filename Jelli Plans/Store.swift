import SwiftUI
import SwiftData
import EventKit

// CloudKit requires a default value on every property.
@Model final class Entry {
    var kind: String = "task"   // task, note, sticker
    var text: String = ""
    var key: String = ""        // day for tasks/notes, page for stickers
    var done: Bool = false
    var x: Double = 380
    var y: Double = 500
    init(kind: String, text: String, key: String) {
        self.kind = kind; self.text = text; self.key = key
    }
}

@Model final class Ink {
    var key: String = ""
    @Attribute(.externalStorage) var data: Data = Data()
    var updated: Date = Date()
    init(key: String) { self.key = key }
}

enum Spread: String, CaseIterable, Identifiable {
    case day = "Day", week = "Week", month = "Month", year = "Year"
    var id: Self { self }
    var unit: Calendar.Component {
        switch self { case .day: .day; case .week: .weekOfYear; case .month: .month; case .year: .year }
    }
    func date(_ offset: Int) -> Date {
        let cal = Calendar.current
        let start = cal.dateInterval(of: unit, for: .now)!.start
        return cal.date(byAdding: unit, value: offset, to: start)!
    }
}

extension Date {
    var key: String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: self)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}

// Apple Calendar, plus any Google account added to the device.
@MainActor final class Cal: ObservableObject {
    let store = EKEventStore()
    @Published var version = 0
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.version += 1 }
        }
        Task {
            _ = try? await store.requestFullAccessToEvents()
            version += 1
        }
    }
    func events(_ unit: Calendar.Component, _ date: Date) -> [EKEvent] {
        guard let i = Calendar.current.dateInterval(of: unit, for: date) else { return [] }
        let p = store.predicateForEvents(withStart: i.start, end: i.end, calendars: nil)
        return store.events(matching: p).sorted { $0.startDate < $1.startDate }
    }
    func add(_ title: String, at date: Date) throws {
        let e = EKEvent(eventStore: store)
        e.title = title
        e.startDate = date
        e.endDate = date.addingTimeInterval(3600)
        e.calendar = store.defaultCalendarForNewEvents
        try store.save(e, span: .thisEvent)
    }
}
