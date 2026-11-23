import Foundation
import OSLog
import WidgetKit

extension WidgetSnapshot {
    init(document: TempoDocument, now: Date, calendar: Calendar) {
        let today = calendar.dateInterval(of: .day, for: now)!
        let horizon = calendar.date(byAdding: .day, value: 2, to: today.start)!
        let analysis = TimeAnalysis(interval: today, entries: document.entries, blocks: document.blocks, calendar: calendar)
        version = 1
        generated = now
        validUntil = horizon
        timeZone = calendar.timeZone.identifier
        day = today
        let nextTimedID = document.blocks.filter { !$0.isAllDay && $0.start > now }
            .min { ($0.start, $0.id) < ($1.start, $1.id) }?.id
        events = document.blocks.filter {
            ($0.start < horizon && $0.end > today.start) || $0.id == nextTimedID
        }.sorted {
            ($0.start, $0.end, $0.id) < ($1.start, $1.end, $1.id)
        }.map { Event(id: $0.id, title: $0.title, category: $0.category.rawValue, start: $0.start, end: $0.end, allDay: $0.isAllDay) }
        tasks = document.todos.filter { !$0.isCompleted }.sorted {
            if $0.attention != $1.attention { return $0.attention > $1.attention }
            return ($0.deadline ?? .distantFuture, $0.id) < ($1.deadline ?? .distantFuture, $1.id)
        }.prefix(12).map {
            Task(id: $0.id, title: $0.title, deadline: $0.deadline, hasDeadlineTime: $0.hasDeadlineTime,
                 priority: $0.attentionDescription, urgency: $0.urgency, importance: $0.importance, completionToken: $0.completionToken)
        }
        completedTasks = document.todos.filter(\.isCompleted).sorted {
            let lhs = $0.completedAt ?? .distantPast
            let rhs = $1.completedAt ?? .distantPast
            return lhs == rhs ? $0.id < $1.id : lhs > rhs
        }.prefix(3).map {
            Task(id: $0.id, title: $0.title, deadline: $0.deadline, hasDeadlineTime: $0.hasDeadlineTime,
                 priority: $0.attentionDescription, urgency: $0.urgency, importance: $0.importance,
                 completionToken: $0.completionToken)
        }
        let focus = document.activeSession.map {
            Focus(id: $0.id, title: $0.block?.title ?? $0.standalone?.title ?? "Focus",
                  running: $0.runningSince != nil, confirmedSeconds: $0.duration,
                  runningSince: $0.runningSince, checkpoint: $0.checkpoint)
        }
        let planned = document.todos.filter { !$0.isCompleted && ($0.deadline.map { today.contains($0) && $0 < today.end } ?? false) }
            .reduce(0) { $0 + ($1.plannedMinutes ?? 0) * 60 }
        time = TimeSummary(actual: analysis.actual, scheduled: analysis.scheduled, planned: planned,
                           covered: TimeDay(interval: today, entries: document.entries, blocks: document.blocks).covered,
                           categories: analysis.categories.map { CategoryTotal(name: $0.name, seconds: $0.seconds) }, focus: focus, controlToken: document.widgetTimerToken)
    }
}

@MainActor final class WidgetPublisher {
    private let directory: URL
    private let reload: (String) -> Void
    private var previous: WidgetSnapshot?
    init(directory: URL, reload: @escaping (String) -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: $0) }) {
        self.directory = directory
        self.reload = reload
    }

    func publish(_ document: TempoDocument?, now: Date = Date(), calendar: Calendar = .current) throws {
        let url = directory.appendingPathComponent(WidgetSnapshot.filename)
        guard let document else {
            do { try FileManager.default.removeItem(at: url) }
            catch let error as CocoaError where error.code == .fileNoSuchFile { }
            WidgetSnapshot.logger.info("Snapshot invalidated after primary load failure")
            previous = nil
            WidgetSnapshot.kinds.forEach(reload)
            return
        }
        let next = WidgetSnapshot(document: document, now: now, calendar: calendar)
        let dayChanged = previous?.day != next.day || previous?.timeZone != next.timeZone
        let needsRepair = previous.map { now < $0.generated || now >= $0.validUntil } ?? false
            || !FileManager.default.fileExists(atPath: url.path)
        let nowChanged = dayChanged || previous?.events != next.events
        let todoChanged = dayChanged || previous?.tasks != next.tasks || previous?.completedTasks != next.completedTasks
        let timeChanged = dayChanged || previous?.time != next.time
        guard nowChanged || todoChanged || timeChanged || needsRepair else { return }
        let payload = try JSONEncoder().encode(next)
        WidgetSnapshot.logger.debug("Generated snapshot schema=\(next.version, privacy: .public) bytes=\(payload.count, privacy: .public)")
        try payload.write(to: url, options: .atomic)
        WidgetSnapshot.logger.info("Published snapshot schema=\(next.version, privacy: .public) at=\(now.timeIntervalSince1970, privacy: .public) path=\(url.path, privacy: .private)")
        let focusChanged = previous?.time.controlToken != next.time.controlToken || previous?.time.focus?.id != next.time.focus?.id ||
            previous?.time.focus?.running != next.time.focus?.running ||
            previous?.time.focus?.title != next.time.focus?.title
        if nowChanged || todoChanged || dayChanged || focusChanged ||
            previous?.time.actual != next.time.actual || previous?.time.scheduled != next.time.scheduled ||
            previous?.time.planned != next.time.planned || previous?.time.categories != next.time.categories ||
            previous?.time.covered != next.time.covered || needsRepair {
            reload("tempo.hub")
        }
        if nowChanged || needsRepair { reload("tempo.now") }
        if todoChanged || needsRepair { reload("tempo.todo") }
        // The elapsed value is a durable sample. Checkpoints can update the file without burning the refresh budget.
        if needsRepair || dayChanged || previous?.time.controlToken != next.time.controlToken || previous?.time.focus?.id != next.time.focus?.id ||
            previous?.time.focus?.running != next.time.focus?.running ||
            previous?.time.focus?.title != next.time.focus?.title ||
            previous?.time.actual != next.time.actual || previous?.time.scheduled != next.time.scheduled ||
            previous?.time.planned != next.time.planned || previous?.time.categories != next.time.categories ||
            previous?.time.covered != next.time.covered {
            reload("tempo.time")
        }
        previous = next
    }
}
