import SwiftUI

/// Thanh trượt mảnh với nấc rung như vòng khẩu độ. Kéo tương đối nên chạm nhầm không làm nhảy giá trị.
struct LuminaSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double
    let format: (Double) -> String

    @State private var startValue: Double?

    private let knob: CGFloat = 26
    private let detents = 40.0

    private var fraction: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }
    private var originFraction: Double { range.lowerBound < 0 ? -range.lowerBound / (range.upperBound - range.lowerBound) : 0 }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(title).foregroundStyle(.white.opacity(0.6))
                Spacer()
                Text(format(value)).monospacedDigit().foregroundStyle(.white)
            }
            .font(.footnote.weight(.medium))

            GeometryReader { geo in
                let travel = max(geo.size.width - knob, 1)
                let x: CGFloat = travel * CGFloat(fraction)
                let origin: CGFloat = travel * CGFloat(originFraction)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.18)).frame(height: 2)
                    Capsule().fill(.white)
                        .frame(width: abs(x - origin), height: 2)
                        .offset(x: min(x, origin) + knob / 2)
                    Circle().fill(.white).frame(width: knob, height: knob).offset(x: x)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { drag in
                            let start = startValue ?? value
                            startValue = start
                            let span = range.upperBound - range.lowerBound
                            let moved = Double(drag.translation.width / travel)
                            var next: Double = start + moved * span
                            if range.lowerBound < 0, abs(next) < span * 0.012 { next = 0 } // hít nhẹ về 0
                            value = min(max(next, range.lowerBound), range.upperBound)
                        }
                        .onEnded { _ in startValue = nil }
                )
                .onTapGesture(count: 2) { value = defaultValue }
            }
            .frame(height: 44)
        }
        .sensoryFeedback(.selection, trigger: Int((fraction * detents).rounded()))
        .accessibilityRepresentation {
            Slider(value: $value, in: range) { Text(title) }
                .accessibilityValue(format(value))
        }
    }
}
