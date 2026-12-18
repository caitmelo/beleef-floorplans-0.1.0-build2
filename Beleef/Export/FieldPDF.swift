import UIKit

enum PDFKind {
    case plan
    case inspection
}

enum FieldPDF {
    enum ExportError: LocalizedError {
        case noLevel, noRows, imageMissing(String), conflictingPhoto(String), invalidPDF

        var errorDescription: String? {
            switch self {
            case .noLevel: return "Add a level and capture a plan before exporting."
            case .noRows: return "Add a room and record your inspection before exporting."
            case .imageMissing(let reference):
                return "Photo \(reference) could not be read. Check the original before sharing the report."
            case .conflictingPhoto(let room):
                return "A photo in \(room) has more than one assignment. Check its room and item before exporting."
            case .invalidPDF: return "The PDF could not be opened after saving. Please try again."
            }
        }
    }
}

// Measurements in PDF points on A4. A private page writer owns every text rectangle.
// Headings and answers use the same, non-overlapping column widths.
@MainActor
private final class FieldPages {
    static let paper = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
    static let columns: [CGFloat] = [139, 70, 85, 70, 159]
    static let headings = ["Item", "Clean", "Undamaged", "Working", "Photo references"]
    static let headingSize: CGFloat = 10
    static let inset: CGFloat = 6

    let x: CGFloat = 36
    let right: CGFloat = 559
    let bottom: CGFloat = 774
    let width: CGFloat = 523
    let ink = UIColor(red: 0.075, green: 0.15, blue: 0.18, alpha: 1)
    let subtle = UIColor(red: 0.29, green: 0.37, blue: 0.40, alpha: 1)
    let teal = UIColor(red: 0.0, green: 0.38, blue: 0.32, alpha: 1)
    let faint = UIColor(red: 0.93, green: 0.96, blue: 0.95, alpha: 1)
    let amber = UIColor(red: 0.56, green: 0.29, blue: 0.02, alpha: 1)
    private let pdf: UIGraphicsPDFRendererContext
    let address: String
    let generated: String
    let sample: Bool
    var y: CGFloat = 0
    var page = 0
    var photoError: FieldPDF.ExportError?
    var context: CGContext { pdf.cgContext }

    init(_ renderer: UIGraphicsPDFRendererContext, address: String, sample: Bool) {
        self.pdf = renderer
        self.address = address
        self.sample = sample
        self.generated = Date().formatted(date: .abbreviated, time: .shortened)
    }

    private func line(_ raw: String, _ left: CGFloat, _ top: CGFloat, _ w: CGFloat, size: CGFloat = 10,
                      weight: UIFont.Weight = .regular, color: UIColor? = nil, align: NSTextAlignment = .left) {
        let value = raw.components(separatedBy: .newlines).joined(separator: " ") as NSString
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = .byTruncatingTail
        let rect = CGRect(x: left, y: top, width: w, height: ceil(size * 1.55))
        context.saveGState()
        context.clip(to: rect)
        value.draw(in: rect, withAttributes: [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color ?? ink, .paragraphStyle: style
        ])
        context.restoreGState()
    }

    private func band(_ rect: CGRect, color: UIColor) {
        context.setFillColor(color.cgColor)
        context.fill(rect)
    }

    func start(_ document: String, heading: String) {
        pdf.beginPage()
        page += 1
        line("beleef", x, 24, 130, size: 24, weight: .bold, color: teal)
        line(document, x + 140, 34, 220, weight: .semibold, color: subtle)
        line(sample ? "SAMPLE   /   DRAFT" : "DRAFT", right - 152, 34, 152, weight: .bold, color: amber, align: .right)
        band(CGRect(x: x, y: 62, width: width, height: 1), color: teal)
        line(heading, x, 74, width, size: 18, weight: .bold)
        line(address, x, 100, width, size: 11, color: subtle)
        band(CGRect(x: x, y: 789, width: width, height: 1), color: faint)
        line("Generated \(generated)", x, 799, 239, size: 9, color: subtle)
        line("Review before use", x + 239, 799, 175, size: 9, color: subtle)
        line("Page \(page)", right - 89, 799, 89, size: 9, weight: .semibold, align: .right)
        y = 130
    }

    private func cells(_ values: [String], widths: [CGFloat], heading: Bool, color: UIColor? = nil) {
        let h: CGFloat = heading ? 25 : 23
        band(CGRect(x: x, y: y, width: width, height: h), color: heading ? faint : .white)
        var left = x
        for pair in zip(values, widths) {
            let w = pair.1 - Self.inset * 2
            if heading {
                let f = UIFont.systemFont(ofSize: Self.headingSize, weight: .semibold)
                assert((pair.0 as NSString).size(withAttributes: [.font: f]).width <= w,
                       "PDF heading does not fit its own column")
            }
            line(pair.0, left + Self.inset, y + 6, w,
                 size: heading ? Self.headingSize : 9.5, weight: heading ? .semibold : .regular,
                 color: heading ? ink : color)
            left += pair.1
        }
        y += h
        band(CGRect(x: x, y: y, width: width, height: 0.5), color: faint)
    }

    /// Long notes always flow to a new page. Split at a word boundary when possible,
    /// falling back to a character boundary for long unbroken identifiers.
    private func paragraph(_ text: String, color: UIColor? = nil, continuation: () -> Void) {
        let body = UIFont.systemFont(ofSize: 10)
        let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        let maxWidth = width - Self.inset * 2
        let attrs: [NSAttributedString.Key: Any] = [.font: body, .paragraphStyle: style, .foregroundColor: color ?? ink]
        var rest = text[...]
        while !rest.isEmpty {
            if bottom - y < 40 { continuation() }
            let available = bottom - y - 7
            let limit = min(3500, rest.count)
            func measure(_ n: Int) -> CGFloat {
                let part = String(rest.prefix(n)) as NSString
                let r = part.boundingRect(with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude),
                                          options: options, attributes: attrs, context: nil)
                return ceil(r.height)
            }
            var take = limit
            if measure(limit) > available {
                var lo = 1
                var hi = limit
                while lo < hi {
                    let middle = (lo + hi + 1) / 2
                    if measure(middle) <= available { lo = middle } else { hi = middle - 1 }
                }
                take = lo
            }
            if take < rest.count, let split = rest.prefix(take).lastIndex(where: { $0.isWhitespace }) {
                let boundary = rest.distance(from: rest.startIndex, to: split) + 1
                if boundary > take / 2 { take = boundary }
            }
            let part = String(rest.prefix(take)) as NSString
            let height = measure(take) + 2
            part.draw(with: CGRect(x: x + Self.inset, y: y + 2, width: maxWidth, height: height),
                      options: options, attributes: attrs, context: nil)
            y += height + 5
            rest = rest.dropFirst(take)
        }
    }

    private func titleBar(_ name: String) {
        band(CGRect(x: x, y: y, width: width, height: 26), color: ink)
        line(name, x + 7, y + 6, width - 14, size: 11, weight: .semibold, color: .white)
        y += 26
    }

    // Keep the original indices to match the labels used on the plan, even if a
    // user excludes a surface. Unconfirmed openings are absent from both outputs.
    private func displayed(in scan: FieldScan) -> [(offset: Int, element: Segment)] {
        scan.segments.enumerated().filter { $0.element.appearsOnDrawing }
    }

    func plans(_ survey: Survey) {
        for level in survey.levels {
            start("FLOOR PLAN", heading: level.name)
            guard let scan = level.scan, !displayed(in: scan).isEmpty else {
                titleBar("No drawable survey for this level")
                y += 8
                paragraph("Capture or review this level before relying on the plan.", color: amber) {
                    self.start("FLOOR PLAN", heading: level.name)
                }
                if level.scan == nil {
                    for room in level.rooms {
                        guard let dimensions = room.measuredSize else { continue }
                        paragraph("Manual measurement / " + room.name + " / " + dimensions, color: teal) {
                            self.start("FLOOR PLAN", heading: level.name)
                        }
                    }
                }
                continue
            }
            let frame = CGRect(x: x, y: y, width: width, height: 528)
            context.saveGState()
            context.clip(to: frame)
            PlanPainter.draw(scan: scan, rooms: level.rooms, in: frame.insetBy(dx: 5, dy: 6), context: context)
            context.restoreGState()
            y = frame.maxY + 8
            let warningCount = scan.warnings.count + scan.wallAudit.count
            titleBar("Observed segments  /  \(scan.pendingCount) pending review  /  \(warningCount) warnings")
            y += 7
            line("Ink: observed walls     Dashed amber: uncertain walls     Teal: confirmed features",
                 x, y, width, size: 10, weight: .semibold, color: teal)
            line("Unconfirmed doors, openings and windows are omitted. No floor area has been inferred.",
                 x, y + 18, width, color: subtle)
            line("See segment schedule for lengths in metres. Verify dimensions on site before relying on them.",
                 x, y + 36, width, size: 9.5, color: subtle)
        }
        for level in survey.levels {
            guard let scan = level.scan else { continue }
            let columns: [CGFloat] = [50, 94, 80, 77, 105, 117]
            let labels = ["ID", "Feature", "Length", "Height", "Confidence", "Review"]
            func schedulePage() {
                start("SEGMENT SCHEDULE", heading: level.name)
                let recorded = scan.capturedAt.formatted(date: .abbreviated, time: .shortened)
                titleBar("Observed dimensions in metres  /  \(recorded)")
                cells(labels, widths: columns, heading: true)
            }
            schedulePage()
            paragraph("Property: " + survey.address, continuation: schedulePage)
            paragraph("Present confirms the feature only. All scan dimensions still need checking.", color: subtle, continuation: schedulePage)
            for (index, segment) in displayed(in: scan) {
                if y + 23 > bottom { schedulePage() }
                let status = segment.review == .confirmed ? "Present" : "Check on site"
                let length = String(format: "%.2f", segment.length)
                let height = String(format: "%.2f", segment.height)
                cells(["S\(index + 1)", segment.kind.rawValue.capitalized, length, height,
                       segment.confidence.rawValue.capitalized, status],
                      widths: columns, heading: false, color: segment.review == .confirmed ? ink : amber)
            }
            y += 10
            let omitted = scan.segments.count - displayed(in: scan).count
            if omitted > 0 {
                paragraph("\(omitted) excluded, invalid or unconfirmed features omitted from the drawing and schedule.",
                          color: amber, continuation: schedulePage)
            }
            for warning in scan.warnings + scan.wallAudit {
                paragraph("Check on site: " + warning, color: amber, continuation: schedulePage)
            }
            for room in level.rooms {
                if let dimensions = room.measuredSize {
                    paragraph("Manual measurement / " + room.name + " / " + dimensions,
                              color: teal, continuation: schedulePage)
                }
            }
            for room in level.rooms {
                if let span = scan.span(at: room.id) {
                    paragraph("Estimated wall spans at " + room.name + " marker: " + span.label +
                              ". Supports: " + span.source + ". Check against a tape or laser.",
                              color: subtle, continuation: schedulePage)
                }
            }
            let unplaced = level.rooms.filter { scan.roomAnchors[$0.id]?.isFinite != true }.map(\.name)
            if !unplaced.isEmpty {
                paragraph("Rooms without a plan marker: " + unplaced.joined(separator: ", "),
                          color: subtle, continuation: schedulePage)
            }
        }
    }

    private struct Exhibit {
        let id: UUID
        let key: String
        let location: String
        let subject: String
    }

    func inspection(_ survey: Survey, loadPhoto: (UUID) -> UIImage?) {
        var exhibits: [Exhibit] = []
        func referencesFor(_ ids: [UUID], in location: String, subject: String) -> String {
            var keys: [String] = []
            for id in ids {
                let key = String(format: "P%03d", exhibits.count + 1)
                exhibits.append(Exhibit(id: id, key: key, location: location, subject: subject))
                keys.append(key)
            }
            return keys.joined(separator: ", ")
        }
        func newSheet() { start("CONDITION REPORT", heading: "Property inspection") }
        newSheet()
        let notRecorded = "Not recorded"
        let inspector = survey.inspector.isEmpty ? notRecorded : survey.inspector
        let water = survey.waterReading.isEmpty ? notRecorded : survey.waterReading
        titleBar("Inspection details")
        y += 5
        paragraph("Property: " + survey.address, continuation: newSheet)
        let created = survey.createdAt.formatted(date: .abbreviated, time: .shortened)
        paragraph("Inspector: \(inspector)     /     Record created: \(created)", continuation: newSheet)
        paragraph("Start of tenancy", color: subtle, continuation: newSheet)
        paragraph("Water meter (manual): \(water)", continuation: newSheet)
        paragraph("\(survey.items.count) items     /     \(survey.remaining) need review     /     \(survey.notInspected) marked not inspected",
                  color: survey.remaining > 0 ? amber : teal, continuation: newSheet)
        if !survey.items.contains(where: { $0.answers.contains(where: { $0 != .unknown }) }) {
            paragraph("No checklist answers recorded. Unanswered items have no condition assessment.",
                      color: amber, continuation: newSheet)
        }
        paragraph("Y = Yes     N = No     NI = Not inspected     N/A = Not applicable     - = Unanswered     n/r = Not requested",
                  color: subtle, continuation: newSheet)
        paragraph("Field observations only. This draft is not a statutory tenancy form. Review it with the supporting photos.",
                  color: subtle, continuation: newSheet)
        if !survey.notes.isEmpty { paragraph("Property notes: " + survey.notes, continuation: newSheet) }
        for level in survey.levels {
            if level.rooms.isEmpty {
                if y + 64 > bottom { newSheet() }
                y += 10
                titleBar(level.name)
                paragraph("No rooms recorded on this level.", color: amber, continuation: newSheet)
            }
            for room in level.rooms {
                let location = level.name + "  /  " + room.name
                func roomPage() {
                    newSheet()
                    titleBar(location + " (continued)")
                }
                func resume() {
                    roomPage()
                    cells(Self.headings, widths: Self.columns, heading: true)
                }
                if y + 100 > bottom { newSheet() }
                y += 11
                titleBar(location)
                if let dimensions = room.measuredSize {
                    paragraph("Manual measurement: " + dimensions, color: teal, continuation: roomPage)
                }
                if !room.note.isEmpty { paragraph("Room notes: " + room.note, continuation: roomPage) }
                let roomRefs = referencesFor(room.photoIDs, in: location, subject: "Room overview")
                if !roomRefs.isEmpty { paragraph("Room photos: " + roomRefs, color: teal, continuation: roomPage) }
                if room.items.isEmpty {
                    paragraph("No items recorded.", color: amber, continuation: roomPage)
                    continue
                }
                var needsHeader = true
                for item in room.items {
                    let refs = referencesFor(item.photoIDs, in: location, subject: item.name)
                    let refsFit = (refs as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 9.5)]).width < 145
                    let longName = (item.name as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 9.5)]).width > 125
                    let detail = !item.note.isEmpty || item.needsEvidence || longName || !refsFit
                    let rowHeight: CGFloat = detail ? 65 : 23
                    if y + rowHeight + (needsHeader ? 25 : 0) > bottom {
                        roomPage()
                        needsHeader = true
                    }
                    if needsHeader {
                        cells(Self.headings, widths: Self.columns, heading: true)
                        needsHeader = false
                    }
                    func mark(_ a: Answer) -> String { a == .unknown ? "-" : a.short }
                    cells([item.name, mark(item.clean), mark(item.undamaged),
                           item.testsWorking ? mark(item.working) : "n/r", refsFit ? refs : "See below"],
                          widths: Self.columns, heading: false, color: item.needsReview || item.hasIssue ? amber : ink)
                    if longName { paragraph("Item: " + item.name, continuation: resume) }
                    if !refsFit { paragraph("Photos: " + refs, color: teal, continuation: resume) }
                    if item.needsEvidence {
                        paragraph("Review required. No note or item photo supports this answer.", color: amber, continuation: resume)
                    }
                    if !item.note.isEmpty {
                        paragraph(item.name + " / " + item.note, color: subtle, continuation: resume)
                    }
                }
            }
        }
        for (index, exhibit) in exhibits.enumerated() {
            if index % 4 == 0 { start("CONDITION REPORT", heading: "Photo evidence") }
            let column = CGFloat(index % 2)
            let row = CGFloat((index % 4) / 2)
            let left = x + column * 269
            let top = y + row * 322
            let box = CGRect(x: left, y: top + 56, width: 254, height: 246)
            line(exhibit.key, left, top, 50, size: 11, weight: .bold, color: teal)
            line(exhibit.subject, left + 50, top, 204, size: 11, weight: .semibold)
            line(exhibit.location, left, top + 19, 254, size: 10, color: subtle)
            line(survey.photoOrigins[exhibit.id] ?? "Source not recorded", left, top + 36, 254, size: 9, color: subtle)
            band(box, color: faint)
            // Release each decoded photograph before drawing the next one.
            let drawn: Bool = autoreleasepool {
                guard let photo = loadPhoto(exhibit.id), photo.size.width > 0, photo.size.height > 0 else { return false }
                let scale = min(box.width / photo.size.width, box.height / photo.size.height)
                let w = photo.size.width * scale
                let h = photo.size.height * scale
                photo.draw(in: CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h))
                return true
            }
            if !drawn {
                photoError = .imageMissing(exhibit.key + " (" + exhibit.location + " / " + exhibit.subject + ")")
                return
            }
        }
    }
}

extension FieldPDF {
    /// The caller presents only the returned URL. Failed or partial files are discarded.
    @MainActor
    static func export(_ project: Survey, kind: PDFKind, loadPhoto: (UUID) -> UIImage?) throws -> URL {
        let name: String
        switch kind {
        case .plan:
            guard project.levels.contains(where: { level in
                level.scan?.segments.contains(where: { $0.appearsOnDrawing }) == true
            }) else { throw ExportError.noLevel }
            name = "Beleef Floor Plan"
        case .inspection:
            guard !project.rooms.isEmpty else { throw ExportError.noRows }
            // Each photograph is assigned to one overview or specific checklist item.
            // Do not print contradictory evidence if a damaged file violates this rule.
            var seen = Set<UUID>()
            for room in project.rooms {
                let photoIDs = room.photoIDs + room.items.flatMap(\.photoIDs)
                guard photoIDs.allSatisfy({ seen.insert($0).inserted }) else {
                    throw ExportError.conflictingPhoto(room.name)
                }
            }
            name = "Beleef Condition Report"
        }
        let fileName = name + (project.isDemo ? " - Sample" : "") + " - Draft.pdf"
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let output = directory.appendingPathComponent(fileName)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            let format = UIGraphicsPDFRendererFormat()
            format.documentInfo = [kCGPDFContextTitle as String: name, kCGPDFContextCreator as String: "Beleef"]
            let renderer = UIGraphicsPDFRenderer(bounds: FieldPages.paper, format: format)
            var failure: ExportError?
            try renderer.writePDF(to: output) { context in
                let writer = FieldPages(context, address: project.address, sample: project.isDemo)
                switch kind {
                case .plan: writer.plans(project)
                case .inspection: writer.inspection(project, loadPhoto: loadPhoto)
                }
                failure = writer.photoError
            }
            if let failure { throw failure }
            guard let pdf = CGPDFDocument(output as CFURL), pdf.numberOfPages > 0 else { throw ExportError.invalidPDF }
            try files.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: output.path)
            return output
        } catch {
            try? files.removeItem(at: directory)
            throw error
        }
    }
}
