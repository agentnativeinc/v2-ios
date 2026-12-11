import SwiftUI
import Observation

// The shapes here follow agentnativeinc/v2: every saved version has the prompt(s) that made it,
// timed changes in editor lanes (text, captions, graphics, video, voice, music, sfx), cuts with the
// seconds they removed, whole-video changes, and timed comments (with an ink drawing) that the agent
// marks "Done in vN" when it fixes them.

struct Person: Identifiable, Hashable {
    let id: String
    let name: String
    let email: String
    let hue: Color
    var username: String = ""
    /// A flat colour standing in for a profile photo (nil = neutral up3 disc).
    var photo: Color? = nil
    var followers: Int = 0
    var following: Int = 0
    var joined: Date = Date().addingTimeInterval(-40 * 86400)

    var initials: String {
        name.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined()
    }
    var first: String { name.split(separator: " ").first.map(String.init) ?? name }

    static let riley = Person(id: "riley", name: "Riley Brown", email: "riley@v2.video", hue: .clear, username: "rileybrown",
                              photo: Color(hex: 0xC9B48A), followers: 1_284, following: 37, joined: Date().addingTimeInterval(-41 * 86400))
    static let shrey = Person(id: "shrey", name: "Shreyansh", email: "shrey@agentnative.com", hue: .clear, username: "shreyansh",
                              photo: Color(hex: 0x9FB3C8), followers: 412, following: 58)
    static let ansh = Person(id: "ansh", name: "Ansh Nanda", email: "ansh@agentnative.com", hue: .clear, username: "ansh", followers: 96, following: 40)
    static let maya = Person(id: "maya", name: "Maya Ortiz", email: "maya@clientco.com", hue: .clear, username: "maya")
    static let doug = Person(id: "doug", name: "Doug Stamper", email: "doug@example.com", hue: .clear, username: "doug-stamper",
                             photo: Color(hex: 0xB7A99A), followers: 203, following: 12)
    static let kevin = Person(id: "kevin", name: "6'7 Kevin", email: "kevin@example.com", hue: .clear, username: "67kevin", followers: 88, following: 9)
    static let agent = Person(id: "agent", name: "Claude Code", email: "agent", hue: .clear)
}

enum Role: String { case owner = "Owner", collaborator = "Collaborator", client = "Client" }

struct Member: Identifiable {
    var person: Person
    var role: Role
    var id: String { person.id }
}

struct Stroke: Identifiable, Hashable {
    var id = UUID()
    /// Points normalized to the video frame (0...1).
    var points: [CGPoint]
    var color: Color
}

struct Reply: Identifiable, Hashable {
    var id = UUID()
    var author: Person
    var text: String
    var createdAt: Date
}

@Observable
final class Comment: Identifiable {
    let id = UUID()
    var author: Person
    var at: Double
    var text: String
    var createdAt: Date
    /// "V4" when the agent fixed it in that version, "you" when marked done by hand, nil while open.
    var doneIn: String?
    var strokes: [Stroke]
    var replies: [Reply]

    init(_ author: Person, at: Double, _ text: String, ago: TimeInterval,
         doneIn: String? = nil, strokes: [Stroke] = [], replies: [Reply] = []) {
        self.author = author
        self.at = at
        self.text = text
        self.createdAt = Date().addingTimeInterval(-ago)
        self.doneIn = doneIn
        self.strokes = strokes
        self.replies = replies
    }

    var done: Bool { doneIn != nil }
}

/// v2's change lanes, laid out like an editor.
enum Lane: String, CaseIterable, Identifiable {
    case text, captions, graphics, video, voice, music, sfx, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .text: "Text"
        case .captions: "Captions"
        case .graphics: "Graphics"
        case .video: "Video"
        case .voice: "Voice"
        case .music: "Music"
        case .sfx: "SFX"
        case .other: "Changes"
        }
    }
    var icon: String {
        switch self {
        case .text: "textformat"
        case .captions: "captions.bubble"
        case .graphics: "square.on.circle"
        case .video: "video"
        case .voice: "waveform"
        case .music: "music.note"
        case .sfx: "speaker.wave.2"
        case .other: "plus"
        }
    }
    var color: Color {
        switch self {
        case .text: Color(hex: 0xF2D45C)
        case .captions: Color(hex: 0xE3B95B)
        case .graphics: Color(hex: 0x7AA2F7)
        case .video: Color(hex: 0xA78BFA)
        case .voice: Color(hex: 0x4FD58C)
        case .music: Color(hex: 0x4FC3D5)
        case .sfx: Color(hex: 0xF0883E)
        case .other: Color(hex: 0x8E919A)
        }
    }
    var isSound: Bool { self == .voice || self == .music || self == .sfx }
}

struct ChangeSpan: Identifiable {
    var id = UUID()
    var from: Double
    var to: Double
    var text: String
    var lane: Lane
    var retimed = false
    var src: String? = nil
}

struct CutMark: Identifiable {
    var id = UUID()
    var at: Double
    var removed: Double
    var text: String
}

/// One playable render of a version.
struct Render: Identifiable {
    var id = UUID()
    var url: URL
    var aspect: CGFloat
    var duration: Double
}

struct ProjectFile: Identifiable {
    var id = UUID()
    var path: String
    var size: Int64
    var status: String? = nil   // "A", "M", "D" as git shows them
    var note: String? = nil
    var preview: URL? = nil

    var icon: String {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "mp4", "mov", "mxf": return "film"
        case "mp3", "wav", "m4a": return "waveform"
        case "tsx", "ts", "js", "py", "swift", "html", "css": return "chevron.left.forwardslash.chevron.right"
        case "json": return "curlybraces"
        case "png", "jpg", "jpeg": return "photo"
        case "md", "txt": return "doc.text"
        default: return "doc"
        }
    }
}

@Observable
final class Version: Identifiable {
    let id = UUID()
    var n: Int
    var message: String
    var prompts: [String]
    var by: Person
    var savedAt: Date
    var render: Render?
    var spans: [ChangeSpan]
    var cuts: [CutMark]
    var whole: [String]
    var files: [ProjectFile]
    var comments: [Comment]
    /// The model the agent ran (the Asked card shows its mark).
    var model: String = "Claude Opus 5.5"
    var howMade: String? = nil
    var views: Int = 0
    var sentForReview: Bool
    var restoredFrom: Int?
    var mergedFrom: String?

    init(n: Int, message: String, prompts: [String] = [], by: Person = .riley, ago: TimeInterval, render: Render?,
         spans: [ChangeSpan] = [], cuts: [CutMark] = [], whole: [String] = [], files: [ProjectFile] = [],
         comments: [Comment] = [], sentForReview: Bool = false, restoredFrom: Int? = nil, mergedFrom: String? = nil) {
        self.n = n
        self.message = message
        self.prompts = prompts.isEmpty ? [message] : prompts
        self.by = by
        self.savedAt = Date().addingTimeInterval(-ago)
        self.render = render
        self.spans = spans
        self.cuts = cuts
        self.whole = whole
        self.files = files
        self.comments = comments
        self.sentForReview = sentForReview
        self.restoredFrom = restoredFrom
        self.mergedFrom = mergedFrom
    }

    var label: String { "V\(n)" }
    var open: [Comment] { comments.filter { !$0.done }.sorted { $0.at < $1.at } }
    var changeCount: Int { spans.count + cuts.count + whole.count }
    var cutTotal: Double { cuts.reduce(0) { $0 + $1.removed } }
}

struct Branch: Identifiable {
    enum State { case proposed, inProgress, needsSync, merged }
    var id = UUID()
    var name: String
    var by: Person
    var fromN: Int
    var saves: Int
    var proposed: Bool
    var lastPrompt: String
    var updatedAt: Date
    var state: State = .inProgress
    /// The main version this would become when merged.
    var wouldBe: Int? = nil
}

enum Access: String, CaseIterable { case `private` = "Private", `public` = "Public" }

@Observable
final class VideoProject: Identifiable {
    let id = UUID()
    var slug: String
    var title: String
    var owner: Person
    var people: [Member]
    var visibility: Access
    var folder: String?
    var versions: [Version]
    var branches: [Branch]
    var startingFiles: [ProjectFile]
    var startNote: String
    var views: Int
    var updatedAt: Date
    var stars: Int = 0
    var starred = false
    var forks: Int = 0
    var forkOf: String? = nil
    var readme: String = ""
    var featured = false

    init(slug: String, title: String, owner: Person = .riley, people: [Member] = [], visibility: Access,
         folder: String? = nil, versions: [Version], branches: [Branch] = [], startingFiles: [ProjectFile] = [],
         startNote: String = "", views: Int = 0, ago: TimeInterval) {
        self.slug = slug
        self.title = title
        self.owner = owner
        self.people = people
        self.visibility = visibility
        self.folder = folder
        self.versions = versions
        self.branches = branches
        self.startingFiles = startingFiles
        self.startNote = startNote
        self.views = views
        self.updatedAt = Date().addingTimeInterval(-ago)
    }

    var latest: Version? { versions.max { $0.n < $1.n } }
    /// Portrait videos are Shorts, like the web's 9:16 grid.
    var isShort: Bool { (latest?.render?.aspect ?? 16 / 9) < 1 }
    var duration: Double? { latest?.render?.duration }
    var poster: URL? { latest?.render?.url ?? startingFiles.first?.preview }
    func version(_ n: Int) -> Version? { versions.first { $0.n == n } }
    var openCount: Int { versions.reduce(0) { $0 + $1.open.count } }
    var commentCount: Int { versions.reduce(0) { $0 + $1.comments.count } }
}

struct VideoRoute: Hashable {
    let videoID: UUID
    var n: Int? = nil
    var commentID: UUID? = nil
}
