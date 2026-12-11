import SwiftUI
import Observation

@Observable
final class Store {
    var me: Person = .riley
    var videos: [VideoProject]
    var seen: Set<UUID> = []
    /// People I follow, by id.
    var following: Set<String> = ["shrey", "doug", "kevin"]
    var trashCount = 3
    /// Versions saved per day for the last 52 weeks (oldest first), for the streak calendar.
    let saves: [Int] = Seed.saves()

    init() {
        videos = Seed.videos()
    }

    var mine: [VideoProject] { videos.filter { $0.owner == me }.sorted { $0.updatedAt > $1.updatedAt } }
    var shared: [VideoProject] { videos.filter { $0.owner != me && $0.people.contains { $0.person == me } } }
    var followingFeed: [VideoProject] {
        videos.filter { $0.owner != me && following.contains($0.owner.id) && $0.visibility == .public }
            .sorted { $0.updatedAt > $1.updatedAt }
    }
    var starred: [VideoProject] { videos.filter { $0.starred } }
    func videos(by p: Person) -> [VideoProject] { videos.filter { $0.owner == p }.sorted { $0.updatedAt > $1.updatedAt } }

    var streak: Int {
        var n = 0
        for c in saves.reversed() { if c > 0 { n += 1 } else { break } }
        return n
    }
    var longest: Int {
        var best = 0, run = 0
        for c in saves { run = c > 0 ? run + 1 : 0; best = max(best, run) }
        return best
    }
    var savedThisYear: Int { saves.reduce(0, +) }

    func toggleFollow(_ p: Person) {
        if following.contains(p.id) { following.remove(p.id) } else { following.insert(p.id) }
    }

    func video(_ id: UUID) -> VideoProject? { videos.first { $0.id == id } }

    struct Activity: Identifiable {
        let video: VideoProject
        let version: Version
        let comment: Comment
        var id: UUID { comment.id }
    }

    var activity: [Activity] {
        videos.flatMap { v in
            v.versions.flatMap { ver in
                ver.comments.filter { $0.author != me }.map { Activity(video: v, version: ver, comment: $0) }
            }
        }
        .sorted { $0.comment.createdAt > $1.comment.createdAt }
    }

    var unread: Int { activity.filter { !seen.contains($0.id) }.count }

    /// A new video with the upload as V1, or the upload as the next version of an existing one.
    @discardableResult
    func upload(_ up: PendingUpload, title: String, message: String, into existing: VideoProject?, visibility: Access) -> VideoRoute {
        let render = Render(url: up.url, aspect: up.aspect, duration: up.duration)
        let file = ProjectFile(path: "renders/\(up.url.lastPathComponent)", size: up.size, status: "A")
        if let v = existing {
            let n = (v.latest?.n ?? 0) + 1
            let ver = Version(n: n, message: message.isEmpty ? "Uploaded from iPhone" : message, by: me, ago: 0,
                              render: render, whole: ["New render uploaded from iPhone"], files: [file])
            v.versions.append(ver)
            v.updatedAt = Date()
            return VideoRoute(videoID: v.id, n: n)
        }
        let slug = title.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
        let ver = Version(n: 1, message: message.isEmpty ? "First upload" : message, by: me, ago: 0, render: render,
                          spans: [ChangeSpan(from: 0, to: max(up.duration, 0.1), text: "Uploaded render", lane: .video)],
                          files: [file])
        let v = VideoProject(slug: slug, title: title.isEmpty ? "Untitled video" : title,
                             people: [Member(person: me, role: .owner)], visibility: visibility,
                             versions: [ver], ago: 0)
        videos.insert(v, at: 0)
        return VideoRoute(videoID: v.id, n: 1)
    }
}

struct PendingUpload: Identifiable {
    let id = UUID()
    let url: URL
    let aspect: CGFloat
    let duration: Double
    let size: Int64
}

// MARK: - Seed

enum Media {
    static func url(_ name: String) -> URL {
        Bundle.main.url(forResource: name, withExtension: "mp4")
            ?? Bundle.main.url(forResource: name, withExtension: "mp4", subdirectory: "Media")
            ?? URL(fileURLWithPath: "/dev/null")
    }
}

enum Ink {
    static func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, color: Color = V2.accent) -> Stroke {
        let pts = (0...44).map { i -> CGPoint in
            let a = Double(i) / 40 * 2 * .pi - 0.4
            return CGPoint(x: cx + r * cos(a) * 1.0, y: cy + r * sin(a) * 1.7)
        }
        return Stroke(points: pts, color: color)
    }

    static func arrow(from a: CGPoint, to b: CGPoint, color: Color = V2.danger) -> [Stroke] {
        let dx = b.x - a.x, dy = b.y - a.y
        let len = max(0.001, sqrt(dx * dx + dy * dy))
        let ux = dx / len, uy = dy / len
        let head: CGFloat = 0.05
        let l = CGPoint(x: b.x - head * (ux + uy * 0.6), y: b.y - head * (uy - ux * 0.6) * 1.7)
        let r = CGPoint(x: b.x - head * (ux - uy * 0.6), y: b.y - head * (uy + ux * 0.6) * 1.7)
        return [Stroke(points: [a, b], color: color), Stroke(points: [l, b, r], color: color)]
    }
}

enum Seed {
    static let h: TimeInterval = 3600
    static let d: TimeInterval = 86400

    static func videos() -> [VideoProject] {
        [nineWays(), morningBuild(), footage(), codexShort(), collab(), jeep(), graphene(), iraIntro()]
    }

    /// A deterministic year of saves: quiet for months, then a 41-day streak, like Riley's.
    static func saves() -> [Int] {
        var out: [Int] = []
        var x: UInt32 = 7
        for i in 0..<364 {
            x = x &* 1_103_515_245 &+ 12345
            let r = Int((x >> 16) % 100)
            if i < 300 { out.append(r < 4 ? 1 : 0) }
            else if i < 323 { out.append(r < 55 ? 1 + r % 3 : 0) }
            else { out.append(1 + r % 9) }
        }
        return out
    }

    static func codexShort() -> VideoProject {
        let r = Render(url: Media.url("the_morning_build_nov_13_v2"), aspect: 9 / 16, duration: 59.4)
        let v1 = Version(n: 1, message: "Codex vs Claude Code in 60 seconds", by: .riley, ago: 4 * d, render: r,
                         spans: [ChangeSpan(from: 0, to: 59.4, text: "Talking head, vertical, captions on", lane: .video)])
        v1.views = 5_210
        let p = VideoProject(slug: "codex-vs-claude-code", title: "Codex vs Claude Code in 60 seconds",
                             people: [Member(person: .riley, role: .owner)], visibility: .public, folder: "Shorts",
                             versions: [v1], views: 5_210, ago: 4 * d)
        p.stars = 31
        return p
    }

    static func collab() -> VideoProject {
        let r = Render(url: Media.url("intro_v2"), aspect: 16 / 9, duration: 33.63)
        var vs: [Version] = []
        for n in 1...9 {
            let v = Version(n: n, message: n == 9 ? "from light-mode" : "pass \(n)", by: .shrey, ago: Double(10 - n) * d, render: r,
                            spans: [ChangeSpan(from: 2, to: 6, text: "Light-mode title card", lane: .graphics)])
            vs.append(v)
        }
        let p = VideoProject(slug: "collab-launch-video", title: "collab-launch-video", owner: .shrey,
                             people: [Member(person: .shrey, role: .owner), Member(person: .riley, role: .collaborator)],
                             visibility: .public, versions: vs, views: 10, ago: 3 * d)
        p.stars = 1; p.forks = 2
        p.readme = "Launch video for collaborators and branches on v2.video. Light mode throughout."
        return p
    }

    static func jeep() -> VideoProject {
        let r = Render(url: Media.url("intro_v1"), aspect: 16 / 9, duration: 34.23)
        let v = Version(n: 4, message: "Final grade and music", by: .doug, ago: 2 * d, render: r)
        let p = VideoProject(slug: "jeep", title: "I gave Claude the keys to my 32-year-old Jeep", owner: .doug,
                             people: [Member(person: .doug, role: .owner)], visibility: .public, versions: [v], views: 14, ago: 2 * d)
        p.stars = 6
        return p
    }

    static func graphene() -> VideoProject {
        let r = Render(url: Media.url("intro_v3"), aspect: 16 / 9, duration: 33.63)
        let v = Version(n: 2, message: "Tighter chapters", by: .kevin, ago: 5 * d, render: r)
        return VideoProject(slug: "graphene-doc", title: "graphene-doc", owner: .kevin,
                            people: [Member(person: .kevin, role: .owner)], visibility: .public, versions: [v], views: 9, ago: 5 * d)
    }

    static func iraIntro() -> VideoProject {
        let r = Render(url: Media.url("the_morning_build_nov_13_v1"), aspect: 9 / 16, duration: 59.4)
        let v = Version(n: 3, message: "Captions bigger", by: .shrey, ago: 6 * d, render: r)
        return VideoProject(slug: "ira-intro", title: "Ira intro", owner: .shrey,
                            people: [Member(person: .shrey, role: .owner)], visibility: .public, versions: [v], views: 9, ago: 6 * d)
    }

    static func nineWays() -> VideoProject {
        let r1 = Render(url: Media.url("intro_v1"), aspect: 16 / 9, duration: 34.23)
        let r2 = Render(url: Media.url("intro_v2"), aspect: 16 / 9, duration: 33.63)
        let r3 = Render(url: Media.url("intro_v3"), aspect: 16 / 9, duration: 33.63)

        let v1 = Version(
            n: 1, message: "First cut from the talking head and screen recordings",
            prompts: ["Make V1 from the starting files: talking head A-cam plus the Codex screen recordings. Hook first, tease the nine ways, end on the subscribe card."],
            ago: 6 * d, render: r1,
            spans: [
                ChangeSpan(from: 0, to: 34.2, text: "Talking head, A-cam", lane: .video, src: "assets/imported/A001_C0449.mp4"),
                ChangeSpan(from: 0.6, to: 4.4, text: "'9 Ways to Master AI Agents'", lane: .text),
                ChangeSpan(from: 0, to: 34.2, text: "Captions, Geist 64px, yellow highlight", lane: .captions),
                ChangeSpan(from: 0, to: 34.2, text: "Talking head VO", lane: .voice, src: "assets/imported/A001_C0449.wav"),
                ChangeSpan(from: 0, to: 34.2, text: "Chasing Horizons", lane: .music, src: "assets/imported/chasing-horizons.mp3"),
                ChangeSpan(from: 28.4, to: 34.2, text: "End card with subscribe", lane: .graphics),
            ],
            files: [
                ProjectFile(path: "src/Intro.tsx", size: 6_312, status: "A"),
                ProjectFile(path: "src/captions.ts", size: 2_104, status: "A"),
                ProjectFile(path: "assets/imported/A001_C0449.mp4", size: 1_214_000_000, status: "A"),
                ProjectFile(path: "assets/imported/chasing-horizons.mp3", size: 7_820_000, status: "A"),
            ],
            comments: [
                Comment(.shrey, at: 3.2, "Hook takes too long to land. Get to 'nine ways' in under two seconds.", ago: 5 * d, doneIn: "V2"),
                Comment(.ansh, at: 12.4, "Captions cover your mouth here, move them up.", ago: 5 * d, doneIn: "V2",
                        strokes: [Ink.circle(0.5, 0.78, 0.12)]),
                Comment(.riley, at: 19.6, "Dead air after 'compute', cut it.", ago: 5 * d, doneIn: "V2"),
            ])

        let v2 = Version(
            n: 2, message: "Tighter hook, captions up, dead air out",
            prompts: ["fix my comments", "Make the hook land in under two seconds"],
            ago: 3 * d, render: r2,
            spans: [
                ChangeSpan(from: 0.3, to: 2.4, text: "'Here are 9 ways to master AI agents'", lane: .text, retimed: true),
                ChangeSpan(from: 0, to: 33.6, text: "Captions moved up 180px", lane: .captions, retimed: true),
            ],
            cuts: [CutMark(at: 19.6, removed: 0.6, text: "dead air after 'compute'")],
            whole: ["Hook re-timed from 3.8s to 2.1s"],
            files: [
                ProjectFile(path: "src/Intro.tsx", size: 6_540, status: "M"),
                ProjectFile(path: "src/captions.ts", size: 2_188, status: "M"),
            ],
            comments: [
                Comment(.maya, at: 8.1, "Can we see the actual agents working here instead of just your face?", ago: 2 * d, doneIn: "V3"),
                Comment(.shrey, at: 15.0, "Music is fighting the VO.", ago: 2 * d, doneIn: "V3"),
            ],
            sentForReview: true)

        let v3 = Version(
            n: 3, message: "Codex b-roll, music ducked under voice",
            prompts: ["fix my comments", "Use the Codex terminal recording as b-roll from 0:07 to 0:12", "Duck the music −6 dB under the voice"],
            ago: 5 * h, render: r3,
            spans: [
                ChangeSpan(from: 7.0, to: 12.0, text: "B-roll: Codex terminal running three agents", lane: .video, src: "assets/imported/codex-terminal.mov"),
                ChangeSpan(from: 7.0, to: 7.5, text: "Whoosh into b-roll", lane: .sfx, src: "assets/generated/whoosh.wav"),
                ChangeSpan(from: 13.2, to: 16.6, text: "Lower third: Riley Brown, v2.video", lane: .graphics),
                ChangeSpan(from: 0, to: 33.6, text: "Music ducked −6 dB under voice", lane: .music, retimed: true, src: "assets/imported/chasing-horizons.mp3"),
            ],
            files: [
                ProjectFile(path: "src/Intro.tsx", size: 7_016, status: "M"),
                ProjectFile(path: "src/LowerThird.tsx", size: 1_880, status: "A"),
                ProjectFile(path: "assets/imported/codex-terminal.mov", size: 214_000_000, status: "A"),
                ProjectFile(path: "assets/generated/whoosh.wav", size: 412_000, status: "A"),
                ProjectFile(path: ".v2/commit.json", size: 1_402, status: "M"),
            ],
            comments: [
                Comment(.shrey, at: 1.2, "Hook is so much better. Keep this exactly.", ago: 4 * h,
                        replies: [Reply(author: .riley, text: "Agent nailed it on the first try", createdAt: Date().addingTimeInterval(-3.5 * h))]),
                Comment(.ansh, at: 9.4, "B-roll is too fast. Hold the terminal one more second.", ago: 3 * h,
                        strokes: [Ink.circle(0.52, 0.5, 0.2, color: V2.accent)]),
                Comment(.maya, at: 14.6, "Lower third overlaps your face, move it left.", ago: 2 * h,
                        strokes: Ink.arrow(from: CGPoint(x: 0.62, y: 0.8), to: CGPoint(x: 0.25, y: 0.8))),
                Comment(.riley, at: 30.5, "End card should say v2.video, not the old URL.", ago: 40 * 60),
            ],
            sentForReview: true)

        return VideoProject(
            slug: "9-ways-intro", title: "9 Ways to Master AI Agents — Intro",
            people: [Member(person: .riley, role: .owner), Member(person: .shrey, role: .collaborator),
                     Member(person: .ansh, role: .collaborator), Member(person: .maya, role: .client)],
            visibility: .private, folder: "YouTube",
            versions: [v1, v2, v3],
            branches: [
                Branch(name: "punchier-outro", by: .shrey, fromN: 3, saves: 2, proposed: true,
                       lastPrompt: "Cut the outro to 3 seconds and land on the logo", updatedAt: Date().addingTimeInterval(-1 * h)),
                Branch(name: "alt-music", by: .ansh, fromN: 2, saves: 1, proposed: false,
                       lastPrompt: "Try a lo-fi bed instead of Chasing Horizons", updatedAt: Date().addingTimeInterval(-2 * d)),
            ],
            views: 184, ago: 40 * 60)
        .with {
            $0.stars = 12; $0.forks = 1; $0.featured = true
            $0.readme = "Intro for the 9 Ways to Master AI Agents YouTube video. Hook in under two seconds, Codex b-roll, end card with the v2.video URL."
            v3.howMade = "Claude Code cut the A-cam talking head with FFmpeg from Scribe word times. Captions and the lower third are Remotion components; music is Chasing Horizons ducked under the voice."
            v2.model = "GPT-5.5 Codex"
            $0.branches[0].state = .proposed; $0.branches[0].wouldBe = 4
            $0.branches[1].state = .needsSync
            $0.branches.append(Branch(name: "captions-v2", by: .ansh, fromN: 1, saves: 3, proposed: true,
                                      lastPrompt: "Bigger captions with a butter highlight", updatedAt: Date().addingTimeInterval(-4 * d),
                                      state: .merged, wouldBe: 2))
        }
    }

    static func morningBuild() -> VideoProject {
        let r1 = Render(url: Media.url("the_morning_build_nov_13_v1"), aspect: 9 / 16, duration: 59.4)
        let r2 = Render(url: Media.url("the_morning_build_nov_13_v2"), aspect: 9 / 16, duration: 59.4)
        let v1 = Version(
            n: 1, message: "First cut of the Nov 13 Morning Build",
            prompts: ["Cut today's Morning Build into a vertical under 60 seconds. Captions on, punch in on every new story."],
            ago: 27 * d, render: r1,
            spans: [
                ChangeSpan(from: 0, to: 59.4, text: "Talking head, vertical", lane: .video, src: "assets/imported/C0512.mp4"),
                ChangeSpan(from: 0, to: 59.4, text: "Captions", lane: .captions),
                ChangeSpan(from: 0, to: 2.5, text: "'The Morning Build'", lane: .text),
            ],
            comments: [
                Comment(.ansh, at: 5.5, "Punch-in is too aggressive, feels jumpy.", ago: 26 * d, doneIn: "V2"),
            ])
        let v2 = Version(
            n: 2, message: "Softer punch-ins, bigger captions",
            prompts: ["fix my comments", "Make captions 20% bigger"],
            ago: 26 * d, render: r2,
            spans: [
                ChangeSpan(from: 0, to: 59.4, text: "Captions 20% bigger", lane: .captions, retimed: true),
                ChangeSpan(from: 4.8, to: 6.2, text: "Punch-in eased, 108% → 104%", lane: .video, retimed: true),
            ],
            cuts: [CutMark(at: 41.0, removed: 1.2, text: "repeat of 'and that's the build'")],
            comments: [
                Comment(.shrey, at: 22.3, "This story is the strongest, open on it tomorrow.", ago: 25 * d),
            ])
        return VideoProject(
            slug: "morning-build-nov-13", title: "The Morning Build — Nov 13",
            people: [Member(person: .riley, role: .owner), Member(person: .ansh, role: .collaborator)],
            visibility: .public, folder: "Shorts", versions: [v1, v2], views: 2_431, ago: 26 * d)
            .with { $0.stars = 48; $0.readme = "Daily vertical. Under 60 seconds, captions on, punch in on every new story." }
    }

    static func footage() -> VideoProject {
        VideoProject(
            slug: "dec-9-footage", title: "Dec 9 footage",
            people: [Member(person: .riley, role: .owner)],
            visibility: .private, versions: [],
            startingFiles: [
                ProjectFile(path: "C0601.MP4", size: 2_140_000_000, note: "Main take, ignore the first 40s", preview: Media.url("intro_v1")),
                ProjectFile(path: "C0602.MP4", size: 1_380_000_000, note: "B-roll of the desk setup", preview: Media.url("the_morning_build_nov_13_v1")),
                ProjectFile(path: "C0603.MP4", size: 960_000_000, preview: Media.url("intro_v3")),
            ],
            startNote: "Talking-head intro for the Codex video. Second take of the hook is best.",
            ago: 20 * h)
    }
}

extension VideoProject {
    @discardableResult
    func with(_ f: (VideoProject) -> Void) -> VideoProject { f(self); return self }
}
