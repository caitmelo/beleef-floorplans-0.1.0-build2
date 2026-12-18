import SwiftUI

struct SolidAction: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 8)
            .background(enabled ? Palette.teal : Color.secondary.opacity(0.28), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .foregroundStyle(.white)
            .opacity(configuration.isPressed ? 0.80 : 1)
    }
}

extension View {
    func fieldCard(padding: CGFloat = 16) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct MarkIcon: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Palette.ink)
            BrandOutline()
                .stroke(Palette.mint, style: StrokeStyle(lineWidth: 3.1, lineCap: .square, lineJoin: .miter))
                .padding(10)
        }
        .frame(width: 46, height: 46)
    }
}

struct BrandOutline: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height) }
        p.move(to: point(0.47, 0.95))
        p.addLine(to: point(0.08, 0.95))
        p.addLine(to: point(0.08, 0.06))
        p.addLine(to: point(0.78, 0.06))
        p.addLine(to: point(0.78, 0.49))
        p.addLine(to: point(0.94, 0.49))
        p.addLine(to: point(0.94, 0.95))
        p.addLine(to: point(0.78, 0.95))
        p.move(to: point(0.78, 0.49))
        p.addLine(to: point(0.46, 0.49))
        return p
    }
}

struct NoticeLine: View {
    let message: String
    var body: some View {
        Label {
            Text(message).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.circle")
        }
        .foregroundStyle(Palette.amber)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FieldSection: View {
    let title: String
    var detail: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.bold()).foregroundStyle(Palette.ink)
            Spacer()
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
        }.padding(.top, 4)
    }
}

struct FloorMiniature: View {
    let scan: FieldScan
    var body: some View {
        Canvas { graphics, size in
            let lines = scan.segments.filter(\.appearsOnDrawing)
            let xs = lines.flatMap { [$0.start.x, $0.end.x] }
            let ys = lines.flatMap { [$0.start.y, $0.end.y] }
            guard let x = xs.min(), let y = ys.min(), let maxX = xs.max(), let maxY = ys.max() else { return }
            let scale = min((size.width - 8) / max(0.1, CGFloat(maxX - x)), (size.height - 8) / max(0.1, CGFloat(maxY - y)))
            func map(_ p: PlanPoint) -> CGPoint {
                CGPoint(x: size.width / 2 + scale * CGFloat(p.x - (x + maxX) / 2),
                        y: size.height / 2 + scale * CGFloat(p.y - (y + maxY) / 2))
            }
            for segment in lines {
                var path = Path()
                path.move(to: map(segment.start))
                path.addLine(to: map(segment.end))
                let color = segment.hasWeakReading ? Palette.amber : (segment.kind == .wall ? Palette.ink : Palette.teal)
                graphics.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.3, lineCap: .square))
            }
        }
        .padding(8)
        .frame(width: 74, height: 74)
        .background(Palette.mint.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityHidden(true)
    }
}
