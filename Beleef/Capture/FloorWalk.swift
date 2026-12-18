#if canImport(RoomPlan) && !targetEnvironment(simulator) && !targetEnvironment(macCatalyst)
import SwiftUI
import AVFoundation
import CoreImage
import ImageIO
import simd
import QuartzCore
import UIKit
@preconcurrency import ARKit
@preconcurrency import RoomPlan

// Reuse the context for the synchronous snapshot at each shutter press.
private let walkImageContext = CIContext(options: [.cacheIntermediates: false])

/// RoomCaptureView owns the ARSession delegate. Only observe its current frame,
/// without replacing that delegate or opening a second camera.
@objc(BeleefFreshWalkDelegate)
private final class WalkDelegate: NSObject, RoomCaptureViewDelegate {
    let result: (CapturedRoomData, Error?) -> Void

    init(result: @escaping (CapturedRoomData, Error?) -> Void) {
        self.result = result
        super.init()
    }

    required init?(coder: NSCoder) { return nil }
    func encode(with coder: NSCoder) {}

    func captureView(shouldPresent data: CapturedRoomData, error: Error?) -> Bool {
        result(data, error)
        // FloorWalk explicitly runs RoomBuilder for this room. No system result sheet.
        return false
    }

    func captureView(didPresent processedResult: CapturedRoom, error: Error?) {}
}

@MainActor
final class FloorWalk: ObservableObject {
    enum Stage: Equatable { case requesting, walking, processing, between, review, failed, closed }

    @Published private(set) var stage = Stage.requesting
    @Published private(set) var status = "Checking the camera…"
    @Published private(set) var stable = false
    @Published private(set) var savingPhoto = false
    @Published private(set) var feedback = ""
    @Published private(set) var photoCount = 0
    @Published private(set) var completed = 0
    @Published private(set) var draft: CaptureDraft?
    @Published private(set) var denied = false

    private(set) var preview: RoomCaptureView?
    private var delegate: WalkDelegate?
    private var rooms = [CapturedRoom]()
    private var warnings = [String]()
    private var pins = [CapturePin]()
    private var roomPins = [CapturePin]()
    private var started = false
    private var stoppingFloor = false
    private var activeBuild: UUID?
    private var renderingFloor: Bool { activeBuild != nil }
    private(set) var projectionFailed = false
    private var interrupted = false
    private var firstStable = false
    private var lastFrameTime: TimeInterval?
    private var frameAdvancedAt: CFTimeInterval?
    private var badSince: CFTimeInterval?
    private var processingSince: CFTimeInterval?
    private var feedbackUntil: CFTimeInterval = 0
    private var autoAttempts = Set<UUID>()
    private var stillSince: (room: UUID, pose: simd_float4x4, time: TimeInterval)?
    @Published private(set) var waitingForPhoto = false

    func prepare() async {
        guard stage == .requesting else { return }
        guard RoomCaptureSession.isSupported else {
            fail("Scanning needs an iPhone with LiDAR. You can still inspect rooms and add photos without a scan.")
            return
        }
        let authorised: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: authorised = true
        case .notDetermined: authorised = await AVCaptureDevice.requestAccess(for: .video)
        default: authorised = false
        }
        guard !Task.isCancelled, stage == .requesting else { return }
        guard authorised else {
            denied = true
            fail("Allow camera access in Settings, then open this floor again.")
            return
        }
        let view = RoomCaptureView(frame: .zero)
        let receiver = WalkDelegate { [weak self] data, error in
            Task { @MainActor [weak self] in
                await self?.received(data, error: error)
            }
        }
        view.isModelEnabled = false
        view.delegate = receiver
        delegate = receiver
        preview = view
        status = "Point the camera at a wall and move slowly."
        stage = .walking
    }

    func startIfNeeded() {
        guard stage == .walking, !started, let preview else { return }
        started = true
        badSince = CACurrentMediaTime()
        preview.captureSession.run(configuration: RoomCaptureSession.Configuration())
    }

    func startNext() {
        guard stage == .between, let preview else { return }
        guard freshFrame() != nil else {
            show("Return to the last doorway until tracking recovers.")
            return
        }
        // This is the SAME session. Never create a new world origin between rooms.
        started = true
        stoppingFloor = false
        stable = false
        lastFrameTime = nil
        frameAdvancedAt = nil
        feedback = ""
        badSince = nil
        stage = .walking
        preview.captureSession.run(configuration: RoomCaptureSession.Configuration())
    }

    func stopRoom(finishFloor: Bool) {
        guard stage == .walking, started, !savingPhoto, let preview else { return }
        guard freshFrame() != nil else {
            show("Hold still facing the last wall until tracking recovers.")
            return
        }
        stoppingFloor = finishFloor
        stage = .processing
        status = "Processing this room…"
        processingSince = CACurrentMediaTime()
        started = false
        preview.captureSession.stop(pauseARSession: finishFloor)
    }

    private func received(_ data: CapturedRoomData, error: Error?) async {
        guard stage != .closed, stage != .failed, stage != .review, !renderingFloor else { return }
        guard stage == .processing, error == nil else {
            fail(error?.localizedDescription ?? "Camera capture was interrupted. Rescan this floor to keep the walls aligned.")
            return
        }
        do {
            let room = try await RoomBuilder(options: []).capturedRoom(from: data)
            guard stage == .processing, !renderingFloor else { return }
            guard !room.walls.isEmpty else { throw CaptureProblem.noStraightWalls }
            rooms.append(room)
            completed = rooms.count
            pins.append(contentsOf: roomPins)
            roomPins.removeAll()
            processingSince = nil
            if stoppingFloor {
                await finish()
            } else {
                stage = .between
                feedback = ""
                status = "Keep the doorway in view. Stay on this floor."
            }
        } catch {
            guard stage == .processing, !renderingFloor else { return }
            fail(error.localizedDescription)
        }
    }

    func finish(onlyPart: Int? = nil) async {
        guard !rooms.isEmpty, !renderingFloor,
              stage == .processing || stage == .between || stage == .failed else { return }
        if let part = onlyPart {
            guard stage == .failed, rooms.count > 1, rooms.indices.contains(part) else { return }
        }
        var notices = warnings
        if interrupted {
            notices.append("The scan was interrupted. Only completed rooms could be retained. Check missing spaces.")
        }
        let token = UUID()
        activeBuild = token
        stage = .processing
        status = "Preparing your floor plan…"
        processingSince = CACurrentMediaTime()
        releaseCamera()
        do {
            let result = try await RoomProjection.build(rooms: rooms, pins: pins, warnings: notices,
                                                        onlyPart: onlyPart)
            // A timed-out request may finish while the user is recovering another room.
            guard activeBuild == token, stage == .processing else { return }
            activeBuild = nil
            processingSince = nil
            draft = result
            stage = .review
        } catch {
            guard activeBuild == token, stage == .processing else { return }
            fail(error.localizedDescription)
        }
    }

    var canKeepPrior: Bool { !rooms.isEmpty && !renderingFloor }

    func roomDescription(_ part: Int, names: [SurveyRoom]) -> String {
        guard rooms.indices.contains(part) else { return "" }
        let pinIDs = Set(pins.filter { $0.part == part }.map(\.roomID))
        let labels = names.filter { pinIDs.contains($0.id) }.map(\.name).joined(separator: ", ")
        let detail = labels.isEmpty ? "\(rooms[part].walls.count) walls" : labels
        return "Scan \(part + 1) · \(detail)"
    }

    func chooseAgain() {
        guard stage == .review, draft?.onlyPart != nil else { return }
        draft = nil
        status = "Choose a room scan. Only the selected room will appear on the plan."
        stage = .failed
    }

    func sceneChanged(_ phase: ScenePhase) {
        guard phase == .background, !renderingFloor,
              stage == .walking || stage == .between || stage == .processing else { return }
        // A new origin would be unsafe to splice into the previous one.
        fail("The app left the screen. To avoid shifted walls, this scan has stopped. Photos already saved are safe.")
    }

    private func releaseCamera() {
        preview?.delegate = nil
        if started { preview?.captureSession.stop(pauseARSession: true) }
        preview?.captureSession.arSession.pause()
        started = false
        preview = nil
        delegate = nil
    }

    func close() {
        activeBuild = nil
        processingSince = nil
        stage = .closed
        releaseCamera()
    }

    private func fail(_ message: String) {
        guard stage != .closed else { return }
        if renderingFloor { projectionFailed = true }
        else if !rooms.isEmpty { interrupted = true }
        activeBuild = nil
        processingSince = nil
        status = message
        stage = .failed
        releaseCamera()
    }

    private func freshFrame() -> ARFrame? {
        guard let frame = preview?.captureSession.arSession.currentFrame else { return nil }
        // Confirm that the camera is advancing before exposing its pixels. Never
        // assume AR frame timestamps and the UI clock share an epoch.
        let now = CACurrentMediaTime()
        if let last = lastFrameTime, frame.timestamp < last {
            fail("The camera timeline restarted. Start a new scan to avoid shifted walls.")
            return nil
        }
        if let last = lastFrameTime, frame.timestamp > last { frameAdvancedAt = now }
        lastFrameTime = frame.timestamp
        guard let advanced = frameAdvancedAt, now - advanced < 0.75,
              case .normal = frame.camera.trackingState else { return nil }
        return frame
    }

    /// Sample just the status four times a second. Never store a queue of ARFrames.
    func tick() {
        let now = CACurrentMediaTime()
        if !feedback.isEmpty, now > feedbackUntil { feedback = "" }
        if stage == .processing, let since = processingSince, now - since > 90 {
            fail("The scan took too long to process. Saved photos are still available.")
            return
        }
        guard stage == .between || (stage == .walking && started) else { return }
        let good = freshFrame() != nil
        guard stage == .walking || stage == .between else { return }
        if good != stable { stable = good }
        if good {
            badSince = nil
            firstStable = true
            let message = stage == .between
                ? "Keep the doorway in view. Stay on this floor."
                : "Walk slowly. Show the corners, then finish before the stairs."
            if message != status { status = message }
            return
        }
        let since = badSince ?? now
        badSince = since
        let message = firstStable
            ? "Pause and face the last wall you scanned."
            : "Move slowly across a well-lit wall."
        if message != status { status = message }
        if firstStable, now - since > 1.5 {
            let warning = "Tracking weakened during capture. Check the alignment of adjoining rooms."
            if !warnings.contains(warning) { warnings.append(warning) }
        }
        if now - since > (firstStable ? 10 : 20) {
            fail("Tracking was lost. The current room was stopped to avoid moving earlier walls. Saved photos are safe.")
        }
    }

    func pin(_ room: SurveyRoom) {
        guard stage == .walking, let frame = freshFrame() else {
            show("Wait until tracking is steady.")
            return
        }
        let p = frame.camera.transform.columns.3
        let location = PlanPoint(x: Double(p.x), y: Double(p.z))
        guard location.isFinite else { return }
        roomPins.removeAll { $0.roomID == room.id }
        roomPins.append(CapturePin(roomID: room.id, part: rooms.count, point: location))
        show("Pinned \(room.name) at your position.")
    }

    func show(_ message: String) {
        feedback = message
        feedbackUntil = CACurrentMediaTime() + 3.5
    }

    /// Opt-in only. A settled frame is evidence for a named room, never an
    /// item or a condition. Cap automatic attempts at one per selected room.
    func autoPhoto(room: SurveyRoom?, save: @escaping (UUID, Data) -> Bool) {
        guard stage == .walking, let room, !autoAttempts.contains(room.id),
              !savingPhoto, let frame = freshFrame() else {
            stillSince = nil
            if waitingForPhoto { waitingForPhoto = false }
            return
        }
        if !waitingForPhoto { waitingForPhoto = true }
        let pose = frame.camera.transform
        guard let old = stillSince, old.room == room.id,
              simd_distance(old.pose.columns.3, pose.columns.3) < 0.05,
              simd_dot(old.pose.columns.2, pose.columns.2) > 0.998,
              simd_dot(old.pose.columns.1, pose.columns.1) > 0.998 else {
            stillSince = (room.id, pose, frame.timestamp)
            return
        }
        guard frame.timestamp - old.time >= 1.25 else { return }
        waitingForPhoto = false
        stillSince = nil
        photograph(room, save: save)
    }

    func photograph(_ room: SurveyRoom, save: @escaping (UUID, Data) -> Bool) {
        guard stage == .walking, !savingPhoto, let frame = freshFrame() else {
            show("No fresh frame. Hold still and try again.")
            return
        }
        // Freeze both the user-selected room ID and the frame at tap time.
        autoAttempts.insert(room.id)
        let orientation: CGImagePropertyOrientation
        switch preview?.window?.windowScene?.interfaceOrientation {
        case .landscapeLeft: orientation = .down
        case .landscapeRight: orientation = .up
        case .portraitUpsideDown: orientation = .left
        default: orientation = .right
        }
        // CIImage is lazy. Render now so the worker never receives ARKit's pixel buffer.
        let image = CIImage(cvPixelBuffer: frame.capturedImage).oriented(orientation)
        guard let snapshot = walkImageContext.createCGImage(
            image, from: image.extent, format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB), deferred: false
        ) else {
            show("Photo could not be captured. Try again.")
            return
        }
        savingPhoto = true
        let encoding = Task.detached(priority: .userInitiated) { [snapshot] in
            autoreleasepool {
                UIImage(cgImage: snapshot).jpegData(compressionQuality: 0.90)
            }
        }
        Task { @MainActor [weak self] in
            let data = await encoding.value
            guard let self, self.stage != .closed else { return }
            self.savingPhoto = false
            guard let data, save(room.id, data) else {
                self.show("Photo could not be saved. Try again.")
                return
            }
            self.photoCount += 1
            self.show("Photo saved to \(room.name).")
        }
    }
}
#endif
