import SwiftUI
import Charts
import AtmosphereCore

/// Starts and controls the Pomodoro timer. The first click also switches the feature on.
struct FocusMenu: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SmartFeature.pomodoro.rawValue) private var isOn = false

    var body: some View {
        if let timer = model.pomodoro {
            Menu {
                Section("\(timer.phase.rawValue) · Round \(timer.round) of \(timer.settings.rounds)") {
                    Button(timer.isPaused ? "Resume Timer" : "Pause Timer") { model.togglePomodoroPause() }
                    Button(timer.phase == .work ? "Skip to Break" : "Skip to Focus") { model.nextPomodoroPhase() }
                    Button("Stop") { model.stopPomodoro() }
                }
            } label: {
                Label(title, systemImage: symbol).monospacedDigit()
            }
            .fixedSize()
            .help("Focus timer")
        } else {
            Button("Focus", systemImage: "timer") {
                isOn = true
                model.startPomodoro()
            }
            .fixedSize()
            .help("Start a \(model.pomodoroSettings.work)-minute focus timer")
        }
    }

    private var title: String {
        guard let timer = model.pomodoro else { return "Focus" }
        return "\(timer.phase == .work ? "Focus" : "Break") \(SleepTimerMenu.format(model.pomodoroRemaining))"
    }

    private var symbol: String {
        guard let timer = model.pomodoro else { return "timer" }
        return timer.isPaused ? "pause" : timer.phase == .work ? "timer" : "cup.and.saucer"
    }
}

/// The Focus tab in Settings: one pane per feature, so each fits without a long scroll.
struct FocusSettings: View {
    private enum Pane: String, CaseIterable { case timer = "Timer", schedules = "Schedules", stats = "Stats" }
    @AppStorage("focusPane") private var pane = Pane.timer

    var body: some View {
        VStack(spacing: 0) {
            Picker("Focus feature", selection: $pane) {
                ForEach(Pane.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented).labelsHidden()
            .frame(width: 300)
            .padding(.top, 16)
            Form {
                switch pane {
                case .timer: TimerPane()
                case .schedules: SchedulesPane()
                case .stats: StatsPane()
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
    }
}

private func note(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
}

private struct TimerPane: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SmartFeature.pomodoro.rawValue) private var isOn = false

    var body: some View {
        @Bindable var model = model
        Section {
            Toggle(isOn: $isOn) {
                Text("Pomodoro timer")
                Text("Alternates focus and breaks. The Focus button in the player also turns it on.")
            }
            if isOn { status }
        }
        .onChange(of: isOn) { model.featuresChanged() }

        Section {
            HStack(spacing: 0) {
                MinutesControl(title: "Focus", minutes: $model.pomodoroSettings.work, range: 5...120, step: 5)
                Divider()
                MinutesControl(title: "Short break", minutes: $model.pomodoroSettings.shortBreak, range: 1...30, step: 1)
                Divider()
                MinutesControl(title: "Long break", minutes: $model.pomodoroSettings.longBreak, range: 5...60, step: 5)
            }
            Stepper("Long break after \(model.pomodoroSettings.rounds) focus rounds", value: $model.pomodoroSettings.rounds, in: 2...8)
        }
        .disabled(!isOn)
        .opacity(isOn ? 1 : 0.5)

        Section {
            Picker("During focus", selection: $model.pomodoroSettings.workScene) {
                Text("Whatever is playing").tag(SceneChoice.keep)
                SceneOptions { SceneChoice.scene($0) }
            }
            Picker("During breaks", selection: $model.pomodoroSettings.breakScene) {
                Text("Keep playing").tag(SceneChoice.keep)
                Text("Silence").tag(SceneChoice.silence)
                SceneOptions { SceneChoice.scene($0) }
            }
            Toggle("Chime at each change", isOn: $model.pomodoroSettings.chime)
        } footer: {
            if model.pomodoro != nil { note("Changes apply the next time you start the timer.") }
        }
        .disabled(!isOn)
        .opacity(isOn ? 1 : 0.5)

        // Always available, because the sleep timer shows the clock too.
        Section {
            LabeledContent {
                ClockOpacitySlider().frame(width: 220)
            } label: {
                Text("Flip clock opacity")
                Text("Shown in the player while a timer runs.")
            }
        }
    }

    private var status: some View {
        HStack {
            if let timer = model.pomodoro {
                VStack(alignment: .leading, spacing: 2) {
                    Text(SleepTimerMenu.format(model.pomodoroRemaining)).font(.title2.bold()).monospacedDigit()
                    Text(timer.isPaused ? "Paused" : "\(timer.phase.rawValue) · Round \(timer.round) of \(timer.settings.rounds)")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(timer.isPaused ? "Resume" : "Pause") { model.togglePomodoroPause() }
                Button("Stop") { model.stopPomodoro() }
            } else {
                Text("Ready when you are").foregroundStyle(.secondary)
                Spacer()
                Button("Start Focus", systemImage: "play.fill") { model.startPomodoro() }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

/// A length in minutes with its stepper, sized to sit three in a row.
private struct MinutesControl: View {
    let title: String
    @Binding var minutes: Int
    let range: ClosedRange<Int>
    let step: Int

    var body: some View {
        VStack(spacing: 4) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Text("\(minutes)").font(.title2.bold()).monospacedDigit()
                Text("min").foregroundStyle(.secondary)
                Stepper(title, value: $minutes, in: range, step: step)
                    .labelsHidden()
                    .accessibilityValue("\(minutes) minutes")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }
}

private struct SchedulesPane: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SmartFeature.schedules.rawValue) private var isOn = false

    var body: some View {
        @Bindable var model = model
        Section {
            Toggle(isOn: $isOn) {
                Text("Schedules")
                Text("Start a scene at a set time. Atmosphere must be open and your Mac awake.")
            }
        }
        .onChange(of: isOn) { model.featuresChanged() }

        ForEach($model.schedules) { $schedule in
            Section {
                ScheduleRow(schedule: $schedule) { model.schedules.removeAll { $0.id == schedule.id } }
            }
            .disabled(!isOn)
            .opacity(isOn ? 1 : 0.5)
        }

        Section {
            HStack {
                Text(model.schedules.isEmpty ? "No schedules yet" : "Add another time").foregroundStyle(.secondary)
                Spacer()
                Button("Add Schedule", systemImage: "plus", action: add)
            }
        }
        .disabled(!isOn)
        .opacity(isOn ? 1 : 0.5)
    }

    private func add() {
        let first = Catalog.templates.first.map { AppModel.Origin.template($0.id) }
        model.schedules.append(Schedule(scene: model.title(of: model.origin) != nil ? model.origin : first ?? .custom))
    }
}

private struct StatsPane: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SmartFeature.stats.rawValue) private var isOn = false
    @State private var confirming = false

    var body: some View {
        Section {
            Toggle(isOn: $isOn) {
                Text("Listening stats")
                Text("Counts your listening time. Kept only on this Mac.")
            }
        }
        .onChange(of: isOn) { model.featuresChanged() }

        if !model.stats.isEmpty {
            Section { ListeningChart(stats: model.stats) }
            Section {
                LabeledContent("Listening history") {
                    Button("Clear…") { confirming = true }
                }
            }
            .confirmationDialog("Clear your listening history?", isPresented: $confirming) {
                Button("Clear History", role: .destructive) { model.clearStats() }
            } message: {
                Text("This cannot be undone.")
            }
        } else if isOn {
            Section { Text("Play something, and your listening time will appear here.").foregroundStyle(.secondary) }
        }
    }
}

/// Every template and preset, as picker options.
private struct SceneOptions<Tag: Hashable>: View {
    @Environment(AppModel.self) private var model
    let tag: (AppModel.Origin) -> Tag

    var body: some View {
        if !model.presets.isEmpty {
            Section("My Mixes") {
                ForEach(model.presets) { Text($0.name).tag(tag(.preset($0.id))) }
            }
        }
        Section("Scenes") {
            ForEach(Catalog.templates) { Text($0.name).tag(tag(.template($0.id))) }
        }
    }
}

private struct ScheduleRow: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SmartFeature.schedules.rawValue) private var isOn = false
    @Binding var schedule: Schedule
    let delete: () -> Void

    private var time: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: schedule.hour, minute: schedule.minute, second: 0, of: .now) ?? .now },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                // One write, so the schedule is saved once.
                var copy = schedule
                copy.hour = parts.hour ?? 0
                copy.minute = parts.minute ?? 0
                schedule = copy
            })
    }

    /// Weekday numbers in the order this region shows them.
    private var weekdays: [Int] { (0..<7).map { ($0 + Calendar.current.firstWeekday - 1) % 7 + 1 } }

    private var next: String {
        guard isOn, schedule.enabled else { return "Off" }
        guard model.title(of: schedule.scene) != nil else { return "Choose a scene" }
        guard let date = schedule.next(after: .now) else { return "Choose at least one day" }
        return "Next: \(date.formatted(.dateTime.weekday(.wide).hour().minute()))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                DatePicker("Start time", selection: time, displayedComponents: .hourAndMinute).labelsHidden()
                days
                Spacer()
                Toggle("Schedule on", isOn: $schedule.enabled).labelsHidden().toggleStyle(.switch)
            }
            HStack(spacing: 6) {
                // Labels sit outside the pickers: a labelled picker takes the whole row in a form.
                Text("Play").foregroundStyle(.secondary).accessibilityHidden(true)
                Picker("Scene", selection: $schedule.scene) {
                    if model.title(of: schedule.scene) == nil { Text("Choose a scene").tag(schedule.scene) }
                    SceneOptions { $0 }
                }
                .labelsHidden().fixedSize()
                Spacer()
                Text("Fade in").foregroundStyle(.secondary).accessibilityHidden(true)
                Picker("Fade in", selection: $schedule.fadeIn) {
                    Text("Off").tag(0)
                    ForEach([5, 10, 20, 30], id: \.self) { Text("\($0) min").tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            HStack {
                Text(next).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Delete", role: .destructive, action: delete).buttonStyle(.link)
            }
        }
        .padding(.vertical, 4)
    }

    private var days: some View {
        HStack(spacing: 4) {
            ForEach(weekdays, id: \.self) { day in
                let on = schedule.days.contains(day)
                Button {
                    if on { schedule.days.remove(day) } else { schedule.days.insert(day) }
                } label: {
                    Text(Calendar.current.veryShortStandaloneWeekdaySymbols[day - 1])
                        .font(.caption.bold())
                        .frame(width: 26, height: 26)
                        .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .background(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .circle)
                }
                .buttonStyle(.plain)
                .help(Calendar.current.standaloneWeekdaySymbols[day - 1])
                .accessibilityLabel(Calendar.current.standaloneWeekdaySymbols[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .opacity(schedule.enabled ? 1 : 0.5)
    }
}

/// Minutes listened on each of the last seven days.
private struct ListeningChart: View {
    let stats: ListeningStats
    @State private var hovered: Date?

    private static func text(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    var body: some View {
        let days = stats.recent(7)
        let selected = days.first { day in hovered.map { Calendar.current.isDate($0, inSameDayAs: day.date) } ?? false }
        let total = days.reduce(0) { $0 + $1.seconds }
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                figure(selected.map { $0.date.formatted(.dateTime.weekday(.wide)) } ?? "Today", (selected ?? days.last)?.seconds ?? 0)
                figure("Last 7 days", total)
                figure("Daily average", total / 7)
            }
            Chart(days) { day in
                BarMark(x: .value("Day", day.date, unit: .day), y: .value("Minutes", day.seconds / 60), width: .fixed(22))
                    .clipShape(.rect(topLeadingRadius: 4, topTrailingRadius: 4))
                    .opacity(selected == nil || selected?.id == day.id ? 1 : 0.45)
                    .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide)))
                    .accessibilityValue(Self.text(day.seconds))
            }
            .foregroundStyle(.tint)
            .chartXSelection(value: $hovered)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true)
                }
            }
            .chartYScale(domain: 0...max(10, (days.map(\.seconds).max() ?? 0) / 60 * 1.1))
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(Color.gray.opacity(0.25))
                    AxisValueLabel { Text("\(value.as(Double.self) ?? 0, format: .number) min") }
                }
            }
            .frame(height: 150)
        }
        .padding(.vertical, 6)
    }

    private func figure(_ title: String, _ seconds: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(Self.text(seconds)).font(.title2.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
