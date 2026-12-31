import DrishiAI
import SwiftUI

struct ReadingPick: Decodable, Identifiable {
    let id: String
    let score: Double
    let reason: String
    let detail: String
    let tech: Bool
    let minutes: Int?

    var formattedScore: String { score.formatted(.number.precision(.fractionLength(1))) }
}

struct ReadingQueue: Decodable {
    let text: String
    let status: String
    let updated: Double
    let picks: [ReadingPick]
    var progress: RankingProgress?
}

struct RankingProgress: Decodable {
    let completed: Int
    let total: Int
    let waiting: Bool
}

enum ReadingMode: String, CaseIterable {
    case top = "Top Picks", tech = "Tech & AI", quick = "Quick Reads"

    func includes(_ pick: ReadingPick) -> Bool {
        switch self {
        case .top: true
        case .tech: pick.tech
        case .quick: (pick.minutes ?? Int.max) <= 5
        }
    }
}

@Observable @MainActor
final class ForYouModel {
    var queue: ReadingQueue?
    var mode = ReadingMode.top
    var editing = false
    var draft = ""
    var issue: String?
    var saving = false
    private var generation = 0
    private let path = "/api/v1/recommendations"

    var configured: Bool { queue?.text.isEmpty == false }
    var active: Bool { queue?.status == "queued" || queue?.status == "running" }
    var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    func pick(_ id: String) -> ReadingPick? { queue?.picks.first { $0.id == id } }

    func articles(in store: BasketStore) -> [Article] {
        (queue?.picks ?? []).filter(mode.includes).compactMap { pick in
            guard let article = store.article(pick.id), !article.read, article.location == "inbox",
                  article.saved_at != nil || article.feed_ids.contains(where: { store.library.feeds[$0] != nil })
            else { return nil }
            return article
        }
    }

    func edit() {
        draft = queue?.text ?? ""
        editing = true
    }

    func load(_ store: BasketStore) async {
        let revision = generation
        let scope = store.updateScope
        do {
            let response: ReadingQueue = try await store.api.call(path)
            guard revision == generation, scope == store.updateScope, !Task.isCancelled else { return }
            queue = response
            issue = nil
        } catch {
            if !Task.isCancelled && generation == revision { issue = error.localizedDescription }
        }
    }

    func submit(_ store: BasketStore, profile: Bool) async {
        guard !saving, let account = store.profile?.id else { return }
        saving = true
        defer { saving = false }
        generation += 1
        let scope = store.updateScope
        let api = store.api
        do {
            if profile {
                let endpoint = store.origin.appending(path: "api/v1/ai")
                let text = trimmed
                var body = ["text": text]
                if !text.isEmpty {
                    body["token_digest"] = try WorkerRegistration.register(endpoint: endpoint, account: account).digest
                }
                try await api.send(path + "/profile", method: "PUT", body: body)
                if text.isEmpty {
                    try? FileManager.default.removeItem(at: WorkerRegistration.file(endpoint: endpoint, account: account))
                    queue = nil
                }
                editing = false
            } else {
                try await api.send(path + "/refresh", method: "POST")
            }
            guard scope == store.updateScope else { return }
            generation += 1
            await load(store)
        } catch {
            issue = error.localizedDescription
        }
    }
}

// SwiftUI's segmented picker caps its width even when the pane has room.
struct ReadingModePicker: NSViewRepresentable {
    @Binding var mode: ReadingMode
    @Environment(\.isEnabled) private var enabled

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: ReadingMode.allCases.map(\.rawValue), trackingMode: .selectOne,
                                         target: context.coordinator, action: #selector(Coordinator.choose(_:)))
        control.controlSize = .small
        control.segmentDistribution = .fillProportionally
        control.setAccessibilityLabel("Reading mode")
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.selection = $mode
        control.selectedSegment = ReadingMode.allCases.firstIndex(of: mode) ?? 0
        control.isEnabled = enabled
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSegmentedControl, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? nsView.intrinsicContentSize.width, height: nsView.intrinsicContentSize.height)
    }

    @MainActor final class Coordinator: NSObject {
        var selection: Binding<ReadingMode>?

        @objc func choose(_ sender: NSSegmentedControl) {
            guard ReadingMode.allCases.indices.contains(sender.selectedSegment) else { return }
            selection?.wrappedValue = ReadingMode.allCases[sender.selectedSegment]
        }
    }
}

struct ForYouShelf: View {
    @Environment(\.basketStyle) private var style
    @Environment(BasketStore.self) private var store
    let model: ForYouModel
    @Binding var selection: Set<String>
    let articles: [Article]
    let leadingInset: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            LibraryPaneHeader(horizontalInset: 12, leadingInset: leadingInset) {
                HStack(spacing: 7) {
                    Image(systemName: "sparkles").foregroundStyle(style.accent)
                    Text("For You").fontWeight(.semibold).lineLimit(1)
                    Spacer(minLength: 0)
                    if model.configured {
                        Button {
                            Task { await model.submit(store, profile: false) }
                        } label: {
                            Image(systemName: "arrow.clockwise").frame(width: 21, height: 24)
                        }
                        .help("Refresh recommendations")
                        .accessibilityLabel("Refresh recommendations")
                        .disabled(model.saving || model.active)
                    }
                    if model.queue != nil {
                        Button(action: openProfile) {
                            Image(systemName: model.editing ? "person.crop.circle.fill" : "person.crop.circle")
                                .font(.system(size: 15))
                                .foregroundStyle(model.editing ? style.accent : style.color(BasketTokens.text))
                                .frame(width: 21, height: 24)
                        }
                        .help("User Profile")
                        .accessibilityLabel("User Profile")
                        .disabled(model.saving)
                    }
                }
                .buttonStyle(.plain)
            }
            if model.configured {
                ReadingModePicker(mode: Binding(get: { model.mode }, set: { mode in
                    model.mode = mode
                    selection = []
                }))
                .padding(BasketTokens.spacing)
                .disabled(model.saving)
            }
            if let issue = model.issue {
                Text(issue).foregroundStyle(.secondary).padding(8)
                Button("Retry") { Task { await model.load(store) } }
            } else if model.queue == nil {
                ProgressView().controlSize(.small).padding()
            } else if model.configured {
                status.font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.bottom, 9)
            }
            if model.configured {
                Divider()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(articles) { article in
                            if let pick = model.pick(article.id) {
                                Button {
                                    model.editing = false
                                    selection = [article.id]
                                } label: {
                                    row(article, pick)
                                }.buttonStyle(.plain)
                                Divider()
                            }
                        }
                        if articles.isEmpty && !model.active {
                            Text("No unread picks in this mode.").foregroundStyle(.secondary).padding()
                        }
                    }
                }
                .id(model.mode)
            } else if model.queue != nil && model.issue == nil {
                VStack(spacing: 12) {
                    Image(systemName: "sparkles").font(.system(size: 30)).foregroundStyle(style.accent)
                    Text("Personalise your reading").font(.headline)
                    Text("Tell us what interests you to get personalised picks from subscriptions and Read Later.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Set up Profile", action: openProfile)
                        .buttonStyle(BasketButton(primary: true))
                        .disabled(model.editing || model.saving)
                }
                .multilineTextAlignment(.center)
                .padding(18)
                .frame(maxWidth: 300, maxHeight: .infinity)
            } else {
                Spacer()
            }
        }
        .task(id: "\(store.sessionRevision)-\(model.active)") {
            guard store.authenticated else { return }
            while !Task.isCancelled {
                if !model.saving { await model.load(store) }
                do { try await Task.sleep(for: .seconds(model.active ? 5 : 60)) }
                catch { return }
            }
        }
    }

    private func openProfile() {
        guard !model.editing else { return }
        selection = []
        model.edit()
    }

    @ViewBuilder private var status: some View {
        switch model.queue?.status {
        case "queued", "running":
            if let progress = model.queue?.progress, progress.total > 0 {
                VStack(spacing: 5) {
                    HStack {
                        Text(progress.waiting ? "Waiting for worker…" : "Ranking articles…")
                        Spacer(minLength: 4)
                        Text("\(progress.completed) / \(progress.total)").monospacedDigit()
                    }
                    HStack(spacing: 8) {
                        let fraction = Double(progress.completed) / Double(progress.total)
                        ProgressView(value: fraction)
                            .progressViewStyle(.linear).tint(style.accent)
                            .accessibilityLabel("Ranking progress")
                        Text(fraction, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit().accessibilityHidden(true)
                    }
                }
            } else {
                Text("Ranking articles…")
            }
        case "failed": Text("Ranking failed. Check Codex sign-in, then refresh.")
        default:
            if let updated = model.queue?.updated, updated > 0 {
                let count = model.queue?.progress?.completed ?? 0
                let summary = count > 0 ? "\(count) \(count == 1 ? "article" : "articles") evaluated" : "No new articles"
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let date = Date(timeIntervalSince1970: updated)
                    let when = context.date.timeIntervalSince(date) < 60 ? "just now"
                        : date.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
                    Text("\(summary) · Updated \(when)")
                }
            }
        }
    }

    private func row(_ article: Article, _ pick: ReadingPick) -> some View {
        let selected = selection.contains(article.id)
        let accent = selected ? BasketStyle(scheme: .light, accentName: style.accentName).accent : style.accent
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(article.title).fontWeight(.semibold).lineLimit(3)
                Spacer(minLength: 4)
                Text(pick.formattedScore).bold().foregroundStyle(accent)
            }
            HStack(spacing: 4) {
                Text(article.source).lineLimit(1)
                if let minutes = pick.minutes { Text("· \(minutes) min").fixedSize() }
                if article.isStarred { Image(systemName: "star.fill") }
            }.font(.caption).foregroundStyle(.secondary)
            Label(pick.reason, systemImage: "sparkles").font(.callout).foregroundStyle(.secondary)
                .lineLimit(3).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        .foregroundStyle(selected ? style.selectionText : style.color(BasketTokens.text))
        .background(selected ? style.selection : .clear)
    }
}

struct ReadingProfileEditor: View {
    @Environment(BasketStore.self) private var store
    @Bindable var model: ForYouModel
    @BasketState private var clearing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("What do you like to read?").font(.title.bold())
                Text("Describe your interests, what you want to learn and what you’d rather skip.")
                Text("Reading preferences").font(.headline)
                TextEditor(text: $model.draft).font(.body).padding(8).frame(minHeight: 230)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.secondary.opacity(0.5)))
                    .accessibilityLabel("Reading preferences")
                Text("\(model.draft.count) / 4,000").font(.caption).foregroundStyle(.secondary)
                Text("Saving enables daily ranking and weekly interest updates. Your Mac worker sends this profile, recent reading activity and article samples to Codex, even when Feed is closed.")
                    .foregroundStyle(.secondary)
                if let issue = model.issue { Text(issue).foregroundStyle(.red) }
                HStack {
                    Button("Cancel") { model.editing = false }.buttonStyle(BasketButton())
                    Spacer()
                    Button(model.configured ? "Save & Re-rank" : "Save & Generate Recommendations") {
                        Task { await model.submit(store, profile: true) }
                    }
                    .buttonStyle(BasketButton(primary: true))
                    .disabled(model.trimmed.isEmpty || model.draft.count > 4000)
                }
                if model.configured {
                    Button("Clear profile and pause recommendations", role: .destructive) { clearing = true }
                        .confirmationDialog("Clear your profile and cached ratings?", isPresented: $clearing) {
                            Button("Clear Profile", role: .destructive) {
                                model.draft = ""
                                Task { await model.submit(store, profile: true) }
                            }
                        }
                }
            }.disabled(model.saving).frame(maxWidth: 660).padding(30)
        }
    }
}

struct PickExplanation: View {
    let pick: ReadingPick
    @BasketState private var expanded = true
    var body: some View {
        DisclosureGroup("Why this pick · \(pick.formattedScore) / 10", isExpanded: $expanded) {
            Text(pick.reason + " " + pick.detail).frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
        }
        .font(.callout).padding(10).background(.tint.opacity(0.09), in: .rect(cornerRadius: 6))
    }
}
