import SwiftUI
import UIKit
import CoreText

// v2.video's design system (DESIGN.md in rbrown101010/video-versions), carried over to iOS:
// - Dark only. Slate page, four flat surface steps (up1…up4). No borders, rings, glows or shadows on tiles;
//   siblings are separated by air.
// - Soft Butter is an event: only the "here and now" thing (active tab, current comment, focused field,
//   played scrubber, starred). Resting primary buttons are Cream. Zero red anywhere.
// - Geist 13/500 for UI, Geist Mono only for measured facts (times, versions, counts, sizes).
// - Key-cap tags (Tag 260) instead of pills and status dots.

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

enum V2 {
    // Surfaces: --page, --well, --up1…--up4
    static let page = Color(hex: 0x0B0D10)
    static let well = Color(hex: 0x111419)
    static let up1 = Color(hex: 0x16191C)
    static let up2 = Color(hex: 0x1F2326)
    static let up3 = Color(hex: 0x2B2F33)
    static let up4 = Color(hex: 0x353A3E)

    // Ink
    static let ink = Color(red: 230 / 255, green: 237 / 255, blue: 243 / 255, opacity: 0.92)
    static let ink2 = Color(red: 230 / 255, green: 237 / 255, blue: 243 / 255, opacity: 0.58)
    static let ink3 = Color(red: 230 / 255, green: 237 / 255, blue: 243 / 255, opacity: 0.32)
    static let dark = Color(hex: 0x14171C)
    static let dark2 = Color(hex: 0x14171C, alpha: 0.68)

    // Lines (key caps, menus, rail dividers only)
    static let lineSoft = Color(red: 230 / 255, green: 237 / 255, blue: 243 / 255, opacity: 0.08)
    static let line = Color(red: 230 / 255, green: 237 / 255, blue: 243 / 255, opacity: 0.13)
    static let line2 = Color(red: 230 / 255, green: 237 / 255, blue: 243 / 255, opacity: 0.24)

    // Soft Butter (oklch 0.84 0.095 92) and Cream
    static let butter = Color(hex: 0xDDC88A)
    static let butterDeep = Color(hex: 0xC9AE68)
    static let cream = Color(hex: 0xEBE8E1)
    static let dangerBg = Color(hex: 0xDCDCDC)
    static let dangerInk = Color(hex: 0x161616)
    static let scrim = Color.black.opacity(0.62)

    // Old names, mapped onto the web tokens.
    static let bg = page
    static let room = page
    static let surface = up1
    static let raised = up2
    static let sunk = up3
    static let text = ink
    static let muted = ink2
    static let accent = butter
    static let accentFill = cream
    static let onAccent = dark
    static let accentWash = butter.opacity(0.16)
    static let success = cream
    static let danger = ink
    static let changed = ink2
    static let changeNew = ink
    static let changeCut = ink3
    static let changeSame = up2
    static let btn = up1
    static let pit = up1
    static let lineHover = line2

    // Radii: --r-sm 6, --r 9, --r-lg 12
    static let rSm: CGFloat = 6
    static let r: CGFloat = 9
    static let rLg: CGFloat = 12

    static func font(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { Fonts.geist(size, weight) }
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { Fonts.geistMono(size, weight) }
}

// MARK: - Fonts

/// Geist and Geist Mono ship in the app as variable fonts; register them once and set the weight axis directly.
enum Fonts {
    static func register() {
        for name in ["Geist", "GeistMono"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf")
                ?? Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    private static func wght(_ w: Font.Weight) -> CGFloat {
        switch w {
        case .regular: 400
        case .medium: 500
        case .semibold: 600
        case .bold, .heavy, .black: 600   // the web never goes above 600
        case .light, .thin, .ultraLight: 400
        default: 500
        }
    }

    private static var cache: [String: UIFont] = [:]

    static func ui(_ family: String, _ size: CGFloat, _ weight: Font.Weight) -> UIFont {
        let key = "\(family)-\(size)-\(wght(weight))"
        if let f = cache[key] { return f }
        let axis: NSNumber = 0x77676874 // 'wght'
        let desc = UIFontDescriptor(fontAttributes: [
            .family: family,
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [axis: wght(weight)],
        ])
        let f = UIFont(descriptor: desc, size: size)
        let out = f.familyName == family ? f : UIFont.systemFont(ofSize: size, weight: .init(rawValue: (wght(weight) - 400) / 500))
        cache[key] = out
        return out
    }

    static func geist(_ size: CGFloat, _ weight: Font.Weight) -> Font { Font(ui("Geist", size, weight)) }
    static func geistMono(_ size: CGFloat, _ weight: Font.Weight) -> Font { Font(ui("Geist Mono", size, weight)).monospacedDigit() }
}

// MARK: - Formatting

/// m:ss like the web player (0:12, 12:04).
func clock(_ t: Double) -> String {
    let t = max(0, t.isFinite ? t : 0)
    return String(format: "%d:%02d", Int(t) / 60, Int(t) % 60)
}

/// Kept for older call sites.
func mmss(_ t: Double) -> String { clock(t) }

func stamp(_ t: Double, fps: Double = 30) -> String { clock(t) }

func ago(_ d: Date) -> String {
    let s = -d.timeIntervalSinceNow
    if s < 60 { return "now" }
    if s < 3600 { return "\(Int(s / 60))m" }
    if s < 86400 { return "\(Int(s / 3600))h" }
    if s < 7 * 86400 { return "\(Int(s / 86400))d" }
    return d.formatted(.dateTime.month(.abbreviated).day())
}

func shortDate(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }

func bytes(_ n: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
}

func count(_ n: Int, _ word: String) -> String {
    let num = n >= 10_000 ? String(format: "%.0fK", Double(n) / 1000) : n >= 1000 ? String(format: "%.1fK", Double(n) / 1000) : "\(n)"
    return "\(num) \(word)\(n == 1 ? "" : "s")"
}

extension Collection {
    subscript(safe i: Index) -> Element? { indices.contains(i) ? self[i] : nil }
}

// MARK: - Primitives

/// Buttons: primary = Cream, normal = up1 (up2 inside a tile), quiet = text only. Never Butter at rest.
struct V2Button: ButtonStyle {
    enum Kind { case normal, primary, quiet, danger }
    var kind: Kind = .normal
    var full = false
    var compact = false
    var inTile = false

    func makeBody(configuration: Configuration) -> some View {
        let fill: Color = switch kind {
        case .primary: V2.cream
        case .normal: configuration.isPressed ? (inTile ? V2.up3 : V2.up2) : (inTile ? V2.up2 : V2.up1)
        case .quiet: configuration.isPressed ? V2.up1 : .clear
        case .danger: configuration.isPressed ? V2.dangerBg : (inTile ? V2.up2 : V2.up1)
        }
        let ink: Color = switch kind {
        case .primary: V2.dark
        case .danger: configuration.isPressed ? V2.dangerInk : V2.ink
        case .quiet: V2.ink2
        case .normal: V2.ink
        }
        return configuration.label
            .font(V2.font(13, .medium))
            .foregroundStyle(ink)
            .padding(.horizontal, compact ? 12 : 14)
            .frame(maxWidth: full ? .infinity : nil, minHeight: compact ? 32 : 40)
            .background(RoundedRectangle(cornerRadius: V2.r, style: .continuous).fill(fill))
            .opacity(configuration.isPressed && kind == .primary ? 0.85 : 1)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Neutral avatar: a photo-less up3 disc with initials. The agent gets its model mark.
struct Avatar: View {
    let person: Person
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            Circle().fill(person.photo ?? V2.up3)
            if person.id == Person.agent.id {
                Image(systemName: "sparkle").font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(V2.ink)
            } else {
                Text(person.initials)
                    .font(V2.font(size * 0.36, .semibold))
                    .foregroundStyle(person.photo == nil ? V2.ink2 : V2.dark)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Tag 260: a key cap. 5pt corners, 1pt line edge and a 2pt line-2 bottom edge. Butter only when `on`.
struct KeyCap: View {
    let text: String
    var on = false
    var mono = true
    var small = false

    var body: some View {
        Text(text)
            .font(mono ? V2.mono(small ? 11 : 12, .medium) : V2.font(small ? 11 : 12, .medium))
            .foregroundStyle(on ? V2.dark : V2.ink)
            .padding(.horizontal, small ? 5 : 7)
            .padding(.top, small ? 1.5 : 2.5)
            .padding(.bottom, small ? 2.5 : 3.5)
            .background(
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous).fill(on ? V2.butterDeep : V2.line2)
                    RoundedRectangle(cornerRadius: 5, style: .continuous).fill(on ? V2.butter : V2.up2)
                        .padding(.bottom, 2)
                }
            )
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(on ? Color.clear : V2.line, lineWidth: 1))
    }
}

/// The comment timestamp chip: Butter ink on a faint Butter wash (the one place the web lets Butter rest is a timestamp).
struct StampChip: View {
    let at: Double
    var end: Double? = nil
    var body: some View {
        Text(end.map { "\(clock(at))–\(clock($0))" } ?? clock(at))
            .font(V2.mono(12, .medium))
            .foregroundStyle(V2.butter)
    }
}

/// A flat widget tile: up1, 12pt corners, no border.
struct Tile<Content: View>: View {
    var title: String? = nil
    var count: Int? = nil
    var padding: CGFloat = 14
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack(spacing: 6) {
                    Text(title).font(V2.font(13, .medium)).foregroundStyle(V2.ink2)
                    if let count { KeyCap(text: "\(count)", small: true) }
                }
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(padding)
        .background(RoundedRectangle(cornerRadius: V2.rLg, style: .continuous).fill(V2.up1))
    }
}

extension View {
    /// A flat up1 tile background.
    func tile(_ fill: Color = V2.up1, radius: CGFloat = V2.rLg) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill))
    }
    /// Kept for older call sites: the web has no rings, so these are flat tiles now.
    func box(_ fill: Color = V2.up1) -> some View { tile(fill) }
    func ring(_ color: Color = V2.lineSoft, radius: CGFloat = V2.rLg) -> some View { self }
}

/// A row of tabs with a Butter underline that glides between them (home, profile).
struct UnderlineTabs<T: Hashable>: View {
    let tabs: [T]
    @Binding var selection: T
    var label: (T) -> String
    var badge: (T) -> Int? = { _ in nil }
    var trailing: AnyView? = nil
    @Namespace private var ns

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(tabs, id: \.self) { t in
                        let on = t == selection
                        Button { withAnimation(.spring(duration: 0.28, bounce: 0.1)) { selection = t } } label: {
                            VStack(spacing: 0) {
                                HStack(spacing: 6) {
                                    Text(label(t))
                                        .font(V2.font(14, .medium))
                                        .foregroundStyle(on ? V2.ink : V2.ink2)
                                    if let b = badge(t) { KeyCap(text: "\(b)", small: true) }
                                }
                                .padding(.horizontal, 10)
                                .frame(height: 42)
                                ZStack {
                                    if on {
                                        Rectangle().fill(V2.butter).frame(height: 2)
                                            .matchedGeometryEffect(id: "u", in: ns)
                                    } else {
                                        Rectangle().fill(.clear).frame(height: 2)
                                    }
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(t)
                    }
                }
            }
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
            .onChange(of: selection) { _, s in withAnimation { proxy.scrollTo(s, anchor: .center) } }
            }
            if let trailing { trailing.padding(.bottom, 12) }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(V2.line).frame(height: 1) }
    }
}

/// The shelf: equal tiles where the active one is a whole Butter surface (web: Comments / What changed).
struct ShelfTile: View {
    let title: String
    let number: String
    let sub: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(V2.font(12, .medium)).foregroundStyle(on ? V2.dark : V2.ink2)
                Text(number).font(V2.mono(22, .regular)).foregroundStyle(on ? V2.dark : V2.ink)
                Text(sub).font(V2.font(12, .medium)).foregroundStyle(on ? V2.dark2 : V2.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(13)
            .background(RoundedRectangle(cornerRadius: V2.rLg, style: .continuous).fill(on ? V2.butter : V2.up1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Segmented switch: up1 well, the active segment an up3 surface (web "active segmented switch").
struct V2Segmented<T: Hashable>: View {
    let options: [T]
    @Binding var selection: T
    var label: (T) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { o in
                let on = o == selection
                Button { withAnimation(.easeOut(duration: 0.15)) { selection = o } } label: {
                    Text(label(o))
                        .font(V2.font(13, .medium))
                        .foregroundStyle(on ? V2.ink : V2.ink2)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(RoundedRectangle(cornerRadius: V2.r - 2, style: .continuous).fill(on ? V2.up3 : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: V2.r, style: .continuous).fill(V2.up1))
    }
}

/// Switch 152: Butter track when on.
struct V2Switch: View {
    @Binding var on: Bool
    var body: some View {
        Button { withAnimation(.spring(duration: 0.25)) { on.toggle() } } label: {
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule().fill(on ? V2.butter : V2.up3).frame(width: 42, height: 26)
                Circle().fill(on ? V2.dark : V2.ink2).frame(width: 20, height: 20).padding(3)
            }
        }
        .buttonStyle(.plain)
    }
}

/// A search field: flat up1, Butter on focus with dark ink.
struct SearchBox: View {
    @Binding var text: String
    var prompt = "Search videos"
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium))
                .foregroundStyle(focused ? V2.dark2 : V2.ink2)
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(focused ? V2.dark2 : V2.ink2))
                .font(V2.font(16, .regular))
                .foregroundStyle(focused ? V2.dark : V2.ink)
                .tint(V2.dark)
                .focused($focused)
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(focused ? V2.dark2 : V2.ink3)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: V2.r, style: .continuous).fill(focused ? V2.butter : V2.up1))
        .animation(.easeOut(duration: 0.18), value: focused)
    }
}

/// The v2 mark: a cream tile with a V in front of a butter tile, the next version behind it.
struct V2Mark: View {
    var size: CGFloat = 24
    var body: some View {
        let tile = size * 0.68
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: tile * 0.3, style: .continuous)
                .fill(V2.butter)
                .frame(width: tile, height: tile)
                .offset(x: size - tile, y: 0)
            RoundedRectangle(cornerRadius: tile * 0.3, style: .continuous)
                .fill(V2.cream)
                .frame(width: tile, height: tile)
                .overlay(
                    RoundedRectangle(cornerRadius: tile * 0.3 + size * 0.04, style: .continuous)
                        .strokeBorder(V2.page, lineWidth: size * 0.05)
                        .padding(-size * 0.04)
                )
                .overlay(Text("V").font(.system(size: tile * 0.62, weight: .heavy, design: .rounded)).foregroundStyle(V2.dark))
                .offset(x: 0, y: size - tile)
        }
        .frame(width: size, height: size, alignment: .topLeading)
    }
}

/// "v2.video" wordmark like the web top bar: the 2 in Butter.
struct V2Logo: View {
    var body: some View {
        HStack(spacing: 8) {
            V2Mark(size: 22)
            (Text("v").foregroundStyle(V2.ink) + Text("2").foregroundStyle(V2.butter) + Text(".video").foregroundStyle(V2.ink))
                .font(V2.font(17, .semibold))
                .tracking(-0.3)
        }
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text).font(V2.font(13, .medium)).foregroundStyle(V2.ink2)
    }
}

/// One muted line for empty states.
struct EmptyLine: View {
    let text: String
    var body: some View {
        Text(text).font(V2.font(13, .regular)).foregroundStyle(V2.ink2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
    }
}

/// A row inside a menu-like list: icon, label, optional trailing.
struct MenuRow: View {
    let icon: String
    let title: String
    var trailing: String? = nil
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(V2.ink2).frame(width: 22)
            Text(title).font(V2.font(14, .medium)).foregroundStyle(V2.ink)
            Spacer()
            if let trailing { Text(trailing).font(V2.mono(12)).foregroundStyle(V2.ink2) }
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(V2.ink3)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}

/// A light toast for failures and quiet confirmations (the web keeps these neutral, never red).
struct Toast: View {
    let text: String
    var body: some View {
        Text(text)
            .font(V2.font(13, .medium))
            .foregroundStyle(V2.dark)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(V2.cream, in: RoundedRectangle(cornerRadius: V2.r, style: .continuous))
    }
}

extension View {
    func box(fill: Color) -> some View { tile(fill) }
}

/// Older label chip, now a flat up2 tag with no colour (the web keeps state out of colour).
struct Tag: View {
    let text: String
    var icon: String? = nil
    var color: Color = V2.ink2
    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.system(size: 10, weight: .semibold)) }
            Text(text)
        }
        .font(V2.font(11, .medium))
        .foregroundStyle(V2.ink)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(V2.up2, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

/// `count(_:_:)` under a name that doesn't clash with methods called `count`.
func countLabel(_ n: Int, _ word: String) -> String { count(n, word) }
