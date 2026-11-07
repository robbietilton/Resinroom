import SwiftUI
import ResinroomCore

/// Prepare's layer bar, standing up beside the 3D view like the print: the top is the whole plate, and dragging
/// lower cuts the model at that layer. Issue ticks sit beside the track. The layer number shows only while you
/// use the bar: hovering, dragging, or a moment after an arrow-key step.
struct LayerBar: View {
    @ObservedObject var preview: PrintPreview
    let marks: [Int: Bool]
    @Environment(\.interfaceAccent) private var accent
    @State private var hovering = false
    @State private var dragging = false
    @State private var flashing = false
    private let inset: CGFloat = 14
    static let width: CGFloat = 26

    var body: some View {
        let count = preview.layerCount
        GeometryReader { geometry in
            let span = max(geometry.size.height - 2 * inset, 1)
            let x = geometry.size.width / 2
            let y = handleY(span: span)
            ZStack(alignment: .topLeading) {
                Capsule().fill(AppTheme.controlBackground)
                    .frame(width: 3, height: span).position(x: x, y: inset + span / 2)
                if preview.cutActive {
                    // What's left standing below the cut.
                    Capsule().fill(AppTheme.accentColor(accent))
                        .frame(width: 3, height: max(0, inset + span - y)).position(x: x, y: (y + inset + span) / 2)
                }
                Canvas { context, _ in
                    for (layer, error) in marks where count > 1 {
                        let my = inset + (1 - CGFloat(layer) / CGFloat(count - 1)) * span
                        context.fill(Path(roundedRect: CGRect(x: x - 10, y: my - 1, width: 6, height: 2), cornerRadius: 1),
                                     with: .color(error ? .red : AppTheme.warning))
                    }
                }.allowsHitTesting(false)
                if count > 0 {
                    Circle().fill(preview.cutActive ? AppTheme.accentColor(accent) : AppTheme.controlTint)
                        .frame(width: 11, height: 11).position(x: x, y: y)
                    if hovering || dragging || flashing {
                        label.fixedSize().frame(width: 0, height: 0, alignment: .trailing).position(x: -4, y: y)
                            .allowsHitTesting(false)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                guard count > 1 else { return }
                dragging = true
                preview.setCut(layer(at: value.location.y, span: span))
            }.onEnded { _ in dragging = false })
        }
        .frame(width: Self.width)
        .opacity(count > 0 ? 1 : 0.4)
        .onHover { hovering = $0 }
        .modifier(LayerScroll(preview: preview))
        .task(id: preview.keyStepCount) {
            guard preview.keyStepCount > 0 else { return }
            flashing = true
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { flashing = false }
        }
        .accessibilityElement()
        .accessibilityLabel("Layer")
        .accessibilityValue(preview.cutActive ? "\(preview.layerIndex + 1) of \(count)" : "Whole plate")
        .accessibilityAdjustableAction { direction in preview.step(direction == .increment ? 1 : -1) }
    }

    private func handleY(span: CGFloat) -> CGFloat {
        let count = preview.layerCount
        guard count > 1, preview.cutActive else { return inset }
        return inset + (1 - CGFloat(preview.layerIndex) / CGFloat(count - 1)) * span
    }

    /// The layer under the pointer. Near an issue tick it snaps to that layer, so ticks are easy to hit.
    private func layer(at y: CGFloat, span: CGFloat) -> Int {
        let count = preview.layerCount
        let f = 1 - min(max((y - inset) / span, 0), 1)
        let raw = Int((f * CGFloat(count - 1)).rounded())
        let snap = marks.keys.min { abs(tickY($0, span) - y) < abs(tickY($1, span) - y) }
        if let snap, abs(tickY(snap, span) - y) <= 4 { return snap }
        return raw
    }
    private func tickY(_ layer: Int, _ span: CGFloat) -> CGFloat {
        inset + (1 - CGFloat(layer) / CGFloat(max(preview.layerCount - 1, 1))) * span
    }

    private var label: some View {
        let layer = preview.cutActive ? preview.layerIndex : preview.layerCount - 1
        let height = preview.height(of: layer).map { " · " + $0.formatted(.number.precision(.fractionLength(1))) + " mm" } ?? ""
        let text = preview.cutActive ? "\((layer + 1).formatted())\(height)" : "All \(preview.layerCount.formatted()) layers\(height)"
        return Text(text)
            .interfaceFont(11.5).monospacedDigit()
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}
