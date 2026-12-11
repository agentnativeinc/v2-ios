import SwiftUI
import UIKit

// MARK: - Profile (web Profile.tsx: a simplified YouTube channel)

enum ProfileTab: Hashable { case home, videos, shorts, stars }

struct ProfileView: View {
    @Environment(Store.self) private var store
    let person: Person
    @State private var tab: ProfileTab = .home
    @State private var sort = "Latest"
    @State private var copied = false

    private var isMe: Bool { person == store.me }
    private var all: [VideoProject] {
        store.videos(by: person).filter { isMe || $0.visibility == .public }.filter { !$0.versions.isEmpty }
    }
    private var wide: [VideoProject] {
        let w = all.filter { !$0.isShort }
        switch sort {
        case "Popular": return w.sorted { $0.views > $1.views }
        case "Oldest": return w.sorted { $0.updatedAt < $1.updatedAt }
        default: return w
        }
    }
    private var shorts: [VideoProject] { all.filter { $0.isShort } }
    private var tabs: [ProfileTab] { shorts.isEmpty ? [.home, .videos, .stars] : [.home, .videos, .shorts, .stars] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                UnderlineTabs(tabs: tabs, selection: $tab, label: { t in
                    switch t {
                    case .home: "Home"
                    case .videos: "Videos"
                    case .shorts: "Shorts"
                    case .stars: "Stars"
                    }
                })
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(V2.page.ignoresSafeArea())
        .navigationTitle(isMe ? "Profile" : person.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(V2.page, for: .navigationBar)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                Avatar(person: person, size: 72)
                VStack(alignment: .leading, spacing: 4) {
                    Text(person.name).font(V2.font(20, .semibold)).foregroundStyle(V2.ink)
                    Text("@\(person.username)").font(V2.font(13, .regular)).foregroundStyle(V2.ink2)
                    HStack(spacing: 0) {
                        Text("\(followers)").font(V2.mono(12, .medium)).foregroundStyle(V2.ink)
                        Text(" followers · ").font(V2.font(12)).foregroundStyle(V2.ink2)
                        Text("\(person.following)").font(V2.mono(12, .medium)).foregroundStyle(V2.ink)
                        Text(" following · ").font(V2.font(12)).foregroundStyle(V2.ink2)
                        Text("\(all.count)").font(V2.mono(12, .medium)).foregroundStyle(V2.ink)
                        Text(" videos").font(V2.font(12)).foregroundStyle(V2.ink2)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                }
            }
            Text("Joined \(person.joined.formatted(.dateTime.month(.wide).day().year()))")
                .font(V2.font(12)).foregroundStyle(V2.ink2)
            HStack(spacing: 8) {
                if isMe {
                    pill("New video", icon: "plus", primary: true) {}
                } else {
                    let on = store.following.contains(person.id)
                    pill(on ? "Following" : "Follow", icon: on ? "checkmark" : "plus", primary: !on) {
                        withAnimation(.easeOut(duration: 0.15)) { store.toggleFollow(person) }
                    }
                }
                pill(copied ? "Copied" : "Copy link", icon: copied ? "checkmark" : "link", primary: false) {
                    UIPasteboard.general.string = "https://v2.video/\(person.username)"
                    withAnimation { copied = true }
                }
            }
        }
    }

    private var followers: Int { person.followers + (store.following.contains(person.id) && !isMe ? 1 : 0) }

    /// Profile header buttons are the one place the web allows pills.
    private func pill(_ title: String, icon: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                Text(title)
            }
            .font(V2.font(13, .medium))
            .foregroundStyle(primary ? V2.dark : V2.ink)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(Capsule().fill(primary ? V2.cream : V2.up1))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case .home:
            if let f = all.first(where: { $0.featured }) ?? wide.first {
                VStack(alignment: .leading, spacing: 8) {
                    NavigationLink(value: VideoRoute(videoID: f.id)) { VideoCard(video: f) }.buttonStyle(.plain)
                    if isMe {
                        Button("Change featured video") {}.buttonStyle(V2Button(kind: .quiet, compact: true))
                    }
                }
            }
            if !wide.isEmpty { row("Videos", see: .videos) { VideoGrid(videos: Array(wide.prefix(2))) } }
            if !shorts.isEmpty { row("Shorts", see: .shorts) { ShortsRow(videos: Array(shorts.prefix(3))) } }
            let popular = all.sorted { $0.views > $1.views }.prefix(2)
            if all.count > 2 { row("Popular", see: .videos) { VideoGrid(videos: Array(popular)) } }
            if isMe { StreakCalendar() }
        case .videos:
            HStack {
                Spacer()
                Menu {
                    ForEach(["Latest", "Popular", "Oldest"], id: \.self) { s in
                        Button { sort = s } label: { if s == sort { Label(s, systemImage: "checkmark") } else { Text(s) } }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.arrow.down").font(.system(size: 11, weight: .semibold))
                        Text(sort)
                    }
                    .font(V2.font(13, .medium)).foregroundStyle(V2.ink2)
                    .padding(.horizontal, 10).frame(height: 30).tile(V2.up1, radius: V2.r)
                }
            }
            if wide.isEmpty { EmptyLine(text: "No landscape videos yet.") } else { VideoGrid(videos: wide) }
        case .shorts:
            if shorts.isEmpty { EmptyLine(text: "No shorts yet.") } else { ShortsRow(videos: shorts) }
        case .stars:
            let starred = isMe ? store.starred : []
            if starred.isEmpty { EmptyLine(text: "Star a public video and it shows here.") } else { VideoGrid(videos: starred, showOwner: true) }
        }
    }

    private func row<C: View>(_ title: String, see: ProfileTab, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(V2.font(15, .semibold)).foregroundStyle(V2.ink)
                Spacer()
                Button("See all") { withAnimation { tab = see } }
                    .font(V2.font(13, .medium)).foregroundStyle(V2.ink2)
            }
            c()
        }
        .padding(.top, 6)
    }
}

/// The year of saves: numbers on one line, then a calendar in four Butter steps.
struct StreakCalendar: View {
    @Environment(Store.self) private var store
    private let cell: CGFloat = 13
    private let gap: CGFloat = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Versions saved in the last year").font(V2.font(13, .medium)).foregroundStyle(V2.ink2)
            HStack(spacing: 16) {
                stat(store.streak, "day streak")
                stat(store.longest, "longest")
                stat(store.savedThisYear, "in the last year")
            }
            Text(store.saves.last ?? 0 > 0 ? "Saved today. Streak safe." : "Save today to keep your streak.")
                .font(V2.font(13, .medium)).foregroundStyle(V2.butter)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: gap) {
                    ForEach(0..<52, id: \.self) { w in
                        VStack(spacing: gap) {
                            ForEach(0..<7, id: \.self) { d in
                                let c = store.saves[safe: w * 7 + d] ?? 0
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(fill(c))
                                    .frame(width: cell, height: cell)
                            }
                        }
                    }
                }
                .padding(12)
            }
            .defaultScrollAnchor(.trailing)
            .tile(V2.up1)
        }
        .padding(.top, 10)
    }

    private func stat(_ n: Int, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text("\(n)").font(V2.mono(14, .medium)).foregroundStyle(V2.ink)
            Text(label).font(V2.font(12)).foregroundStyle(V2.ink2)
        }
    }

    private func fill(_ c: Int) -> Color {
        switch c {
        case 0: V2.up2
        case 1...2: V2.butter.opacity(0.32)
        case 3...5: V2.butter.opacity(0.58)
        case 6...7: V2.butter.opacity(0.8)
        default: V2.butter
        }
    }
}

// MARK: - Learn (web learn/)

struct Lesson: Identifiable, Hashable {
    let slug: String
    let title: String
    let blurb: String
    let task: String
    var id: String { slug }

    static let all: [Lesson] = [
        Lesson(slug: "cutting", title: "Cutting with an agent", blurb: "Transcripts, word times and FFmpeg",
               task: "Ask me which clips to use and where they are. Transcribe them with word times, drop false starts, filler words and long pauses, and render one tight cut with FFmpeg."),
        Lesson(slug: "hyperframes", title: "HyperFrames", blurb: "Motion graphics written as HTML",
               task: "Ask me for a topic, then make a 10-second animated title card for it with HyperFrames and render it to MP4."),
        Lesson(slug: "remotion", title: "Remotion", blurb: "Motion graphics written in React",
               task: "Ask me for a topic, then make a 15-second animated explainer about it with Remotion and render it to MP4."),
        Lesson(slug: "blender", title: "3D with Blender", blurb: "Whole scenes built in Python",
               task: "Build a small scene in Blender with a Python script: one object, one light and a slow camera move. Render one still, show it to me and wait for my OK, then render a 5-second shot."),
        Lesson(slug: "generated", title: "Voice, music and generated shots", blurb: "Tools the agent calls for new media",
               task: "Ask me for a topic, and which text-to-speech service to use. Write a 20-second narration, voice it, and put it over a simple animated title."),
        Lesson(slug: "versions", title: "Versions and feedback", blurb: "Keep every cut, comment, and test new models",
               task: "Ask me which video of mine to use. Save it unchanged as version 1. Then ask me for one change, make it, and save that as version 2, so I can compare them."),
    ]

    var prompt: String {
        """
        If v2 --version fails, install the v2 CLI: curl -fsSL https://v2.video/install.sh | sh
        In a new folder, run v2 init and follow the AGENTS.md it writes. Ask me for any file you need that I haven't given you, and bring files into the project with v2 import.
        \(task)
        Save your work with v2 save, then run v2 push. When I ask for changes, save each one as a new version and push again.
        """
    }
}

struct ToolItem: Identifiable {
    let name: String
    let group: String
    let what: String
    var id: String { name }

    static let all: [ToolItem] = [
        ToolItem(name: "Claude Code", group: "Where the agent runs", what: "The coding agent that does the edit."),
        ToolItem(name: "Codex", group: "Where the agent runs", what: "OpenAI's coding agent. Same job, good at headless edits."),
        ToolItem(name: "v2.video", group: "Version control for video editing", what: "Every version your agent makes, saved."),
        ToolItem(name: "Tella", group: "Recording", what: "Screen and camera recording, editable by an agent."),
        ToolItem(name: "Riverside", group: "Recording", what: "Podcasts with a separate camera and mic per person."),
        ToolItem(name: "Descript", group: "Recording", what: "Edit video by editing the transcript."),
        ToolItem(name: "ElevenLabs Scribe", group: "Transcripts", what: "Word times accurate enough to cut on."),
        ToolItem(name: "Whisper", group: "Transcripts", what: "Free, local transcripts. Good to read, too loose to cut on."),
        ToolItem(name: "Python + OpenCV", group: "Cutting", what: "Looks at frames: faces, framing, shots and colour."),
        ToolItem(name: "Premiere Pro", group: "Cutting", what: "Adobe's editor, driven by an agent through its MCP."),
        ToolItem(name: "HyperFrames", group: "Motion graphics", what: "Graphics written as HTML, rendered to video."),
        ToolItem(name: "Remotion", group: "Motion graphics", what: "Graphics written in React, rendered to video."),
        ToolItem(name: "Three.js", group: "3D", what: "3D in the browser, rendered from code."),
        ToolItem(name: "Blender", group: "3D", what: "Full 3D scenes built and animated from Python."),
        ToolItem(name: "FFmpeg", group: "Rendering", what: "The free tool under almost every agent edit."),
        ToolItem(name: "RunPod", group: "Rendering", what: "Rented GPUs for long renders."),
    ]
}

struct LearnView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Agentic video editing").font(V2.font(28, .semibold)).foregroundStyle(V2.ink).tracking(-0.4)
                    Text("AI video editing means you describe the edit in plain words and an agent does it. The agent picks the takes, makes the cuts, adds the music and exports the file. You never touch a timeline.")
                        .font(V2.font(14, .regular)).foregroundStyle(V2.ink2).lineSpacing(3)
                }
                Text("Levels").font(V2.font(15, .semibold)).foregroundStyle(V2.ink).padding(.top, 6)
                VStack(spacing: 10) {
                    ForEach(Array(Lesson.all.enumerated()), id: \.element.id) { i, l in
                        NavigationLink(value: l) {
                            HStack(alignment: .top, spacing: 14) {
                                Text("\(i + 1)").font(V2.mono(22)).foregroundStyle(V2.ink).frame(width: 22)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(l.title).font(V2.font(14, .medium)).foregroundStyle(V2.ink)
                                    Text(l.blurb).font(V2.font(12)).foregroundStyle(V2.ink2)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(V2.ink3)
                                    .padding(.top, 4)
                            }
                            .padding(14)
                            .tile()
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("Tools").font(V2.font(15, .semibold)).foregroundStyle(V2.ink).padding(.top, 10)
                let groups = Dictionary(grouping: ToolItem.all, by: \.group)
                let order = ToolItem.all.map(\.group).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                ForEach(order, id: \.self) { g in
                    Tile(title: g) {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(groups[g] ?? []) { t in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.name).font(V2.font(14, .medium)).foregroundStyle(V2.ink)
                                    Text(t.what).font(V2.font(13, .regular)).foregroundStyle(V2.ink2)
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
            .padding(.bottom, 30)
        }
        .background(V2.page.ignoresSafeArea())
        .navigationTitle("Learn")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: Lesson.self) { LessonView(lesson: $0) }
    }
}

struct LessonView: View {
    let lesson: Lesson
    @State private var copied = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(lesson.title).font(V2.font(28, .semibold)).foregroundStyle(V2.ink).tracking(-0.4)
                Text(lesson.blurb).font(V2.font(14)).foregroundStyle(V2.ink2)
                Tile(title: "Practise it") {
                    Text(lesson.task).font(V2.font(14, .regular)).foregroundStyle(V2.ink).lineSpacing(3)
                    Text("Every attempt is saved as a version in your account.").font(V2.font(12)).foregroundStyle(V2.ink2)
                    Button {
                        UIPasteboard.general.string = lesson.prompt
                        withAnimation { copied = true }
                    } label: { Label(copied ? "Copied" : "Copy the prompt", systemImage: copied ? "checkmark" : "doc.on.doc") }
                        .buttonStyle(V2Button(kind: .primary))
                }
            }
            .padding(16)
        }
        .background(V2.page.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }
}
