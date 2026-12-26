import SwiftUI

/// The options panel: a little winter window on top, controls below.
struct SnowPanel: View {
    @EnvironmentObject var snow: SnowController
    @State var showsOptions = false

    var body: some View {
        VStack(spacing: 0) {
            WinterScene(isOn: snow.isSnowing, isSeen: snow.isMenuOpen, amount: snow.hasSnowfall && !snow.isStill ? snow.amount : nil)
                .frame(height: 128)
                .overlay(alignment: .bottom) { header }
            VStack(spacing: 14) {
                Group {
                    decorations
                    slider.padding(.horizontal, 4).disabled(!snow.hasSnowfall || snow.isStill).opacity(snow.hasSnowfall && !snow.isStill ? 1 : 0.35)
                        .animation(.easeInOut(duration: 0.25), value: snow.hasSnowfall)
                    HStack(spacing: 8) {
                        ActionButton(title: "Send Santa", action: snow.sendSanta) { SleighIcon() }
                            .disabled(!snow.hasSanta).opacity(snow.hasSanta ? 1 : 0.4)
                        ActionButton(title: "Light fireworks", action: snow.lightFireworks) {
                            Image(systemName: "sparkles").font(.system(size: 17, weight: .medium))
                                .foregroundStyle(LinearGradient(colors: [.pink, .orange, .yellow], startPoint: .bottomLeading, endPoint: .topTrailing))
                        }
                    }
                }
                .disabled(!snow.isSnowing)
                .opacity(snow.isSnowing ? 1 : 0.4)
                .animation(.easeInOut(duration: 0.25), value: snow.isSnowing)
                if let v = snow.newVersion { UpdateRow(version: v) }
                Divider().opacity(0.6)
                footer
                if showsOptions { options.transition(.opacity) }
            }
            .padding(EdgeInsets(top: 14, leading: 14, bottom: 12, trailing: 14))
        }
        .frame(width: PanelController.width)
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Desktop Snow").font(.system(size: 19, weight: .semibold, design: .rounded))
                Text(snow.isSnowing ? snow.amountLabel : "Paused").font(.system(size: 12, weight: .medium, design: .rounded))
                    .opacity(0.85).contentTransition(.opacity)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.45), radius: 4, y: 1)
            Spacer()
if !snow.isSnowing {
                Button { snow.isSnowing = true } label: {
                    Text("Turn on").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Color(red: 0.10, green: 0.20, blue: 0.42))
                        .padding(.horizontal, 13).padding(.vertical, 6).background(Capsule().fill(.white)).contentShape(Capsule())
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(EdgeInsets(top: 0, leading: 16, bottom: 12, trailing: 14))
    }

    private var slider: some View {
        HStack(spacing: 10) {
            Image(systemName: "snowflake").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            SnowSlider(value: $snow.amount, range: 0.25...3)
            Image(systemName: "snowflake").font(.system(size: 17, weight: .semibold)).foregroundStyle(.secondary)
        }
    }

    private var where_: some View {
        HStack(spacing: 4) {
            PlaceButton(title: "Everywhere", symbol: "macwindow.on.rectangle", isOn: !snow.behindWindows) { snow.behindWindows = false }
            PlaceButton(title: "Desktop only", symbol: "menubar.dock.rectangle", isOn: snow.behindWindows) { snow.behindWindows = true }
        }
        .padding(3)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }

    private var decorations: some View {
        HStack(spacing: 7) {
            DecorTile(title: "Snow", symbol: "snowflake", tint: Color(red: 0.24, green: 0.55, blue: 0.98), isOn: $snow.hasSnowfall, help: "Falling snow")
            DecorTile(title: "Frost", symbol: "thermometer.snowflake", tint: Color(red: 0.25, green: 0.76, blue: 0.86), isOn: $snow.hasFrost, help: "Ice in the corners; wipe it away with the pointer")
            DecorTile(title: "Lights", symbol: "lightbulb.fill", tint: Color(red: 0.98, green: 0.66, blue: 0.16), isOn: $snow.hasLights, help: "String lights under the menu bar")
            DecorTile(title: "Tree", symbol: "fir", tint: Color(red: 0.16, green: 0.60, blue: 0.34), isOn: $snow.hasTree, help: "A Christmas tree on your desktop, and now and then a snowman; click it to light it up")
            DecorTile(title: "Santa", symbol: "gift.fill", tint: Color(red: 0.89, green: 0.23, blue: 0.27), isOn: $snow.hasSanta, help: "Santa flies by now and then")
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            Button { withAnimation(.easeInOut(duration: PanelController.time)) { showsOptions.toggle() } } label: {
                HStack(spacing: 5) {
                    Text("Options")
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(showsOptions ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .accessibilityValue(showsOptions ? "Shown" : "Hidden")
            Spacer()
            if snow.newVersion == nil {
                Button(snow.updateNote ?? "Check for Updates", action: snow.checkForUpdateNow).contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: snow.updateNote)
            }
            Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
        .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).padding(.horizontal, 4)
    }

    /// Things people set once.
    private var options: some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Snow and frost").font(.system(size: 12.5))
                where_
            }
            OptionRow("Snow settles on windows and the Dock", isOn: $snow.hasPiles)
            OptionRow("Snow inside the wallpaper", isOn: $snow.hasWallpaperSnow)
            OptionRow("Fireworks at New Year", isOn: $snow.hasFireworks)
            OptionRow("Sounds", isOn: $snow.hasSounds)
            OptionRow("Ease off on battery", isOn: $snow.savesBattery)
            OptionRow("Tell me about new versions", isOn: $snow.checksForUpdates)
            OptionRow("Open at login", isOn: Binding(get: { snow.opensAtLogin }, set: { snow.setOpensAtLogin($0) }))
            if let error = snow.loginError {
                Text(error).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// Holds the panel still at the top while the popover's bottom edge moves to
/// fit it. Left to themselves the two animate separately, and it all jumps.
@MainActor
final class PanelController: NSViewController {
    static let width: CGFloat = 316, time = 0.22
    private unowned let popover: NSPopover
    private let host: NSView
    private var link: CADisplayLink?
    private var from: CGFloat = 0, to: CGFloat = 0, began: CFTimeInterval = 0

    init(snow: SnowController, popover: NSPopover) {
        self.popover = popover
        let relay = Relay()
        let root = SnowPanel().environmentObject(snow).fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { g in Color.clear.onChange(of: g.size.height, initial: true) { relay.act($1) } })
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.86)) // readable over anything
        let h = NSHostingView(rootView: root)
        h.sizingOptions = []
        host = h
        super.init(nibName: nil, bundle: nil)
        to = NSHostingController(rootView: SnowPanel().environmentObject(snow)).sizeThatFits(in: CGSize(width: Self.width, height: 5000)).height
        popover.contentSize = CGSize(width: Self.width, height: to)
        relay.act = { [weak self] in self?.fit($0) }
    }
    required init?(coder: NSCoder) { fatalError() }
    private final class Relay { var act: (CGFloat) -> Void = { _ in } }

    override func loadView() {
        view = NSView(frame: CGRect(x: 0, y: 0, width: Self.width, height: to))
        view.clipsToBounds = true
        // Taller than it ever needs to be, so its layout never changes with the popover's.
        host.frame = CGRect(x: 0, y: to - 1000, width: Self.width, height: 1000)
        host.autoresizingMask = [.minYMargin] // keeps to the top
        view.addSubview(host)
    }

    private func fit(_ height: CGFloat) {
        guard height > 0, abs(height - to) > 0.5 else { return }
        (from, to, began) = (popover.contentSize.height, height, CACurrentMediaTime())
        guard popover.isShown, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return resize(to) }
        guard link == nil else { return }
        link = view.displayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func step() {
        let u = min(1, (CACurrentMediaTime() - began) / Self.time), k = u * u * (3 - 2 * u)
        resize(from + (to - from) * k)
        if u >= 1 { link?.invalidate(); link = nil }
    }

    private func resize(_ height: CGFloat) {
        let animates = popover.animates
        popover.animates = false // it would add its own movement
        popover.contentSize = CGSize(width: Self.width, height: height.rounded())
        popover.animates = animates
    }
}

// MARK: - The winter window

/// Hills, pines and a moon, with snow falling as heavily as it is outside.
struct WinterScene: View {
    let isOn: Bool, isSeen: Bool
    let amount: Double? // nil when no snow is falling

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: !isOn || !isSeen || amount == nil)) { time in
            Canvas(opaque: true) { ctx, size in draw(&ctx, size, time.date.timeIntervalSinceReferenceDate) }
        }
        .saturation(isOn ? 1 : 0.35)
        .brightness(isOn ? 0 : -0.08)
        .animation(.easeInOut(duration: 0.4), value: isOn)
    }

    private func draw(_ c: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let all = CGRect(origin: .zero, size: s)
        c.fill(Path(all), with: .linearGradient(Gradient(colors: [Color(red: 0.05, green: 0.10, blue: 0.26), Color(red: 0.14, green: 0.27, blue: 0.52), Color(red: 0.45, green: 0.55, blue: 0.76)]),
                                                startPoint: .zero, endPoint: CGPoint(x: 0, y: s.height * 0.95)))
        var rng = Seeded(state: 11)
        for _ in 0..<34 {
            let p = CGPoint(x: .random(in: 0...s.width, using: &rng), y: .random(in: 0...s.height * 0.5, using: &rng)), r = CGFloat.random(in: 0.4...1, using: &rng)
            c.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: r * 2, height: r * 2)), with: .color(.white.opacity(.random(in: 0.3...0.85, using: &rng))))
        }
        let moon = CGPoint(x: s.width * 0.80, y: s.height * 0.30)
        c.fill(Path(all), with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.96, blue: 0.84).opacity(0.42), .clear]), center: moon, startRadius: 8, endRadius: 78))
        c.fill(Path(ellipseIn: CGRect(x: moon.x - 13, y: moon.y - 13, width: 26, height: 26)),
               with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.99, blue: 0.94), Color(red: 0.95, green: 0.90, blue: 0.76)]), center: CGPoint(x: moon.x - 4, y: moon.y - 4), startRadius: 0, endRadius: 18))
        ridge(&c, s, base: 0.66, height: 0.13, wave: 1.7, shift: 0.4, top: Color(red: 0.42, green: 0.53, blue: 0.75), bottom: Color(red: 0.34, green: 0.45, blue: 0.68))
        for i in 0..<15 { pine(&c, CGPoint(x: (CGFloat(i) + .random(in: 0.1...0.9, using: &rng)) * s.width / 15, y: s.height * .random(in: 0.73...0.77, using: &rng)), .random(in: 15...25, using: &rng), far: true) }
        ridge(&c, s, base: 0.78, height: 0.08, wave: 1.2, shift: 2.4, top: Color(red: 0.60, green: 0.70, blue: 0.88), bottom: Color(red: 0.36, green: 0.47, blue: 0.70))
        for x in [0.03, 0.53, 0.62, 0.71, 0.96] { pine(&c, CGPoint(x: x * s.width, y: s.height * .random(in: 0.86...0.93, using: &rng)), .random(in: 34...50, using: &rng), far: false) }
        // Darker towards the bottom, so the title reads.
        c.fill(Path(CGRect(x: 0, y: s.height * 0.5, width: s.width, height: s.height * 0.5)),
               with: .linearGradient(Gradient(colors: [.clear, Color(red: 0.05, green: 0.09, blue: 0.22).opacity(0.62)]), startPoint: CGPoint(x: 0, y: s.height * 0.5), endPoint: CGPoint(x: 0, y: s.height)))
        let n = amount.map { Int(26 + $0 * 34) } ?? 0
        for i in 0..<n {
            var f = Seeded(state: UInt64(i + 1) &* 7919)
            let z = Double.random(in: 0.35...1, using: &f), speed = 9 + z * 20, x0 = Double.random(in: 0...1, using: &f), y0 = Double.random(in: 0...1, using: &f), ph = Double.random(in: 0...6, using: &f)
            let y = (y0 * 140 + t * speed).truncatingRemainder(dividingBy: s.height + 12) - 6
            let x = (x0 * s.width + t * 4 * z + sin(t * 0.7 + ph) * 6).truncatingRemainder(dividingBy: s.width + 12) - 6
            let r = 0.7 + z * 1.6
            c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.35 + z * 0.55)))
        }
    }

    private func ridge(_ c: inout GraphicsContext, _ s: CGSize, base: CGFloat, height: CGFloat, wave: CGFloat, shift: CGFloat, top: Color, bottom: Color) {
        var p = Path(); p.move(to: CGPoint(x: 0, y: s.height))
        for x in stride(from: CGFloat(0), through: s.width, by: 4) {
            let u = x / s.width * 2 * .pi
            p.addLine(to: CGPoint(x: x, y: s.height * (base - height * (0.6 * sin(u * wave + shift) + 0.4 * sin(u * wave * 2.3 + shift * 3)) * 0.6)))
        }
        p.addLine(to: CGPoint(x: s.width, y: s.height)); p.closeSubpath()
        c.fill(p, with: .linearGradient(Gradient(colors: [top, bottom]), startPoint: CGPoint(x: 0, y: s.height * (base - height)), endPoint: CGPoint(x: 0, y: s.height)))
    }

    private func pine(_ c: inout GraphicsContext, _ foot: CGPoint, _ h: CGFloat, far: Bool) {
        let dark = far ? Color(red: 0.20, green: 0.32, blue: 0.50) : Color(red: 0.05, green: 0.16, blue: 0.22), snow = far ? Color.white.opacity(0.35) : Color(red: 0.88, green: 0.94, blue: 1).opacity(0.9)
        for i in 0..<4 {
            let k = CGFloat(i), top = foot.y - h + k * h * 0.2, w = h * (0.13 + k * 0.068), low = top + h * 0.36
            var p = Path(); p.move(to: CGPoint(x: foot.x, y: top)); p.addLine(to: CGPoint(x: foot.x + w, y: low))
            p.addQuadCurve(to: CGPoint(x: foot.x - w, y: low), control: CGPoint(x: foot.x, y: low - h * 0.06)); p.closeSubpath()
            c.fill(p, with: .color(dark))
            var q = Path(); q.move(to: CGPoint(x: foot.x, y: top)); q.addLine(to: CGPoint(x: foot.x - w * 0.62, y: top + h * 0.22))
            q.addQuadCurve(to: CGPoint(x: foot.x + w * 0.30, y: top + h * 0.12), control: CGPoint(x: foot.x - w * 0.1, y: top + h * 0.13)); q.closeSubpath()
            c.fill(q, with: .color(snow))
        }
    }
}

// MARK: - Controls

struct SnowSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var body: some View {
        GeometryReader { g in
            let u = (value - range.lowerBound) / (range.upperBound - range.lowerBound), x = 11 + u * (g.size.width - 22)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10)).frame(height: 8)
                Capsule().fill(LinearGradient(colors: [Color(red: 0.62, green: 0.83, blue: 1), Color(red: 0.22, green: 0.52, blue: 0.96)], startPoint: .leading, endPoint: .trailing)).frame(width: x, height: 8)
                Circle().fill(.white).frame(width: 22, height: 22).shadow(color: .black.opacity(0.25), radius: 2.5, y: 1)
                    .overlay(Image(systemName: "snowflake").font(.system(size: 11, weight: .bold)).foregroundStyle(Color(red: 0.25, green: 0.55, blue: 0.95)).rotationEffect(.degrees(u * 300)))
                    .offset(x: x - 11)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                let v = min(1, max(0, (d.location.x - 11) / (g.size.width - 22)))
                value = range.lowerBound + v * (range.upperBound - range.lowerBound)
            })
        }
        .frame(height: 24)
        .accessibilityElement()
        .accessibilityLabel("Amount of snow")
        .accessibilityValue("\(Int(value / range.upperBound * 100)) percent")
        .accessibilityAdjustableAction { value = min(range.upperBound, max(range.lowerBound, value + ($0 == .increment ? 0.25 : -0.25))) }
    }
}

struct PlaceButton: View {
    @Environment(\.colorScheme) private var look
    let title: String, symbol: String, isOn: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.system(size: 12, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? .primary : .secondary)
                .frame(maxWidth: .infinity).padding(.vertical, 6)
                .background { if isOn { Capsule().fill(look == .dark ? Color.white.opacity(0.17) : .white).shadow(color: .black.opacity(0.16), radius: 1.5, y: 0.5) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct DecorTile: View {
    let title: String, symbol: String, tint: Color
    @Binding var isOn: Bool
    let help: String
    @State private var hovering = false
    var body: some View {
        Button { isOn.toggle() } label: {
            VStack(spacing: 6) {
                Group { if symbol == "fir" { Fir().frame(width: 17, height: 20) } else { Image(systemName: symbol).font(.system(size: 15, weight: .semibold)) } }
                    .foregroundStyle(isOn ? .white : Color.secondary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(isOn ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.primary.opacity(0.10))))
                    .shadow(color: isOn ? tint.opacity(0.4) : .clear, radius: 4, y: 1)
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(isOn ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(hovering ? 0.10 : 0.055)))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.18), value: isOn)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

/// SF Symbols has only broad-leaved trees.
struct Fir: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            for (top, low, half) in [(0.0, 0.40, 0.27), (0.20, 0.64, 0.39), (0.42, 0.87, 0.50)] {
                p.move(to: CGPoint(x: r.midX, y: r.minY + r.height * top))
                p.addLine(to: CGPoint(x: r.midX + r.width * half, y: r.minY + r.height * low))
                p.addLine(to: CGPoint(x: r.midX - r.width * half, y: r.minY + r.height * low))
                p.closeSubpath()
            }
            p.addRect(CGRect(x: r.midX - r.width * 0.09, y: r.minY + r.height * 0.86, width: r.width * 0.18, height: r.height * 0.14))
        }
    }
}

struct ActionButton<Icon: View>: View {
    let title: String
    let action: () -> Void
    @ViewBuilder let icon: Icon
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) { icon.frame(height: 22); Text(title).font(.system(size: 12, weight: .semibold)) }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(hovering ? 0.13 : 0.08)))
                .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
    }
}

/// Shown only when there's a newer version.
struct UpdateRow: View {
    let version: String
    @ObservedObject private var updater = Updater.shared
    private static let blue = Color(red: 0.22, green: 0.52, blue: 0.96)

    private var title: String { updater.step == .failed ? "Couldn’t update" : "Desktop Snow \(version) is out" }
    private var note: String {
        switch updater.step {
        case .ready: "You have \(Updates.current)"
        case .downloading(let share): "Downloading… \(Int(share * 100))%"
        case .installing: "Installing. It’ll reopen by itself."
        case .failed: "You still have \(Updates.current)"
        }
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(note).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
            }
            Spacer()
            switch updater.step {
            case .ready:
                if Updater.canInstall { button("Update") { updater.update(to: version) } } else { button("Get it", openPage) }
            case .downloading(let share):
                ZStack {
                    Circle().stroke(Self.blue.opacity(0.22), lineWidth: 2.5)
                    Circle().trim(from: 0, to: max(0.03, share)).stroke(Self.blue, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.25), value: share)
                }
                .frame(width: 20, height: 20).padding(.trailing, 4).accessibilityHidden(true)
            case .installing: ProgressView().controlSize(.small).padding(.trailing, 4)
            case .failed: button("Get it", openPage)
            }
        }
        .frame(minHeight: 32)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Self.blue.opacity(0.12)))
    }

    private func openPage() { NSWorkspace.shared.open(Updates.page) }
    private func button(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 13).padding(.vertical, 5).background(Capsule().fill(Self.blue)).contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

struct SleighIcon: View {
    private static let image = asset("sleigh-00")
    var body: some View {
        if let i = Self.image { Image(decorative: i, scale: 1).resizable().interpolation(.high).scaledToFit().frame(width: 32, height: 30) } else { Image(systemName: "gift.fill") }
    }
}

struct OptionRow: View {
    let title: String
    @Binding var isOn: Bool
    init(_ title: String, isOn: Binding<Bool>) { (self.title, _isOn) = (title, isOn) }
    var body: some View {
        HStack {
            Text(title).font(.system(size: 12.5))
            Spacer()
            Toggle(title, isOn: $isOn).toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
