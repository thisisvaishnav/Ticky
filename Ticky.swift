import Combine
import SwiftUI
import EventKit
import AppKit

@main
struct Ticky: App {
    @StateObject private var model = Notebook()
    var body: some Scene {
        MenuBarExtra {
            Panel(book: model)
        } label: {
            Image(nsImage: Self.mark).resizable().frame(width:19.55,height:15.525).accessibilityLabel("Ticky")
        }.menuBarExtraStyle(.window)
    }

    static let mark: NSImage = {
        let icon = NSImage(size:NSSize(width:23,height:18),flipped:true) { _ in
            NSColor(srgbRed:0.067,green:0.667,blue:1,alpha:1).setStroke()
            let lines = NSBezierPath()
            lines.lineCapStyle = .round
            lines.lineWidth = 3.3
            for y:CGFloat in [4.5,13.5] {
                lines.move(to:.init(x:2,y:y))
                lines.line(to:.init(x:11.5,y:y))
            }
            lines.stroke()
            let ring = NSBezierPath(ovalIn:NSRect(x:16,y:10.5,width:6,height:6))
            ring.lineWidth = 1.8
            ring.stroke()
            NSColor.white.setStroke()
            let tick = NSBezierPath()
            tick.lineCapStyle = .round
            tick.lineJoinStyle = .round
            tick.lineWidth = 2.4
            tick.move(to:.init(x:16,y:4))
            tick.line(to:.init(x:18.2,y:6.3))
            tick.line(to:.init(x:21.8,y:2.1))
            tick.stroke()
            return true
        }
        icon.isTemplate = false
        return icon
    }()
}

extension View {
    func tile(_ tint:Color = .white) -> some View {
        padding(6.9).background(tint.opacity(tint == .white ? 0.075 : 0.14),in:RoundedRectangle(cornerRadius:12,style:.continuous))
    }
}

struct Entry: Identifiable, Codable {
    var id = UUID()
    var title: String
    var day: String?
    var prompt: String?
    var done = false
    var priority: Int?
    var tags: String?
    var favorite: Bool?
    var used: Date?
    var removed: Date?
    var due: Date {
        get {
            let a = (day ?? "").split(separator:"-").compactMap { Int($0) }
            guard a.count == 3 else { return Date() }
            return calendar.date(from:DateComponents(year:a[0],month:a[1],day:a[2])) ?? Date()
        }
        set { day = stamp(newValue) }
    }
}
var calendar: Calendar {
    var c = Calendar(identifier:.gregorian)
    c.firstWeekday = 2
    return c
}
func stamp(_ d:Date) -> String {
    let c = calendar.dateComponents([.year,.month,.day], from:d)
    return "\(c.year!)-\(c.month!)-\(c.day!)"
}
extension String {
    var clean: String { trimmingCharacters(in:.whitespacesAndNewlines) }
}

struct Meeting: Identifiable {
    let id = UUID()
    let title, source, status, details, time: String
    let start, end: Date
    let link: URL?
    init(_ e:EKEvent) {
        title = e.title ?? "Untitled"
        source = e.calendar.title
        start = e.startDate
        end = e.endDate
        details = [e.location,e.notes,e.url?.absoluteString].compactMap { $0 }.joined(separator:"\n\n")
        let minutes = max(0,Int(e.endDate.timeIntervalSince(e.startDate)/60))
        let finish = e.endDate.formatted(date:calendar.isDate(e.startDate,inSameDayAs:e.endDate) ? .omitted : .abbreviated,time:.shortened)
        time = e.isAllDay ? "All day · \(max(1,calendar.dateComponents([.day],from:e.startDate,to:e.endDate).day ?? 1)) day(s)" :
            "\(e.startDate.formatted(date:.omitted,time:.shortened)) – \(finish) · \(minutes) min"
        let response = e.attendees?.first(where: { $0.isCurrentUser })?.participantStatus
        if e.status == .canceled { status = "Cancelled" }
        else {
            switch response {
            case .accepted: status = "Accepted"
            case .declined: status = "Declined"
            case .tentative: status = "Tentative"
            case .pending: status = "Pending"
            default: status = e.organizer?.isCurrentUser == true ? "Organizer" : "No RSVP shown"
            }
        }
        let text = details
        let matches = try? NSDataDetector(types:NSTextCheckingResult.CheckingType.link.rawValue)
        link = matches?.matches(in:text,range:NSRange(text.startIndex...,in:text)).compactMap { $0.url }.first { url in
            guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
            return ["meet.google.com","zoom.us","zoom.com","teams.microsoft.com","teams.live.com","webex.com","meet.jit.si"].contains { host == $0 || host.hasSuffix("." + $0) }
        }
    }
    func occurs(_ day:Date) -> Bool {
        let range = calendar.dateInterval(of:.day,for:day)!
        return start < range.end && (end > range.start || start >= range.start)
    }
}

final class Notebook: ObservableObject {
    @Published var tab = "Today"
    @Published var selected = Date()
    @Published var today = Date()
    @Published var draft: Entry?
    @Published var preview: Entry?
    @Published var meeting: Meeting?
    @Published var copied: UUID?
    @Published var trash = false
    @Published var settings = false
    @Published var scope = "Day"
    @Published var query = ""
    @Published var filter = "All"
    @Published var completed = false
    @Published var input = ""
    @Published var undoID: UUID?
    let store = EKEventStore()
    @Published var events: [Meeting] = []
    @Published var access = EKEventStore.authorizationStatus(for:.event)
    @Published var choices: [EKCalendar] = []
    @Published var ids = Set(UserDefaults.standard.stringArray(forKey:"selectedCalendars") ?? [])
    @Published var status = "Choose Google calendars"
    @Published var calendarError = ""
    func reload() {
        access = EKEventStore.authorizationStatus(for:.event)
        events = []
        choices = []
        guard access == .fullAccess else { status = "Calendar access needed"; return }
        choices = store.calendars(for:.event).filter {
            $0.source.sourceType == .calDAV && !$0.source.title.localizedCaseInsensitiveContains("icloud")
        }.sorted { $0.title < $1.title }
        let calendars = choices.filter { ids.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else {
            status = ids.isEmpty ? "Choose Google calendars" : "Calendar unavailable · check sync"
            return
        }
        let m = calendar.dateInterval(of:.month,for:selected)!
        let predicate = store.predicateForEvents(withStart:m.start,end:m.end,calendars:calendars)
        events = store.events(matching:predicate).sorted { $0.startDate < $1.startDate }.map(Meeting.init)
        let now = Date().formatted(date:.omitted,time:.shortened)
        status = calendars.count < ids.count ? "Missing calendar · check sync" :
            (events.isEmpty ? "Empty month · check sync · \(now)" : "Mac data · \(now) · sync unknown")
    }
    func toggle(_ id:String) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        UserDefaults.standard.set(Array(ids),forKey:"selectedCalendars")
        reload()
    }
    @Published private(set) var items: [Entry] = []
    @Published var error = ""
    private var blocked = false
    private let file = URL.applicationSupportDirectory.appending(path: "Ticky/items.json")
    init() {
        do { items = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: file)) }
        catch where (error as NSError).code == NSFileReadNoSuchFileError { }
        catch { blocked = true; self.error = "Couldn’t read saved data. Editing disabled to protect it." }
    }
    @discardableResult func commit(_ list:[Entry]) -> Bool {
        guard !blocked else { return false }
        do {
            try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode(list).write(to:file,options:.atomic)
            items = list
            error = ""
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
    @discardableResult func save(_ item:Entry) -> Bool {
        var list = items
        if let i = list.firstIndex(where: { $0.id == item.id }) { list[i] = item }
        else { list.append(item) }
        return commit(list)
    }
    func change(_ item:Entry,_ edit:(inout Entry)->Void) {
        var x = item
        edit(&x)
        save(x)
    }
    func swap(_ a:Entry,_ b:Entry) {
        var list = items
        guard let i = list.firstIndex(where:{$0.id == a.id}), let j = list.firstIndex(where:{$0.id == b.id}) else { return }
        list.swapAt(i,j)
        commit(list)
    }
    func copy(_ item:Entry) {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(item.prompt ?? "",forType:.string) {
            change(item) { $0.used = Date() }
            copied = item.id
            DispatchQueue.main.asyncAfter(deadline:.now()+1.4) { self.copied = nil }
        }
    }
    var live:[Entry] { items.filter { $0.removed == nil } }
    var prompts:[Entry] {
        let list = live.filter { x in
            x.prompt != nil && (filter != "Stars" || x.favorite == true) &&
            (query.clean.isEmpty || [x.title,x.prompt ?? "",x.tags ?? ""].contains { $0.localizedCaseInsensitiveContains(query.clean) })
        }
        if filter == "Recent" {
            return list.filter { $0.used != nil }.sorted { ($0.used ?? .distantPast) > ($1.used ?? .distantPast) }
        }
        return list
    }
    var date:Date { tab == "Today" ? today : selected }
    var tasks:[Entry] {
        let span = calendar.dateInterval(of:scope == "Week" ? .weekOfYear : .month,for:date)!
        return live.filter { x in
            guard x.prompt == nil else { return false }
            if scope == "Day" { return x.day == stamp(date) }
            return !x.done && x.due >= span.start && x.due < span.end
        }
    }
    func carry() {
        let target = calendar.date(byAdding:.day,value:1,to:today)!
        var list = items
        for i in list.indices where list[i].removed == nil && list[i].prompt == nil && !list[i].done && list[i].day == stamp(date) {
            list[i].due = target
        }
        commit(list)
    }
}

struct Panel: View {
    @ObservedObject var book:Notebook
    private var cal:Calendar { calendar }
    var month:Date { cal.dateInterval(of:.month,for:book.selected)!.start }
    var body:some View {
        VStack(alignment:.leading,spacing:6.9) {
            if let edit = Binding($book.draft) { editor(edit) }
            else if let x = book.preview { preview(x) }
            else if let m = book.meeting { details(m) }
            else if book.settings { settings }
            else if book.trash { trash }
            else {
                navigation.frame(height:27.6)
                Divider()
                if book.tab == "Prompts" { prompts }
                else {
                    if book.tab == "Calendar" { agenda }
                    else { tasks }
                }
                Divider()
                HStack {
                    Button { book.trash = true } label: { Label("Trash",systemImage:"trash") }
                    if let id = book.undoID, let x = book.items.first(where:{$0.id == id}) {
                        Button("Undo delete") { restore(x) }.foregroundStyle(accent).keyboardShortcut("z")
                    }
                    Spacer()
                    Button { NSApp.terminate(nil) } label: { Image(systemName:"power") }.help("Quit Ticky")
                }.font(.system(size:10.35))
            }
            if !book.error.isEmpty { Text(book.error).foregroundStyle(.orange) }
        }
        .buttonStyle(.plain).controlSize(.small)
        .font(.system(size:11.5,weight:.medium,design:.rounded))
        .padding(13.8).frame(width:363.4,height:423.2,alignment:.topLeading)
        .background(Color.black)
        .preferredColorScheme(.dark).tint(accent)
        .onAppear { book.today = Date(); if book.tab == "Calendar" { book.reload() } }
        .onChange(of:book.tab) { book.scope = "Day"; if book.tab == "Calendar" { book.reload() } }
        .onChange(of:book.selected) { book.scope = "Day"; book.reload() }
        .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)) { _ in book.today = Date() }
        .onReceive(NotificationCenter.default.publisher(for:.EKEventStoreChanged).debounce(for:.milliseconds(350),scheduler:RunLoop.main)) { _ in
            if book.tab == "Calendar" { book.reload() }
        }
    }
    var accent:Color {
        switch book.tab {
        case "Calendar": return Color(red:1,green:0.32,blue:0.34)
        case "Prompts": return .cyan
        default: return .orange
        }
    }
    var navigation:some View {
        HStack(spacing:6.9) {
            Capsule().fill(accent).frame(width:4.6,height:20.7)
            Text(book.tab).font(.system(size:16.1,weight:.bold,design:.rounded))
            Spacer()
            Text("v3.4").font(.system(size:10.35)).foregroundStyle(.secondary)
            tabButton("Today","checklist")
            tabButton("Calendar","calendar")
            tabButton("Prompts","text.quote")
        }
    }
    func tabButton(_ title:String,_ symbol:String) -> some View {
        Button { book.tab = title } label: {
            Image(systemName:symbol).font(.system(size:12.65,weight:.semibold))
                .frame(width:27.6,height:27.6)
                .background(book.tab == title ? accent.opacity(0.38) : Color.white.opacity(0.12),in:Circle())
        }.help(title).accessibilityLabel(title)
    }
    func progress(_ done:Int,_ total:Int) -> some View {
        HStack(spacing:16.1) {
            ZStack {
                Circle().stroke(accent.opacity(0.19),lineWidth:5.75)
                Circle().trim(from:0,to:CGFloat(done)/CGFloat(max(total,1)))
                    .stroke(accent,style:StrokeStyle(lineWidth:5.75,lineCap:.round)).rotationEffect(.degrees(-90))
                Image(systemName:"checkmark").font(.title3.bold()).foregroundStyle(accent)
            }.frame(width:36.8,height:36.8)
            VStack(alignment:.leading,spacing:3.45) {
                Text(total == 0 ? "A clear day" : done == total ? "All done" : "\(total-done) remaining").font(.system(size:12.65,weight:.bold))
                Text("\(done) of \(total) complete").foregroundStyle(.secondary).font(.system(size:10.35))
            }
            Spacer()
            Text(book.date.formatted(.dateTime.day())).font(.system(size:25.3,weight:.bold,design:.rounded)).foregroundStyle(accent)
        }.padding(5.75).tile()
    }
    func restore(_ x:Entry) {
        book.change(x) { $0.removed = nil }
        if book.undoID == x.id { book.undoID = nil }
    }
    @ViewBuilder var trash:some View {
        Button("‹ Back") { book.trash = false }.keyboardShortcut(.cancelAction)
        Text("Recently deleted").font(.system(size:16.1,weight:.bold))
        ScrollView {
            ForEach(book.items.filter { $0.removed != nil }) { x in
                HStack {
                    Text(x.title)
                    Spacer()
                    Button("Restore") { restore(x) }.foregroundStyle(accent)
                }.padding(.vertical,6.9)
            }
        }.frame(height:224.25)
    }
    @ViewBuilder var tasks:some View {
        let list = book.tasks
        let active = list.filter { !$0.done }
        let finished = list.filter { $0.done }
        HStack {
            Text(book.date.formatted(.dateTime.weekday().day()).uppercased()).font(.system(size:12.65,weight:.bold)).foregroundStyle(accent)
            Spacer()
            Picker("",selection:$book.scope) {
                ForEach(["Day","Week","Month"],id:\.self) { Text($0) }
            }.pickerStyle(.segmented).labelsHidden().frame(width:179.4)
        }
        if book.tab == "Today" && book.scope == "Day" { progress(finished.count,list.count) }
        if book.scope == "Day" {
            HStack {
                TextField("Add a task",text:$book.input).textFieldStyle(.plain).onSubmit(add)
                Button(action:add) { Image(systemName:"plus.circle.fill") }.foregroundStyle(accent)
                
            }.tile()
        } else {
            Text("\(active.count) unfinished this \(book.scope.lowercased()) around selected date").font(.system(size:10.35))
        }
        ScrollView {
            LazyVStack(alignment:.leading,spacing:6.9) {
                if active.isEmpty { Text("No unfinished tasks").foregroundStyle(.secondary) }
                ForEach(active) { x in taskRow(x,active) }
                if !finished.isEmpty {
                    DisclosureGroup("Completed (\(finished.count))",isExpanded:$book.completed) {
                        ForEach(finished) { x in taskRow(x,[]) }
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxHeight:.infinity)
        if book.scope == "Day" && !active.isEmpty && cal.isDateInToday(book.date) {
            Button("Move unfinished to tomorrow") { book.carry() }.font(.system(size:10.35)).foregroundStyle(accent)
        }
    }
    func add() {
        guard !book.input.clean.isEmpty else { return }
        if book.save(Entry(title:book.input.clean,day:stamp(book.date))) { book.input = "" }
    }
    func taskRow(_ x:Entry,_ list:[Entry]) -> some View {
        HStack(alignment:.top) {
            Button { book.change(x) { $0.done.toggle() } } label: {
                Image(systemName:x.done ? "checkmark.square.fill" : "square").foregroundStyle(accent)
            }.help("Toggle completion")
            Button { book.draft = x } label: {
                VStack(alignment:.leading) {
                    if book.scope != "Day" { Text(x.due.formatted(date:.abbreviated,time:.omitted)).font(.system(size:10.35)).foregroundStyle(.secondary) }
                    Text(verbatim:x.title).fixedSize(horizontal:false,vertical:true).strikethrough(x.done)
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }
            if let p = x.priority, p > 0 { Text(String(repeating:"!",count:min(p,3))).foregroundStyle(.orange) }
            Menu {
                Button("Edit or reschedule") { book.draft = x }
                Button("Move to tomorrow") { book.change(x) { $0.due = cal.date(byAdding:.day,value:1,to:book.today)! } }
                if let i = list.firstIndex(where:{$0.id == x.id}) {
                    if i > 0 { Button("Move up") { book.swap(x,list[i-1]) } }
                    if i+1 < list.count { Button("Move down") { book.swap(x,list[i+1]) } }
                }
            } label: { Image(systemName:"ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
        }.tile()
    }
    @ViewBuilder var prompts:some View {
        HStack {
            Text("\(book.prompts.count) prompts").foregroundStyle(.secondary)
            Divider().frame(height:20.7)
            TextField("Search prompts",text:$book.query).textFieldStyle(.plain).tile()
                .onSubmit { book.preview = book.prompts.first }
        }
        Picker("",selection:$book.filter) {
            ForEach(["All","Stars","Recent"],id:\.self) { Text($0) }
        }.labelsHidden().pickerStyle(.segmented)
        ScrollView {
            LazyVStack {
                if book.prompts.isEmpty { Text("No matching prompts").foregroundStyle(.secondary) }
                ForEach(book.prompts) { x in
                    HStack {
                        Button { book.change(x) { $0.favorite = !($0.favorite ?? false) } } label: {
                            Image(systemName:x.favorite == true ? "star.fill" : "star").foregroundStyle(.yellow)
                        }.help("Favorite")
                        Button { book.preview = x } label: {
                            Text(verbatim:x.title).lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                        }.help(x.tags ?? "Preview")
                        Button { book.copy(x) } label: { Image(systemName:book.copied == x.id ? "checkmark" : "doc.on.doc") }.help("Copy")
                    }.tile()
                }
            }
        }.frame(maxHeight:.infinity)
        Button { book.draft = Entry(title:"",prompt:"") } label: {
            Label("New prompt",systemImage:"plus").frame(maxWidth:.infinity).padding(.vertical,6.9)
                .background(accent.opacity(0.78),in:RoundedRectangle(cornerRadius:11.5))
        }.keyboardShortcut("n")
    }
    @ViewBuilder func preview(_ x:Entry) -> some View {
        Button("‹ Prompts") { book.preview = nil }.keyboardShortcut(.cancelAction)
        Text(x.title).lineLimit(2).font(.system(size:12.65,weight:.bold))
        Text(x.tags ?? "").lineLimit(1).foregroundStyle(accent)
        ScrollView { Text(verbatim:x.prompt ?? "").textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }.frame(height:224.25)
        HStack {
            Button("Edit") { book.preview = nil; book.draft = book.items.first { $0.id == x.id } }.keyboardShortcut("e")
            Spacer()
            Button(book.copied == x.id ? "Copied" : "Copy prompt") { book.copy(x) }.foregroundStyle(accent).keyboardShortcut(.defaultAction)
        }
    }
    @ViewBuilder func editor(_ b:Binding<Entry>) -> some View {
        let x = b.wrappedValue
        Text(x.prompt == nil ? "Task" : "Prompt").font(.system(size:16.1,weight:.bold))
        TextField("Title",text:b.title).textFieldStyle(.roundedBorder)
        if let text = Binding(b.prompt) {
            TextField("Tags, separated by commas",text:Binding(get:{ b.wrappedValue.tags ?? "" },set:{ b.wrappedValue.tags = $0 })).textFieldStyle(.roundedBorder)
            TextEditor(text:text).scrollContentBackground(.hidden).padding(6.9).frame(height:178.25)
                .background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:9.2))
                .overlay(alignment:.topLeading) {
                    if text.wrappedValue.isEmpty { Text("Paste or write your full prompt here…").foregroundStyle(.secondary).padding(11.5).allowsHitTesting(false) }
                }
        } else {
            DatePicker("Due",selection:b.due,displayedComponents:.date)
            Picker("Priority",selection:Binding(get:{ b.wrappedValue.priority ?? 0 },set:{ b.wrappedValue.priority = $0 })) {
                Text("None").tag(0)
                Text("Low").tag(1)
                Text("Medium").tag(2)
                Text("High").tag(3)
            }.pickerStyle(.segmented)
        }
        HStack {
            if book.items.contains(where:{$0.id == x.id}) {
                Button("Delete") {
                    book.change(x) { $0.removed = Date() }
                    if book.error.isEmpty { book.undoID = x.id; book.draft = nil }
                }.foregroundStyle(.red)
            }
            Spacer()
            Button("Cancel") { book.draft = nil }.keyboardShortcut(.cancelAction)
            Button("Save  ⌘S") { if book.save(x) { book.draft = nil } }.keyboardShortcut("s")
                .foregroundStyle(accent).disabled(x.title.clean.isEmpty || x.prompt?.clean.isEmpty == true)
        }
    }
    var grid: some View {
        let offset = (cal.component(.weekday,from:month)+5)%7
        let count = cal.range(of:.day,in:.month,for:month)!.count
        return VStack(spacing:4.6) {
            HStack {
                Button { move(-1) } label: { Image(systemName:"chevron.left") }
                Spacer()
                Button { book.selected = Date() } label: { Text(month.formatted(.dateTime.month().year()).uppercased()).font(.system(size:12.65,weight:.bold)).foregroundStyle(accent) }.help("Jump to today")
                Spacer()
                Button { move(1) } label: { Image(systemName:"chevron.right") }
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:1.15),count:7),spacing:3.45) {
                ForEach(["Mo","Tu","We","Th","Fr","Sa","Su"],id:\.self) { Text($0).font(.system(size:10.35)).foregroundStyle(.secondary) }
                ForEach(0..<(count+offset),id:\.self) { i in
                    if i < offset { Color.clear.frame(height:18.4) }
                    else {
                        let d = cal.date(byAdding:.day,value:i-offset,to:month)!
                        let active = cal.isDate(d,inSameDayAs:book.selected)
                        Button { book.selected = d } label: {
                            Text(String(i-offset+1)).frame(width:18.4,height:18.4)
                                .foregroundStyle(active ? Color.white : (cal.isDateInToday(d) ? accent : Color.white))
                                .background(active ? accent : Color.clear,in:Circle())
                                .overlay(alignment:.bottom) { markers(d).offset(y:3) }
                        }
                    }
                }
            }
            Divider()
        }
    }
    func move(_ delta:Int) {
        book.selected = cal.date(byAdding:.month,value:delta,to:month)!
    }
    func markers(_ day:Date) -> some View {
        let key = stamp(day)
        return HStack(spacing:2.3) {
            if book.events.contains(where:{$0.occurs(day)}) { Circle().fill(.blue).frame(width:3.45,height:3.45) }
            if book.live.contains(where:{$0.day == key}) { Circle().fill(.orange).frame(width:3.45,height:3.45) }
        }
    }
    @ViewBuilder var agenda:some View {
        let meetings = book.events.filter { $0.occurs(book.selected) }
        HStack {
            Button { book.settings = true } label: { Label("Calendars",systemImage:"slider.horizontal.3") }.foregroundStyle(accent)
            Spacer()
            Text(book.status).lineLimit(1).help(book.status).font(.system(size:10.35)).foregroundStyle(.secondary)
            Button { book.reload() } label: { Image(systemName:"arrow.clockwise") }.help("Reload local Apple Calendar data")
        }
        HStack(alignment:.top,spacing:9.2) {
            VStack(alignment:.leading,spacing:4.6) {
                Text("AGENDA").font(.system(size:10.35,weight:.bold)).foregroundStyle(accent)
                meetingList(meetings)
            }.frame(width:166.75)
            grid.frame(width:159.85)
        }.frame(height:179.4,alignment:.top)
        Divider()
        tasks
    }
    func meetingColor(_ m:Meeting) -> Color {
        let colors:[Color] = [.cyan,.orange,.indigo,.pink,.mint]
        return colors[m.title.utf8.reduce(0) { ($0 + Int($1)) % colors.count }]
    }
    func meetingList(_ meetings:[Meeting]) -> some View {
        ScrollView {
            LazyVStack(alignment:.leading) {
                if meetings.isEmpty {
                    Text("No local meetings shown · Check Apple Calendar sync").font(.system(size:10.35)).foregroundStyle(.secondary)
                }
                ForEach(meetings) { m in
                    let hue = meetingColor(m)
                    HStack {
                        Capsule().fill(hue).frame(width:3.45,height:34.5)
                        Button { book.meeting = m } label: {
                            VStack(alignment:.leading,spacing:2.3) {
                                Text(m.title).foregroundStyle(hue).fontWeight(.bold).lineLimit(1)
                                Text(m.time).font(.system(size:10.35)).fixedSize(horizontal:false,vertical:true)
                                Text(m.status + " · " + m.source).font(.system(size:10.35)).foregroundStyle(.secondary).lineLimit(1)
                            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                        }.opacity(["Cancelled","Declined"].contains(m.status) ? 0.55 : 1)
                        join(m)
                    }.tile(hue)
                }
            }
        }.frame(height:154.1)
    }
    @ViewBuilder func join(_ m:Meeting) -> some View {
        if let link = m.link, m.status != "Cancelled" {
            Link("Join",destination:link).help(link.absoluteString)
        }
    }
    @ViewBuilder func details(_ m:Meeting) -> some View {
        Button("‹ Calendar") { book.meeting = nil }.keyboardShortcut(.cancelAction)
        ScrollView {
            VStack(alignment:.leading,spacing:6.9) {
                Text(m.title).font(.system(size:16.1,weight:.bold))
                Text(m.start.formatted(date:.complete,time:.omitted))
                Text(m.time)
                Text(m.status + " · " + m.source).foregroundStyle(.secondary)
                join(m)
                Text(verbatim:m.details).textSelection(.enabled)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.frame(height:250.7)
    }
    @ViewBuilder var settings:some View {
        Button("‹ Calendar") { book.settings = false }.keyboardShortcut(.cancelAction)
        Text("Choose Google calendars").font(.system(size:16.1,weight:.bold))
        Text("Select only your Google accounts below. macOS lists Google alongside other CalDAV services.").foregroundStyle(.secondary)
        if book.access == .fullAccess {
            ScrollView {
                VStack(alignment:.leading,spacing:13.8) {
                    ForEach(book.choices,id:\.calendarIdentifier) { c in
                        let id = c.calendarIdentifier
                        Button { book.toggle(id) } label: {
                            Label(c.source.title + " · " + c.title,systemImage:book.ids.contains(id) ? "checkmark.circle.fill" : "circle")
                        }
                    }
                    if book.choices.isEmpty { Text("Enable Google Calendars in System Settings → Internet Accounts.") }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:129.95)
            Button("Clear selection") { for id in Array(book.ids) { book.toggle(id) } }
        } else if book.access == .notDetermined || book.access == .writeOnly {
            Button("Allow calendar reading") {
                Task {
                    do { _ = try await book.store.requestFullAccessToEvents() }
                    catch { book.calendarError = error.localizedDescription }
                    book.reload()
                }
            }.foregroundStyle(accent)
        } else { Text("Allow Ticky in System Settings → Privacy & Security → Calendars.") }
        Text(book.calendarError).foregroundStyle(.orange)
        Text("Google sync may still be in progress. Refresh calendars in Apple Calendar with ⌘R, then reload Ticky. Blue dots mark meetings and orange dots mark tasks.").font(.system(size:10.35))
        Button("Reload local calendars") { book.reload() }.foregroundStyle(accent)
    }
}
