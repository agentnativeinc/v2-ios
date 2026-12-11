import SwiftUI
import UIKit
import AVFoundation

// MARK: - What changed (web: the "Asked" card, then a spine of changes)

struct ChangesPanel: View {
    let p: Playback
    let version: Version
    var onCompare: (() -> Void)? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Asked").font(V2.font(12, .medium)).foregroundStyle(V2.ink2)
                        Spacer()
                        Text(version.model).font(V2.mono(11)).foregroundStyle(V2.ink2)
                    }
                    ForEach(version.prompts.indices, id: \.self) { i in
                        Text(version.prompts[i])
                            .font(V2.font(15, .medium))
                            .foregroundStyle(V2.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 6) {
                        Text("\(version.by.first) · \(shortDate(version.savedAt))")
                        if let r = version.restoredFrom { KeyCap(text: "Restored V\(r)", mono: false, small: true) }
                        if let m = version.mergedFrom { KeyCap(text: "Merged \(m)", mono: false, small: true) }
                    }
                    .font(V2.font(12, .regular))
                    .foregroundStyle(V2.ink2)
                }
                .padding(14)
                .tile()

                if version.changeCount == 0 {
                    EmptyLine(text: version.n == 1 ? "Version 1 is the first version, so everything in it is new." : "No changes logged.")
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(version.spans.sorted { $0.from < $1.from }) { s in
                            spine(at: s.from, label: clock(s.from), kind: s.lane.label, text: s.text)
                        }
                        ForEach(version.cuts) { c in
                            spine(at: c.at, label: clock(c.at), kind: "Cut", text: "\(String(format: "%.1f", c.removed)) s removed: \(c.text)")
                        }
                        ForEach(version.whole, id: \.self) { w in
                            spine(at: nil, label: "Whole video", kind: nil, text: w)
                        }
                    }
                    .padding(.vertical, 6)
                    .tile()
                }

                if let onCompare {
                    Button(action: onCompare) {
                        Label("Compare with Version \(version.n - 1)", systemImage: "square.split.2x1")
                    }
                    .buttonStyle(V2Button(full: true))
                }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
    }

    private func spine(at: Double?, label: String, kind: String?, text: String) -> some View {
        Button {
            if let at { p.pause(); p.seek(at) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 0) {
                    Circle().fill(V2.ink2).frame(width: 6, height: 6).padding(.top, 6)
                    Rectangle().fill(V2.line).frame(width: 1).frame(maxHeight: .infinity)
                }
                .frame(width: 8)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(label).font(at == nil ? V2.font(12, .medium) : V2.mono(12, .medium))
                            .foregroundStyle(at == nil ? V2.ink2 : V2.butter)
                        if let kind { Text(kind).font(V2.font(12, .regular)).foregroundStyle(V2.ink3) }
                    }
                    Text(text).font(V2.font(14, .regular)).foregroundStyle(V2.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, 12)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// What a version changed, laid out like an editor: a lane per kind, a block per change, following the video.
struct LanesView: View {
    let p: Playback
    let version: Version

    var body: some View {
        let lanes = Lane.allCases.filter { l in version.spans.contains { $0.lane == l } }
        let d = max(p.duration > 0 ? p.duration : (version.render?.duration ?? 1), 0.01)
        let live = version.spans.filter { p.time >= $0.from && p.time < $0.to }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "Timeline")
                Spacer()
                Text(stamp(p.time)).font(V2.mono(11)).foregroundStyle(V2.muted)
            }
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    Color.clear.frame(height: 14)
                    ForEach(lanes) { l in
                        HStack(spacing: 5) {
                            Image(systemName: l.icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(l.color)
                            Text(l.label).font(.system(size: 11, weight: .medium)).foregroundStyle(V2.muted)
                        }
                        .frame(height: 28)
                    }
                    if !version.cuts.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: "scissors").font(.system(size: 10, weight: .semibold)).foregroundStyle(V2.changeCut)
                            Text("Cuts").font(.system(size: 11, weight: .medium)).foregroundStyle(V2.muted)
                        }
                        .frame(height: 18)
                    }
                }
                .frame(width: 74, alignment: .leading)

                GeometryReader { geo in
                    let w = geo.size.width
                    let x: (Double) -> CGFloat = { CGFloat(min(max($0 / d, 0), 1)) * w }
                    ZStack(alignment: .topLeading) {
                        let step: Double = d > 120 ? 30 : d > 40 ? 10 : 5
                        ForEach(Array(stride(from: 0.0, through: d, by: step)), id: \.self) { t in
                            Text(clock(t)).font(V2.mono(9)).foregroundStyle(V2.muted)
                                .fixedSize()
                                .offset(x: min(x(t), w - 24))
                            Rectangle().fill(V2.lineSoft).frame(width: 1, height: geo.size.height - 14).offset(x: x(t), y: 14)
                        }
                        ForEach(Array(lanes.enumerated()), id: \.element) { i, l in
                            ForEach(version.spans.filter { $0.lane == l }) { s in
                                Button { p.pause(); p.seek(s.from) } label: {
                                    let on = p.time >= s.from && p.time < s.to
                                    Text(s.text)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(V2.text)
                                        .lineLimit(1)
                                        .padding(.horizontal, 5)
                                        .frame(width: max(6, x(s.to) - x(s.from)), height: 28, alignment: .leading)
                                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(l.color.opacity(on ? 0.38 : 0.2)))
                                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .strokeBorder(l.color.opacity(on ? 0.9 : 0.5), style: StrokeStyle(lineWidth: 1, dash: s.retimed ? [3, 2] : [])))
                                        .clipped()
                                }
                                .buttonStyle(.plain)
                                .offset(x: x(s.from), y: 14 + 6 + CGFloat(i) * 34)
                            }
                        }
                        ForEach(version.cuts) { c in
                            Image(systemName: "scissors")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(V2.changeCut)
                                .frame(width: 18, height: 18)
                                .background(V2.changeCut.opacity(0.16), in: Circle())
                                .offset(x: x(c.at) - 9, y: 14 + 6 + CGFloat(lanes.count) * 34)
                        }
                        Rectangle().fill(V2.accent).frame(width: 2, height: geo.size.height - 10)
                            .offset(x: x(p.time) - 1, y: 10)
                            .allowsHitTesting(false)
                    }
                    .contentShape(Rectangle())
                }
                .frame(height: 14 + 6 + CGFloat(lanes.count) * 34 + (version.cuts.isEmpty ? 0 : 24))
            }
            .padding(12)
            .box()

            if !live.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(live) { s in
                        HStack(spacing: 6) {
                            Circle().fill(s.lane.color).frame(width: 6, height: 6)
                            Text(s.text).font(.system(size: 12)).foregroundStyle(V2.text).lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }
}

// MARK: - Versions (v2's feed: every version, newest first) and branches

struct VersionsPanel: View {
    let video: VideoProject
    let current: Int
    var onOpen: (Int) -> Void
    var onCompare: (CompareTarget) -> Void
    var onMerge: (Branch) -> Void

    @State private var review: Branch?

    var body: some View {
        let versions = video.versions.sorted { $0.n > $1.n }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(versions) { v in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top, spacing: 12) {
                            Button { onOpen(v.n) } label: {
                                Color.clear
                                    .frame(width: 112, height: 64)
                                    .overlay(PosterView(url: v.render?.url, at: 3))
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .ring(V2.lineSoft, radius: 8)
                                    .overlay(alignment: .bottomTrailing) {
                                        if let d = v.render?.duration {
                                            Text(clock(d)).font(V2.mono(10, .semibold)).foregroundStyle(.white)
                                                .padding(.horizontal, 4).padding(.vertical, 1)
                                                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
                                                .padding(4)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(v.label).font(V2.mono(13, .bold))
                                    if v.n == video.latest?.n { Tag(text: "Latest", color: V2.accent) }
                                    if v.n == current { Tag(text: "Watching", icon: "eye") }
                                }
                                Text(v.restoredFrom.map { "Restored V\($0)" } ?? v.message)
                                    .font(.system(size: 14, weight: .semibold))
                                    .lineLimit(2)
                                Text("saved \(ago(v.savedAt)) ago by \(v.by.first)")
                                    .font(.system(size: 12)).foregroundStyle(V2.muted)
                            }
                            Spacer(minLength: 0)
                        }
                        HStack(spacing: 6) {
                            if v.changeCount > 0 { Tag(text: "\(v.changeCount) change\(v.changeCount == 1 ? "" : "s")", color: V2.changed) }
                            if !v.cuts.isEmpty { Tag(text: "\(String(format: "%.1f", v.cutTotal)) s cut", icon: "scissors", color: V2.changeCut) }
                            if v.sentForReview { Tag(text: "Sent for review", icon: "paperplane") }
                        }
                        HStack(spacing: 8) {
                            Button { onOpen(v.n) } label: {
                                Text(v.open.isEmpty ? "Comment mode" : "Comment mode · \(v.open.count) open")
                            }
                            .buttonStyle(V2Button(kind: v.open.isEmpty && v.n != video.latest?.n ? .normal : .primary))
                            if v.n > 1 {
                                Menu {
                                    ForEach(versions.filter { $0.n < v.n }) { o in
                                        Button("\(o.label)  \(o.message)") { onCompare(CompareTarget(newer: v.n, older: o.n)) }
                                    }
                                } label: {
                                    Text("Compare with…")
                                }
                                .buttonStyle(V2Button())
                            }
                        }
                    }
                    .padding(12)
                    .box()
                }

                if !video.branches.isEmpty {
                    SectionLabel(text: "Branches").padding(.top, 8)
                    ForEach(video.branches) { b in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.triangle.branch").foregroundStyle(V2.muted)
                                Text(b.name).font(V2.mono(13, .semibold))
                                if b.proposed { Tag(text: "Proposed", color: V2.success) }
                                Spacer()
                                Avatar(person: b.by, size: 20)
                            }
                            Text("\"\(b.lastPrompt)\"").font(.system(size: 13)).foregroundStyle(V2.text)
                            Text("\(b.by.first) · from main's V\(b.fromN) · \(b.saves) save\(b.saves == 1 ? "" : "s") · \(ago(b.updatedAt)) ago")
                                .font(.system(size: 12)).foregroundStyle(V2.muted)
                            if b.proposed {
                                Button("Review merge") { review = b }.buttonStyle(V2Button(kind: .primary))
                            }
                        }
                        .padding(12)
                        .box()
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
        .sheet(item: $review) { b in
            MergeSheet(video: video, branch: b) {
                review = nil
                onMerge(b)
            }
            .presentationDetents([.medium])
            .presentationBackground(V2.bg)
        }
    }
}

struct MergeSheet: View {
    let video: VideoProject
    let branch: Branch
    var onMerge: () -> Void

    var body: some View {
        let next = (video.latest?.n ?? 0) + 1
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "arrow.triangle.merge").foregroundStyle(V2.success)
                Text("Merge \(branch.name)").font(.system(size: 18, weight: .bold))
            }
            Text("\(branch.by.name) proposed this branch. Merging makes its newest version main's V\(next) and closes the branch.")
                .font(.system(size: 14)).foregroundStyle(V2.muted)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(1...max(1, branch.saves), id: \.self) { i in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(branch.name) v\(i)").font(V2.mono(12, .semibold)).foregroundStyle(V2.accent)
                        Text(i == branch.saves ? branch.lastPrompt : "Trim the outro music tail")
                            .font(.system(size: 13))
                    }
                }
                Text("M src/Outro.tsx").font(V2.mono(12)).foregroundStyle(V2.changed)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .box()
            Spacer()
            Button("Merge into main as V\(next)", action: onMerge)
                .buttonStyle(V2Button(kind: .primary, full: true))
        }
        .padding(20)
        .background(V2.bg)
    }
}

// MARK: - People

struct PeoplePanel: View {
    let video: VideoProject
    let version: Version
    var onReview: () -> Void
    var onAdd: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(video.people) { m in
                        HStack(spacing: 10) {
                            Avatar(person: m.person, size: 32)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(m.person.name).font(.system(size: 14, weight: .semibold))
                                Text(m.person.email).font(.system(size: 12)).foregroundStyle(V2.muted)
                            }
                            Spacer()
                            Tag(text: m.role.rawValue, color: m.role == .owner ? V2.accent : (m.role == .client ? V2.changed : V2.muted))
                        }
                        .padding(.vertical, 10)
                        if m.id != video.people.last?.id { Rectangle().fill(V2.lineSoft).frame(height: 1) }
                    }
                }
                .padding(.horizontal, 12)
                .box()

                Button(action: onAdd) { Label("Add a collaborator or client", systemImage: "person.badge.plus") }
                    .buttonStyle(V2Button(full: true))

                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: "Review")
                    Text("Clients see only versions sent for review. Collaborators see every version and can push branches.")
                        .font(.system(size: 13)).foregroundStyle(V2.muted)
                    let sent = video.versions.filter { $0.sentForReview }.map(\.label)
                    Text(sent.isEmpty ? "Nothing sent for review yet." : "Sent for review: \(sent.joined(separator: ", "))")
                        .font(.system(size: 13, weight: .medium))
                    Button(action: onReview) {
                        Label(version.sentForReview ? "\(version.label) is sent for review" : "Send \(version.label) for review", systemImage: "paperplane")
                    }
                    .buttonStyle(V2Button(kind: version.sentForReview ? .normal : .primary, full: true))
                    .disabled(version.sentForReview)
                }
                .padding(12)
                .box()

                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: "Access")
                    V2Segmented(options: Access.allCases,
                                selection: Binding(get: { video.visibility }, set: { video.visibility = $0 })) { $0.rawValue }
                    Text(video.visibility == .public ? "Anyone with the link can watch it." : "Only you and the people you added can watch it.")
                        .font(.system(size: 12)).foregroundStyle(V2.muted)
                }
                .padding(12)
                .box()
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
    }
}

struct AddPersonSheet: View {
    let video: VideoProject
    var onDone: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var role: Role = .collaborator

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a person").font(.system(size: 18, weight: .bold))
            TextField("name@example.com", text: $email)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(12)
                .background(V2.pit, in: RoundedRectangle(cornerRadius: V2.r))
                .ring(V2.lineSoft, radius: V2.r)
            V2Segmented(options: [Role.collaborator, Role.client], selection: $role) { $0 == .client ? "Client" : "Collaborator" }
            Text(role == .client ? "Clients see only versions sent for review, and can comment on them." : "Collaborators see every version, comment, and push branches with their own agent.")
                .font(.system(size: 13)).foregroundStyle(V2.muted)
            Spacer()
            Button("Add and email them a link") {
                let name = email.split(separator: "@").first.map { String($0).capitalized } ?? email
                video.people.append(Member(person: Person(id: email, name: name, email: email, hue: Color(hex: 0xA78BFA)), role: role))
                onDone("added \(email) as a \(role.rawValue.lowercased())")
                dismiss()
            }
            .buttonStyle(V2Button(kind: .primary, full: true))
            .disabled(!email.contains("@"))
        }
        .padding(20)
        .background(V2.bg)
    }
}

// MARK: - Files

struct FilesPanel: View {
    let video: VideoProject
    let version: Version
    var onCopy: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(version.files) { f in
                        HStack(spacing: 10) {
                            Text(f.status ?? " ")
                                .font(V2.mono(12, .bold))
                                .foregroundStyle(f.status == "A" ? V2.changeNew : f.status == "D" ? V2.changeCut : V2.changed)
                                .frame(width: 14)
                            Image(systemName: f.icon).font(.system(size: 13)).foregroundStyle(V2.muted).frame(width: 20)
                            Text(f.path).font(V2.mono(12)).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 6)
                            Text(bytes(f.size)).font(V2.mono(11)).foregroundStyle(V2.muted)
                        }
                        .padding(.vertical, 11)
                        if f.id != version.files.last?.id { Rectangle().fill(V2.lineSoft).frame(height: 1) }
                    }
                    if version.files.isEmpty {
                        Text("No files changed in \(version.label).").font(.system(size: 13)).foregroundStyle(V2.muted).padding(.vertical, 14)
                    }
                }
                .padding(.horizontal, 12)
                .box()

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(text: "With your agent")
                    command("v2 clone \(video.owner.id)/\(video.slug)", "Download every version")
                    command("v2 restore v\(version.n)", "Bring back \(version.label) exactly")
                    command("v2 diff", "Watch, compare and comment on your Mac")
                }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
    }

    private func command(_ cmd: String, _ hint: String) -> some View {
        Button {
            UIPasteboard.general.string = cmd
            onCopy("Copied \(cmd)")
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(cmd).font(V2.mono(13, .medium)).foregroundStyle(V2.text)
                    Text(hint).font(.system(size: 12)).foregroundStyle(V2.muted)
                }
                Spacer()
                Image(systemName: "doc.on.doc").foregroundStyle(V2.muted)
            }
            .padding(12)
            .box(fill: V2.well)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Fix my comments

// MARK: - Starting files (before V1)

struct StartingFilesView: View {
    let video: VideoProject
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Starting files").font(.system(size: 13, weight: .medium)).foregroundStyle(V2.muted)
                    Text(video.title).font(.system(size: 26, weight: .bold)).tracking(-0.5)
                    Text("Raw footage before V1. Your agent makes V1 from these.")
                        .font(.system(size: 14)).foregroundStyle(V2.muted)
                }
                if !video.startNote.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionLabel(text: "Note for the agent")
                        Text(video.startNote).font(.system(size: 14))
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .box()
                }
                ForEach(video.startingFiles) { f in
                    HStack(spacing: 12) {
                        Color.clear.frame(width: 104, height: 60)
                            .overlay(PosterView(url: f.preview, at: 4))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .ring(V2.lineSoft, radius: 8)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(f.path).font(V2.mono(13, .semibold))
                            Text(bytes(f.size)).font(V2.mono(11)).foregroundStyle(V2.muted)
                            if let n = f.note { Text(n).font(.system(size: 12)).foregroundStyle(V2.text).lineLimit(2) }
                        }
                        Spacer(minLength: 0)
                    }
                }
                Button {
                    UIPasteboard.general.string = "Make V1 from the starting files of \(video.owner.id)/\(video.slug). Run `v2 clone \(video.owner.id)/\(video.slug)`, read the notes, cut V1, then `v2 save` and `v2 push`."
                    copied = true
                } label: {
                    Label(copied ? "Prompt copied, paste it to your agent" : "Make V1 with your agent", systemImage: copied ? "checkmark" : "sparkles")
                }
                .buttonStyle(V2Button(kind: .primary, full: true))
            }
            .padding(16)
        }
        .background(V2.bg)
        .navigationTitle("")
    }
}

// MARK: - About (facts, README, how it was made, made by, forks)

struct AboutPanel: View {
    let video: VideoProject
    let version: Version
    var onProfile: (Person) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    fact("Length", clock(version.render?.duration ?? 0))
                    fact("Frame", (version.render?.aspect ?? 1) < 1 ? "9:16" : "16:9")
                    fact("Size", bytes(version.files.reduce(0) { $0 + $1.size }))
                    fact("Files", "\(version.files.count)")
                }
                HStack(spacing: 8) {
                    fact("Views", countLabel(video.views, "view").components(separatedBy: " ").first ?? "")
                    fact("Stars", "\(video.stars)")
                    fact("Forks", "\(video.forks)")
                    fact("Versions", "\(video.versions.count)")
                }
                if !video.readme.isEmpty {
                    Tile(title: "README") {
                        Text(video.readme).font(V2.font(14, .regular)).foregroundStyle(V2.ink).lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Tile(title: "How it was made") {
                    Text(version.howMade ?? "Made with \(version.model) from the prompt \u{201C}\(version.prompts.first ?? version.message)\u{201D}.")
                        .font(V2.font(14, .regular)).foregroundStyle(V2.ink).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Tile(title: "Made by") {
                    let people = [video.owner] + video.people.map(\.person).filter { $0 != video.owner }
                    ForEach(people, id: \.id) { person in
                        Button { onProfile(person) } label: {
                            HStack(spacing: 10) {
                                Avatar(person: person, size: 28)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(person.name).font(V2.font(14, .medium)).foregroundStyle(V2.ink)
                                    Text("@\(person.username)").font(V2.font(12, .regular)).foregroundStyle(V2.ink2)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(V2.ink3)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Tile(title: "Forks", count: video.forks) {
                    Text(video.forks == 0 ? "Nobody has forked this video yet." : "\(video.forks) people made their own copy to change.")
                        .font(V2.font(13, .regular)).foregroundStyle(V2.ink2)
                    if let f = video.forkOf {
                        Text("Forked from \(f)").font(V2.font(13, .regular)).foregroundStyle(V2.ink2)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(V2.font(11, .medium)).foregroundStyle(V2.ink2)
            Text(value).font(V2.mono(14)).foregroundStyle(V2.ink).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .tile()
    }
}

// MARK: - Settings (visibility, people, review, delete)

struct SettingsPanel: View {
    @Bindable var video: VideoProject
    let version: Version
    let isOwner: Bool
    var onReview: () -> Void
    var onAdd: () -> Void
    var onDelete: () -> Void
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Tile(title: "Visibility") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(video.visibility == .public ? "Public" : "Private").font(V2.font(14, .medium)).foregroundStyle(V2.ink)
                            Text(video.visibility == .public ? "Anyone with the link can watch and comment." : "Only the people below can see it.")
                                .font(V2.font(12, .regular)).foregroundStyle(V2.ink2)
                        }
                        Spacer()
                        V2Switch(on: Binding(get: { video.visibility == .public },
                                             set: { video.visibility = $0 ? .public : .private }))
                            .disabled(!isOwner)
                    }
                }
                Tile(title: "People", count: video.people.count) {
                    ForEach(video.people) { m in
                        HStack(spacing: 10) {
                            Avatar(person: m.person, size: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(m.person.name).font(V2.font(14, .medium)).foregroundStyle(V2.ink)
                                Text(m.person.email).font(V2.font(12, .regular)).foregroundStyle(V2.ink2)
                            }
                            Spacer()
                            Text(m.role.rawValue).font(V2.font(12, .medium)).foregroundStyle(V2.ink2)
                        }
                    }
                    if isOwner {
                        Button(action: onAdd) { Label("Add a collaborator or client", systemImage: "plus") }
                            .buttonStyle(V2Button(full: true, inTile: true))
                    }
                }
                Tile(title: "Sent for review") {
                    let sent = video.versions.filter { $0.sentForReview }.map { "Version \($0.n)" }
                    Text(sent.isEmpty ? "Nothing sent yet. Clients get an email with a link to the version." : sent.joined(separator: ", "))
                        .font(V2.font(13, .regular)).foregroundStyle(V2.ink2)
                    Button(action: onReview) {
                        Text(version.sentForReview ? "Version \(version.n) is sent" : "Send Version \(version.n) for review")
                    }
                    .buttonStyle(V2Button(kind: version.sentForReview ? .normal : .primary, full: true))
                    .disabled(version.sentForReview)
                }
                if isOwner {
                    Tile(title: "Delete video") {
                        Text("It goes to Recently deleted for 30 days, then it's gone.")
                            .font(V2.font(13, .regular)).foregroundStyle(V2.ink2)
                        Button("Delete video") { confirmDelete = true }
                            .buttonStyle(V2Button(kind: .danger, full: true))
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
        .confirmationDialog("Delete \u{201C}\(video.title)\u{201D}?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete video", role: .destructive, action: onDelete)
        }
    }
}

// MARK: - Edit with your AI agent (web EditWithAiModal)

struct EditWithAISheet: View {
    let video: VideoProject
    let version: Version
    var onRun: () -> Void
    @State private var mode = 0
    @State private var ask = ""
    @State private var copied = false

    private var open: [Comment] { version.open }
    private var next: Int { (video.latest?.n ?? version.n) + 1 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Edit with your AI agent").font(V2.font(20, .semibold)).foregroundStyle(V2.ink)
                V2Segmented(options: [0, 1], selection: $mode, label: {
                    $0 == 0 ? "Fix the \(open.count) open comment\(open.count == 1 ? "" : "s")" : "Describe your own change"
                })
                if mode == 1 {
                    TextField("What should change?", text: $ask, axis: .vertical)
                        .lineLimit(2...4)
                        .font(V2.font(14, .regular))
                        .foregroundStyle(V2.ink)
                        .padding(12)
                        .tile(V2.up2, radius: V2.r)
                }
                Text("Paste this into your AI agent (Claude Code, Codex, Cursor…). It opens this video on your computer, \(mode == 0 ? "fixes the \(open.count) open comment\(open.count == 1 ? "" : "s")" : "makes your change"), renders it and pushes Version \(next) here for you to review.")
                    .font(V2.font(13, .regular)).foregroundStyle(V2.ink2).lineSpacing(2)
                ScrollView {
                    Text(prompt)
                        .font(V2.mono(11))
                        .foregroundStyle(V2.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(12)
                }
                .frame(height: 260)
                .tile(V2.well, radius: V2.r)
                Button {
                    UIPasteboard.general.string = prompt
                    withAnimation { copied = true }
                } label: {
                    Label(copied ? "Copy again" : "Copy prompt", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(V2Button(kind: .primary, full: true))
                Button("Run it here (demo)", action: onRun)
                    .buttonStyle(V2Button(kind: .quiet, full: true))
                    .disabled(mode == 0 && open.isEmpty)
            }
            .padding(20)
        }
        .background(V2.page)
    }

    private var prompt: String {
        let page = "https://v2.video/\(video.owner.username)/\(video.slug)/v/\(version.n)"
        var s = """
        VIDEO: \(video.title)
        VERSION: Version \(version.n) (\(version.message))
        PAGE: \(page)

        THE CHANGE I WANT
        \(mode == 0 ? "Fix the \(open.count) open comments on Version \(version.n)." : (ask.isEmpty ? "(describe the change)" : ask))


        """
        if mode == 0 && !open.isEmpty {
            s += "OPEN NOTES ON V\(version.n)\n"
            for c in open { s += "- \(clock(c.at)) \(c.author.name): \(c.text)\n" }
            s += "\n"
        }
        s += "HOW V\(version.n) WAS MADE\n\(version.howMade ?? "\(version.model): \(version.prompts.first ?? version.message)")\n\n"
        if !video.readme.isEmpty { s += "README\n\(video.readme)\n\n" }
        s += """
        STEPS
        1. Run v2 --version. If it fails: curl -fsSL https://v2.video/install.sh | sh
        2. v2 login
        3. v2 clone \(video.owner.username)/\(video.slug)
        4. v2 restore \(version.n)
        5. Make the change, then render it.
        6. v2 save "\(mode == 0 ? "fix the open comments" : "my change")" and v2 push
        7. Send me the link to Version \(next).
        """
        return s
    }
}
