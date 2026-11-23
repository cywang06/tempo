import SwiftUI

struct CalendarImportSheet: View {
    @EnvironmentObject private var todos: TodoStore
    @EnvironmentObject private var calendar: CalendarStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = CalendarImportModel()
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Import from Apple Calendar").font(.system(size: 26, weight: .medium, design: .serif))
                    Text("Bring your existing events into Tempo.").font(.system(size: 13)).foregroundStyle(Palette.muted)
                }
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).disabled(model.busy)
            }
            Text("A one-time copy. Tempo never modifies your Apple Calendar. Imported events are independent and timer tracking starts off.")
                .font(.system(size: 12)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            #if CALENDAR_IMPORT_QA
            Text("ISOLATED SYNTHETIC IMPORT QA · Apple Calendar is not accessed")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.accent)
            #endif
            Divider()
            if let error = model.error {
                VStack(alignment: .leading, spacing: 6) {
                    Text(error).font(.system(size: 12)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    if model.access == .denied {
                        Link("Open Calendar Privacy Settings", destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                    }
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Palette.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityElement(children: .contain)
            }
            if model.stage == .sources { sources }
            else if model.stage == .preview { preview }
            else { result }
            Spacer(minLength: 0)
            if model.busy { HStack { ProgressView().controlSize(.small); Text("Reading selected calendars…").font(.system(size: 12)) } }
        }.padding(26).frame(width: 760, height: 690).foregroundStyle(Palette.ink).background(Palette.background).tint(Palette.accent)
            .interactiveDismissDisabled(model.busy).onDisappear { model.cancel() }
    }
    private var sources: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Source calendars").font(.system(size: 14, weight: .semibold))
                Spacer()
                Button(model.sources.isEmpty ? "Allow Calendar Access" : "Reload Calendars") { Task { await model.loadSources() } }
                    .disabled(model.busy)
            }
            if model.sources.isEmpty {
                Text(model.access == .authorized ? "No event calendars are available." : "Choose Allow Calendar Access to read the calendar list. Select only the sources you want to preview.")
                    .font(.system(size: 12)).foregroundStyle(Palette.muted).padding(.vertical, 14)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(model.sources) { source in
                            HStack(spacing: 12) {
                                Circle().fill(Color(hex: source.colorHex)).frame(width: 8, height: 8).accessibilityHidden(true)
                                Toggle(isOn: Binding(get: { model.selectedSources.contains(source.id) }, set: { value in
                                    if value { model.selectedSources.insert(source.id) } else { model.selectedSources.remove(source.id) }
                                })) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(source.title).lineLimit(2)
                                        Text(model.sourceDetail(source.id)).font(.system(size: 10)).foregroundStyle(Palette.muted).lineLimit(2)
                                    }
                                }.toggleStyle(.checkbox).accessibilityLabel(model.sourceLabel(source.id))
                                Spacer()
                                Picker("Tempo category", selection: Binding(get: { model.categories[source.id] ?? .personal }, set: { model.categories[source.id] = $0 })) {
                                    ForEach(Category.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                                }.frame(width: 190).accessibilityLabel("Category for " + model.sourceLabel(source.id))
                            }.font(.system(size: 12))
                        }
                    }.padding(4)
                }.frame(maxHeight: 225)
            }
            Divider()
            HStack(spacing: 20) {
                DatePicker("From", selection: $model.from, displayedComponents: .date)
                DatePicker("Through", selection: $model.through, displayedComponents: .date)
            }.datePickerStyle(.field).font(.system(size: 12))
            Text("Inclusive local dates · up to 366 calendar days · overlapping events included").font(.system(size: 11)).foregroundStyle(Palette.muted)
            HStack {
                Spacer()
                Button("Preview Events") { Task { await model.preview(in: todos) } }
                    .buttonStyle(QuietButton(prominent: true)).disabled(model.selectedSources.isEmpty || model.busy)
            }
        }.disabled(model.busy)
    }
    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(model.rows.count) events · \(model.selectedEvents.count) selected").font(.system(size: 13, weight: .medium))
                Spacer()
                Button("Select All New") { model.selectedEvents = Set(model.rows.filter { $0.status == .ready }.map(\.id)) }
                Button("Deselect All") { model.selectedEvents = [] }
            }.font(.system(size: 11))
            if model.rows.isEmpty {
                Text("No events overlap these dates in the calendars you selected.")
                    .font(.system(size: 13)).foregroundStyle(Palette.muted).frame(maxWidth: .infinity, minHeight: 160)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.rows) { row in
                            HStack(alignment: .top, spacing: 12) {
                                Toggle(isOn: Binding(get: { model.selectedEvents.contains(row.id) }, set: { selected in
                                    if selected { model.selectedEvents.insert(row.id) } else { model.selectedEvents.remove(row.id) }
                                })) { Text(row.event.displayTitle).font(.system(size: 13, weight: .medium)).lineLimit(2) }
                                    .toggleStyle(.checkbox).disabled(!row.status.selectable).frame(maxWidth: .infinity, alignment: .leading)
                                VStack(alignment: .trailing, spacing: 5) {
                                    Text(row.event.start.formatted(date: .abbreviated, time: .omitted)).font(.system(size: 11))
                                    Text(row.event.allDay ? "All Day · through " + row.event.end.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted) : TimeText.time(row.event.start) + " – " + row.event.end.formatted(date: .abbreviated, time: .shortened))
                                        .font(.system(size: 10)).foregroundStyle(Palette.muted)
                                }.frame(width: 220, alignment: .trailing)
                            }.padding(.top, 12)
                            HStack(alignment: .top) {
                                Text(model.sourceLabel(row.event.calendarID) + " → " + (model.categories[row.event.calendarID] ?? .personal).rawValue)
                                Spacer()
                                Text(row.status.message).multilineTextAlignment(.trailing)
                            }.font(.system(size: 10)).foregroundStyle(Palette.muted).padding(.top, 4).padding(.bottom, 12)
                            Divider()
                        }
                    }.padding(.horizontal, 4)
                }
            }
            HStack {
                Button("Change Calendars or Dates") { model.back() }
                Spacer()
                Button(model.error == nil ? "Import Selected" : "Retry Import") { Task { await model.commit(in: todos) } }
                    .buttonStyle(QuietButton(prominent: true)).disabled(model.rows.isEmpty)
            }.font(.system(size: 12))
        }.disabled(model.busy)
    }
    @ViewBuilder private var result: some View {
        if let result = model.result {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(result.imported) events imported").font(.system(size: 23, weight: .medium, design: .serif))
                Text("\(result.alreadyImported) already imported · \(result.deselected) deselected · \(result.skipped) skipped")
                    .font(.system(size: 13)).foregroundStyle(Palette.muted)
                if !result.details.isEmpty {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(model.rows.filter { result.details[$0.id] != nil }) { row in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(row.event.displayTitle).font(.system(size: 12, weight: .medium)).lineLimit(2)
                                    Text(result.details[row.id]!).font(.system(size: 11)).foregroundStyle(Palette.muted)
                                }
                            }
                        }
                    }.frame(maxHeight: 220)
                }
                Button("View in Calendar") {
                    calendar.cancel(); calendar.reference = result.firstDate ?? model.from; calendar.recenter += 1; dismiss()
                }.buttonStyle(QuietButton(prominent: true))
            }.padding(.vertical, 16)
        }
    }
}
