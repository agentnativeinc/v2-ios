import SwiftUI
import UIKit
import AVFoundation

// MARK: - Compare (two versions in step; the earlier one follows across every cut in between)

struct CompareView: View {
    @Environment(\.dismiss) private var dismiss
    let video: VideoProject
    let newer: Int
    let older: Int

    @State private var a = Playback()
    @State private var b = Playback()
    @State private var listenTo = 0

    var body: some View {
        let A = video.version(newer)
        let B = video.version(older)
        let vertical = (A?.render?.aspect ?? 16 / 9) < 1
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .background(V2.btn, in: Circle())
                }
                .buttonStyle(.plain)
                Spacer()
                VStack(spacing: 1) {
                    Text("V\(newer) vs V\(older)").font(V2.mono(15, .bold))
                    Text(video.title).font(.system(size: 11)).foregroundStyle(V2.muted).lineLimit(1)
                }
                Spacer()
                Color.clear.frame(width: 40, height: 40)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            Group {
                if vertical {
                    HStack(spacing: 6) { pane(a, A, tag: "V\(newer)", lead: true); pane(b, B, tag: "V\(older)", lead: false) }
                        .frame(maxHeight: 380)
                } else {
                    VStack(spacing: 6) { pane(a, A, tag: "V\(newer)", lead: true); pane(b, B, tag: "V\(older)", lead: false) }
                }
            }
            .padding(.horizontal, 8)

            CompareControls(a: a, b: b, video: video, newer: newer, older: older, fallback: A?.render?.duration ?? 1)

            V2Segmented(options: [0, 1], selection: $listenTo) { $0 == 0 ? "Hear V\(newer)" : "Hear V\(older)" }
            .padding(.horizontal, 16)
            .onChange(of: listenTo) { _, v in
                a.player.isMuted = v != 0
                b.player.isMuted = v == 0
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(text: "What changed since V\(older)")
                    ForEach(((older + 1)...max(older + 1, newer)).compactMap { video.version($0) }) { v in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(v.label) · \(v.message)").font(.system(size: 13, weight: .semibold))
                            ForEach(v.spans) { s in
                                HStack(spacing: 8) {
                                    Image(systemName: s.lane.icon).font(.system(size: 10)).foregroundStyle(s.lane.color).frame(width: 14)
                                    Text(s.text).font(.system(size: 12)).foregroundStyle(V2.muted).lineLimit(1)
                                }
                            }
                            ForEach(v.cuts) { c in
                                HStack(spacing: 8) {
                                    Image(systemName: "scissors").font(.system(size: 10)).foregroundStyle(V2.changeCut).frame(width: 14)
                                    Text("cut \(String(format: "%.1f", c.removed)) s: \(c.text)").font(.system(size: 12)).foregroundStyle(V2.muted)
                                }
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .box()
                    }
                }
                .padding(16)
            }
        }
        .background(V2.bg.ignoresSafeArea())
        .onAppear {
            if let u = A?.render?.url { a.load(u, fallbackDuration: A?.render?.duration ?? 0) }
            if let u = B?.render?.url { b.load(u, fallbackDuration: B?.render?.duration ?? 0) }
            b.player.isMuted = true
        }
        .onDisappear { a.pause(); b.pause() }
    }

    private func pane(_ p: Playback, _ v: Version?, tag: String, lead: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            V2.room
            PlayerLayerView(player: p.player)
                .aspectRatio(v?.render?.aspect ?? 16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text(tag)
                .font(V2.mono(12, .bold))
                .foregroundStyle(lead ? V2.onAccent : V2.text)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(lead ? V2.accentFill : Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                .padding(8)
        }
        .clipShape(RoundedRectangle(cornerRadius: V2.r, style: .continuous))
        .ring(V2.lineSoft, radius: V2.r)
    }
}

struct CompareControls: View {
    let a: Playback
    let b: Playback
    let video: VideoProject
    let newer: Int
    let older: Int
    let fallback: Double

    var body: some View {
        let d = max(a.duration > 0 ? a.duration : fallback, 0.01)
        let same = video.map(a.time, from: newer, to: older)
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button {
                    if a.playing { a.pause(); b.pause(); b.seek(same) } else { b.seek(same); a.play(); b.play() }
                } label: {
                    Image(systemName: a.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(V2.onAccent)
                        .frame(width: 40, height: 40)
                        .background(V2.accentFill, in: Circle())
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 2) {
                    Text(stamp(a.time)).font(V2.mono(13, .semibold))
                    Text("Same moment in V\(older): \(stamp(same))").font(V2.mono(11)).foregroundStyle(V2.muted)
                }
                Spacer()
            }
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(V2.sunk).frame(height: 4)
                    ForEach(((older + 1)...max(older + 1, newer)).compactMap { video.version($0) }.flatMap(\.cuts)) { c in
                        RoundedRectangle(cornerRadius: 1).fill(V2.changeCut).frame(width: 2, height: 12)
                            .offset(x: CGFloat(min(c.at / d, 1)) * w - 1)
                    }
                    Capsule().fill(V2.text).frame(width: CGFloat(min(a.time / d, 1)) * w, height: 4)
                    Circle().fill(V2.text).frame(width: 14, height: 14).offset(x: CGFloat(min(a.time / d, 1)) * w - 7)
                }
                .frame(height: 26)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            a.scrubbing = true
                            if a.playing { a.pause(); b.pause() }
                            let t = Double(min(max(g.location.x / w, 0), 1)) * d
                            a.seek(t)
                            b.seek(video.map(t, from: newer, to: older))
                        }
                        .onEnded { _ in a.scrubbing = false }
                )
            }
            .frame(height: 26)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .onChange(of: a.time) { _, t in
            guard a.playing else { return }
            let want = video.map(t, from: newer, to: older)
            if abs(b.time - want) > 0.3 { b.seek(want) }
        }
        .onChange(of: a.playing) { _, playing in
            if !playing { b.pause() }
        }
    }
}

// MARK: - Activity

