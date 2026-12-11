import SwiftUI
import UIKit
import AVFoundation

enum PageTab: String, CaseIterable, Identifiable {
    case comments = "Comments", changes = "What changed", versions = "Versions", about = "About", files = "Files", settings = "Settings"
    var id: String { rawValue }
}

struct CompareTarget: Identifiable {
    let newer: Int
    let older: Int
    var id: String { "\(newer)-\(older)" }
}

enum PageSheet: String, Identifiable {
    case panel, ai, addPerson
    var id: String { rawValue }
}

extension VideoProject {
    /// The same moment in another version, following every cut in between (v2's History.back / stepForward).
    func map(_ t: Double, from a: Int, to b: Int) -> Double {
        var t = t
        if b < a {
            for k in stride(from: a, to: b, by: -1) {
                guard let V = version(k) else { continue }
                t += V.cuts.filter { $0.at <= t + 0.001 }.reduce(0) { $0 + $1.removed }
            }
        } else if b > a {
            for k in (a + 1)...b {
                guard let V = version(k) else { continue }
                var off = 0.0
                var inCut: Double?
                for c in V.cuts.sorted(by: { $0.at < $1.at }) {
                    let start = c.at + off
                    if t < start { break }
                    if t < start + c.removed { inCut = c.at; break }
                    off += c.removed
                }
                t = inCut ?? (t - off)
            }
        }
        return max(0, t)
    }
}

struct VideoPage: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let route: VideoRoute

    @State private var p = Playback()
    @State private var n = 0
    @State private var tab: PageTab = .comments
    @State private var selected: UUID?
    @State private var composing = false
    @State private var replyTo: Comment?
    @State private var showDone = false
    @State private var compare: CompareTarget?
    @State private var sheet: PageSheet?
    @State private var resumeAt: Double?
    @State private var toast: String?
    @State private var profile: Person?
    /// The comment that was just added; its mark drops onto the scrubber.
    @State private var landing: UUID?

    var body: some View {
        Group {
            if let video = store.video(route.videoID) {
                if let version = video.version(n), let render = version.render {
                    page(video, version, render)
                } else if video.versions.isEmpty {
                    StartingFilesView(video: video)
                } else {
                    V2.page
                }
            }
        }
        .background(V2.page.ignoresSafeArea())
        .toolbar(.hidden, for: .tabBar)
        .toolbar(store.video(route.videoID)?.versions.isEmpty == false ? .hidden : .visible, for: .navigationBar)
        .onAppear(perform: setup)
        .onDisappear { p.pause() }
        .overlay(alignment: .top) {
            if let toast {
                Toast(text: toast)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .navigationDestination(item: $profile) { ProfileView(person: $0) }
    }

    private func setup() {
        guard n == 0, let video = store.video(route.videoID) else { return }
        n = route.n ?? video.latest?.n ?? 0
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-compose") { composing = true }
        if args.contains("-panel") { sheet = .panel }
        if args.contains("-ai") { sheet = .ai }
        if args.contains("-about") { tab = .about; sheet = .panel }
        if args.contains("-changes") { tab = .changes; sheet = .panel }
        if args.contains("-demoLand"), let c = video.version(n)?.open.dropFirst().first {
            Task { try? await Task.sleep(for: .seconds(2)); land(c) }
        }
        #endif
        if let cid = route.commentID, let c = video.version(n)?.comments.first(where: { $0.id == cid }) {
            selected = cid
            resumeAt = c.at
            showDone = c.done
        }
    }

    private func showToast(_ s: String) {
        withAnimation(.spring(duration: 0.35)) { toast = s }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.easeOut(duration: 0.25)) { if toast == s { toast = nil } }
        }
    }

    private func link(_ video: VideoProject, _ version: Version) -> URL {
        URL(string: "https://v2.video/\(video.owner.username)/\(video.slug)/v/\(version.n)")!
    }

    // MARK: Page

    private func page(_ video: VideoProject, _ version: Version, _ render: Render) -> some View {
        VStack(spacing: 0) {
            if !composing {
                topBar(video, version)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            StageView(p: p, render: render, version: version, selected: selected)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, composing ? 8 : 0)
            if !composing {
                PlayerSheet(p: p, version: version, fallback: render.duration, selected: selected, landing: landing,
                            onPick: pick,
                            onComment: { withAnimation(.spring(duration: 0.35)) { composing = true } },
                            onComments: { tab = .comments; sheet = .panel },
                            onAI: { sheet = .ai })
                    .transition(.move(edge: .bottom))
            }
        }
        // The composer floats over the video and grows upward as you type, so the frame stays put.
        .overlay(alignment: .bottom) {
            if composing {
                Composer(p: p, replyTo: replyTo, onClose: closeComposer) { send($0, in: version) }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(V2.page.ignoresSafeArea())
        .task(id: render.url) {
            p.load(render.url, fallbackDuration: render.duration)
            if let t = resumeAt {
                try? await Task.sleep(for: .milliseconds(350))
                p.seek(t)
                resumeAt = nil
            }
        }
        .sheet(item: $sheet) { s in
            switch s {
            case .panel:
                PanelSheet(tab: $tab, counts: { count($0, video, version) }) { panel(video, version) }
                    .presentationDetents([.medium, .large])
                    .presentationBackground(V2.page)
            case .ai:
                EditWithAISheet(video: video, version: version) { runAgent(video, version) }
                    .presentationDetents([.large])
                    .presentationBackground(V2.page)
            case .addPerson:
                AddPersonSheet(video: video) { showToast($0) }
                    .presentationDetents([.medium])
                    .presentationBackground(V2.page)
            }
        }
        .fullScreenCover(item: $compare) { c in
            CompareView(video: video, newer: c.newer, older: c.older)
        }
    }

    /// Web top bar: owner / video / version on the left; Star and ⋯ on the right.
    private func topBar(_ video: VideoProject, _ version: Version) -> some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: { SquareIcon(name: "chevron.down") }
                .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 3) {
                Text(video.title)
                    .font(V2.font(15, .semibold))
                    .foregroundStyle(V2.ink)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Button { profile = video.owner } label: {
                        Text(video.owner.username)
                            .font(V2.font(12, .medium))
                            .foregroundStyle(V2.ink2)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    Text("/").font(V2.font(12)).foregroundStyle(V2.ink3)
                    versionMenu(video, version)
                }
            }
            Spacer(minLength: 4)
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    video.starred.toggle()
                    video.stars += video.starred ? 1 : -1
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: video.starred ? "star.fill" : "star")
                        .font(.system(size: 13, weight: .semibold))
                    Text("\(video.stars)").font(V2.mono(12, .medium))
                }
                .foregroundStyle(video.starred ? V2.dark : V2.ink)
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(RoundedRectangle(cornerRadius: V2.r, style: .continuous).fill(video.starred ? V2.butter : V2.up1))
            }
            .buttonStyle(.plain)
            Menu { moreMenu(video, version) } label: { SquareIcon(name: "ellipsis") }
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    private func versionMenu(_ video: VideoProject, _ version: Version) -> some View {
        Menu {
            Section("Main") {
                ForEach(video.versions.sorted { $0.n > $1.n }) { v in
                    Button { switchTo(v.n, in: video) } label: {
                        if v.n == n {
                            Label("Version \(v.n)  \(v.message)", systemImage: "checkmark")
                        } else {
                            Text("Version \(v.n)  \(v.message)")
                        }
                    }
                }
            }
            if video.versions.count > 1 {
                Menu("Compare Version \(version.n) with…") {
                    ForEach(video.versions.filter { $0.n != n }.sorted { $0.n > $1.n }) { o in
                        Button("Version \(o.n)  \(o.message)") {
                            compare = CompareTarget(newer: max(n, o.n), older: min(n, o.n))
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                KeyCap(text: version.label, small: true).fixedSize()
                if version.n == video.latest?.n { KeyCap(text: "Latest", mono: false, small: true).fixedSize() }
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(V2.ink2)
            }
        }
    }

    @ViewBuilder
    private func moreMenu(_ video: VideoProject, _ version: Version) -> some View {
        Section("\(video.visibility.rawValue) · \(countLabel(video.views, "view"))") {
            Button { withAnimation(.spring(duration: 0.35)) { composing = true } } label: { Label("Add a comment", systemImage: "text.bubble") }
            Button { tab = .comments; sheet = .panel } label: { Label("All comments", systemImage: "list.bullet") }
            Button { sheet = .ai } label: { Label("Edit with AI", systemImage: "sparkles") }
        }
        Section {
            Button {
                UIPasteboard.general.string = link(video, version).absoluteString
                showToast("Link copied")
            } label: { Label("Copy link", systemImage: "link") }
            Button { showToast("Downloading Version \(version.n)") } label: { Label("Download", systemImage: "arrow.down.to.line") }
            if video.owner != store.me {
                Button {
                    video.forks += 1
                    showToast("Forked to @\(store.me.username)")
                } label: { Label("Fork", systemImage: "arrow.triangle.branch") }
            }
            if version.n != video.latest?.n {
                Button { restore(version, in: video) } label: { Label("Restore Version \(version.n)", systemImage: "clock.arrow.circlepath") }
            }
        }
        Section {
            ForEach([PageTab.about, .files, .versions, .settings]) { t in
                Button { tab = t; sheet = .panel } label: { Label(t.rawValue, systemImage: t.icon) }
            }
        }
        Section {
            if video.owner == store.me {
                Button {
                    video.visibility = video.visibility == .private ? .public : .private
                    showToast(video.visibility == .public ? "Public: anyone with the link can watch" : "Private: only the people you added")
                } label: {
                    Label(video.visibility == .private ? "Make public…" : "Make private…",
                          systemImage: video.visibility == .private ? "globe" : "lock")
                }
            } else {
                let on = store.following.contains(video.owner.id)
                Button { store.toggleFollow(video.owner) } label: {
                    Label(on ? "Unfollow \(video.owner.first)" : "Follow \(video.owner.first)", systemImage: on ? "person.badge.minus" : "person.badge.plus")
                }
            }
            Button { profile = video.owner } label: { Label("View profile", systemImage: "person.crop.circle") }
        }
    }

    private func count(_ t: PageTab, _ video: VideoProject, _ version: Version) -> Int? {
        switch t {
        case .comments: version.open.count
        case .changes: version.changeCount
        case .versions: video.versions.count
        case .files: version.files.count
        case .about, .settings: nil
        }
    }

    @ViewBuilder
    private func panel(_ video: VideoProject, _ version: Version) -> some View {
        switch tab {
        case .comments, .changes:
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    ShelfTile(title: "Comments", number: "\(version.comments.count)",
                              sub: "\(version.open.count) open", on: tab == .comments) {
                        withAnimation(.easeOut(duration: 0.15)) { tab = .comments }
                    }
                    ShelfTile(title: "What changed", number: "\(version.changeCount)",
                              sub: version.changeCount == 1 ? "change" : "changes", on: tab == .changes) {
                        withAnimation(.easeOut(duration: 0.15)) { tab = .changes }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                if tab == .comments {
                    CommentsPanel(version: version, me: store.me, selected: selected, showDone: $showDone,
                                  onPick: { c in sheet = nil; pick(c) },
                                  onReply: { c in
                                      sheet = nil
                                      replyTo = c
                                      pick(c)
                                      withAnimation(.spring(duration: 0.35)) { composing = true }
                                  },
                                  onAI: { sheet = .ai })
                } else {
                    ChangesPanel(p: p, version: version, onCompare: version.n > 1 ? {
                        sheet = nil
                        compare = CompareTarget(newer: version.n, older: version.n - 1)
                    } : nil)
                }
            }
        case .versions:
            VersionsPanel(video: video, current: n,
                          onOpen: { sheet = nil; switchTo($0, in: video) },
                          onCompare: { sheet = nil; compare = $0 },
                          onMerge: { sheet = nil; merge($0, in: video) })
        case .about:
            AboutPanel(video: video, version: version, onProfile: { sheet = nil; profile = $0 })
        case .files:
            FilesPanel(video: video, version: version) { showToast($0) }
        case .settings:
            SettingsPanel(video: video, version: version, isOwner: video.owner == store.me,
                          onReview: {
                              version.sentForReview = true
                              let clients = video.people.filter { $0.role == .client }.count
                              showToast("Sent Version \(version.n) for review to \(clients) client\(clients == 1 ? "" : "s")")
                          },
                          onAdd: { sheet = .addPerson },
                          onDelete: {
                              sheet = nil
                              store.videos.removeAll { $0.id == video.id }
                              store.trashCount += 1
                              dismiss()
                          })
        }
    }

    // MARK: Actions

    private func closeComposer() {
        withAnimation(.spring(duration: 0.35)) {
            composing = false
            replyTo = nil
        }
    }

    private func pick(_ c: Comment) {
        p.pause()
        p.seek(c.at)
        withAnimation(.easeOut(duration: 0.15)) {
            selected = c.id
            if c.done { showDone = true }
        }
    }

    private func send(_ text: String, in version: Version) {
        if let r = replyTo {
            withAnimation { r.replies.append(Reply(author: store.me, text: text, createdAt: Date())) }
            selected = r.id
            closeComposer()
            showToast("Reply added")
            return
        }
        let c = Comment(store.me, at: p.time, text, ago: 0)
        version.comments.append(c)
        selected = c.id
        closeComposer()
        land(c)
    }

    private func land(_ c: Comment) {
        landing = c.id
        Task {
            try? await Task.sleep(for: .seconds(3.2))
            if landing == c.id { landing = nil }
        }
    }

    private func switchTo(_ m: Int, in video: VideoProject) {
        guard m != n else { return }
        resumeAt = video.map(p.time, from: n, to: m)
        selected = nil
        n = m
    }

    private func restore(_ version: Version, in video: VideoProject) {
        let next = (video.latest?.n ?? 0) + 1
        let v = Version(n: next, message: "restore Version \(version.n)", by: store.me, ago: 0, render: version.render,
                        whole: ["Every file brought back exactly as it was in Version \(version.n)"], files: version.files,
                        restoredFrom: version.n)
        video.versions.append(v)
        video.updatedAt = Date()
        switchTo(next, in: video)
        showToast("Restored Version \(version.n) as Version \(next)")
    }

    private func merge(_ b: Branch, in video: VideoProject) {
        guard let latest = video.latest else { return }
        let next = latest.n + 1
        let v = Version(n: next, message: b.lastPrompt, prompts: [b.lastPrompt], by: b.by, ago: 0, render: latest.render,
                        spans: [ChangeSpan(from: 28.0, to: 31.0, text: "Outro cut to 3 seconds, lands on the logo", lane: .graphics)],
                        cuts: [CutMark(at: 31.0, removed: 2.6, text: "old outro tail")],
                        files: [ProjectFile(path: "src/Outro.tsx", size: 2_210, status: "M")],
                        mergedFrom: "\(b.name) v\(b.saves)")
        video.versions.append(v)
        video.branches.removeAll { $0.id == b.id }
        video.updatedAt = Date()
        switchTo(next, in: video)
        showToast("Merged \(b.name) as Version \(next), credited to \(b.by.first)")
    }

    /// Demo of the loop: the agent fixes the open comments and pushes the next version, each one marked Fixed in it.
    private func runAgent(_ video: VideoProject, _ version: Version) {
        guard let latest = video.latest else { return }
        let next = latest.n + 1
        let open = version.open
        let v = Version(n: next, message: "fix the \(open.count) open comments", prompts: ["Fix the \(open.count) open comments on Version \(version.n)"],
                        by: store.me, ago: 0, render: latest.render,
                        spans: open.map { ChangeSpan(from: $0.at, to: min($0.at + 2, latest.render?.duration ?? $0.at + 2), text: $0.text, lane: .other) },
                        files: [ProjectFile(path: "src/Intro.tsx", size: 7_240, status: "M"),
                                ProjectFile(path: ".v2/commit.json", size: 1_512, status: "M")])
        for c in open { c.doneIn = "V\(next)" }
        video.versions.append(v)
        video.updatedAt = Date()
        sheet = nil
        switchTo(next, in: video)
        showToast("Version \(next) is up: \(open.count) comment\(open.count == 1 ? "" : "s") fixed")
    }
}

extension PageTab {
    var icon: String {
        switch self {
        case .comments: "text.bubble"
        case .changes: "square.stack.3d.up"
        case .versions: "clock.arrow.circlepath"
        case .about: "info.circle"
        case .files: "folder"
        case .settings: "gearshape"
        }
    }
}

/// A flat 36pt square icon button (web icon buttons: up1, 9pt corners, no ring).
struct SquareIcon: View {
    let name: String
    var body: some View {
        Image(systemName: name)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(V2.ink)
            .frame(width: 36, height: 36)
            .background(RoundedRectangle(cornerRadius: V2.r, style: .continuous).fill(V2.up1))
            .contentShape(Rectangle())
    }
}

/// Every part of the video page in one sheet, with the web's underline tabs on top.
struct PanelSheet<Content: View>: View {
    @Binding var tab: PageTab
    var counts: (PageTab) -> Int?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            UnderlineTabs(tabs: PageTab.allCases, selection: $tab, label: { $0.rawValue }, badge: { t in
                guard let c = counts(t), c > 0, t == .comments || t == .changes else { return nil }
                return c
            })
            .padding(.horizontal, 8)
            .padding(.top, 14)
            content()
                .frame(maxHeight: .infinity)
        }
        .background(V2.page)
    }
}

// MARK: - Stage

struct StageView: View {
    let p: Playback
    let render: Render
    let version: Version
    let selected: UUID?

    var body: some View {
        ZStack {
            Color.black
            ZStack {
                PlayerLayerView(player: p.player)
                StrokesOverlay(strokes: shownStrokes)
            }
            .aspectRatio(render.aspect, contentMode: .fit)
        }
        .contentShape(Rectangle())
        .onTapGesture { p.toggle() }
    }

    private var shownStrokes: [Stroke] {
        guard !p.playing, let s = selected,
              let c = version.comments.first(where: { $0.id == s }), abs(p.time - c.at) < 0.2 else { return [] }
        return c.strokes
    }
}

/// Under the video: the scrubber with a mark per open comment, play and time, Edit with AI, and "Add a comment…".
struct PlayerSheet: View {
    let p: Playback
    let version: Version
    let fallback: Double
    let selected: UUID?
    let landing: UUID?
    var onPick: (Comment) -> Void
    var onComment: () -> Void
    var onComments: () -> Void
    var onAI: () -> Void

    var body: some View {
        let d = p.duration > 0 ? p.duration : fallback
        VStack(spacing: 0) {
            ProgressScrubber(p: p, version: version, duration: d, selected: selected, landing: landing, onPick: onPick)
                .zIndex(1)
                .padding(.horizontal, 16)
                .padding(.top, 8)
            HStack(spacing: 10) {
                Button { p.toggle() } label: {
                    Image(systemName: p.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(V2.ink)
                        .frame(width: 32, height: 40, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                HStack(spacing: 0) {
                    Text(clock(p.time)).foregroundStyle(V2.ink)
                    Text(" / ").foregroundStyle(V2.ink3)
                    Text(clock(d)).foregroundStyle(V2.ink2)
                }
                .font(V2.mono(13))
                Spacer()
                Menu {
                    Section("Speed") {
                        ForEach([0.5, 1.0, 1.5, 2.0], id: \.self) { r in
                            Button { p.setRate(Float(r)) } label: {
                                if Double(p.rate) == r { Label("\(r.formatted())×", systemImage: "checkmark") } else { Text("\(r.formatted())×") }
                            }
                        }
                    }
                    Section {
                        Button { p.seek(p.time - 5) } label: { Label("Back 5 seconds", systemImage: "gobackward.5") }
                        Button { p.step(frames: -1) } label: { Label("Previous frame", systemImage: "chevron.left") }
                        Button { p.step(frames: 1) } label: { Label("Next frame", systemImage: "chevron.right") }
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(V2.ink2)
                        .frame(width: 36, height: 40)
                        .contentShape(Rectangle())
                }
                Button(action: onAI) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles").font(.system(size: 12, weight: .semibold))
                        Text("Edit with AI")
                    }
                }
                .buttonStyle(V2Button(kind: .primary, compact: true))
            }
            .padding(.horizontal, 16)
            HStack(spacing: 8) {
                Button(action: onComment) {
                    HStack(spacing: 8) {
                        Text("Add a comment…")
                            .font(V2.font(14, .regular))
                            .foregroundStyle(V2.ink3)
                        Spacer(minLength: 0)
                        KeyCap(text: clock(p.time), small: true)
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 8)
                    .frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: V2.r, style: .continuous).fill(V2.up2))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button(action: onComments) {
                    HStack(spacing: 6) {
                        Image(systemName: "text.bubble").font(.system(size: 14, weight: .medium))
                        Text("\(version.open.count)")
                            .font(V2.mono(13, .medium))
                            .contentTransition(.numericText())
                            .animation(.spring(duration: 0.4), value: version.open.count)
                    }
                    .foregroundStyle(V2.ink)
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: V2.r, style: .continuous).fill(V2.up2))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 8)
        }
        .background(SheetBackground())
    }
}

/// A thin scrubber, the played part in Butter, a mark per open comment; drag anywhere on it to scrub.
struct ProgressScrubber: View {
    let p: Playback
    let version: Version
    let duration: Double
    let selected: UUID?
    var landing: UUID? = nil
    var onPick: (Comment) -> Void

    var body: some View {
        let d = max(duration, 0.01)
        GeometryReader { geo in
            let w = geo.size.width
            let x: (Double) -> CGFloat = { CGFloat(min(max($0 / d, 0), 1)) * w }
            ZStack(alignment: .leading) {
                Color.clear
                Capsule().fill(V2.up3).frame(height: 4)
                Capsule().fill(V2.butter).frame(width: x(p.time), height: 4)
                Circle().fill(V2.butter)
                    .frame(width: p.scrubbing ? 14 : 8, height: p.scrubbing ? 14 : 8)
                    .offset(x: x(p.time) - (p.scrubbing ? 7 : 4))
                    .animation(.spring(duration: 0.25), value: p.scrubbing)
                ForEach(version.open.filter { $0.id != landing }) { c in
                    let on = c.id == selected
                    let size: CGFloat = on ? 9 : 7
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(on ? V2.butter : V2.ink)
                        .frame(width: size, height: size)
                        .padding(8)
                        .contentShape(Rectangle())
                        .onTapGesture { onPick(c) }
                        .offset(x: min(max(x(c.at), size / 2), w - size / 2) - size / 2 - 8, y: -11)
                }
                if let id = landing, let c = version.comments.first(where: { $0.id == id }) {
                    let cx = x(c.at)
                    LandingMarker(comment: c, nudge: min(max(cx, 110), w - 110) - cx)
                        .position(x: cx, y: 5)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        p.scrubbing = true
                        if p.playing { p.pause() }
                        p.seek(Double(min(max(g.location.x / w, 0), 1)) * d)
                    }
                    .onEnded { _ in p.scrubbing = false }
            )
        }
        .frame(height: 30)
    }
}

/// The flat up1 surface the player and composer sit on, rounded at the top.
struct SheetBackground: View {
    var body: some View {
        UnevenRoundedRectangle(topLeadingRadius: V2.rLg, topTrailingRadius: V2.rLg, style: .continuous)
            .fill(V2.up1)
            .ignoresSafeArea(edges: .bottom)
    }
}

// MARK: - Comments (Flask-style cards: no avatars, the time first)

struct CommentsPanel: View {
    let version: Version
    let me: Person
    let selected: UUID?
    @Binding var showDone: Bool
    var onPick: (Comment) -> Void
    var onReply: (Comment) -> Void
    var onAI: () -> Void

    var body: some View {
        let all = version.comments.sorted { $0.at < $1.at }
        let open = all.filter { !$0.done }
        let shown = showDone ? all : open
        let doneCount = all.count - open.count
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if !open.isEmpty {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Fix the \(open.count) open comment\(open.count == 1 ? "" : "s")")
                                    .font(V2.font(13, .medium)).foregroundStyle(V2.ink)
                                Text("Your AI agent pushes Version \(version.n + 1) here.")
                                    .font(V2.font(12, .regular)).foregroundStyle(V2.ink2)
                            }
                            Spacer(minLength: 0)
                            Button("Edit with AI", action: onAI).buttonStyle(V2Button(kind: .primary, compact: true))
                        }
                        .padding(12)
                        .tile()
                    }
                    ForEach(shown) { c in
                        CommentCard(c: c, me: me, selected: c.id == selected, onPick: { onPick(c) }, onReply: { onReply(c) })
                            .id(c.id)
                            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                    }
                    if shown.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(doneCount > 0 ? "Every comment on Version \(version.n) is fixed." : "No comments on Version \(version.n) yet.")
                                .font(V2.font(14, .medium)).foregroundStyle(V2.ink)
                            Text("Pause where you want something different and write what you want.")
                                .font(V2.font(13, .regular)).foregroundStyle(V2.ink2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .tile()
                    }
                    if doneCount > 0 {
                        Button(showDone ? "Hide fixed" : "Show \(doneCount) fixed") {
                            withAnimation(.easeOut(duration: 0.2)) { showDone.toggle() }
                        }
                        .buttonStyle(V2Button(kind: .quiet))
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: selected) { _, s in
                if let s { withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(s, anchor: .center) } }
            }
        }
    }
}

struct CommentCard: View {
    let c: Comment
    let me: Person
    let selected: Bool
    var onPick: () -> Void
    var onReply: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(clock(c.at)).font(V2.mono(12, .medium)).foregroundStyle(selected ? V2.dark : V2.butter)
                Text(c.author.id == me.id ? "You" : c.author.name).font(V2.font(13, .medium)).foregroundStyle(selected ? V2.dark : V2.ink)
                Text(shortDate(c.createdAt)).font(V2.font(12, .regular)).foregroundStyle(selected ? V2.dark2 : V2.ink3)
                Spacer(minLength: 0)
                if c.done { KeyCap(text: "Fixed", mono: false, small: true) }
            }
            Text(c.text)
                .font(V2.font(14, .regular))
                .foregroundStyle(selected ? V2.dark : (c.done ? V2.ink2 : V2.ink))
                .fixedSize(horizontal: false, vertical: true)
            if !c.replies.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(c.replies) { r in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(r.author.id == me.id ? "You" : r.author.name).font(V2.font(12, .medium))
                                Text(shortDate(r.createdAt)).font(V2.font(11, .regular)).opacity(0.6)
                            }
                            Text(r.text).font(V2.font(13, .regular)).fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(selected ? V2.dark : V2.ink)
                    }
                }
                .padding(.leading, 10)
                .overlay(alignment: .leading) { Rectangle().fill(selected ? V2.dark.opacity(0.25) : V2.line2).frame(width: 1) }
                .padding(.top, 2)
            }
            HStack(spacing: 16) {
                Button("Reply", action: onReply)
                if let d = c.doneIn {
                    Text(d == "you" ? "Fixed by you" : "Fixed in Version \(d.dropFirst())")
                    Button("Reopen") { withAnimation { c.doneIn = nil } }
                } else {
                    Button("Mark fixed") { withAnimation { c.doneIn = "you" } }
                }
            }
            .font(V2.font(12, .medium))
            .foregroundStyle(selected ? V2.dark2 : V2.ink2)
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: V2.rLg, style: .continuous).fill(selected ? V2.butter : V2.up1))
        .contentShape(Rectangle())
        .onTapGesture(perform: onPick)
    }
}

/// Floats over the video: ✕, the field (2 lines, grows to 4 as you type, Butter while focused) and a short send button.
struct Composer: View {
    let p: Playback
    let replyTo: Comment?
    var onClose: () -> Void
    var onSend: (String) -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(V2.ink2)
                    .frame(width: 32, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 6) {
                if replyTo == nil {
                    Text(clock(p.time))
                        .font(V2.mono(12, .medium))
                        .foregroundStyle(focused ? V2.dark : V2.ink)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(focused ? V2.dark.opacity(0.12) : V2.up3))
                }
                TextField("", text: $text, prompt: Text(replyTo.map { "Reply to \($0.author.first)…" } ?? "Add a comment…")
                    .foregroundStyle(focused ? V2.dark.opacity(0.55) : V2.ink3), axis: .vertical)
                    .lineLimit(2...4)
                    .font(V2.font(15, .regular))
                    .foregroundStyle(focused ? V2.dark : V2.ink)
                    .tint(V2.dark)
                    .focused($focused)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: V2.rLg, style: .continuous).fill(focused ? V2.butter : V2.up2))
            .animation(.easeOut(duration: 0.15), value: focused)
            .animation(.easeOut(duration: 0.15), value: text)
            Button(action: send) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(canSend ? V2.dark : V2.ink3)
                    .frame(width: 38, height: 32)
                    .background(RoundedRectangle(cornerRadius: V2.r, style: .continuous).fill(canSend ? V2.cream : V2.up2))
                    .animation(.easeOut(duration: 0.15), value: canSend)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .padding(.bottom, 2)
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(SheetBackground())
        .onAppear {
            p.pause()
            focused = true
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-longDraft") {
                text = "The lower third covers your face here. Move it left and hold it a beat longer so people can read the name before it slides out, then cut straight to the terminal."
            }
            #endif
        }
    }

    private func send() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        onSend(t)
        text = ""
        focused = false
    }
}

/// A new comment rises as a cream bubble, drops onto its moment on the scrubber and becomes a mark.
struct LandingMarker: View {
    let comment: Comment
    /// Keeps the bubble on screen near the ends of the bar; the mark itself lands exactly on the time.
    let nudge: CGFloat

    @State private var up = false
    @State private var landed = false
    @State private var ring = false
    @State private var label = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .stroke(V2.butter, lineWidth: 2)
                .frame(width: 10, height: 10)
                .scaleEffect(ring ? 3.4 : 1)
                .opacity(landed && !ring ? 0.9 : 0)
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(V2.butter)
                .frame(width: 9, height: 9)
                .scaleEffect(landed ? 1 : 0.01)
            Text(clock(comment.at))
                .font(V2.mono(12, .medium))
                .foregroundStyle(V2.dark)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(V2.butter, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .fixedSize()
                .scaleEffect(label ? 1 : 0.5, anchor: .bottom)
                .opacity(label ? 1 : 0)
                .offset(y: label ? -24 : -12)
            bubble
                .scaleEffect(landed ? 0.06 : (up ? 1 : 0.7), anchor: .bottom)
                .opacity(landed ? 0 : (up ? 1 : 0))
                .offset(x: landed ? 0 : nudge, y: landed ? -4 : (up ? -46 : -20))
        }
        .frame(width: 10, height: 10)
        .task {
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(.spring(duration: 0.45, bounce: 0.35)) { up = true }
            try? await Task.sleep(for: .milliseconds(850))
            withAnimation(.spring(duration: 0.42, bounce: 0.45)) { landed = true }
            try? await Task.sleep(for: .milliseconds(180))
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(.easeOut(duration: 0.7)) { ring = true }
            withAnimation(.spring(duration: 0.4, bounce: 0.4)) { label = true }
            try? await Task.sleep(for: .milliseconds(1500))
            withAnimation(.easeOut(duration: 0.3)) { label = false }
        }
    }

    private var bubble: some View {
        Text(comment.text)
            .font(V2.font(13, .medium))
            .foregroundStyle(V2.dark)
            .lineLimit(1)
            .frame(maxWidth: 170, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(V2.cream, in: RoundedRectangle(cornerRadius: V2.r, style: .continuous))
            .fixedSize()
    }
}
