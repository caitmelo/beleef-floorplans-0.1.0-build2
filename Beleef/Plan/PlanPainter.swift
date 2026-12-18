import UIKit

/// A single, uniform projection for PDF output, on-screen drawing and inverse hit testing.
/// Y here is the plan's second horizontal axis, never elevation.
private struct PlanProjection {
    let centre: CGPoint
    let origin: CGPoint
    let scale: CGFloat

    init(world: CGRect, paper: CGRect) {
        centre = CGPoint(x: world.midX, y: world.midY)
        origin = CGPoint(x: paper.midX, y: paper.midY)
        scale = min(paper.width / max(world.width, 0.5), paper.height / max(world.height, 0.5))
    }

    func project(_ p: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + (p.x - centre.x) * scale, y: origin.y + (p.y - centre.y) * scale)
    }

    func unproject(_ p: CGPoint) -> CGPoint {
        CGPoint(x: centre.x + (p.x - origin.x) / scale, y: centre.y + (p.y - origin.y) / scale)
    }
}

private extension CGPoint {
    func distance(toSegment a: CGPoint, end b: CGPoint) -> CGFloat {
        let vx = b.x - a.x, vy = b.y - a.y
        let squared = vx * vx + vy * vy
        guard squared > 0 else { return hypot(x - a.x, y - a.y) }
        let fraction = min(1, max(0, ((x - a.x) * vx + (y - a.y) * vy) / squared))
        return hypot(x - a.x - fraction * vx, y - a.y - fraction * vy)
    }
}

enum PlanInk {
    static let wall = UIColor(red: 0.09, green: 0.16, blue: 0.18, alpha: 1)
    static let detail = UIColor(red: 0.00, green: 0.42, blue: 0.36, alpha: 1)
    static let warning = UIColor(red: 0.72, green: 0.36, blue: 0.05, alpha: 1)
    static let secondary = UIColor(red: 0.29, green: 0.35, blue: 0.37, alpha: 1)
    static let selection = UIColor(red: 0.10, green: 0.32, blue: 0.93, alpha: 1)
}

extension Segment {
    var planColor: UIColor {
        if hasWeakReading { return PlanInk.warning }
        return kind == .wall ? PlanInk.wall : PlanInk.detail
    }
}

private extension PlanPoint {
    var cg: CGPoint { CGPoint(x: x, y: y) }
}

private struct PlanLayout {
    struct Line {
        let number: Int
        let sample: Segment
        let a: CGPoint
        let b: CGPoint
    }

    let projection: PlanProjection
    let lines: [Line]
    let content: CGRect

    init?(scan: FieldScan, rect: CGRect, preview: UUID?) {
        guard rect.width >= 90, rect.height >= 90 else { return nil }
        let shown = scan.segments.enumerated().filter { _, s in
            s.appearsOnDrawing || (s.id == preview && s.isUsable)
        }
        guard let first = shown.first?.element else { return nil }
        var left = first.start.x, right = left, top = first.start.y, bottom = top
        for (_, s) in shown {
            left = min(left, min(s.start.x, s.end.x))
            right = max(right, max(s.start.x, s.end.x))
            top = min(top, min(s.start.y, s.end.y))
            bottom = max(bottom, max(s.start.y, s.end.y))
        }
        let bounds = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        let pad = min(38, min(rect.width, rect.height) * 0.105)
        let content = rect.insetBy(dx: 5, dy: 5).insetBottom(21)
        let transform = PlanProjection(world: bounds, paper: content.insetBy(dx: pad, dy: pad))
        self.content = content
        self.projection = transform
        self.lines = shown.map { i, segment in
            Line(number: i + 1, sample: segment, a: transform.project(segment.start.cg), b: transform.project(segment.end.cg))
        }
    }
}

private extension CGRect {
    func insetBottom(_ amount: CGFloat) -> CGRect {
        CGRect(x: minX, y: minY, width: width, height: height - amount)
    }
}

/// Static ink only. No wall extension, guessing the room perimeter, or clipping outside fragments.
enum PlanPainter {
    static func draw(scan: FieldScan, rooms: [SurveyRoom], in rect: CGRect, context: CGContext) {
        draw(scan: scan, rooms: rooms, in: rect, context: context, selected: nil)
    }

    static func hit(_ point: CGPoint, scan: FieldScan, rect: CGRect, selected: UUID?, radius: CGFloat) -> UUID? {
        guard let layout = PlanLayout(scan: scan, rect: rect, preview: selected) else { return nil }
        var best: UUID?
        var distance = radius
        for line in layout.lines {
            let d = point.distance(toSegment: line.a, end: line.b)
            if d < distance || (d == distance && line.sample.kind != .wall) {
                best = line.sample.id
                distance = d
            }
        }
        return best
    }

    static func location(_ point: CGPoint, scan: FieldScan, rect: CGRect) -> PlanPoint? {
        guard let layout = PlanLayout(scan: scan, rect: rect, preview: nil),
              layout.content.contains(point) else { return nil }
        let p = layout.projection.unproject(point)
        return PlanPoint(x: Double(p.x), y: Double(p.y))
    }

    static func draw(scan: FieldScan, rooms: [SurveyRoom], in rect: CGRect,
                     context c: CGContext, selected: UUID?) {
        guard rect.width > 0, rect.height > 0 else { return }
        c.saveGState()
        UIGraphicsPushContext(c)
        defer {
            UIGraphicsPopContext()
            c.restoreGState()
        }
        c.clip(to: rect)
        c.setFillColor(UIColor.white.cgColor)
        c.fill(rect)
        guard let layout = PlanLayout(scan: scan, rect: rect, preview: selected) else {
            let area = rect.insetBy(dx: 12, dy: 12)
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            ("No visible surfaces. Review the segment list." as NSString)
                .draw(in: area, withAttributes: [.font: UIFont.systemFont(ofSize: 12),
                                                 .foregroundColor: PlanInk.secondary, .paragraphStyle: style])
            return
        }
        let scale = layout.projection.scale
        let thickness = max(2.2, min(6.5, scale * 0.11)) // A stroke in points, not a wall-depth estimate.
        c.setLineCap(.butt)
        func stroke(_ line: PlanLayout.Line, color: UIColor, width: CGFloat, dash: [CGFloat] = []) {
            c.setStrokeColor(color.cgColor)
            c.setLineDash(phase: 0, lengths: dash)
            c.setLineWidth(width)
            c.beginPath()
            c.move(to: line.a)
            c.addLine(to: line.b)
            c.strokePath()
        }
        for l in layout.lines where l.sample.kind == .wall && l.sample.appearsOnDrawing {
            stroke(l, color: l.sample.planColor, width: thickness, dash: l.sample.hasWeakReading ? [5, 3] : [])
        }
        for l in layout.lines where l.sample.kind != .wall && l.sample.appearsOnDrawing {
            // The user confirmed this feature. Only its own measured span is symbolised.
            stroke(l, color: .white, width: thickness + 1)
            stroke(l, color: PlanInk.detail, width: 2.5, dash: l.sample.kind == .opening ? [3, 2] : [])
            if l.sample.kind == .window { stroke(l, color: .white, width: 0.9) }
            if l.sample.kind == .door {
                c.setFillColor(PlanInk.detail.cgColor)
                for p in [l.a, l.b] { c.fillEllipse(in: CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4)) }
            }
        }
        if let l = layout.lines.first(where: { $0.sample.id == selected }) {
            stroke(l, color: PlanInk.selection.withAlphaComponent(0.20), width: thickness + 10)
            stroke(l, color: PlanInk.selection, width: 3, dash: l.sample.appearsOnDrawing ? [] : [4, 3])
            c.setFillColor(PlanInk.selection.cgColor)
            for p in [l.a, l.b] { c.fillEllipse(in: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)) }
        }

        var occupied = [CGRect]()
        // Keep text within its own box. Short segments can still be inspected in the schedule.
        func label(_ value: String, at point: CGPoint, font: UIFont, ink: UIColor, fill: UIColor) -> Bool {
            let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
            let text = value as NSString
            let size = text.size(withAttributes: style)
            let box = CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                             width: size.width, height: size.height).insetBy(dx: -3, dy: -2)
            guard layout.content.contains(box), !occupied.contains(where: { $0.intersects(box) }) else { return false }
            // A line intersects this label only if it cuts one of its edges or lies entirely inside.
            for l in layout.lines where crosses(l.a, l.b, box.insetBy(dx: -thickness / 2, dy: -thickness / 2)) {
                return false
            }
            occupied.append(box.insetBy(dx: -2, dy: -1))
            fill.setFill()
            UIBezierPath(roundedRect: box, cornerRadius: 3).fill()
            text.draw(at: CGPoint(x: box.minX + 3, y: box.minY + 2), withAttributes: style)
            return true
        }
        var sizeLabels = [(String, CGPoint)]()
        for room in rooms {
            guard let anchor = scan.roomAnchors[room.id], anchor.isFinite,
                  abs(anchor.x) < 12_000, abs(anchor.y) < 12_000 else { continue }
            let name = room.name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            guard !name.isEmpty else { continue }
            let p = layout.projection.project(anchor.cg)
            let style = UIFont.systemFont(ofSize: 11, weight: .semibold)
            if label(name, at: p, font: style, ink: PlanInk.wall, fill: .white) {
                if let size = room.measuredSize {
                    sizeLabels.append(("Manual " + size, CGPoint(x: p.x, y: p.y + 18)))
                } else if let span = scan.span(at: room.id) {
                    sizeLabels.append(("Span ≈ " + span.label, CGPoint(x: p.x, y: p.y + 18)))
                }
            } else {
                // Never move a name to another room to make it fit. The dot preserves the placement.
                if layout.content.insetBy(dx: 3, dy: 3).contains(p), !occupied.contains(where: { $0.contains(p) }) {
                    c.setFillColor(PlanInk.detail.cgColor)
                    let dot = CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)
                    c.fillEllipse(in: dot)
                    occupied.append(dot.insetBy(dx: -2, dy: -2))
                }
            }
        }

        let priority = layout.lines.sorted { $0.sample.length > $1.sample.length }
        let dimFont = UIFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
        for (size, point) in sizeLabels {
            _ = label(size, at: point, font: dimFont, ink: PlanInk.detail, fill: .white)
        }
        for l in priority where l.sample.appearsOnDrawing {
            let dx = l.b.x - l.a.x, dy = l.b.y - l.a.y, distance = hypot(dx, dy)
            guard distance >= 17 else { continue }
            let mid = CGPoint(x: (l.a.x + l.b.x) / 2, y: (l.a.y + l.b.y) / 2)
            let s = l.sample
            let ref = "S\(l.number)"
            let full = ref + "  " + String(format: "%.2f m", s.length)
            let ink = s.hasWeakReading ? PlanInk.warning : (s.kind == .wall ? PlanInk.secondary : PlanInk.detail)
            tryLabel: for value in [full, ref] {
                let width = (value as NSString).size(withAttributes: [.font: dimFont]).width
                if value == full && distance < width * 0.66 { continue }
                let offset = thickness / 2 + 6 + (abs(dy) * width / 2 + abs(dx) * 6) / distance
                for d in [offset, -offset] {
                    let p = CGPoint(x: mid.x - dy / distance * d, y: mid.y + dx / distance * d)
                    if label(value, at: p, font: dimFont, ink: ink, fill: .white) { break tryLabel }
                }
            }
        }
        drawScale(in: rect, pixelsPerMetre: scale, context: c)
    }

    private static func crosses(_ a: CGPoint, _ b: CGPoint, _ box: CGRect) -> Bool {
        var from: CGFloat = 0
        var to: CGFloat = 1
        func clip(_ start: CGFloat, _ delta: CGFloat, _ low: CGFloat, _ high: CGFloat) -> Bool {
            if delta == 0 { return (low...high).contains(start) }
            let t1 = (low - start) / delta, t2 = (high - start) / delta
            from = max(from, min(t1, t2))
            to = min(to, max(t1, t2))
            return from <= to
        }
        return clip(a.x, b.x - a.x, box.minX, box.maxX) && clip(a.y, b.y - a.y, box.minY, box.maxY)
    }

    private static func drawScale(in rect: CGRect, pixelsPerMetre scale: CGFloat, context c: CGContext) {
        let options: [CGFloat] = [100, 50, 20, 10, 5, 2, 1, 0.5, 0.2, 0.1, 0.05]
        guard let m = options.first(where: { $0 * scale <= rect.width * 0.25 }), m * scale >= 8 else { return }
        let x = rect.minX + 12, y = rect.maxY - 14, end = x + scale * m
        c.setStrokeColor(PlanInk.wall.cgColor)
        c.setLineDash(phase: 0, lengths: [])
        c.setLineWidth(1)
        c.strokeLineSegments(between: [CGPoint(x: x, y: y), CGPoint(x: end, y: y),
                                       CGPoint(x: x, y: y - 3), CGPoint(x: x, y: y + 3),
                                       CGPoint(x: end, y: y - 3), CGPoint(x: end, y: y + 3)])
        (String(format: "%g m", Double(m)) as NSString).draw(at: CGPoint(x: end + 6, y: y - 6),
            withAttributes: [.font: UIFont.systemFont(ofSize: 9, weight: .medium), .foregroundColor: PlanInk.wall])
    }
}
