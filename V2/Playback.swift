import SwiftUI
import AVFoundation
import Observation
import UniformTypeIdentifiers
import CoreTransferable

@Observable
final class Playback {
    let player = AVPlayer()
    var time: Double = 0
    var duration: Double = 0
    var playing = false
    var rate: Float = 1
    var scrubbing = false
    @ObservationIgnored private var token: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private(set) var url: URL?

    init() {
        token = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, !self.scrubbing else { return }
                let s = t.seconds
                if s.isFinite { self.time = s }
            }
        }
    }

    func load(_ url: URL, fallbackDuration: Double = 0) {
        guard url != self.url else { return }
        self.url = url
        pause()
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        time = 0
        duration = fallbackDuration
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.playing = false }
        }
        Task {
            if let d = try? await item.asset.load(.duration), d.seconds.isFinite, d.seconds > 0 {
                self.duration = d.seconds
            }
        }
    }

    func toggle() { playing ? pause() : play() }

    func play() {
        if duration > 0, time >= duration - 0.05 { seek(0) }
        player.rate = rate
        playing = true
    }

    func pause() {
        player.pause()
        playing = false
    }

    func setRate(_ r: Float) {
        rate = r
        if playing { player.rate = r }
    }

    func seek(_ t: Double) {
        let upper = duration > 0 ? duration : t
        let c = min(max(0, t), upper)
        time = c
        player.seek(to: CMTime(seconds: c, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func step(frames: Int) {
        pause()
        seek(time + Double(frames) / 30)
    }
}

final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    var gravity: AVLayerVideoGravity = .resizeAspect

    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.backgroundColor = .clear
        v.playerLayer.player = player
        v.playerLayer.videoGravity = gravity
        return v
    }

    func updateUIView(_ v: PlayerUIView, context: Context) {
        if v.playerLayer.player !== player { v.playerLayer.player = player }
        v.playerLayer.videoGravity = gravity
    }
}

// MARK: - Posters

enum Poster {
    static var cache: [String: UIImage] = [:]

    static func image(for url: URL, at: Double) async -> UIImage? {
        let key = url.absoluteString + "@\(at)"
        if let c = cache[key] { return c }
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 720, height: 720)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        guard let result = try? await gen.image(at: CMTime(seconds: at, preferredTimescale: 600)) else { return nil }
        let img = UIImage(cgImage: result.image)
        cache[key] = img
        return img
    }
}

struct PosterView: View {
    let url: URL?
    var at: Double = 2
    @State private var img: UIImage?

    var body: some View {
        ZStack {
            V2.well
            if let img {
                Image(uiImage: img).resizable().scaledToFill()
                    .transition(.opacity)
            }
        }
        .task(id: url) {
            guard let url else { return }
            let i = await Poster.image(for: url, at: at)
            withAnimation(.easeOut(duration: 0.2)) { img = i }
        }
    }
}

// MARK: - Ink (drawing on the frame)

struct StrokesOverlay: View {
    let strokes: [Stroke]
    var body: some View {
        Canvas { ctx, size in
            for s in strokes {
                guard let f = s.points.first else { continue }
                var path = Path()
                path.move(to: CGPoint(x: f.x * size.width, y: f.y * size.height))
                for pt in s.points.dropFirst() {
                    path.addLine(to: CGPoint(x: pt.x * size.width, y: pt.y * size.height))
                }
                if s.points.count == 1 {
                    path.addLine(to: CGPoint(x: f.x * size.width + 0.5, y: f.y * size.height))
                }
                ctx.stroke(path, with: .color(.black.opacity(0.35)), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                ctx.stroke(path, with: .color(s.color), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
            }
        }
        .allowsHitTesting(false)
    }
}

struct DrawingCanvas: View {
    @Binding var strokes: [Stroke]
    let color: Color
    @State private var current: Stroke?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.white.opacity(0.001)
                StrokesOverlay(strokes: strokes + (current.map { [$0] } ?? []))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let pt = CGPoint(x: min(max(g.location.x / geo.size.width, 0), 1),
                                         y: min(max(g.location.y / geo.size.height, 0), 1))
                        if current == nil { current = Stroke(points: [pt], color: color) } else { current?.points.append(pt) }
                    }
                    .onEnded { _ in
                        if let c = current { strokes.append(c) }
                        current = nil
                    }
            )
        }
    }
}

// MARK: - Importing videos

nonisolated enum MediaFiles {
    static func copyIn(_ src: URL) throws -> URL {
        let dir = URL.documentsDirectory.appending(path: "Uploads", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let ext = src.pathExtension.isEmpty ? "mov" : src.pathExtension
        let dest = dir.appending(path: UUID().uuidString + "." + ext)
        try FileManager.default.copyItem(at: src, to: dest)
        return dest
    }

    static func probe(_ url: URL) async -> (aspect: CGFloat, duration: Double, size: Int64) {
        let asset = AVURLAsset(url: url)
        var aspect: CGFloat = 16 / 9
        var dur = 0.0
        if let d = try? await asset.load(.duration), d.seconds.isFinite { dur = d.seconds }
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let pair = try? await track.load(.naturalSize, .preferredTransform) {
            let r = CGRect(origin: .zero, size: pair.0).applying(pair.1)
            if abs(r.height) > 0 { aspect = abs(r.width) / abs(r.height) }
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        return (aspect, dur, size)
    }
}

nonisolated struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            PickedMovie(url: try MediaFiles.copyIn(received.file))
        }
    }
}
