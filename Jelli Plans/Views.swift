import SwiftUI
import SwiftData
import EventKit

@main struct JournalApp: App {
    var body: some Scene {
        WindowGroup { RootView().preferredColorScheme(.light) }
            .modelContainer(for: [Entry.self, Ink.self])   // syncs once iCloud is enabled
    }
}

let accent = Color(red: 0.16, green: 0.36, blue: 0.42)
let paper = Color(red: 0.98, green: 0.98, blue: 0.96)

@MainActor final class AppState: ObservableObject {
    @Published var drawing = false
}

struct RootView: View {
    @Environment(\.modelContext) private var db
    @StateObject private var state = AppState()
    @StateObject private var cal = Cal()
    @State private var spread = Spread.day
    @State private var index = 0
    @State private var adding = false

    var body: some View {
        NavigationStack {
            Pager(index: $index, drawing: state.drawing) { i in
                AnyView(PageView(spread: spread, date: spread.date(i))
                    .environmentObject(state).environmentObject(cal)
                    .modelContext(db))
            }
            .id(spread)
            .background(accent.opacity(0.15))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Spread", selection: $spread) {
                        ForEach(Spread.allCases) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).frame(width: 240)
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Previous", systemImage: "chevron.left") { index -= 1 }
                    Button("Today") { index = 0 }
                    Button("Next", systemImage: "chevron.right") { index += 1 }
                    Spacer()
                    Toggle("Draw", systemImage: "pencil.tip", isOn: $state.drawing)
                    Button("Add", systemImage: "plus") { adding = true }
                }
            }
            .onChange(of: spread) { index = 0 }
            .sheet(isPresented: $adding) {
                AddView(spread: spread, page: spread.date(index)).environmentObject(cal)
            }
        }.tint(accent)
    }
}

struct PageView: View {
    let spread: Spread
    let date: Date
    @EnvironmentObject var state: AppState
    @EnvironmentObject var cal: Cal
    @Environment(\.modelContext) private var db
    @Query private var entries: [Entry]
    @Query private var inks: [Ink]

    var pageKey: String { "\(spread.rawValue)-\(date.key)" }
    var title: String {
        switch spread {
        case .day: date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        case .week: "Week of " + date.formatted(.dateTime.day().month(.wide))
        case .month: date.formatted(.dateTime.month(.wide).year())
        case .year: date.formatted(.dateTime.year())
        }
    }
    var ink: Ink? {
        inks.filter { $0.key == pageKey }.max { $0.updated < $1.updated }
    }

    var body: some View {
        GeometryReader { g in
            // Fixed page size keeps ink aligned on every device.
            sheet.frame(width: 768, height: 1024)
                .background(paper)
                .scaleEffect(min(g.size.width / 768, g.size.height / 1024))
                .frame(width: g.size.width, height: g.size.height)
        }.background(paper)
    }

    var sheet: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 16) {
                Text(title).font(.system(size: 40, design: .serif)).foregroundStyle(accent)
                layout
                Spacer(minLength: 0)
            }.padding(32).frame(width: 768, height: 1024, alignment: .topLeading)
            InkCanvas(data: ink?.data ?? Data(), drawing: state.drawing) { data in
                let page = ink ?? Ink(key: pageKey)
                if page.modelContext == nil { db.insert(page) }
                page.data = data
                page.updated = .now
            }
            ForEach(entries.filter { $0.kind == "sticker" && $0.key == pageKey }) { s in
                Text(s.text).font(.system(size: 64))
                    .contextMenu { Button("Delete", role: .destructive) { db.delete(s) } }
                    .position(x: s.x, y: s.y)
                    .gesture(DragGesture(coordinateSpace: .named("page")).onChanged {
                        s.x = $0.location.x; s.y = $0.location.y
                    })
                    .allowsHitTesting(!state.drawing)
            }
        }.coordinateSpace(name: "page")
    }

    @ViewBuilder var layout: some View {
        let days = Calendar.current
        switch spread {
        case .day:
            agenda(date, limit: 20)
        case .week:
            LazyVGrid(columns: [GridItem(), GridItem()], spacing: 8) {
                ForEach(0..<7, id: \.self) { n in
                    cell(days.date(byAdding: .day, value: n, to: date)!, height: 215, limit: 6)
                }
            }
        case .month:
            let lead = (days.component(.weekday, from: date) - days.firstWeekday + 7) % 7
            let count = days.range(of: .day, in: .month, for: date)!.count
            LazyVGrid(columns: Array(repeating: GridItem(spacing: 2), count: 7), spacing: 2) {
                ForEach(0..<(lead + count), id: \.self) { n in
                    if n < lead { Color.clear.frame(height: 140) }
                    else { cell(days.date(byAdding: .day, value: n - lead, to: date)!, height: 140, limit: 4) }
                }
            }
        case .year:
            LazyVGrid(columns: [GridItem(), GridItem(), GridItem()], spacing: 12) {
                ForEach(0..<12, id: \.self) { n in
                    let m = days.date(byAdding: .month, value: n, to: date)!
                    let prefix = String(m.key.prefix(7))
                    let tasks = entries.filter { $0.kind == "task" && $0.key.hasPrefix(prefix) }.count
                    VStack(alignment: .leading) {
                        Text(m.formatted(.dateTime.month(.wide))).font(.title2)
                        Text("\(cal.events(.month, m).count) events, \(tasks) tasks").font(.callout)
                        Spacer()
                    }.padding(8).frame(maxWidth: .infinity, minHeight: 205, alignment: .leading)
                        .border(accent.opacity(0.3))
                }
            }
        }
    }

    func cell(_ d: Date, height: CGFloat, limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(d.formatted(spread == .week ? .dateTime.weekday().day() : .dateTime.day())).bold()
            agenda(d, limit: limit).font(.system(size: spread == .week ? 15 : 11))
            Spacer(minLength: 0)
        }.padding(4).frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height).clipped().border(accent.opacity(0.3))
    }

    func agenda(_ d: Date, limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(cal.events(.day, d).prefix(limit).enumerated()), id: \.offset) { _, e in
                Text((e.isAllDay ? "" : e.startDate.formatted(date: .omitted, time: .shortened) + " ") + (e.title ?? ""))
                    .foregroundStyle(accent).lineLimit(1)
            }
            ForEach(entries.filter { $0.key == d.key && $0.kind != "sticker" }.prefix(limit)) { item in
                HStack(spacing: 4) {
                    if item.kind == "task" {
                        Image(systemName: item.done ? "checkmark.square" : "square")
                    }
                    Text(item.text).strikethrough(item.done).lineLimit(spread == .day ? 4 : 1)
                }
                .contentShape(Rectangle())
                .onTapGesture { if item.kind == "task" { item.done.toggle() } }
                .contextMenu { Button("Delete", role: .destructive) { db.delete(item) } }
            }
        }
    }
}

struct AddView: View {
    let spread: Spread
    let page: Date
    @EnvironmentObject var cal: Cal
    @Environment(\.modelContext) private var db
    @Environment(\.dismiss) private var dismiss
    @State private var kind = "task"
    @State private var text = ""
    @State private var date = Date()
    @State private var error: String?
    let stickers = ["⭐️", "❤️", "🌸", "☕️", "🎉", "📚", "✈️", "🏃", "🌙", "✅"]

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $kind) {
                    ForEach(["task", "event", "note", "sticker"], id: \.self) { Text($0.capitalized).tag($0) }
                }.pickerStyle(.segmented)
                if kind == "sticker" {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 50))]) {
                        ForEach(stickers, id: \.self) { s in
                            Button(s) {
                                db.insert(Entry(kind: "sticker", text: s, key: "\(spread.rawValue)-\(page.key)"))
                                dismiss()
                            }.font(.largeTitle).buttonStyle(.plain)
                        }
                    }
                } else {
                    TextField("Title", text: $text, axis: .vertical)
                    DatePicker("When", selection: $date, displayedComponents: kind == "event" ? [.date, .hourAndMinute] : [.date])
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Add to page")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            if kind == "event" { try cal.add(text, at: date) }
                            else { db.insert(Entry(kind: kind, text: text, key: date.key)) }
                            dismiss()
                        } catch { self.error = "Couldn’t save the event. Allow calendar access in Settings." }
                    }.disabled(text.isEmpty || kind == "sticker")
                }
            }
            .onAppear { date = spread == .day ? page : .now }
        }
    }
}
