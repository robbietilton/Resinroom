import SwiftUI
import ResinroomCore

/// Prepare's layer bar, standing up beside the 3D view like the print: the top is the whole plate, and dragging
/// lower cuts the model at that layer. Issues tint the track where they are. It is always there, so the 3D view keeps
/// its size; with nothing sliced yet it shows an empty track that does nothing.
struct LayerBar: View {
    @ObservedObject var preview: PrintPreview
    @AppStorage("test.nerv.warning") private var nervWarning = "" // TEMP: repaint when the colour under test changes.
    @Environment(\.colorScheme) private var colorScheme
    /// Layers with something to check, and whether any is an error.
    let issues: [(layers: ClosedRange<Int>, isError: Bool)]
    let enabled: Bool
    @State private var hovering = false
    /// The last slice's layer count, kept while the plate re-slices (hiding or showing a part) so the bar and its marks
    /// don't blink out for the moment there's no slice.
    @State private var lastCount = 0
    private let inset: CGFloat = 14
    static let width: CGFloat = 26

    var body: some View {
        let live = preview.layerCount
        let count = enabled ? (live > 0 ? live : preview.isOpening ? lastCount : 0) : 0
        GeometryReader { geometry in
            let span = max(geometry.size.height - 2 * inset, 1)
            let x = geometry.size.width / 2
            let y = handleY(span: span, count: count)
            ZStack(alignment: .topLeading) {
                Capsule().fill(AppTheme.controlBackground)
                    .frame(width: 3, height: span).position(x: x, y: inset + span / 2)
                if count > 0 {
                    if preview.cutActive {
                        // What's left standing below the cut.
                        Capsule().fill(Color(white: 0.75))
                            .frame(width: 3, height: max(0, inset + span - y)).position(x: x, y: (y + inset + span) / 2)
                    }
                    // Issues tint the track itself: a run of layers is a segment, a single layer a short pill.
                    Canvas { context, _ in
                        guard count > 1 else { return }
                        func layerY(_ layer: Int) -> CGFloat { inset + (1 - CGFloat(layer) / CGFloat(count - 1)) * span }
                        for issue in issues.sorted(by: { !$0.isError && $1.isError }) { // Errors on top.
                            let top = layerY(issue.layers.upperBound), bottom = layerY(issue.layers.lowerBound)
                            let height = max(6, bottom - top), mid = (top + bottom) / 2
                            context.fill(Path(roundedRect: CGRect(x: x - 2, y: mid - height / 2, width: 4, height: height), cornerRadius: 2),
                                         with: .color(issue.isError ? .red : AppTheme.warningPlain))
                        }
                    }.allowsHitTesting(false)
                    // At rest it blends in; reaching for it or cutting makes it stand out: grey to white in Dark, the
                    // other way round in Light, where white is the quiet one.
                    let active = preview.cutActive || hovering
                    let rest = colorScheme == .light ? Color.white : Color(white: 0.55)
                    let inUse = colorScheme == .light ? Color(white: 0.55) : Color.white
                    Circle().fill(onIssue ? AppTheme.warningPlain : active ? inUse : rest)
                        .overlay(Circle().strokeBorder(.black.opacity(0.25), lineWidth: 0.5))
                        .frame(width: 11, height: 11).position(x: x, y: y)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                guard count > 1 else { return }
                preview.setCut(layer(at: value.location.y, span: span, count: count))
            }.onEnded { _ in
                NSApp.keyWindow?.focusViewport() // So the arrow keys and Esc work straight after dragging.
            })
            .allowsHitTesting(count > 1)
        }
        .frame(width: Self.width)
        .onChange(of: preview.layerCount) { _, n in if n > 0 { lastCount = n } }
        .onAppear { if preview.layerCount > 0 { lastCount = preview.layerCount } }
        .onHover { hovering = $0 && enabled }
        .modifier(LayerScroll(preview: preview))
        .accessibilityElement()
        .accessibilityLabel("Layer")
        .accessibilityValue(count == 0 ? "Nothing sliced" : preview.cutActive ? "\(preview.layerIndex + 1) of \(count)" : "Whole plate")
        .accessibilityAdjustableAction { direction in
            if count > 1 { preview.step(direction == .increment ? 1 : -1) }
        }
    }

    private var onIssue: Bool {
        preview.cutActive && issues.contains { $0.layers.contains(preview.layerIndex) }
    }

    private func handleY(span: CGFloat, count: Int) -> CGFloat {
        guard count > 1, preview.cutActive else { return inset }
        return inset + (1 - CGFloat(preview.layerIndex) / CGFloat(count - 1)) * span
    }

    /// The layer under the pointer. Near an issue it snaps to where the issue starts, so short ones are easy to hit.
    private func layer(at y: CGFloat, span: CGFloat, count: Int) -> Int {
        func tickY(_ layer: Int) -> CGFloat { inset + (1 - CGFloat(layer) / CGFloat(max(count - 1, 1))) * span }
        let f = 1 - min(max((y - inset) / span, 0), 1)
        let raw = Int((f * CGFloat(count - 1)).rounded())
        let snap = issues.map(\.layers.lowerBound).min { abs(tickY($0) - y) < abs(tickY($1) - y) }
        if let snap, abs(tickY(snap) - y) <= 4 { return snap }
        return raw
    }
}
