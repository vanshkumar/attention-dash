import SwiftUI

struct Dash: View {
    var glasses = false
    @State private var hovering = false
    @State private var jumps = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button { jumps += 1 } label: {
            Canvas { context, size in
                context.withCGContext { cg in
                    cg.scaleBy(x: size.width / 160, y: size.height / 148)
                    ClockArt(context: cg).runner(wink: hovering, glasses: glasses)
                }
            }.aspectRatio(160 / 148, contentMode: .fit)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .rotationEffect(.degrees(hovering && !reduceMotion ? -5 : 0))
        .animation(reduceMotion ? nil : .spring(duration: 0.28), value: hovering)
        .keyframeAnimator(initialValue: 0.0, trigger: jumps) { [reduceMotion] content, phase in
            content.offset(y: reduceMotion ? 0 : phase * 10)
                .rotationEffect(.degrees(reduceMotion ? 0 : phase * 9))
        } keyframes: { _ in
            CubicKeyframe(-1.0, duration: 0.14)
            CubicKeyframe(0.2, duration: 0.15)
            CubicKeyframe(0.0, duration: 0.10)
        }
        .accessibilityLabel("Make Dash jump")
        .help("Hi, I’m Dash!")
    }
}

struct Metric: View {
    let label: String
    let value: String
    let hint: String
    var tint: Color = .accent
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) { data }.buttonStyle(.plain)
            .onHover { hover = $0 }
    }

    private var data: some View {
        VStack(alignment: .leading, spacing: 5) {
            tint.opacity(hover ? 1 : 0.52).frame(height: 2).padding(.bottom, 6)
            Text(label).font(.system(size: 13, weight: .medium)).underline(hover)
            Text(value).font(.system(size: 36, weight: .medium, design: .serif))
                .foregroundStyle(tint)
            Text(hint).font(.callout)
        }
        .foregroundStyle(Color.muted)
        .lineLimit(1).minimumScaleFactor(0.8)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}
