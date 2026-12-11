import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import AVFoundation

/// Somewhere to go from any tab: a video, a person's profile, or a Learn lesson.
struct ProfileRoute: Hashable { let personID: String }

enum RootTab: Hashable { case home, learn, profile }

struct RootView: View {
    @Environment(Store.self) private var store
    @State private var tab: RootTab = .home

    var body: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house", value: RootTab.home) {
                HomeView(onProfile: { tab = .profile })
            }
            Tab("Learn", systemImage: "graduationcap", value: RootTab.learn) {
                NavigationStack { LearnView() }
            }
            Tab("Profile", systemImage: "person.crop.circle", value: RootTab.profile) {
                NavigationStack {
                    ProfileView(person: store.me)
                        .withDestinations()
                }
            }
        }
        .tint(V2.ink)
    }
}

extension View {
    /// Every stack can open videos and profiles.
    func withDestinations() -> some View {
        self
            .navigationDestination(for: VideoRoute.self) { VideoPage(route: $0) }
            .navigationDestination(for: ProfileRoute.self) { r in ProfileScreen(personID: r.personID) }
    }
}

struct ProfileScreen: View {
    @Environment(Store.self) private var store
    let personID: String
    var body: some View {
        if let p = store.videos.flatMap({ [$0.owner] + $0.people.map(\.person) }).first(where: { $0.id == personID }) {
            ProfileView(person: p)
        }
    }
}

// MARK: - Home

enum HomeTab: Hashable { case yours, following }

struct HomeView: View {
    @Environment(Store.self) private var store
    var onProfile: () -> Void = {}
    @State private var path = NavigationPath()
    @State private var tab: HomeTab = .yours
    @State private var folder: String? = nil
    @State private var query = ""
    @State private var showNew = false

    private func matches(_ v: VideoProject) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty || v.title.lowercased().contains(q) || v.owner.name.lowercased().contains(q)
    }

    private var list: [VideoProject] {
        let base = tab == .yours ? store.mine : store.followingFeed
        return base.filter { matches($0) && (tab == .following || folder == nil || $0.folder == folder) }
    }

    private var folders: [String] {
        Array(Set(store.mine.compactMap(\.folder))).sorted()
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                        .padding(.bottom, 14)

                    UnderlineTabs(tabs: [HomeTab.yours, .following], selection: $tab,
                                  label: { $0 == .yours ? "Your videos" : "Following" },
                                  badge: { $0 == .yours ? store.mine.count : nil },
                                  trailing: AnyView(StreakLine()))
                        .padding(.horizontal, 16)

                    VStack(alignment: .leading, spacing: 16) {
                        SearchBox(text: $query, prompt: tab == .yours ? "Search your videos" : "Search videos from people you follow")

                        if tab == .yours && query.isEmpty && !folders.isEmpty {
                            folderRow
                        }

                        if list.isEmpty {
                            EmptyLine(text: tab == .following
                                      ? "The people you follow haven’t made a video public yet."
                                      : (query.isEmpty ? "No videos in this folder yet." : "Nothing matches “\(query)”."))
                        } else if !query.isEmpty {
                            VideoGrid(videos: list, showOwner: tab == .following)
                        } else {
                            let wide = list.filter { !$0.isShort }
                            let shorts = list.filter { $0.isShort }
                            if !wide.isEmpty {
                                section("Videos") { VideoGrid(videos: wide, showOwner: tab == .following) }
                            }
                            if !shorts.isEmpty {
                                section("Shorts") { ShortsRow(videos: shorts, showOwner: tab == .following) }
                            }
                        }

                        if tab == .yours && query.isEmpty && folder == nil && !store.shared.isEmpty {
                            section("Shared with you") { VideoGrid(videos: store.shared, showOwner: true) }
                        }

                        if tab == .yours {
                            Button { } label: {
                                Text("Recently deleted (\(store.trashCount))")
                                    .font(V2.font(13, .medium)).foregroundStyle(V2.ink2)
                                    .frame(maxWidth: .infinity).frame(height: 44)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 40)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(V2.page.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .withDestinations()
            #if DEBUG
            .onAppear {
                // Screenshots: launch with `-openVideo` to land on the first video.
                if path.isEmpty, ProcessInfo.processInfo.arguments.contains("-openVideo"), let v = store.mine.first(where: { !$0.isShort && !$0.versions.isEmpty }) {
                    path.append(VideoRoute(videoID: v.id))
                }
            }
            #endif
            .sheet(isPresented: $showNew) {
                NewVideoSheet { route in
                    showNew = false
                    Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        path.append(route)
                    }
                }
                .presentationDetents([.large])
                .presentationBackground(V2.page)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            V2Logo()
            Spacer()
            Button { showNew = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus").font(.system(size: 12, weight: .bold))
                    Text("New")
                }
            }
            .buttonStyle(V2Button(kind: .primary, compact: true))
            Button(action: onProfile) { Avatar(person: store.me, size: 32) }
                .buttonStyle(.plain)
        }
        .frame(height: 44)
    }

    private var folderRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                folderButton(nil, "All videos")
                ForEach(folders, id: \.self) { f in folderButton(f, f) }
            }
        }
    }

    private func folderButton(_ f: String?, _ label: String) -> some View {
        let on = folder == f
        return Button { withAnimation(.easeOut(duration: 0.15)) { folder = f } } label: {
            HStack(spacing: 6) {
                if f != nil { Image(systemName: "folder").font(.system(size: 12, weight: .medium)) }
                Text(label)
            }
            .font(V2.font(13, .medium))
            .foregroundStyle(on ? V2.dark : V2.ink2)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: V2.r, style: .continuous).fill(on ? V2.butter : V2.up1))
        }
        .buttonStyle(.plain)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(V2.font(15, .semibold)).foregroundStyle(V2.ink)
            content()
        }
        .padding(.top, 4)
    }
}

/// One line at the end of the tab row: the streak, numbers in mono.
struct StreakLine: View {
    @Environment(Store.self) private var store
    var body: some View {
        HStack(spacing: 4) {
            Text("\(store.streak)").font(V2.mono(13, .medium)).foregroundStyle(V2.ink)
            Text("day streak").font(V2.font(12, .medium)).foregroundStyle(V2.ink2)
        }
    }
}

// MARK: - Grid & cards (web Slots.tsx)

/// Landscape videos: one full-width column on a phone (the web's 260px minimum).
struct VideoGrid: View {
    let videos: [VideoProject]
    var showOwner = false
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 22) {
            ForEach(videos) { v in
                NavigationLink(value: VideoRoute(videoID: v.id)) { VideoCard(video: v, showOwner: showOwner) }
                    .buttonStyle(.plain)
            }
        }
    }
}

/// Shorts: three 9:16 tiles across.
struct ShortsRow: View {
    let videos: [VideoProject]
    var showOwner = false
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 18) {
            ForEach(videos) { v in
                NavigationLink(value: VideoRoute(videoID: v.id)) { VideoCard(video: v, showOwner: showOwner, short: true) }
                    .buttonStyle(.plain)
            }
        }
    }
}

struct VideoCard: View {
    let video: VideoProject
    var showOwner = false
    var short = false

    private var meta: String {
        var parts: [String] = []
        if showOwner { parts.append(video.owner.name) }
        if video.versions.isEmpty { parts.append("No versions yet") }
        else {
            parts.append(count(video.views, "view"))
            if !short { parts.append(ago(video.updatedAt)) }
            if !showOwner && !short { parts.append(count(video.versions.count, "version")) }
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            V2.well
                .aspectRatio(short ? 9 / 16 : 16 / 9, contentMode: .fit)
                .overlay(PosterView(url: video.poster, at: video.versions.isEmpty ? 4 : 2.5))
                .clipShape(RoundedRectangle(cornerRadius: V2.rSm, style: .continuous))
                .overlay(alignment: .topLeading) {
                    if let l = video.latest {
                        KeyCap(text: l.label, small: short).padding(short ? 5 : 8)
                    } else {
                        KeyCap(text: "Starting files", mono: false, small: true).padding(8)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let d = video.duration {
                        Text(clock(d))
                            .font(V2.mono(short ? 10 : 11, .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Color(red: 11 / 255, green: 13 / 255, blue: 16 / 255, opacity: 0.82),
                                        in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .padding(short ? 5 : 8)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if video.visibility == .private && !short {
                        Image(systemName: "lock.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Color(red: 11 / 255, green: 13 / 255, blue: 16 / 255, opacity: 0.82), in: Circle())
                            .padding(8)
                    }
                }
            HStack(alignment: .top, spacing: 10) {
                if showOwner && !short { Avatar(person: video.owner, size: 30) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(video.title)
                        .font(V2.font(short ? 13 : 14, .medium))
                        .foregroundStyle(V2.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(meta)
                        .font(V2.font(12, .regular))
                        .foregroundStyle(V2.ink2)
                        .lineLimit(1)
                }
            }
        }
        .contentShape(Rectangle())
    }
}

// MARK: - New video (web NewVideo.tsx + iPhone upload)

struct NewVideoSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onDone: (VideoRoute) -> Void

    @State private var copied = false
    @State private var showPrompt = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var showFiles = false
    @State private var loading = false
    @State private var pending: PendingUpload?
    @State private var failure: String?

    static let prompt = """
    Make me a video with v2. If v2 --version fails, install the v2 CLI: curl -fsSL https://v2.video/install.sh | sh
    In a new folder, run v2 init and follow the AGENTS.md it writes. Ask me for my footage and what the video is, then make the first cut.
    Save it with v2 save, then run v2 push and give me the link it prints.
    """

    var body: some View {
        NavigationStack {
            Group {
                if let up = pending {
                    UploadForm(upload: up, onDone: onDone)
                } else {
                    choose
                }
            }
            .background(V2.page.ignoresSafeArea())
            .navigationTitle("New video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() }.foregroundStyle(V2.ink2) } }
        }
    }

    private var choose: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Make your first video").font(V2.font(20, .semibold)).foregroundStyle(V2.ink)
                    Text("Paste this into your coding agent. The video lands here.")
                        .font(V2.font(14, .regular)).foregroundStyle(V2.ink2)
                }
                Tile {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            Image(systemName: "terminal").font(.system(size: 15, weight: .medium)).foregroundStyle(V2.ink2)
                            Text("Paste it into your agent").font(V2.font(14, .medium)).foregroundStyle(V2.ink)
                        }
                        if showPrompt {
                            Text(Self.prompt)
                                .font(V2.mono(12))
                                .foregroundStyle(V2.ink)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .tile(V2.up2, radius: V2.r)
                                .textSelection(.enabled)
                        }
                        HStack(spacing: 8) {
                            Button {
                                UIPasteboard.general.string = Self.prompt
                                withAnimation { copied = true }
                            } label: {
                                Label(copied ? "Copied" : "Copy the prompt", systemImage: copied ? "checkmark" : "doc.on.doc")
                            }
                            .buttonStyle(V2Button(kind: .primary))
                            Button(showPrompt ? "Hide the prompt" : "See the prompt") { withAnimation { showPrompt.toggle() } }
                                .buttonStyle(V2Button(kind: .quiet))
                        }
                    }
                }
                SectionLabel(text: "Or bring a render from this phone").padding(.top, 6)
                VStack(spacing: 0) {
                    PhotosPicker(selection: $pickerItem, matching: .videos, preferredItemEncoding: .current) {
                        MenuRow(icon: "photo.on.rectangle", title: "Upload from Photos")
                    }
                    .buttonStyle(.plain)
                    Rectangle().fill(V2.lineSoft).frame(height: 1).padding(.leading, 48)
                    Button { showFiles = true } label: { MenuRow(icon: "folder", title: "Upload from Files") }
                        .buttonStyle(.plain)
                }
                .tile()
                if loading {
                    HStack(spacing: 10) {
                        ProgressView().tint(V2.ink2)
                        Text("Getting your video…").font(V2.font(13, .medium)).foregroundStyle(V2.ink2)
                    }
                }
                if let failure { EmptyLine(text: failure) }
            }
            .padding(16)
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.movie]) { result in
            if case .success(let url) = result { importFile(url) }
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            loading = true
            Task {
                defer { loading = false; pickerItem = nil }
                do {
                    guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { return }
                    await prepare(movie.url)
                } catch {
                    failure = "Couldn't get that video. Try another."
                }
            }
        }
    }

    private func importFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let local = try MediaFiles.copyIn(url)
            loading = true
            Task {
                await prepare(local)
                loading = false
            }
        } catch {
            failure = "Couldn't open that file."
        }
    }

    private func prepare(_ url: URL) async {
        let info = await MediaFiles.probe(url)
        withAnimation { pending = PendingUpload(url: url, aspect: info.aspect, duration: info.duration, size: info.size) }
    }
}

struct UploadForm: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let upload: PendingUpload
    var onDone: (VideoRoute) -> Void

    @State private var title = ""
    @State private var message = ""
    @State private var target: UUID?
    @State private var visibility: Access = .private
    @State private var progress: Double = -1

    private var existing: VideoProject? { target.flatMap { store.video($0) } }

    var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Color.clear
                        .aspectRatio(upload.aspect >= 1 ? upload.aspect : 1, contentMode: .fit)
                        .overlay(PosterView(url: upload.url, at: 1))
                        .clipShape(RoundedRectangle(cornerRadius: V2.rSm, style: .continuous))
                        .overlay(alignment: .bottomLeading) {
                            Text("\(clock(upload.duration)) · \(bytes(upload.size))")
                                .font(V2.mono(11, .medium)).foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 3)
                                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 5))
                                .padding(8)
                        }

                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(text: "Upload as")
                        Menu {
                            Button { target = nil } label: { Label("A new video (V1)", systemImage: "plus.rectangle") }
                            Section("Next version of…") {
                                ForEach(store.mine.filter { !$0.versions.isEmpty }) { v in
                                    Button("\(v.title)  →  V\((v.latest?.n ?? 0) + 1)") { target = v.id }
                                }
                            }
                        } label: {
                            HStack {
                                Image(systemName: existing == nil ? "plus.rectangle" : "square.stack.3d.up")
                                Text(existing.map { "\($0.title) → V\(($0.latest?.n ?? 0) + 1)" } ?? "A new video (V1)")
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11)).foregroundStyle(V2.muted)
                            }
                            .font(V2.font(14, .medium))
                            .foregroundStyle(V2.text)
                            .padding(12)
                            .tile(V2.up1, radius: V2.r)
                        }
                    }

                    if existing == nil {
                        field("Title", text: $title, prompt: "What are you making?")
                    }
                    field(existing == nil ? "Note for V1" : "What changed?", text: $message,
                          prompt: existing == nil ? "First cut from the shoot" : "Tighter hook, new music…")

                    if existing == nil {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionLabel(text: "Who can watch")
                            V2Segmented(options: Access.allCases, selection: $visibility) { $0.rawValue }
                        }
                    }

                    if progress >= 0 {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: progress).tint(V2.butter)
                            Text(progress < 1 ? "Uploading… \(Int(progress * 100))%" : "Making the playback copy…")
                                .font(V2.mono(11)).foregroundStyle(V2.muted)
                        }
                    }

                    Button(action: start) {
                        Text(existing.map { "Upload as V\(($0.latest?.n ?? 0) + 1)" } ?? "Upload as V1")
                    }
                    .buttonStyle(V2Button(kind: .primary, full: true))
                    .disabled(progress >= 0 || (existing == nil && title.trimmingCharacters(in: .whitespaces).isEmpty))
                }
                .padding(16)
            }
            .background(V2.page.ignoresSafeArea())
    }

    private func field(_ label: String, text: Binding<String>, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: label)
            TextField(prompt, text: text)
                .font(V2.font(16, .regular))
                .padding(12)
                .background(V2.up1, in: RoundedRectangle(cornerRadius: V2.r, style: .continuous))
        }
    }

    private func start() {
        progress = 0
        Task {
            for i in 1...20 {
                try? await Task.sleep(for: .milliseconds(60))
                withAnimation(.linear(duration: 0.06)) { progress = Double(i) / 20 }
            }
            try? await Task.sleep(for: .milliseconds(400))
            let route = store.upload(upload, title: title, message: message, into: existing, visibility: visibility)
            onDone(route)
        }
    }
}
