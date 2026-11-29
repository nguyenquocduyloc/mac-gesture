import Cocoa
import Foundation
import ApplicationServices
import Carbon.HIToolbox
import ServiceManagement

// ============================================================================
// MARK: - MultitouchSupport Framework Bridge
// ============================================================================

typealias MTContactCallbackFunction = @convention(c) (
    UnsafeMutableRawPointer,
    UnsafeMutableRawPointer,
    Int32,
    Double,
    Int32
) -> Void

private let mtFrameworkPath = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
private let mtFramework: UnsafeMutableRawPointer? = dlopen(mtFrameworkPath, RTLD_LAZY)

private let _MTDeviceCreateList: @convention(c) () -> CFArray = {
    guard let handle = mtFramework, let sym = dlsym(handle, "MTDeviceCreateList") else {
        fatalError("Cannot load MTDeviceCreateList")
    }
    return unsafeBitCast(sym, to: (@convention(c) () -> CFArray).self)
}()

private let _MTDeviceStart: @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32 = {
    guard let handle = mtFramework, let sym = dlsym(handle, "MTDeviceStart") else {
        fatalError("Cannot load MTDeviceStart")
    }
    return unsafeBitCast(sym, to: (@convention(c) (UnsafeMutableRawPointer, Int32) -> Int32).self)
}()

private let _MTDeviceStop: @convention(c) (UnsafeMutableRawPointer) -> Void = {
    guard let handle = mtFramework, let sym = dlsym(handle, "MTDeviceStop") else {
        fatalError("Cannot load MTDeviceStop")
    }
    return unsafeBitCast(sym, to: (@convention(c) (UnsafeMutableRawPointer) -> Void).self)
}()

private let _MTRegisterContactFrameCallback: @convention(c) (UnsafeMutableRawPointer, MTContactCallbackFunction) -> Void = {
    guard let handle = mtFramework, let sym = dlsym(handle, "MTRegisterContactFrameCallback") else {
        fatalError("Cannot load MTRegisterContactFrameCallback")
    }
    return unsafeBitCast(sym, to: (@convention(c) (UnsafeMutableRawPointer, MTContactCallbackFunction) -> Void).self)
}()

// ============================================================================
// MARK: - MTTouch Raw Memory Layout
// ============================================================================

let kNormXOffset = 32
let kNormYOffset = 36
var detectedStride: Int = 0

func detectStride(touchData: UnsafeMutableRawPointer, count: Int) -> Int {
    guard count >= 2 else { return 0 }
    let candidates = [64, 72, 80, 84, 88, 96, 104, 112, 128]
    for stride in candidates {
        let x = touchData.load(fromByteOffset: stride + kNormXOffset, as: Float.self)
        let y = touchData.load(fromByteOffset: stride + kNormYOffset, as: Float.self)
        if x >= 0.0 && x <= 1.0 && y >= 0.0 && y <= 1.0 && (x > 0.001 || y > 0.001) {
            return stride
        }
    }
    return 0
}

func readAveragePosition(touchData: UnsafeMutableRawPointer, count: Int) -> (x: Float, y: Float)? {
    guard detectedStride > 0, count > 0 else { return nil }
    var sumX: Float = 0, sumY: Float = 0, valid = 0
    for i in 0..<count {
        let base = detectedStride * i
        let x = touchData.load(fromByteOffset: base + kNormXOffset, as: Float.self)
        let y = touchData.load(fromByteOffset: base + kNormYOffset, as: Float.self)
        if x >= 0.0 && x <= 1.0 && y >= 0.0 && y <= 1.0 {
            sumX += x; sumY += y; valid += 1
        }
    }
    guard valid > 0 else { return nil }
    return (sumX / Float(valid), sumY / Float(valid))
}

// ============================================================================
// MARK: - Action Definitions
// ============================================================================

enum TapAction: String, CaseIterable {
    case none             = "none"
    case middleClick      = "middle_click"
    case rightClick       = "right_click"
    case searchGoogle     = "search_google"
    case closeTab         = "close_tab"
    case newTab           = "new_tab"
    case reopenTab        = "reopen_tab"
    case refreshPage      = "refresh_page"
    case copySelection    = "copy"
    case pasteClipboard   = "paste"
    case undo             = "undo"
    case missionControl   = "mission_control"
    case appExpose        = "app_expose"
    case launchpad        = "launchpad"
    case spotlight        = "spotlight"
    case customShortcut   = "custom_shortcut"

    var displayName: String {
        switch self {
        case .none:           return "Disabled"
        case .middleClick:    return "Middle Click"
        case .rightClick:     return "Right Click"
        case .searchGoogle:   return "Search Google / Open Link"
        case .closeTab:       return "Close Tab  (⌘W)"
        case .newTab:         return "New Tab  (⌘T)"
        case .reopenTab:      return "Reopen Closed Tab  (⇧⌘T)"
        case .refreshPage:    return "Refresh Page  (⌘R)"
        case .copySelection:  return "Copy  (⌘C)"
        case .pasteClipboard: return "Paste  (⌘V)"
        case .undo:           return "Undo  (⌘Z)"
        case .missionControl: return "Mission Control"
        case .appExpose:      return "App Exposé"
        case .launchpad:      return "Launchpad"
        case .spotlight:      return "Spotlight  (⌘Space)"
        case .customShortcut: return "Custom Shortcut"
        }
    }

    var category: String {
        switch self {
        case .none: return "Off"
        case .middleClick, .rightClick: return "Mouse"
        case .searchGoogle: return "Web"
        case .closeTab, .newTab, .reopenTab, .refreshPage: return "Browser"
        case .copySelection, .pasteClipboard, .undo: return "Edit"
        case .missionControl, .appExpose, .launchpad, .spotlight: return "System"
        case .customShortcut: return "Custom"
        }
    }

    var isEnabled: Bool { return self != .none }

    func execute() {
        guard self != .none else { return }
        switch self {
        case .none:             break
        case .middleClick:      simulateMiddleClick()
        case .rightClick:       simulateRightClick()
        case .searchGoogle:     searchSelectedTextWithGoogle()
        case .closeTab:         simulateKeyCombo(key: kVK_ANSI_W, flags: .maskCommand)
        case .newTab:           simulateKeyCombo(key: kVK_ANSI_T, flags: .maskCommand)
        case .reopenTab:        simulateKeyCombo(key: kVK_ANSI_T, flags: [.maskCommand, .maskShift])
        case .refreshPage:      simulateKeyCombo(key: kVK_ANSI_R, flags: .maskCommand)
        case .copySelection:    simulateKeyCombo(key: kVK_ANSI_C, flags: .maskCommand)
        case .pasteClipboard:   simulateKeyCombo(key: kVK_ANSI_V, flags: .maskCommand)
        case .undo:             simulateKeyCombo(key: kVK_ANSI_Z, flags: .maskCommand)
        case .missionControl:   openMissionControl()
        case .appExpose:        openAppExpose()
        case .launchpad:        openLaunchpad()
        case .spotlight:        simulateKeyCombo(key: kVK_Space, flags: .maskCommand)
        case .customShortcut:   break // handled separately with finger count context
        }
    }
}

// ── Multi-Tap Sequence ──

/// Pure state machine for consecutive taps of the same finger count.
/// Returns 1, 2, or 3 when the sequence resolves.
struct MultiTapSequence {
    private(set) var pendingCount: Int = 0
    private(set) var lastTapTime: TimeInterval?

    mutating func registerTap(at time: TimeInterval, window: TimeInterval) -> Int? {
        if let last = lastTapTime, time - last <= window {
            pendingCount += 1
        } else {
            pendingCount = 1
        }
        lastTapTime = time

        if pendingCount >= 3 {
            reset()
            return 3
        }
        return nil
    }

    mutating func flushIfExpired(now: TimeInterval, window: TimeInterval) -> Int? {
        guard pendingCount > 0, let last = lastTapTime, now - last >= window else {
            return nil
        }
        let count = pendingCount
        reset()
        return count // 1 or 2
    }

    func remaining(now: TimeInterval, window: TimeInterval) -> TimeInterval? {
        guard pendingCount > 0, let last = lastTapTime else { return nil }
        return max(0, last + window - now)
    }

    mutating func reset() {
        pendingCount = 0
        lastTapTime = nil
    }
}

// ── Gesture Slots & Custom Shortcuts ──

struct GestureSlot: Hashable {
    let fingerCount: Int
    let tapCount: Int
}

enum SwipeDirection: String, CaseIterable, Hashable {
    case up
    case down

    var displayName: String {
        switch self {
        case .up:   return "Swipe Up"
        case .down: return "Swipe Down"
        }
    }

    var shortLabel: String {
        switch self {
        case .up:   return "↑ Up"
        case .down: return "↓ Down"
        }
    }
}

struct SwipeSlot: Hashable {
    let fingerCount: Int
    let direction: SwipeDirection
}

struct CustomShortcut {
    var keyCode: Int
    var modifiers: UInt64 // CGEventFlags.rawValue

    var isEmpty: Bool { return keyCode == -1 }

    func execute() {
        guard !isEmpty else { return }
        simulateKeyCombo(key: keyCode, flags: CGEventFlags(rawValue: modifiers))
    }

    var displayString: String {
        guard !isEmpty else { return "Not set" }
        return formatShortcut(keyCode: keyCode, modifiers: CGEventFlags(rawValue: modifiers))
    }
}

var customShortcuts: [GestureSlot: CustomShortcut] = [:]
var customSwipeShortcuts: [SwipeSlot: CustomShortcut] = [:]

func customShortcut(for slot: GestureSlot) -> CustomShortcut {
    return customShortcuts[slot] ?? CustomShortcut(keyCode: -1, modifiers: 0)
}

func setCustomShortcut(_ shortcut: CustomShortcut, for slot: GestureSlot) {
    customShortcuts[slot] = shortcut
}

func customSwipeShortcut(for slot: SwipeSlot) -> CustomShortcut {
    return customSwipeShortcuts[slot] ?? CustomShortcut(keyCode: -1, modifiers: 0)
}

func setCustomSwipeShortcut(_ shortcut: CustomShortcut, for slot: SwipeSlot) {
    customSwipeShortcuts[slot] = shortcut
}

func executeGestureAction(action: TapAction, slot: GestureSlot) {
    if action == .searchGoogle {
        searchSelectedTextWithGoogle(prepared: consumePreparedSearchCopy(for: slot.fingerCount))
        return
    }

    if let prepared = preparedSearchCopy {
        preparedSearchCopy = nil
        let sameApp = NSWorkspace.shared.frontmostApplication?.processIdentifier == prepared.appPID
        if action == .copySelection && sameApp {
            // The speculative copy already produced the clipboard contents.
            return
        }
        restorePreparedClipboard(prepared)
    }

    if action == .customShortcut {
        customShortcut(for: slot).execute()
    } else {
        action.execute()
    }
}

func executeGestureAction(action: TapAction, swipeSlot: SwipeSlot) {
    // A swipe supersedes any pending tap sequence; never reuse its copy.
    discardPreparedSearchCopy()

    if action == .customShortcut {
        customSwipeShortcut(for: swipeSlot).execute()
    } else {
        action.execute()
    }
}

// ============================================================================
// MARK: - 4-Finger Tap Sequence
// ============================================================================

let browserBundleIDs: Set<String> = [
    "com.apple.Safari",
    "com.apple.SafariTechnologyPreview",
    "com.google.Chrome",
    "com.google.Chrome.beta",
    "com.google.Chrome.canary",
    "company.thebrowser.Browser",      // Arc
    "com.microsoft.edgemac",
    "com.microsoft.edgemac.Beta",
    "com.brave.Browser",
    "com.brave.Browser.beta",
    "org.mozilla.firefox",
    "com.operasoftware.Opera",
    "com.vivaldi.Vivaldi",
]

func isBrowserApplication(_ app: NSRunningApplication) -> Bool {
    if let id = app.bundleIdentifier, browserBundleIDs.contains(id) {
        return true
    }
    // Fallback for Chromium forks / renamed browsers.
    let name = (app.localizedName ?? "").lowercased()
    let browserNames = ["safari", "chrome", "chromium", "arc", "edge", "brave", "firefox", "opera", "vivaldi"]
    return browserNames.contains { name.contains($0) }
}

func isBrowserFrontmost() -> Bool {
    guard let app = NSWorkspace.shared.frontmostApplication else { return false }
    return isBrowserApplication(app)
}

func nowUptime() -> TimeInterval {
    return ProcessInfo.processInfo.systemUptime
}

func isActionConfigured(_ action: TapAction, slot: GestureSlot) -> Bool {
    switch action {
    case .none:
        return false
    case .customShortcut:
        return !customShortcut(for: slot).isEmpty
    default:
        return true
    }
}

func isActionConfigured(_ action: TapAction, swipeSlot: SwipeSlot) -> Bool {
    switch action {
    case .none:
        return false
    case .customShortcut:
        return !customSwipeShortcut(for: swipeSlot).isEmpty
    default:
        return true
    }
}

func isSwipeActive(fingerCount: Int) -> Bool {
    guard let swipe = swipeConfig(for: fingerCount), swipe.enabled else { return false }
    return SwipeDirection.allCases.contains { direction in
        let slot = SwipeSlot(fingerCount: fingerCount, direction: direction)
        return isActionConfigured(swipe.action(for: direction), swipeSlot: slot)
    }
}

func action(for slot: GestureSlot) -> TapAction {
    guard let gesture = gestureConfig(for: slot.fingerCount),
          slot.tapCount >= 1, slot.tapCount <= 3 else { return .none }
    return gesture.action(for: slot.tapCount)
}

func isSequenceActive(fingerCount: Int) -> Bool {
    guard let gesture = gestureConfig(for: fingerCount), gesture.sequenceEnabled else { return false }
    return (1...3).contains { tapCount in
        let slot = GestureSlot(fingerCount: fingerCount, tapCount: tapCount)
        return isActionConfigured(gesture.action(for: tapCount), slot: slot)
    }
}

func hasMultiTapActions(fingerCount: Int) -> Bool {
    guard let gesture = gestureConfig(for: fingerCount), gesture.sequenceEnabled else { return false }
    return (2...3).contains { tapCount in
        let slot = GestureSlot(fingerCount: fingerCount, tapCount: tapCount)
        return isActionConfigured(gesture.action(for: tapCount), slot: slot)
    }
}

func slotActionName(_ slot: GestureSlot) -> String {
    let act = action(for: slot)
    guard isActionConfigured(act, slot: slot) else { return "Off" }
    return act == .customShortcut ? customShortcut(for: slot).displayString : act.displayName
}

/// Human-readable summary of an enabled finger sequence, or nil when off.
func sequenceSummary(for fingerCount: Int) -> String? {
    guard let gesture = gestureConfig(for: fingerCount), gesture.sequenceEnabled else { return nil }
    let slots = (1...3).map { GestureSlot(fingerCount: fingerCount, tapCount: $0) }
    guard slots.contains(where: { isActionConfigured(action(for: $0), slot: $0) }) else { return nil }
    return slots.map { "\($0.tapCount)T \(slotActionName($0))" }.joined(separator: " · ")
}

func swipeSummary(for fingerCount: Int) -> String? {
    guard let swipe = swipeConfig(for: fingerCount), swipe.enabled else { return nil }
    let slots = SwipeDirection.allCases.map {
        SwipeSlot(fingerCount: fingerCount, direction: $0)
    }
    guard slots.contains(where: {
        isActionConfigured(swipe.action(for: $0.direction), swipeSlot: $0)
    }) else { return nil }

    return slots.map { slot in
        let action = swipe.action(for: slot.direction)
        let name: String
        if !isActionConfigured(action, swipeSlot: slot) {
            name = "Off"
        } else if action == .customShortcut {
            name = customSwipeShortcut(for: slot).displayString
        } else {
            name = action.displayName
        }
        return "\(slot.direction.shortLabel) \(name)"
    }.joined(separator: " · ")
}

func executeSlotAction(_ slot: GestureSlot, respectMaster: Bool = true) {
    var willExecute = false
    defer {
        // A skipped action must not leave a speculative copy on the clipboard.
        if !willExecute { discardPreparedSearchCopy() }
    }

    guard let gesture = gestureConfig(for: slot.fingerCount) else { return }
    if respectMaster && !gesture.sequenceEnabled { return }
    let action = gesture.action(for: slot.tapCount)
    guard isActionConfigured(action, slot: slot) else {
        if debugMode {
            print("⏭️ \(slot.fingerCount)F \(slot.tapCount)T skipped: action not configured")
        }
        return
    }

    if restrictFourFingerToBrowsers && slot.fingerCount == 4 {
        let app = NSWorkspace.shared.frontmostApplication
        let name = app?.localizedName ?? "unknown"
        let bundleID = app?.bundleIdentifier ?? "unknown"
        guard isBrowserFrontmost() else {
            if debugMode {
                print("⏭️ 4F sequence skipped: \(name) (\(bundleID)) is not a browser")
            }
            return
        }
    }

    if debugMode {
        print("➡️ \(slot.fingerCount)F \(slot.tapCount)T → \(action.displayName)")
    }
    willExecute = true
    executeGestureAction(action: action, slot: slot)
}

func executeSwipeAction(fingerCount: Int,
                        _ direction: SwipeDirection,
                        respectMaster: Bool = true) {
    guard let swipe = swipeConfig(for: fingerCount) else { return }
    if respectMaster && !swipe.enabled { return }
    let slot = SwipeSlot(fingerCount: fingerCount, direction: direction)
    let action = swipe.action(for: direction)
    guard isActionConfigured(action, swipeSlot: slot) else {
        if debugMode {
            print("⏭️ \(fingerCount)F \(direction.displayName) skipped: action not configured")
        }
        return
    }

    if restrictFourFingerToBrowsers && fingerCount == 4 {
        let app = NSWorkspace.shared.frontmostApplication
        let name = app?.localizedName ?? "unknown"
        let bundleID = app?.bundleIdentifier ?? "unknown"
        guard isBrowserFrontmost() else {
            if debugMode {
                print("⏭️ 4F swipe skipped: \(name) (\(bundleID)) is not a browser")
            }
            return
        }
    }

    if debugMode {
        print("➡️ \(fingerCount)F \(direction.displayName) → \(action.displayName)")
    }
    executeGestureAction(action: action, swipeSlot: slot)
}

func handleSwipe(fingerCount: Int, _ direction: SwipeDirection) {
    cancelSequence()
    executeSwipeAction(fingerCount: fingerCount, direction)
}

func cancelSequenceTimer() {
    sequenceTimer?.cancel()
    sequenceTimer = nil
}

func cancelSequence() {
    cancelSequenceTimer()
    sequenceState.reset()
    activeSequenceFingerCount = nil
    sequenceSuspended = false
    discardPreparedSearchCopy()
}

func scheduleSequenceFlush(after delay: TimeInterval) {
    cancelSequenceTimer()
    let item = DispatchWorkItem {
        sequenceTimer = nil
        flushSequence()
    }
    sequenceTimer = item
    DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, delay), execute: item)
}

func flushSequence() {
    guard !sequenceSuspended else { return }
    let now = nowUptime()
    if let tapCount = sequenceState.flushIfExpired(now: now, window: multiTapWindow) {
        guard let fingerCount = activeSequenceFingerCount else { return }
        activeSequenceFingerCount = nil
        executeSlotAction(GestureSlot(fingerCount: fingerCount, tapCount: tapCount))
        return
    }
    if sequenceState.pendingCount > 0 {
        let remaining = sequenceState.remaining(now: now, window: multiTapWindow) ?? 0
        scheduleSequenceFlush(after: max(0.02, remaining + 0.01))
    }
}

func handleSequenceTap(fingerCount: Int) {
    // A tap with a different finger count cancels any pending sequence so a
    // delayed action from an older gesture can never fire unexpectedly.
    if let active = activeSequenceFingerCount, active != fingerCount {
        cancelSequence()
    }
    sequenceSuspended = false
    activeSequenceFingerCount = fingerCount
    let completed = sequenceState.registerTap(at: nowUptime(), window: multiTapWindow)
    if let tapCount = completed {
        cancelSequenceTimer()
        activeSequenceFingerCount = nil
        if debugMode {
            print("🖐 \(fingerCount)F tap #\(tapCount) → sequence complete")
        }
        executeSlotAction(GestureSlot(fingerCount: fingerCount, tapCount: tapCount))
        return
    }
    if debugMode {
        print("🖐 \(fingerCount)F tap #\(sequenceState.pendingCount) — waiting \(Int(multiTapWindow * 1000))ms")
    }
    scheduleSequenceFlush(after: multiTapWindow)

    // Use the waiting window productively: if this tap could resolve to the
    // search action, copy now so the action has nothing left to wait for.
    prepareSearchCopyIfNeeded(for: fingerCount, pendingCount: sequenceState.pendingCount)
}

func suspendSequence() {
    guard sequenceState.pendingCount > 0, !sequenceSuspended else { return }
    sequenceSuspended = true
    cancelSequenceTimer()
    if debugMode {
        print("⏸️ Sequence suspended while new touch is down")
    }
}

func resumeSequenceAfterInvalidTouch() {
    guard sequenceState.pendingCount > 0, sequenceSuspended else { return }
    sequenceSuspended = false
    let now = nowUptime()
    if let tapCount = sequenceState.flushIfExpired(now: now, window: multiTapWindow) {
        guard let fingerCount = activeSequenceFingerCount else { return }
        activeSequenceFingerCount = nil
        executeSlotAction(GestureSlot(fingerCount: fingerCount, tapCount: tapCount))
        return
    }
    if sequenceState.pendingCount > 0 {
        let remaining = sequenceState.remaining(now: now, window: multiTapWindow) ?? 0
        scheduleSequenceFlush(after: max(0.02, remaining + 0.01))
    }
}

func handleImmediateTap(slot: GestureSlot) {
    cancelSequence()
    executeSlotAction(slot)
}

// ============================================================================
// MARK: - Swipe Classification
// ============================================================================

/// Classifies a 3- or 4-finger vertical swipe from the peak-count centroid movement.
/// MTTouch normalized coordinates use a lower-left origin (same as NSTouch),
/// so a positive dy means the fingers moved up the trackpad.
struct SwipeClassifier {
    static let movementOnsetDistance: Float = 0.015
    static let minVerticalDistance: Float = 0.08
    static let minVerticalDominance: Float = 1.5
    static let minDuration: TimeInterval = 0.010
    static let maxDuration: TimeInterval = 3.0
    static let supportedFingerCounts = [3, 4]

    static func direction(peakFingers: Int,
                          dx: Float,
                          dy: Float,
                          duration: TimeInterval) -> SwipeDirection? {
        guard supportedFingerCounts.contains(peakFingers) else { return nil }
        guard duration >= minDuration, duration <= maxDuration else { return nil }

        let absX = abs(dx)
        let absY = abs(dy)
        guard absY >= minVerticalDistance, absY >= absX * minVerticalDominance else {
            return nil
        }
        return dy > 0 ? .up : .down
    }
}

// ============================================================================
// MARK: - Self Test
// ============================================================================

func runMultiTapSequenceSelfTest() -> Bool {
    let window: TimeInterval = 0.35
    var failures = 0

    func check(_ condition: Bool, _ name: String) {
        if condition {
            print("  ✅ \(name)")
        } else {
            failures += 1
            print("  ❌ \(name)")
        }
    }

    var seq = MultiTapSequence()
    check(seq.registerTap(at: 0.0, window: window) == nil, "1 tap: no immediate result")
    check(seq.flushIfExpired(now: 0.34, window: window) == nil, "1 tap: not expired before window")
    check(seq.flushIfExpired(now: 0.35, window: window) == 1, "1 tap: resolves to 1 after window")

    seq = MultiTapSequence()
    _ = seq.registerTap(at: 0.0, window: window)
    check(seq.registerTap(at: 0.20, window: window) == nil, "2 taps: no immediate result")
    check(seq.flushIfExpired(now: 0.54, window: window) == nil, "2 taps: not expired before window")
    check(seq.flushIfExpired(now: 0.55, window: window) == 2, "2 taps: resolves to 2 after window")

    seq = MultiTapSequence()
    _ = seq.registerTap(at: 0.0, window: window)
    _ = seq.registerTap(at: 0.20, window: window)
    check(seq.registerTap(at: 0.40, window: window) == 3, "3 taps: resolves immediately")
    check(seq.pendingCount == 0, "3 taps: state resets")

    seq = MultiTapSequence()
    _ = seq.registerTap(at: 0.0, window: window)
    check(seq.registerTap(at: 0.50, window: window) == nil, "gap > window: starts a new sequence")
    check(seq.pendingCount == 1, "gap > window: count resets to 1")
    check(seq.flushIfExpired(now: 0.86, window: window) == 1, "gap > window: resolves to 1")

    seq = MultiTapSequence()
    _ = seq.registerTap(at: 0.0, window: window)
    _ = seq.registerTap(at: 0.20, window: window)
    _ = seq.registerTap(at: 0.40, window: window)
    check(seq.registerTap(at: 0.60, window: window) == nil, "4 taps: 4th starts a fresh sequence")
    check(seq.pendingCount == 1, "4 taps: count resets to 1")
    check(seq.flushIfExpired(now: 0.96, window: window) == 1, "4 taps: fresh sequence resolves to 1")

    if failures == 0 {
        print("✅ Multi-tap sequence self-test passed")
    } else {
        print("❌ Multi-tap sequence self-test failed (\(failures) failure(s))")
    }
    return failures == 0
}

func runSwipeSelfTest() -> Bool {
    var failures = 0

    func check(_ condition: Bool, _ name: String) {
        if condition {
            print("  ✅ \(name)")
        } else {
            failures += 1
            print("  ❌ \(name)")
        }
    }

    func direction(_ fingers: Int, _ dx: Float, _ dy: Float, _ duration: TimeInterval) -> SwipeDirection? {
        return SwipeClassifier.direction(peakFingers: fingers, dx: dx, dy: dy, duration: duration)
    }

    check(direction(3, 0.01, 0.20, 0.35) == .up, "3F upward swipe")
    check(direction(3, -0.01, -0.20, 0.35) == .down, "3F downward swipe")
    check(direction(4, 0.01, 0.20, 0.35) == .up, "4F upward swipe")
    check(direction(4, -0.01, -0.20, 0.35) == .down, "4F downward swipe")
    check(direction(4, 0.10, 0.22, 0.35) == .up, "slightly diagonal upward swipe")
    check(direction(4, 0.30, 0.02, 0.35) == nil, "horizontal movement is not a vertical swipe")
    check(direction(4, 0.20, 0.05, 0.35) == nil, "mostly horizontal movement is rejected")
    check(direction(4, 0.0, 0.05, 0.35) == nil, "too little movement")
    check(direction(4, 0.0, 0.20, 0.005) == nil, "under 10ms is rejected")
    check(direction(4, 0.0, 0.20, 0.010) == .up, "10ms fast swipe is accepted")
    check(direction(4, 0.0, 0.20, 2.0) == .up, "slow deliberate movement is accepted")
    check(direction(4, 0.0, 0.20, 4.0) == nil, "movement held too long is rejected")
    check(direction(2, 0.0, 0.20, 0.35) == nil, "2F vertical movement is ignored")
    check(direction(5, 0.0, 0.20, 0.35) == nil, "5F vertical movement is ignored")

    let guardState = ScrollSuppressionState()
    let guardTime: TimeInterval = 1000
    guardState.configure(blockingEnabled: true, enabledFingerCounts: [3, 4])
    guardState.setActiveFingerCount(3, now: guardTime)
    check(guardState.shouldSuppress(now: guardTime + 0.1), "scroll suppression blocks 3F touches")
    check(guardState.shouldSuppressMomentum(now: guardTime + 0.5), "momentum is blocked after a 3F swipe")
    guardState.setActiveFingerCount(4, now: guardTime + 0.1)
    check(guardState.shouldSuppress(now: guardTime + 0.2), "scroll suppression blocks 4F touches")
    guardState.setActiveFingerCount(0, now: guardTime + 0.3)
    guardState.setActiveFingerCount(2, now: guardTime + 0.3)
    check(guardState.shouldSuppress(now: guardTime + 0.31), "pre-roll blocks the start of 2F scrolling")
    check(!guardState.shouldSuppress(now: guardTime + 0.35), "pre-roll releases 2F scrolling after 30ms")
    check(!guardState.shouldSuppressMomentum(now: guardTime + 0.35), "a new 2F touch clears the old momentum guard")
    guardState.configure(blockingEnabled: false, enabledFingerCounts: [3, 4])
    guardState.setActiveFingerCount(3, now: guardTime + 1)
    check(!guardState.shouldSuppress(now: guardTime + 1.1), "scroll suppression can be disabled")
    check(!guardState.shouldSuppressMomentum(now: guardTime + 1.1), "momentum suppression can be disabled")

    if failures == 0 {
        print("✅ Swipe self-test passed")
    } else {
        print("❌ Swipe self-test failed (\(failures) failure(s))")
    }
    return failures == 0
}

func runLinkSelfTest() -> Bool {
    var failures = 0

    func check(_ condition: Bool, _ name: String) {
        if condition {
            print("  ✅ \(name)")
        } else {
            failures += 1
            print("  ❌ \(name)")
        }
    }

    check(isHttpURL(URL(string: "https://example.com")!), "https URL is accepted")
    check(isHttpURL(URL(string: "http://example.com/path?q=1")!), "http URL with path is accepted")
    check(!isHttpURL(URL(string: "mailto:user@example.com")!), "mailto is rejected")
    check(!isHttpURL(URL(string: "file:///tmp/file.txt")!), "file URL is rejected")
    check(!isHttpURL(URL(string: "javascript:alert(1)")!), "javascript URL is rejected")
    check(!isHttpURL(URL(string: "ftp://example.com")!), "ftp URL is rejected")
    check(!isHttpURL(URL(string: "example.com/path")!), "relative URL is rejected")

    if failures == 0 {
        print("✅ Link self-test passed")
    } else {
        print("❌ Link self-test failed (\(failures) failure(s))")
    }
    return failures == 0
}

func runMouseScrollInversionSelfTest() -> Bool {
    var failures = 0

    func check(_ condition: Bool, _ name: String) {
        if condition {
            print("  ✅ \(name)")
        } else {
            failures += 1
            print("  ❌ \(name)")
        }
    }

    check(shouldInvertMouseScroll(isContinuous: false, userToggle: true,
                                  masterEnabled: true, systemNaturalEnabled: true),
          "physical wheel inverts with natural scrolling on")
    check(!shouldInvertMouseScroll(isContinuous: true, userToggle: true,
                                   masterEnabled: true, systemNaturalEnabled: true),
          "trackpad (continuous) is never inverted")
    check(!shouldInvertMouseScroll(isContinuous: false, userToggle: true,
                                   masterEnabled: true, systemNaturalEnabled: false),
          "no inversion while macOS natural scrolling is off")
    check(!shouldInvertMouseScroll(isContinuous: false, userToggle: false,
                                   masterEnabled: true, systemNaturalEnabled: true),
          "no inversion while the toggle is off")
    check(!shouldInvertMouseScroll(isContinuous: false, userToggle: true,
                                   masterEnabled: false, systemNaturalEnabled: true),
          "master disabled stops inversion")

    if let ev = CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                        wheelCount: 2, wheel1: 30, wheel2: -40, wheel3: 0) {
        let a1 = ev.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let a2 = ev.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        let p1 = ev.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        let p2 = ev.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
        let f1 = ev.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let f2 = ev.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
        invertScrollWheelDeltas(ev)
        check(ev.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -a1 &&
              ev.getIntegerValueField(.scrollWheelEventDeltaAxis2) == -a2 &&
              ev.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == -p1 &&
              ev.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == -p2 &&
              ev.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1) == -f1 &&
              ev.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2) == -f2,
              "all six delta fields are negated exactly")
    }

    if failures == 0 {
        print("✅ Mouse scroll inversion self-test passed")
    } else {
        print("❌ Mouse scroll inversion self-test failed (\(failures) failure(s))")
    }
    return failures == 0
}

func formatShortcut(keyCode: Int, modifiers: CGEventFlags) -> String {
    var parts: [String] = []
    if modifiers.contains(.maskControl)   { parts.append("⌃") }
    if modifiers.contains(.maskAlternate) { parts.append("⌥") }
    if modifiers.contains(.maskShift)     { parts.append("⇧") }
    if modifiers.contains(.maskCommand)   { parts.append("⌘") }

    let keyNames: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫",
        kVK_Escape: "⎋", kVK_ForwardDelete: "⌦",
        kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_LeftArrow: "←", kVK_RightArrow: "→",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4",
        kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "PgUp", kVK_PageDown: "PgDn",
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
        kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
        kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
        kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
        kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
        kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
        kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[",
        kVK_ANSI_RightBracket: "]", kVK_ANSI_Backslash: "\\", kVK_ANSI_Semicolon: ";",
        kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".",
        kVK_ANSI_Slash: "/", kVK_ANSI_Grave: "`",
    ]

    parts.append(keyNames[keyCode] ?? "Key\(keyCode)")
    return parts.joined()
}

let selectableActions = TapAction.allCases.filter { $0 != .none && $0 != .customShortcut }

// ============================================================================
// MARK: - Action Execution Helpers
// ============================================================================

func simulateMiddleClick() {
    guard let sourceEvent = CGEvent(source: nil) else { return }
    let cgPoint = sourceEvent.location
    guard let down = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown,
                              mouseCursorPosition: cgPoint, mouseButton: .center),
          let up = CGEvent(mouseEventSource: nil, mouseType: .otherMouseUp,
                            mouseCursorPosition: cgPoint, mouseButton: .center) else { return }
    down.setIntegerValueField(.mouseEventButtonNumber, value: 2)
    up.setIntegerValueField(.mouseEventButtonNumber, value: 2)
    down.post(tap: .cghidEventTap)
    usleep(15_000)
    up.post(tap: .cghidEventTap)
    if debugMode { print("🖱️ Middle-click at (\(Int(cgPoint.x)), \(Int(cgPoint.y)))") }
}

func simulateRightClick() {
    guard let sourceEvent = CGEvent(source: nil) else { return }
    let cgPoint = sourceEvent.location
    guard let down = CGEvent(mouseEventSource: nil, mouseType: .rightMouseDown,
                              mouseCursorPosition: cgPoint, mouseButton: .right),
          let up = CGEvent(mouseEventSource: nil, mouseType: .rightMouseUp,
                            mouseCursorPosition: cgPoint, mouseButton: .right) else { return }
    down.post(tap: .cghidEventTap)
    usleep(15_000)
    up.post(tap: .cghidEventTap)
    if debugMode { print("🖱️ Right-click at (\(Int(cgPoint.x)), \(Int(cgPoint.y)))") }
}

// ============================================================================
// MARK: - Link Under Cursor
// ============================================================================

/// Returns the PID of the topmost window containing `point` (CG coordinates,
/// top-left origin). Returns nil when that window is not a normal app window
/// (menu bar, Dock, desktop, floating panels).
func windowOwnerPID(at point: CGPoint) -> pid_t? {
    guard let windowList = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements],
        kCGNullWindowID
    ) as? [[String: Any]] else { return nil }

    for info in windowList {
        guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
              let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
              bounds.contains(point) else { continue }

        guard let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue,
              layer == 0 else { return nil }
        return (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
    }
    return nil
}

func axAttributeValue(_ element: AXUIElement, _ attribute: CFString) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else {
        return nil
    }
    return value
}

func axRole(of element: AXUIElement) -> String? {
    return axAttributeValue(element, kAXRoleAttribute as CFString) as? String
}

func axParent(of element: AXUIElement) -> AXUIElement? {
    guard let value = axAttributeValue(element, kAXParentAttribute as CFString),
          CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}

func axURL(from value: CFTypeRef?) -> URL? {
    guard let value = value else { return nil }
    if let url = value as? URL { return url }
    if let url = value as? NSURL { return url as URL }
    if let string = value as? String {
        return URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    return nil
}

func axWindowAncestor(of element: AXUIElement) -> AXUIElement? {
    var current: AXUIElement? = element
    var depth = 0
    while let element = current, depth < 32 {
        if axRole(of: element) == "AXWindow" { return element }
        current = axParent(of: element)
        depth += 1
    }
    return nil
}

func axWindowPID(of element: AXUIElement) -> pid_t? {
    guard let window = axWindowAncestor(of: element) else { return nil }
    var pid: pid_t = 0
    return AXUIElementGetPid(window, &pid) == .success ? pid : nil
}

func axFrame(of element: AXUIElement) -> CGRect? {
    var posValue: CFTypeRef?
    var sizeValue: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posValue) == .success,
          AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
          let posValue = posValue,
          let sizeValue = sizeValue,
          CFGetTypeID(posValue) == AXValueGetTypeID(),
          CFGetTypeID(sizeValue) == AXValueGetTypeID() else {
        return nil
    }

    var position = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(posValue as! AXValue, .cgPoint, &position),
          AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
    return CGRect(origin: position, size: size)
}

func axElementAtPoint(_ point: CGPoint, in app: NSRunningApplication) -> AXUIElement? {
    let appElement = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(appElement, 0.2)

    var element: AXUIElement?
    if AXUIElementCopyElementAtPosition(appElement, Float(point.x), Float(point.y), &element) == .success,
       let hit = element {
        return hit
    }

    // Some apps expose web content through a child process. Fall back to the
    // system-wide hit-test and accept it only when its window belongs to the
    // frontmost app.
    element = nil
    let systemWide = AXUIElementCreateSystemWide()
    if AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &element) == .success,
       let hit = element,
       axWindowPID(of: hit) == app.processIdentifier {
        return hit
    }
    return nil
}

/// Matches AXLink frames against the cursor point. Safari sometimes reports
/// an AXWebArea at a point inside an image link, so climbing from the hit
/// element alone is not enough.
func axLinkByFrameSearch(at point: CGPoint, startingAt root: AXUIElement) -> (element: AXUIElement, url: URL?)? {
    var visited = 0
    var result: (element: AXUIElement, url: URL?)?

    func walk(_ element: AXUIElement, depth: Int) {
        guard result == nil, depth < 40, visited < 10000 else { return }
        visited += 1

        // Skip subtrees whose frame cannot contain the cursor. Elements
        // without a usable frame are traversed anyway.
        if depth > 0, let frame = axFrame(of: element), !frame.isEmpty, !frame.contains(point) {
            return
        }

        if axRole(of: element) == "AXLink" {
            let url = axURL(from: axAttributeValue(element, kAXURLAttribute as CFString))
            result = (element, url)
            return
        }

        guard let children = axAttributeValue(element, kAXChildrenAttribute as CFString) as? [AXUIElement] else {
            return
        }
        for child in children {
            walk(child, depth: depth + 1)
            if result != nil { return }
        }
    }

    walk(root, depth: 0)
    return result
}

/// Looks for an AXLink element at (or above) the element under the cursor.
/// The URL is nil when the link exists but the app does not expose AXURL.
func axLinkAtPoint(_ point: CGPoint, in app: NSRunningApplication) -> (element: AXUIElement, url: URL?)? {
    guard let hit = axElementAtPoint(point, in: app) else {
        return axLinkByFrameSearch(
            at: point,
            startingAt: AXUIElementCreateApplication(app.processIdentifier)
        )
    }

    var current: AXUIElement? = hit
    var depth = 0
    while let element = current, depth < 16 {
        if axRole(of: element) == "AXLink" {
            let url = axURL(from: axAttributeValue(element, kAXURLAttribute as CFString))
                ?? axURL(from: axAttributeValue(hit, kAXURLAttribute as CFString))
            return (element, url)
        }
        current = axParent(of: element)
        depth += 1
    }

    // Safari reports an AXWebArea for some image links instead of the image
    // or link itself. Search the window's link frames as a fallback.
    let hitRole = axRole(of: hit) ?? ""
    let containerRoles: Set<String> = [
        "AXWebArea", "AXGroup", "AXScrollArea", "AXSplitGroup", "AXUnknown", ""
    ]
    guard containerRoles.contains(hitRole) else { return nil }
    let root = axWindowAncestor(of: hit) ?? AXUIElementCreateApplication(app.processIdentifier)
    return axLinkByFrameSearch(at: point, startingAt: root)
}

func isChromiumBasedBrowser(_ app: NSRunningApplication) -> Bool {
    guard let id = app.bundleIdentifier?.lowercased() else { return false }
    return id.contains("chrome")
        || id.contains("chromium")
        || id.contains("edgemac")
        || id.contains("brave")
        || id.contains("thebrowser.browser")
        || id.contains("vivaldi")
        || id.contains("operasoftware")
}

/// Chromium keeps its accessibility tree lazy until a client asks for it.
/// This private attribute is the switch used by assistive tools.
func setManualAccessibility(_ app: NSRunningApplication) {
    let appElement = AXUIElementCreateApplication(app.processIdentifier)
    _ = AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
}

/// Electron and other embedded web views often expose their tree only after
/// the enhanced accessibility interface is requested.
func setEnhancedAccessibility(_ app: NSRunningApplication) {
    let appElement = AXUIElementCreateApplication(app.processIdentifier)
    _ = AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
}

func isHttpURL(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased(),
          scheme == "http" || scheme == "https" else { return false }
    return !(url.host ?? "").isEmpty
}

/// ⌘⇧-click opens a foreground tab; ⌘-click opens a background tab.
/// Both Chrome and Safari were verified to follow these conventions.
func simulateLinkClick(at cgPoint: CGPoint) {
    let flags: CGEventFlags = openLinksInBackground
        ? [.maskCommand]
        : [.maskCommand, .maskShift]
    guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                              mouseCursorPosition: cgPoint, mouseButton: .left),
          let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp,
                            mouseCursorPosition: cgPoint, mouseButton: .left) else { return }
    down.flags = flags
    up.flags = flags
    down.setIntegerValueField(.mouseEventClickState, value: 1)
    up.setIntegerValueField(.mouseEventClickState, value: 1)
    down.post(tap: .cghidEventTap)
    usleep(15_000)
    up.post(tap: .cghidEventTap)
    if debugMode {
        print("🔗 \(openLinksInBackground ? "⌘" : "⌘⇧")-click at (\(Int(cgPoint.x)), \(Int(cgPoint.y)))")
    }
}

func openWebURL(_ url: URL, in app: NSRunningApplication, fallbackPoint: CGPoint) {
    if openLinksInBackground {
        if isBrowserApplication(app) {
            // NSWorkspace always activates the new tab, even with
            // activates = false. A real ⌘-click is the reliable way to keep
            // the current tab active in Chrome and Safari.
            simulateLinkClick(at: fallbackPoint)
            if debugMode { print("🔗 Opened \(url.absoluteString) in background tab") }
        } else {
            // The cursor is in another app, so there is no link to click.
            // LaunchServices still activates the default browser for a URL
            // open even with activates = false, so restore the old frontmost
            // app as soon as the open completes.
            let previousApp = NSWorkspace.shared.frontmostApplication
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            NSWorkspace.shared.open(url, configuration: configuration) { _, error in
                if let error = error, debugMode {
                    print("🔗 Open failed: \(error.localizedDescription)")
                }
                DispatchQueue.main.async { previousApp?.activate() }
            }
            if debugMode { print("🔗 Opened \(url.absoluteString) in default browser (background)") }
        }
        return
    }

    if isBrowserApplication(app), let appURL = app.bundleURL {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: configuration) { _, error in
            if let error = error {
                if debugMode { print("🔗 Open failed: \(error.localizedDescription)") }
                DispatchQueue.main.async {
                    simulateLinkClick(at: fallbackPoint)
                }
            } else if debugMode {
                print("🔗 Opened \(url.absoluteString) in \(app.localizedName ?? "browser")")
            }
        }
    } else {
        NSWorkspace.shared.open(url)
        if debugMode { print("🔗 Opened \(url.absoluteString) in default browser") }
    }
}

func openLinkUnderCursor(at point: CGPoint) {
    guard let frontApp = NSWorkspace.shared.frontmostApplication else {
        if debugMode { print("🔗 Link: no frontmost app") }
        return
    }

    guard let ownerPID = windowOwnerPID(at: point),
          ownerPID == frontApp.processIdentifier else {
        if debugMode { print("🔗 Link: cursor is not over the frontmost app") }
        return
    }

    if isChromiumBasedBrowser(frontApp) {
        setManualAccessibility(frontApp)
    }

    var link = axLinkAtPoint(point, in: frontApp)
    if link == nil && !isBrowserApplication(frontApp) {
        // Give Electron apps a chance to publish their link elements.
        setManualAccessibility(frontApp)
        setEnhancedAccessibility(frontApp)
        link = axLinkAtPoint(point, in: frontApp)
    }

    guard let link = link else {
        if debugMode { print("🔗 Link: nothing under cursor") }
        return
    }

    guard let url = link.url else {
        if debugMode { print("🔗 Link: URL unavailable, using modifier-click") }
        simulateLinkClick(at: point)
        return
    }

    if isHttpURL(url) {
        openWebURL(url, in: frontApp, fallbackPoint: point)
    } else if url.scheme == nil {
        // Relative URL: let the page resolve it with a real click.
        if debugMode { print("🔗 Link: relative URL, using modifier-click") }
        simulateLinkClick(at: point)
    } else if debugMode {
        print("🔗 Link: unsupported scheme \(url.scheme ?? "none")")
    }
}

// ============================================================================
// MARK: - Prepared Search Copy
// ============================================================================

/// A speculative ⌘C started as soon as a search tap is registered. The
/// multi-tap window that follows gives the copy time to finish, so by the
/// time the action resolves the pasteboard already holds the selection.
/// This avoids a fixed clipboard wait on the hot path without trusting AX
/// selection state (Safari and Chromium do not expose web selections).
struct PreparedSearchCopy {
    let appPID: pid_t
    let fingerCount: Int
    let startedAt: TimeInterval
    let changeCountBefore: Int
    let previousItems: [NSPasteboardItem]
}

var preparedSearchCopy: PreparedSearchCopy?

func snapshotPasteboardItems(_ pasteboard: NSPasteboard) -> [NSPasteboardItem] {
    guard let items = pasteboard.pasteboardItems else { return [] }
    return items.compactMap { item in
        let copy = NSPasteboardItem()
        var hasData = false
        for type in item.types {
            if let data = item.data(forType: type) {
                copy.setData(data, forType: type)
                hasData = true
            }
        }
        return hasData ? copy : nil
    }
}

func restorePasteboard(_ pasteboard: NSPasteboard, to items: [NSPasteboardItem]) {
    pasteboard.clearContents()
    if !items.isEmpty {
        pasteboard.writeObjects(items as [NSPasteboardWriting])
    }
}

/// Restore the clipboard only when the speculative copy actually replaced
/// it. A no-selection copy leaves the pasteboard untouched.
func restorePreparedClipboard(_ prepared: PreparedSearchCopy) {
    let pasteboard = NSPasteboard.general
    guard pasteboard.changeCount != prepared.changeCountBefore else { return }
    restorePasteboard(pasteboard, to: prepared.previousItems)
}

func discardPreparedSearchCopy(keepClipboard: Bool = false) {
    guard let prepared = preparedSearchCopy else { return }
    preparedSearchCopy = nil
    if !keepClipboard {
        restorePreparedClipboard(prepared)
    }
}

/// Starts a speculative copy when the tap that just finished could resolve
/// to the search action. Runs while the multi-tap window is still open, so
/// the copy completes before the action executes.
func prepareSearchCopyIfNeeded(for fingerCount: Int, pendingCount: Int) {
    guard preparedSearchCopy == nil else { return }
    guard let gesture = gestureConfig(for: fingerCount), gesture.sequenceEnabled else { return }
    if restrictFourFingerToBrowsers && fingerCount == 4 && !isBrowserFrontmost() { return }

    let current = GestureSlot(fingerCount: fingerCount, tapCount: pendingCount)
    var shouldPrepare = action(for: current) == .searchGoogle
    if !shouldPrepare && pendingCount == 2 {
        // A third tap may still resolve to search, and it fires immediately.
        shouldPrepare = action(for: GestureSlot(fingerCount: fingerCount, tapCount: 3)) == .searchGoogle
    }
    guard shouldPrepare, let app = NSWorkspace.shared.frontmostApplication else { return }

    let pasteboard = NSPasteboard.general
    preparedSearchCopy = PreparedSearchCopy(
        appPID: app.processIdentifier,
        fingerCount: fingerCount,
        startedAt: nowUptime(),
        changeCountBefore: pasteboard.changeCount,
        previousItems: snapshotPasteboardItems(pasteboard)
    )
    simulateKeyCombo(key: kVK_ANSI_C, flags: .maskCommand)
    if debugMode {
        print("📋 Pre-copied selection for \(fingerCount)F \(pendingCount)T")
    }
}

/// Takes the prepared copy for this action, restoring the clipboard and
/// returning nil when it is stale or belongs to another app.
func consumePreparedSearchCopy(for fingerCount: Int) -> PreparedSearchCopy? {
    guard let prepared = preparedSearchCopy else { return nil }
    preparedSearchCopy = nil

    guard prepared.fingerCount == fingerCount,
          let app = NSWorkspace.shared.frontmostApplication,
          app.processIdentifier == prepared.appPID,
          nowUptime() - prepared.startedAt < 2.0 else {
        restorePreparedClipboard(prepared)
        return nil
    }
    return prepared
}

func waitForPasteboardChange(from changeCount: Int, timeout: TimeInterval) {
    let pasteboard = NSPasteboard.general
    let deadline = nowUptime() + timeout
    while pasteboard.changeCount == changeCount, nowUptime() < deadline {
        usleep(5_000)
    }
}

/// Copies the current selection, restores the previous clipboard, then opens
/// a Google search for the selected text in the default browser. When there
/// is no non-empty text selection, opens the link under the cursor in a new
/// foreground tab instead.
///
/// `prepared` is the speculative copy taken during the multi-tap window; when
/// present the pasteboard is already populated, so there is no wait here.
func searchSelectedTextWithGoogle(prepared: PreparedSearchCopy? = nil) {
    let cursorPoint = CGEvent(source: nil)?.location
    let pasteboard = NSPasteboard.general

    let previousItems: [NSPasteboardItem]
    let changeCountBefore: Int

    if let prepared = prepared {
        previousItems = prepared.previousItems
        changeCountBefore = prepared.changeCountBefore
        // Normally the multi-tap window has already elapsed. Poll the small
        // remainder only when a third tap fired immediately; never wait
        // longer than the old fixed path.
        let age = nowUptime() - prepared.startedAt
        if age < 0.25 {
            waitForPasteboardChange(from: changeCountBefore, timeout: min(0.18, 0.25 - age))
        }
    } else {
        previousItems = snapshotPasteboardItems(pasteboard)
        changeCountBefore = pasteboard.changeCount
        simulateKeyCombo(key: kVK_ANSI_C, flags: .maskCommand)
        // Exit as soon as the copy lands; no-selection still waits the full
        // timeout because there is nothing to observe.
        waitForPasteboardChange(from: changeCountBefore, timeout: 0.18)
    }

    let didCopy = pasteboard.changeCount != changeCountBefore
    let selectedText = didCopy ? pasteboard.string(forType: .string) : nil

    // Restore whatever the user had on the clipboard before we copied. Only
    // touch the pasteboard when the copy actually changed it; the
    // no-selection path must not rewrite a clipboard the user did not replace.
    if didCopy {
        restorePasteboard(pasteboard, to: previousItems)
    }

    guard let text = selectedText?.trimmingCharacters(in: .whitespacesAndNewlines),
          !text.isEmpty else {
        if debugMode { print("🔎 Google search: no selected text — checking link under cursor") }
        if let cursorPoint = cursorPoint {
            openLinkUnderCursor(at: cursorPoint)
        }
        return
    }

    var components = URLComponents(string: "https://www.google.com/search")!
    components.queryItems = [URLQueryItem(name: "q", value: text)]
    guard let url = components.url else { return }
    NSWorkspace.shared.open(url)
    if debugMode { print("🔎 Google search: \(text)") }
}

func simulateKeyCombo(key: Int, flags: CGEventFlags) {
    guard let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: true),
          let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: false) else { return }
    keyDown.flags = flags
    keyUp.flags = flags
    keyDown.post(tap: .cghidEventTap)
    usleep(15_000)
    keyUp.post(tap: .cghidEventTap)
    if debugMode { print("⌨️ Key combo executed") }
}

// Private Dock SPI, exported by ApplicationServices. This is the same
// notification mechanism macOS uses for Mission Control/App Exposé.
@_silgen_name("CoreDockSendNotification")
private func coreDockSendNotification(_ notification: CFString, _ unknown: Int32) -> Int32

func sendDockNotification(_ name: String) {
    _ = coreDockSendNotification(name as CFString, 0)
}

func openMissionControl() {
    sendDockNotification("com.apple.expose.awake")
}

func openAppExpose() {
    sendDockNotification("com.apple.expose.front.awake")
}

func openLaunchpad() {
    sendDockNotification("com.apple.launchpad.toggle")
}

// ============================================================================
// MARK: - Gesture Configuration
// ============================================================================

struct GestureConfig {
    let fingerCount: Int
    var actions: [TapAction] // index 0 = 1T, 1 = 2T, 2 = 3T
    var sequenceEnabled: Bool

    var label: String { return "\(fingerCount)-Finger Tap" }

    func action(for tapCount: Int) -> TapAction {
        guard tapCount >= 1, tapCount <= actions.count else { return .none }
        return actions[tapCount - 1]
    }
}

struct SwipeConfig {
    let fingerCount: Int
    var actions: [SwipeDirection: TapAction]
    var enabled: Bool

    func action(for direction: SwipeDirection) -> TapAction {
        return actions[direction] ?? .none
    }
}

var gesture3 = GestureConfig(fingerCount: 3, actions: [.searchGoogle, .none, .none], sequenceEnabled: true)
var gesture4 = GestureConfig(fingerCount: 4, actions: [.newTab, .closeTab, .reopenTab], sequenceEnabled: true)
var gesture5 = GestureConfig(fingerCount: 5, actions: [.none, .none, .none], sequenceEnabled: false)
var swipe3 = SwipeConfig(fingerCount: 3,
                         actions: [.up: .missionControl, .down: .appExpose],
                         enabled: true)
var swipe4 = SwipeConfig(fingerCount: 4,
                         actions: [.up: .newTab, .down: .closeTab],
                         enabled: true)

func gestureConfig(for fingerCount: Int) -> GestureConfig? {
    switch fingerCount {
    case 3: return gesture3
    case 4: return gesture4
    case 5: return gesture5
    default: return nil
    }
}

func swipeConfig(for fingerCount: Int) -> SwipeConfig? {
    switch fingerCount {
    case 3: return swipe3
    case 4: return swipe4
    default: return nil
    }
}

func setSwipeEnabled(fingerCount: Int, enabled: Bool) {
    switch fingerCount {
    case 3: swipe3.enabled = enabled
    case 4: swipe4.enabled = enabled
    default: break
    }
}

// ============================================================================
// MARK: - Global State
// ============================================================================

var isEnabled = true
var debugMode = false
var tapThreshold: TimeInterval = 0.12
let minTapDuration: TimeInterval = 0.02
var maxMovement: Float = 0.03
var multiTapWindow: TimeInterval = 0.35
var blockScrollDuringSwipe = true
var openLinksInBackground = false
var invertMouseScrolling = false
var systemNaturalScrollingEnabled = false

#if GLOBAL_MODE
let restrictFourFingerToBrowsers = false
let buildVariantName = "Global"
#else
let restrictFourFingerToBrowsers = true
let buildVariantName = "Browser only"
#endif

var touchStartTime: TimeInterval = 0
var isTrackingTouch = false
var maxFingersInGesture: Int32 = 0
var startCentroid: (x: Float, y: Float)? = nil
var lastCentroid: (x: Float, y: Float)? = nil
var maxDeviation: Float = 0.0
var swipeMovementStartTime: TimeInterval? = nil
var lastSwipeMovementTime: TimeInterval? = nil
var registeredDevices: [UnsafeMutableRawPointer] = []

/// Thread-safe state shared between the Multitouch callback and the scroll
/// event tap. The tap runs on the main run loop; touch frames arrive on the
/// MultitouchSupport thread.
final class ScrollSuppressionState {
    private let lock = NSLock()
    private let preRollDuration: TimeInterval = 0.030
    private let momentumGuardDuration: TimeInterval = 2.0
    private var blockingEnabled = true
    private var enabledFingerCounts: Set<Int> = [3, 4]
    private var activeFingerCount = 0
    private var preRollDeadline: TimeInterval = 0
    private var momentumGuardDeadline: TimeInterval = 0

    func configure(blockingEnabled: Bool, enabledFingerCounts: Set<Int>) {
        lock.lock()
        defer { lock.unlock() }
        self.blockingEnabled = blockingEnabled
        self.enabledFingerCounts = enabledFingerCounts
    }

    func setActiveFingerCount(_ count: Int,
                              now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        lock.lock()
        defer { lock.unlock() }

        if count == 0 {
            activeFingerCount = 0
            preRollDeadline = 0
            return
        }

        if activeFingerCount == 0 {
            // A new touch sequence cancels the previous gesture's momentum
            // guard. Catch the first scroll events while waiting to see whether
            // this is a 2F scroll or a 3F/4F swipe.
            preRollDeadline = now + preRollDuration
            momentumGuardDeadline = 0
        }
        activeFingerCount = count

        if count == 3 || count == 4 {
            // Fast swipes leave inertial/momentum scroll events after the
            // fingers lift. Keep dropping those until they finish.
            momentumGuardDeadline = now + momentumGuardDuration
        }
    }

    func shouldSuppress(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard blockingEnabled, !enabledFingerCounts.isEmpty else { return false }
        if enabledFingerCounts.contains(activeFingerCount) { return true }
        return activeFingerCount > 0 && now < preRollDeadline
    }

    var shouldSuppress: Bool {
        return shouldSuppress(now: ProcessInfo.processInfo.systemUptime)
    }

    func shouldSuppressMomentum(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard blockingEnabled, !enabledFingerCounts.isEmpty else { return false }
        return now < momentumGuardDeadline
    }

    var shouldSuppressMomentum: Bool {
        return shouldSuppressMomentum(now: ProcessInfo.processInfo.systemUptime)
    }
}

let scrollSuppression = ScrollSuppressionState()
var scrollEventTap: CFMachPort?
var scrollRunLoopSource: CFRunLoopSource?

// Multi-tap state. The touch callback only sets `pendingSequenceTap` and
// `ignoreUntilRelease`; all sequence/timer state lives on the main queue.
var pendingSequenceTap = false
var pendingSequenceFingerCount = 0
var ignoreUntilRelease = false
var sequenceState = MultiTapSequence()
var activeSequenceFingerCount: Int? = nil
var sequenceTimer: DispatchWorkItem?
var sequenceSuspended = false

let defaults = UserDefaults.standard
let kSensitivity = "tapThreshold"
let kEnabled = "isEnabled"
let kMaxMovement = "maxMovement"
let kMultiTapWindow = "multiTapWindow"
let kBlockScrollDuringSwipe = "blockScrollDuringSwipe"
let kOpenLinksInBackground = "openLinksInBackground"
let kInvertMouseScrolling = "invertMouseScrolling"
let kSystemNaturalScrolling = "com.apple.swipescrolldirection"
let kConfigVersion = "sequenceConfigVersion"
let kSequenceConfigVersion = 2

func actionPrefKey(fingerCount: Int, tapCount: Int) -> String {
    return "action_\(fingerCount)finger_\(tapCount)tap"
}

func swipeEnabledPrefKey(fingerCount: Int) -> String {
    return "swipe_\(fingerCount)finger_enabled"
}

func swipeActionPrefKey(fingerCount: Int, _ direction: SwipeDirection) -> String {
    return "swipe_\(fingerCount)finger_\(direction.rawValue)_action"
}

func swipeCustomKeyPrefKey(fingerCount: Int, _ direction: SwipeDirection) -> String {
    return "swipe_\(fingerCount)finger_\(direction.rawValue)_custom_key"
}

func swipeCustomModPrefKey(fingerCount: Int, _ direction: SwipeDirection) -> String {
    return "swipe_\(fingerCount)finger_\(direction.rawValue)_custom_mod"
}

func masterPrefKey(fingerCount: Int) -> String {
    return "sequence_\(fingerCount)finger_enabled"
}

func customKeyPrefKey(_ slot: GestureSlot) -> String {
    return "custom_key_\(slot.fingerCount)finger_\(slot.tapCount)tap"
}

func customModPrefKey(_ slot: GestureSlot) -> String {
    return "custom_mod_\(slot.fingerCount)finger_\(slot.tapCount)tap"
}

func legacyAction(fingerCount: Int) -> TapAction? {
    guard let raw = defaults.string(forKey: "action_\(fingerCount)finger") else { return nil }
    return TapAction(rawValue: raw)
}

func loadPreferences() {
    if defaults.object(forKey: kSensitivity) != nil { tapThreshold = defaults.double(forKey: kSensitivity) }
    if defaults.object(forKey: kEnabled) != nil { isEnabled = defaults.bool(forKey: kEnabled) }
    if defaults.object(forKey: kMaxMovement) != nil { maxMovement = Float(defaults.double(forKey: kMaxMovement)) }
    if defaults.object(forKey: kMultiTapWindow) != nil {
        multiTapWindow = min(1.0, max(0.15, defaults.double(forKey: kMultiTapWindow)))
    }
    if defaults.object(forKey: kBlockScrollDuringSwipe) != nil {
        blockScrollDuringSwipe = defaults.bool(forKey: kBlockScrollDuringSwipe)
    }
    if defaults.object(forKey: kOpenLinksInBackground) != nil {
        openLinksInBackground = defaults.bool(forKey: kOpenLinksInBackground)
    }
    if defaults.object(forKey: kInvertMouseScrolling) != nil {
        invertMouseScrolling = defaults.bool(forKey: kInvertMouseScrolling)
    }

    let storedVersion = defaults.integer(forKey: kConfigVersion)
    let needsMigration = storedVersion < kSequenceConfigVersion
    let hasAnyLegacyAction = [3, 4, 5].contains { legacyAction(fingerCount: $0) != nil }

    var legacySelected: TapAction? = nil
    if let old = defaults.string(forKey: "selectedAction"), let a = TapAction(rawValue: old) {
        legacySelected = a
        defaults.removeObject(forKey: "selectedAction")
    }

    for fc in [3, 4, 5] {
        var actions: [TapAction] = []
        var hasStoredActions = false
        for tapCount in 1...3 {
            if let raw = defaults.string(forKey: actionPrefKey(fingerCount: fc, tapCount: tapCount)),
               let action = TapAction(rawValue: raw) {
                actions.append(action)
                hasStoredActions = true
            } else {
                actions.append(.none)
            }
        }

        if !hasStoredActions {
            if needsMigration && hasAnyLegacyAction {
                let legacy = legacyAction(fingerCount: fc)
                switch fc {
                case 3:
                    actions = [legacy ?? .searchGoogle, .none, .none]
                case 4:
                    actions = [.newTab, .closeTab, .reopenTab]
                    if let selected = legacySelected { actions[0] = selected }
                case 5:
                    actions = [legacy ?? .none, .none, .none]
                default:
                    break
                }
            } else {
                switch fc {
                case 3:
                    actions = [.searchGoogle, .none, .none]
                case 4:
                    actions = [.newTab, .closeTab, .reopenTab]
                case 5:
                    actions = [.none, .none, .none]
                default:
                    break
                }
            }
        }

        let master: Bool
        if defaults.object(forKey: masterPrefKey(fingerCount: fc)) != nil {
            master = defaults.bool(forKey: masterPrefKey(fingerCount: fc))
        } else if needsMigration && hasAnyLegacyAction {
            if fc == 4, let selected = legacySelected {
                master = selected.isEnabled
            } else {
                master = legacyAction(fingerCount: fc)?.isEnabled ?? false
            }
        } else {
            master = (fc == 3 || fc == 4)
        }

        let config = GestureConfig(fingerCount: fc, actions: actions, sequenceEnabled: master)
        switch fc {
        case 3: gesture3 = config
        case 4: gesture4 = config
        case 5: gesture5 = config
        default: break
        }
    }

    let defaultSwipeActions: [Int: [SwipeDirection: TapAction]] = [
        3: [.up: .missionControl, .down: .appExpose],
        4: [.up: .newTab, .down: .closeTab],
    ]
    for fc in [3, 4] {
        var storedSwipeActions: [SwipeDirection: TapAction] = [:]
        for direction in SwipeDirection.allCases {
            if let raw = defaults.string(forKey: swipeActionPrefKey(fingerCount: fc, direction)),
               let action = TapAction(rawValue: raw) {
                storedSwipeActions[direction] = action
            } else {
                storedSwipeActions[direction] = defaultSwipeActions[fc]?[direction] ?? TapAction.none
            }
        }
        let swipeEnabled = defaults.object(forKey: swipeEnabledPrefKey(fingerCount: fc)) != nil
            ? defaults.bool(forKey: swipeEnabledPrefKey(fingerCount: fc))
            : true
        let config = SwipeConfig(fingerCount: fc, actions: storedSwipeActions, enabled: swipeEnabled)
        switch fc {
        case 3: swipe3 = config
        case 4: swipe4 = config
        default: break
        }
    }

    customShortcuts.removeAll()
    for fc in [3, 4, 5] {
        for tapCount in 1...3 {
            let slot = GestureSlot(fingerCount: fc, tapCount: tapCount)
            if let keyNumber = defaults.object(forKey: customKeyPrefKey(slot)) as? NSNumber {
                let modNumber = defaults.object(forKey: customModPrefKey(slot)) as? NSNumber
                customShortcuts[slot] = CustomShortcut(
                    keyCode: keyNumber.intValue,
                    modifiers: modNumber?.uint64Value ?? 0
                )
            } else if needsMigration && tapCount == 1 {
                let keyNumber = defaults.object(forKey: "custom_key_\(fc)finger") as? NSNumber
                let modNumber = defaults.object(forKey: "custom_mod_\(fc)finger") as? NSNumber
                customShortcuts[slot] = CustomShortcut(
                    keyCode: keyNumber?.intValue ?? -1,
                    modifiers: modNumber?.uint64Value ?? 0
                )
            }
        }
    }

    customSwipeShortcuts.removeAll()
    for fc in [3, 4] {
        for direction in SwipeDirection.allCases {
            if let keyNumber = defaults.object(forKey: swipeCustomKeyPrefKey(fingerCount: fc, direction)) as? NSNumber {
                let modNumber = defaults.object(forKey: swipeCustomModPrefKey(fingerCount: fc, direction)) as? NSNumber
                customSwipeShortcuts[SwipeSlot(fingerCount: fc, direction: direction)] = CustomShortcut(
                    keyCode: keyNumber.intValue,
                    modifiers: modNumber?.uint64Value ?? 0
                )
            }
        }
    }

    defaults.set(kSequenceConfigVersion, forKey: kConfigVersion)
    savePreferences()
    refreshSystemNaturalScrolling()
    refreshScrollSuppressionConfig()
}

func savePreferences() {
    for fc in [3, 4, 5] {
        guard let gesture = gestureConfig(for: fc) else { continue }
        for tapCount in 1...3 {
            let slot = GestureSlot(fingerCount: fc, tapCount: tapCount)
            defaults.set(gesture.action(for: tapCount).rawValue, forKey: actionPrefKey(fingerCount: fc, tapCount: tapCount))
            let shortcut = customShortcut(for: slot)
            defaults.set(shortcut.keyCode, forKey: customKeyPrefKey(slot))
            defaults.set(shortcut.modifiers, forKey: customModPrefKey(slot))
        }
        defaults.set(gesture.sequenceEnabled, forKey: masterPrefKey(fingerCount: fc))
        // Keep the old 1T key in sync so a downgrade still behaves sensibly.
        defaults.set(gesture.action(for: 1).rawValue, forKey: "action_\(fc)finger")
    }

    for fc in [3, 4] {
        guard let swipe = swipeConfig(for: fc) else { continue }
        for direction in SwipeDirection.allCases {
            defaults.set(swipe.action(for: direction).rawValue,
                         forKey: swipeActionPrefKey(fingerCount: fc, direction))
            let slot = SwipeSlot(fingerCount: fc, direction: direction)
            let shortcut = customSwipeShortcut(for: slot)
            defaults.set(shortcut.keyCode, forKey: swipeCustomKeyPrefKey(fingerCount: fc, direction))
            defaults.set(shortcut.modifiers, forKey: swipeCustomModPrefKey(fingerCount: fc, direction))
        }
        defaults.set(swipe.enabled, forKey: swipeEnabledPrefKey(fingerCount: fc))
    }

    defaults.set(tapThreshold, forKey: kSensitivity)
    defaults.set(isEnabled, forKey: kEnabled)
    defaults.set(Double(maxMovement), forKey: kMaxMovement)
    defaults.set(multiTapWindow, forKey: kMultiTapWindow)
    defaults.set(blockScrollDuringSwipe, forKey: kBlockScrollDuringSwipe)
    defaults.set(openLinksInBackground, forKey: kOpenLinksInBackground)
    defaults.set(invertMouseScrolling, forKey: kInvertMouseScrolling)
    defaults.set(kSequenceConfigVersion, forKey: kConfigVersion)
}

// ============================================================================
// MARK: - Scroll Suppression
// ============================================================================

func refreshScrollSuppressionConfig() {
    let counts = Set([3, 4].filter { isSwipeActive(fingerCount: $0) })
    scrollSuppression.configure(blockingEnabled: isEnabled && blockScrollDuringSwipe,
                                enabledFingerCounts: counts)
}

/// macOS stores the shared trackpad/mouse "Natural scrolling" switch here.
func refreshSystemNaturalScrolling() {
    systemNaturalScrollingEnabled = defaults.bool(forKey: kSystemNaturalScrolling)
}

/// Pure decision helper so every combination can be covered by --selftest.
/// Only a physical wheel mouse is inverted, and only while macOS Natural
/// Scrolling is on (otherwise the mouse is already behaving traditionally).
func shouldInvertMouseScroll(isContinuous: Bool,
                             userToggle: Bool,
                             masterEnabled: Bool,
                             systemNaturalEnabled: Bool) -> Bool {
    return !isContinuous && userToggle && masterEnabled && systemNaturalEnabled
}

/// Negate every scroll delta field an app might read. Axis3 is documented as
/// unused in CGEventTypes.h, so it is deliberately left alone, as are all
/// non-delta fields (isContinuous, phase, momentum, location, ...).
func invertScrollWheelDeltas(_ event: CGEvent) {
    // Capture every original first. Writing DeltaAxis1/2 makes CoreGraphics
    // recompute PointDelta/FixedPtDelta from the new line value, so reading
    // those fields later would return an already-negated (and rescaled)
    // number — negating it again would leave it pointing the wrong way.
    let a1 = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
    let a2 = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
    let p1 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
    let p2 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
    let f1 = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
    let f2 = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)

    event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -a1)
    event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: -a2)
    // Override the cascade with the original magnitudes, flipped.
    event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: -p1)
    event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: -p2)
    event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -f1)
    event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -f2)
}

let scrollEventTapCallback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = scrollEventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        return Unmanaged.passUnretained(event)
    }

    guard type == .scrollWheel else { return Unmanaged.passUnretained(event) }
    let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
    if isContinuous {
        if scrollSuppression.shouldSuppress {
            return nil
        }
        let momentumPhase = event.getIntegerValueField(.scrollWheelEventMomentumPhase)
        if momentumPhase != 0 && scrollSuppression.shouldSuppressMomentum {
            return nil
        }
    }
    if shouldInvertMouseScroll(isContinuous: isContinuous,
                               userToggle: invertMouseScrolling,
                               masterEnabled: isEnabled,
                               systemNaturalEnabled: systemNaturalScrollingEnabled) {
        invertScrollWheelDeltas(event)
    }
    return Unmanaged.passUnretained(event)
}

func startScrollSuppression() {
    guard scrollEventTap == nil else { return }

    let eventMask = CGEventMask(1) << CGEventType.scrollWheel.rawValue
    guard let tap = CGEvent.tapCreate(tap: .cghidEventTap,
                                      place: .headInsertEventTap,
                                      options: .defaultTap,
                                      eventsOfInterest: eventMask,
                                      callback: scrollEventTapCallback,
                                      userInfo: nil) else {
        NSLog("MacGesture: scroll suppression unavailable — Accessibility/Input Monitoring may be required")
        print("⚠️  Scroll suppression unavailable — Accessibility/Input Monitoring may be required")
        return
    }

    scrollEventTap = tap
    let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    scrollRunLoopSource = source
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    NSLog("MacGesture: scroll suppression active for 3F/4F swipes")
    print("🛡️ Scroll suppression active for 3F/4F swipes")
}

// ============================================================================
// MARK: - Multitouch Callback
// ============================================================================

let touchCallback: MTContactCallbackFunction = { _, touchData, numTouches, timestamp, frame in
    guard isEnabled else {
        scrollSuppression.setActiveFingerCount(0)
        pendingSequenceTap = false
        pendingSequenceFingerCount = 0
        ignoreUntilRelease = false
        isTrackingTouch = false
        return
    }
    let fingerCount = numTouches

    // All fingers lifted → full reset. A pending sequence tap is dispatched
    // only here, so the multi-tap window starts after the fingers are released.
    if fingerCount == 0 {
        scrollSuppression.setActiveFingerCount(0)
        if pendingSequenceTap {
            pendingSequenceTap = false
            let fingers = pendingSequenceFingerCount
            pendingSequenceFingerCount = 0
            DispatchQueue.main.async { handleSequenceTap(fingerCount: fingers) }
        }
        ignoreUntilRelease = false
        isTrackingTouch = false
        maxFingersInGesture = 0
        maxDeviation = 0.0
        startCentroid = nil
        lastCentroid = nil
        swipeMovementStartTime = nil
        lastSwipeMovementTime = nil
        return
    }

    // Keep scroll suppression active while 3/4 fingers are down, including
    // after a swipe has been evaluated and the remaining fingers are lifting.
    // Lower counts are tracked only for the short pre-roll window.
    scrollSuppression.setActiveFingerCount(Int(fingerCount))

    // After evaluating a gesture, ignore the remaining fingers until every
    // finger lifts. Without this, a 4F tap can be re-read as a 3F tap and
    // trigger the 3F action (ghost Google search).
    if ignoreUntilRelease { return }

    // Auto-detect struct stride
    if detectedStride == 0 && fingerCount >= 2 {
        let stride = detectStride(touchData: touchData, count: Int(fingerCount))
        if stride > 0 {
            detectedStride = stride
            if debugMode { print("🔧 Detected MTTouch stride: \(stride) bytes") }
        }
    }

    // 3+ fingers land → start tracking
    if fingerCount >= 3 && !isTrackingTouch {
        isTrackingTouch = true
        touchStartTime = timestamp
        maxFingersInGesture = fingerCount
        maxDeviation = 0.0
        startCentroid = readAveragePosition(touchData: touchData, count: Int(fingerCount))
        lastCentroid = startCentroid
        swipeMovementStartTime = nil
        lastSwipeMovementTime = nil

        // Pause any pending sequence timer while this new touch is down.
        // If this turns out to be the next tap of the same sequence, it will
        // be registered on release; if it is invalid or a different finger
        // count, the main-queue handler decides.
        DispatchQueue.main.async { suspendSequence() }

        if debugMode {
            let pos = startCentroid.map { "(\(String(format: "%.3f", $0.x)), \(String(format: "%.3f", $0.y)))" } ?? "n/a"
            print("👆 \(fingerCount)-finger touch started at \(pos)")
        }
    }

    // While 3+ fingers are down → update peak count + track movement
    if fingerCount >= 3 && isTrackingTouch {
        // More fingers added → upgrade gesture (e.g. 3→4)
        if fingerCount > maxFingersInGesture {
            maxFingersInGesture = fingerCount
            touchStartTime = timestamp
            startCentroid = readAveragePosition(touchData: touchData, count: Int(fingerCount))
            lastCentroid = startCentroid
            swipeMovementStartTime = nil
            lastSwipeMovementTime = nil
            maxDeviation = 0.0
            if debugMode { print("👆 Upgraded to \(fingerCount)-finger gesture") }
        }

        // Track movement ONLY at peak finger count.
        // When fingers start lifting (4→3), the centroid shifts because a
        // different set of fingers is down. We must stop tracking movement
        // at that point to avoid false swipe rejection.
        if fingerCount == maxFingersInGesture {
            if let start = startCentroid,
               let current = readAveragePosition(touchData: touchData, count: Int(fingerCount)) {
                lastCentroid = current
                let dx = current.x - start.x
                let dy = current.y - start.y
                let dist = sqrtf(dx * dx + dy * dy)
                maxDeviation = max(maxDeviation, dist)

                if dist >= SwipeClassifier.movementOnsetDistance {
                    if swipeMovementStartTime == nil {
                        swipeMovementStartTime = timestamp
                    }
                    lastSwipeMovementTime = timestamp
                }
            }
        }
    }

    // Finger count dropped below peak → evaluate gesture immediately.
    // Don't wait for all fingers to lift (fingerCount == 0), because the
    // time spent going 4→3→2→1→0 adds to duration and causes rejection.
    if isTrackingTouch && fingerCount < maxFingersInGesture {
        isTrackingTouch = false
        ignoreUntilRelease = true
        let duration = timestamp - touchStartTime
        let peakFingers = Int(maxFingersInGesture)

        let validDuration = duration > minTapDuration && duration < tapThreshold
        let validMovement = maxDeviation < maxMovement

        let sequenceActive = (peakFingers >= 3 && peakFingers <= 5) && isSequenceActive(fingerCount: peakFingers)

        var dx: Float = 0
        var dy: Float = 0
        var swipeDirection: SwipeDirection? = nil
        let swipeDuration: TimeInterval = {
            guard let start = swipeMovementStartTime,
                  let end = lastSwipeMovementTime else { return duration }
            // A one-frame flick can have start == end. Treat it as one raw
            // touch frame so extremely fast swipes are still recognized.
            return max(0.012, end - start)
        }()

        if let start = startCentroid, let end = lastCentroid {
            dx = end.x - start.x
            dy = end.y - start.y
            if swipeConfig(for: peakFingers)?.enabled == true {
                swipeDirection = SwipeClassifier.direction(
                    peakFingers: peakFingers,
                    dx: dx,
                    dy: dy,
                    duration: swipeDuration
                )
            }
        }

        if debugMode {
            let ms = String(format: "%.0f", duration * 1000)
            let moveMS = String(format: "%.0f", swipeDuration * 1000)
            let mv = String(format: "%.4f", maxDeviation)
            let delta = String(format: "dx %.4f, dy %.4f", dx, dy)
            let reasons = [
                validDuration  ? nil : "duration(\(ms)ms)",
                validMovement  ? nil : "movement(\(mv))",
                sequenceActive ? nil : "\(peakFingers)F not configured"
            ].compactMap { $0 }

            if let swipe = swipeDirection {
                print("👋 \(peakFingers)-FINGER \(swipe.displayName.uppercased())! total \(ms)ms, move \(moveMS)ms, \(delta)")
            } else if validDuration && validMovement && sequenceActive {
                print("✅ \(peakFingers)-FINGER TAP! \(ms)ms, moved \(mv)")
            } else if peakFingers >= 3 && peakFingers <= 5 {
                print("❌ Rejected \(peakFingers)F: total \(ms)ms, move \(moveMS)ms, moved \(mv), \(delta) — \(reasons.joined(separator: ", "))")
            }
        }

        if let swipe = swipeDirection {
            DispatchQueue.main.async { handleSwipe(fingerCount: peakFingers, swipe) }
        } else if validDuration && validMovement && sequenceActive {
            let fingers = peakFingers
            if hasMultiTapActions(fingerCount: fingers) {
                // Wait for full release, then let the main-queue state machine
                // decide 1/2/3 taps.
                pendingSequenceTap = true
                pendingSequenceFingerCount = fingers
            } else {
                // No 2T/3T actions: fire 1T immediately like the old behavior.
                DispatchQueue.main.async {
                    handleImmediateTap(slot: GestureSlot(fingerCount: fingers, tapCount: 1))
                }
            }
        } else {
            // An over-long touch or non-matching movement interrupted a pending
            // sequence; let the main queue resume/expire it.
            DispatchQueue.main.async { resumeSequenceAfterInvalidTouch() }
        }

        maxFingersInGesture = 0
        maxDeviation = 0.0
        startCentroid = nil
        lastCentroid = nil
        swipeMovementStartTime = nil
        lastSwipeMovementTime = nil
    }
}

// ============================================================================
// MARK: - Device Management
// ============================================================================

func startMultitouchMonitoring() {
    let cfList = _MTDeviceCreateList()
    let count = CFArrayGetCount(cfList)
    if count == 0 { print("❌ No multitouch devices found"); return }

    registeredDevices.removeAll()
    for i in 0..<count {
        guard let rawPtr = CFArrayGetValueAtIndex(cfList, i) else { continue }
        let device = UnsafeMutableRawPointer(mutating: rawPtr)
        _MTRegisterContactFrameCallback(device, touchCallback)
        if _MTDeviceStart(device, 0) == 0 {
            registeredDevices.append(device)
            print("✅ Device \(i): started")
        }
    }
    print("📱 Monitoring \(registeredDevices.count)/\(count) device(s)")
}

func restartMonitoring() {
    for d in registeredDevices { _MTDeviceStop(d) }
    registeredDevices.removeAll()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { startMultitouchMonitoring() }
}

// ============================================================================
// MARK: - Menu Bar Icon
// ============================================================================

func createMenuBarIcon(enabled: Bool) -> NSImage {
    let size = NSSize(width: 18, height: 18)
    let image = NSImage(size: size, flipped: false) { rect in
        let ctx = NSGraphicsContext.current!.cgContext
        let color: NSColor = enabled ? .labelColor : .tertiaryLabelColor
        ctx.setFillColor(color.cgColor)

        let dotR: CGFloat = 1.6
        let y: CGFloat = 12.0
        let dotCount = 4
        let totalWidth: CGFloat = 14.0
        let spacing = totalWidth / CGFloat(dotCount - 1)
        let startX: CGFloat = 2.0
        for i in 0..<dotCount {
            ctx.fillEllipse(in: CGRect(x: startX + CGFloat(i) * spacing - dotR,
                                        y: y, width: dotR * 2, height: dotR * 2))
        }

        let padRect = CGRect(x: 1.5, y: 1.0, width: 15, height: 9)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(1.2)
        let path = CGPath(roundedRect: padRect, cornerWidth: 2, cornerHeight: 2, transform: nil)
        ctx.addPath(path)
        ctx.strokePath()

        return true
    }
    image.isTemplate = true
    return image
}

// ============================================================================
// MARK: - Accessibility Helper
// ============================================================================

/// Check accessibility WITHOUT prompting (for UI status display)
func isAccessibilityGranted() -> Bool {
    return AXIsProcessTrusted()
}

/// Check accessibility WITH prompt (for first launch)
func checkAccessibilityWithPrompt() -> Bool {
    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
    return AXIsProcessTrustedWithOptions(opts)
}

func openAccessibilitySettings() {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
}

// ============================================================================
// MARK: - Login Item Management
// ============================================================================

func setupLoginItem() {
    if #available(macOS 13.0, *) {
        let service = SMAppService.mainApp
        let status = service.status
        
        switch status {
        case .notRegistered:
            do {
                try service.register()
                print("✅ Login item registered successfully")
            } catch {
                print("⚠️  Failed to register login item: \(error.localizedDescription)")
            }
        case .enabled:
            print("✅ Login item already enabled")
        case .requiresApproval:
            print("⚠️  Login item requires user approval in System Settings")
        case .notFound:
            print("❌ Login item service not found")
        @unknown default:
            print("⚠️  Unknown login item status")
        }
    } else {
        print("⚠️  Login item management requires macOS 13.0+")
    }
}

func isLoginItemEnabled() -> Bool {
    if #available(macOS 13.0, *) {
        return SMAppService.mainApp.status == .enabled
    }
    return false
}

func setLoginItem(_ enabled: Bool) {
    if #available(macOS 13.0, *) {
        let service = SMAppService.mainApp
        do {
            if enabled {
                if service.status != .enabled {
                    try service.register()
                    print("✅ Login item enabled")
                }
            } else {
                if service.status == .enabled {
                    try service.unregister()
                    print("✅ Login item disabled")
                }
            }
        } catch {
            print("❌ Failed to toggle login item: \(error.localizedDescription)")
        }
    }
}

// ============================================================================
// MARK: - Popover Content ViewController
// ============================================================================

final class FlippedView: NSView {
    override var isFlipped: Bool { return true }
}

class GesturePopoverVC: NSViewController {
    let W: CGFloat = 300
    let padH: CGFloat = 12 // horizontal padding (left & right)
    let padVTop: CGFloat = 4 // padding above header
    let padVBottom: CGFloat = 8 // padding below footer
    let actionListHeight: CGFloat = 360
    var tabControl: NSSegmentedControl!
    var tapTabControl: NSSegmentedControl!
    var swipeTabControl: NSSegmentedControl!
    var masterBtn: NSButton!
    var actionScrollView: NSScrollView!
    var actionContainer: FlippedView!
    var actionButtons: [NSButton] = []
    var summaryLabel: NSTextField?
    var selectedTab = 0  // 0=3F tap, 1=3F swipe, 2=4F tap, 3=4F swipe, 4=5F tap
    var selectedTapTab = 0  // 0=1T, 1=2T, 2=3T
    var selectedSwipeTab = 0  // 0=up, 1=down
    var isSwipeTab: Bool { return selectedTab == 1 || selectedTab == 3 }
    var currentSwipeFingerCount: Int { return selectedTab == 1 ? 3 : 4 }
    var shortcutRecorderBtn: NSButton?
    var keyMonitor: Any?
    var isRecording = false

    weak var appDelegate: AppDelegate?

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: W, height: 100))
        view.wantsLayer = true
        rebuildUI()
    }

    func rebuildUI() {
        view.subviews.forEach { $0.removeFromSuperview() }
        actionButtons.removeAll()

        // Reset view frame to prevent stale geometry from previous popover showing
        view.frame = NSRect(x: 0, y: 0, width: W, height: 100)

        let innerW = W - padH * 2
        var y: CGFloat = padVBottom

        // ── QUIT + VERSION ──
        let quitBtn = makeLink("Quit MacGesture", action: #selector(appDelegate?.doQuit), color: NSColor(red: 227/255.0, green: 34/255.0, blue: 39/255.0, alpha: 1.0))
        quitBtn.target = appDelegate
        quitBtn.frame.origin = CGPoint(x: padH, y: y)
        view.addSubview(quitBtn)

        let versionStr = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "3.1"
        let vLabel = NSTextField(labelWithString: "v\(versionStr)")
        vLabel.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        vLabel.textColor = .tertiaryLabelColor
        vLabel.sizeToFit()
        vLabel.frame.origin = CGPoint(x: W - padH - vLabel.frame.width, y: y + 1)
        view.addSubview(vLabel)
        y += 24

        sep(&y)

        // ── TOOLS ──
        let debugBtn = makeCheckbox("Debug Logging", checked: debugMode, action: #selector(appDelegate?.toggleDebug))
        debugBtn.target = appDelegate
        debugBtn.frame.origin = CGPoint(x: padH, y: y)
        view.addSubview(debugBtn)
        y += 22
        
        // Open at Login toggle (macOS 13.0+)
        if #available(macOS 13.0, *) {
            let loginBtn = makeCheckbox("Open at Login", checked: isLoginItemEnabled(), action: #selector(appDelegate?.toggleLoginItem))
            loginBtn.target = appDelegate
            loginBtn.frame.origin = CGPoint(x: padH, y: y)
            view.addSubview(loginBtn)
            y += 22
        }

        let restartBtn = makeLink("Restart Touch Detection", action: #selector(appDelegate?.doRestart))
        restartBtn.target = appDelegate
        restartBtn.frame.origin = CGPoint(x: padH, y: y)
        view.addSubview(restartBtn)
        y += 22

        let testBtn = makeLink("Test Selected Action (2s)", action: #selector(doTest))
        testBtn.target = self
        testBtn.frame.origin = CGPoint(x: padH, y: y)
        view.addSubview(testBtn)
        y += 24

        sep(&y)

        // ── GENERAL SETTINGS ──
        sectionHeader("GENERAL", at: &y)

        // Movement tolerance
        label("Movement Tolerance", at: &y)
        let movPopup = NSPopUpButton(frame: NSRect(x: padH, y: y, width: innerW, height: 24), pullsDown: false)
        movPopup.font = .systemFont(ofSize: 11); movPopup.controlSize = .small
        let tolerances: [(String, Float)] = [
            ("Strict (1.5mm)", 0.015), ("Default (3mm)", 0.03),
            ("Loose (5mm)", 0.05), ("Very Loose (8mm)", 0.08), ("Disabled", 1.0)
        ]
        for (i, (lbl, val)) in tolerances.enumerated() {
            movPopup.addItem(withTitle: lbl)
            movPopup.item(at: i)?.representedObject = val
            if abs(val - maxMovement) < 0.001 { movPopup.selectItem(at: i) }
        }
        movPopup.target = appDelegate; movPopup.action = #selector(appDelegate?.movementChanged(_:))
        view.addSubview(movPopup)
        y += 28

        // Tap duration
        label("Tap Duration (max)", at: &y)
        let durPopup = NSPopUpButton(frame: NSRect(x: padH, y: y, width: innerW, height: 24), pullsDown: false)
        durPopup.font = .systemFont(ofSize: 11); durPopup.controlSize = .small
        let durations: [(String, TimeInterval)] = [
            ("80ms (very fast)", 0.08), ("100ms (fast)", 0.10),
            ("120ms (default)", 0.12), ("150ms (comfortable)", 0.15),
            ("200ms (relaxed)", 0.20), ("250ms (generous)", 0.25),
            ("350ms (very generous)", 0.35)
        ]
        for (i, (lbl, val)) in durations.enumerated() {
            durPopup.addItem(withTitle: lbl)
            durPopup.item(at: i)?.representedObject = val
            if abs(val - tapThreshold) < 0.001 { durPopup.selectItem(at: i) }
        }
        durPopup.target = appDelegate; durPopup.action = #selector(appDelegate?.durationChanged(_:))
        view.addSubview(durPopup)
        y += 28

        // Multi-tap window (shared by 3F/4F/5F)
        label("Multi-tap Window (all gestures)", at: &y)
        let multiPopup = NSPopUpButton(frame: NSRect(x: padH, y: y, width: innerW, height: 24), pullsDown: false)
        multiPopup.font = .systemFont(ofSize: 11); multiPopup.controlSize = .small
        let multiWindows: [(String, TimeInterval)] = [
            ("250ms (fast)", 0.25), ("300ms", 0.30), ("350ms (default)", 0.35),
            ("400ms", 0.40), ("500ms (relaxed)", 0.50)
        ]
        for (i, (lbl, val)) in multiWindows.enumerated() {
            multiPopup.addItem(withTitle: lbl)
            multiPopup.item(at: i)?.representedObject = val
            if abs(val - multiTapWindow) < 0.001 { multiPopup.selectItem(at: i) }
        }
        multiPopup.target = appDelegate; multiPopup.action = #selector(appDelegate?.multiTapWindowChanged(_:))
        view.addSubview(multiPopup)
        y += 28

        let scrollBlockBtn = makeCheckbox("Block Scrolling During 3F/4F Swipe",
                                          checked: blockScrollDuringSwipe,
                                          action: #selector(appDelegate?.toggleScrollSuppression(_:)))
        scrollBlockBtn.target = appDelegate
        scrollBlockBtn.frame.origin = CGPoint(x: padH, y: y)
        view.addSubview(scrollBlockBtn)
        y += 22

        let backgroundLinkBtn = makeCheckbox("Open Links in Background Tab",
                                             checked: openLinksInBackground,
                                             action: #selector(appDelegate?.toggleOpenLinksInBackground(_:)))
        backgroundLinkBtn.target = appDelegate
        backgroundLinkBtn.frame.origin = CGPoint(x: padH, y: y)
        view.addSubview(backgroundLinkBtn)
        y += 22

        let invertMouseBtn = makeCheckbox("Invert Mouse Scrolling",
                                          checked: invertMouseScrolling,
                                          action: #selector(appDelegate?.toggleInvertMouseScrolling(_:)))
        invertMouseBtn.target = appDelegate
        invertMouseBtn.frame.origin = CGPoint(x: padH, y: y)
        view.addSubview(invertMouseBtn)
        y += 22

        sep(&y)

        // ── ACTION LIST (scrollable, for the selected finger + tap) ──
        actionScrollView = NSScrollView(frame: NSRect(x: 0, y: y, width: W, height: actionListHeight))
        actionScrollView.hasVerticalScroller = true
        actionScrollView.autohidesScrollers = true
        actionScrollView.drawsBackground = false
        actionScrollView.borderType = .noBorder
        actionContainer = FlippedView(frame: NSRect(x: 0, y: 0, width: W, height: actionListHeight))
        actionScrollView.documentView = actionContainer
        view.addSubview(actionScrollView)
        buildActionList()
        y += actionListHeight

        sep(&y)

        // ── TAP SELECTOR (1T / 2T / 3T), replaced by swipe directions on 3F↕ / 4F↕ ──
        tapTabControl = NSSegmentedControl(labels: ["1T", "2T", "3T"], trackingMode: .selectOne,
                                           target: self, action: #selector(tapTabChanged))
        tapTabControl.selectedSegment = selectedTapTab
        tapTabControl.segmentStyle = .texturedRounded
        tapTabControl.controlSize = .small
        tapTabControl.frame = NSRect(x: padH, y: y, width: innerW, height: 24)
        let tapSegmentWidth = innerW / 3
        for i in 0..<3 { tapTabControl.setWidth(tapSegmentWidth, forSegment: i) }
        view.addSubview(tapTabControl)

        swipeTabControl = NSSegmentedControl(labels: SwipeDirection.allCases.map { $0.shortLabel },
                                             trackingMode: .selectOne,
                                             target: self, action: #selector(swipeTabChanged))
        swipeTabControl.selectedSegment = selectedSwipeTab
        swipeTabControl.segmentStyle = .texturedRounded
        swipeTabControl.controlSize = .small
        swipeTabControl.frame = NSRect(x: padH, y: y, width: innerW, height: 24)
        let swipeSegmentWidth = innerW / CGFloat(SwipeDirection.allCases.count)
        for i in 0..<SwipeDirection.allCases.count {
            swipeTabControl.setWidth(swipeSegmentWidth, forSegment: i)
        }
        view.addSubview(swipeTabControl)

        tapTabControl.isHidden = isSwipeTab
        swipeTabControl.isHidden = !isSwipeTab
        y += 28

        // ── SEQUENCE MASTER SWITCH ──
        masterBtn = makeCheckbox("Enable 3-Finger Tap Sequence",
                                 checked: gesture3.sequenceEnabled,
                                 action: #selector(masterToggled(_:)))
        masterBtn.target = self
        masterBtn.font = .systemFont(ofSize: 12, weight: .medium)
        masterBtn.frame.origin = CGPoint(x: padH, y: y)
        view.addSubview(masterBtn)
        y += 26

        // ── FINGER TAB CONTROL ──
        tabControl = NSSegmentedControl(labels: ["3F", "3F↕", "4F", "4F↕", "5F"],
                                         trackingMode: .selectOne,
                                         target: self, action: #selector(tabChanged))
        tabControl.selectedSegment = selectedTab
        tabControl.segmentStyle = .texturedRounded
        tabControl.controlSize = .small
        tabControl.font = .systemFont(ofSize: 10)
        tabControl.frame = NSRect(x: padH, y: y, width: innerW, height: 26)
        let segmentWidth = innerW / 5
        for i in 0..<5 { tabControl.setWidth(segmentWidth, forSegment: i) }
        view.addSubview(tabControl)
        updateTabAppearance()
        updateMasterControl()
        y += 30

        sep(&y)

        // ── ENABLED TOGGLE ──
        let enableBtn = makeCheckbox("Enabled", checked: isEnabled, action: #selector(appDelegate?.toggleEnabled))
        enableBtn.target = appDelegate
        enableBtn.font = .systemFont(ofSize: 12, weight: .medium)
        enableBtn.frame.origin = CGPoint(x: padH, y: y)
        view.addSubview(enableBtn)
        y += 24

        sep(&y)

        // ── ACCESSIBILITY STATUS ──
        let granted = isAccessibilityGranted()
        let accessBg = NSView(frame: NSRect(x: padH, y: y, width: innerW, height: 28))
        accessBg.wantsLayer = true
        accessBg.layer?.cornerRadius = 6
        let softGreen = NSColor(red: 0.53, green: 0.92, blue: 0.45, alpha: 0.95)
        let softAmber = NSColor(red: 0.72, green: 0.62, blue: 0.20, alpha: 0.95)
        accessBg.layer?.backgroundColor = granted
            ? softGreen.withAlphaComponent(0.1).cgColor
            : softAmber.withAlphaComponent(0.1).cgColor
        view.addSubview(accessBg)

        let dotColor: NSColor = granted ? softGreen : softAmber
        let dotLabel = NSTextField(labelWithString: "●")
        dotLabel.font = .systemFont(ofSize: 10)
        dotLabel.textColor = dotColor
        dotLabel.sizeToFit()
        dotLabel.frame.origin = CGPoint(x: padH + 8, y: y + 7)
        view.addSubview(dotLabel)

        let statusText = granted ? "Accessibility: Granted" : "Accessibility: Not Granted"
        let statusLabel = NSTextField(labelWithString: statusText)
        statusLabel.font = .systemFont(ofSize: 11, weight: .medium)
        statusLabel.textColor = granted ? softGreen : softAmber
        statusLabel.sizeToFit()
        statusLabel.frame.origin = CGPoint(x: padH + 22, y: y + 6)
        view.addSubview(statusLabel)

        if !granted {
            let grantBtn = makeLink("Grant →", action: #selector(openAccessSettings), color: softAmber)
            grantBtn.target = self
            grantBtn.font = .systemFont(ofSize: 11, weight: .medium)
            grantBtn.sizeToFit()
            grantBtn.frame.origin = CGPoint(x: W - padH - grantBtn.frame.width - 6, y: y + 5)
            view.addSubview(grantBtn)
        }
        y += 30

        // ── HEADER ──
        let header = NSTextField(labelWithString: "MacGesture")
        header.font = .boldSystemFont(ofSize: 15)
        header.textColor = .labelColor
        header.sizeToFit()
        header.frame.origin = CGPoint(x: padH, y: y - 4)
        view.addSubview(header)

        let summaryText = gesturesSummaryShort()
        let summary = NSTextField(labelWithString: summaryText)
        summary.font = .systemFont(ofSize: 9)
        summary.textColor = .tertiaryLabelColor
        summary.sizeToFit()
        summary.frame.origin = CGPoint(x: W - padH - summary.frame.width, y: y + 2)
        view.addSubview(summary)
        summaryLabel = summary
        y += 22 + padVTop

        // Final — set both the view frame and preferredContentSize so the
        // popover sizes correctly on every open, not just the first time.
        let finalSize = NSSize(width: W, height: y)
        view.frame = NSRect(origin: .zero, size: finalSize)
        preferredContentSize = finalSize
    }

    func buildActionList() {
        actionContainer.subviews.forEach { $0.removeFromSuperview() }
        actionButtons.removeAll()
        stopRecording()
        shortcutRecorderBtn = nil

        let action = currentAction()
        var y: CGFloat = 4

        // Disabled option
        let offBtn = makeRadio("Disabled (Off)", selected: action == .none, tag: -1)
        offBtn.frame.origin = CGPoint(x: padH + 4, y: y)
        actionContainer.addSubview(offBtn)
        actionButtons.append(offBtn)
        y += 20

        for category in ["Mouse", "Web", "Browser", "Edit", "System"] {
            let actions = selectableActions.filter { $0.category == category }
            if actions.isEmpty { continue }

            let catLabel = NSTextField(labelWithString: category.uppercased())
            catLabel.font = .systemFont(ofSize: 9, weight: .semibold)
            catLabel.textColor = .tertiaryLabelColor
            catLabel.sizeToFit()
            catLabel.frame.origin = CGPoint(x: padH + 4, y: y + 2)
            actionContainer.addSubview(catLabel)
            y += 16

            for act in actions {
                let tag = TapAction.allCases.firstIndex(of: act) ?? 0
                let btn = makeRadio(act.displayName, selected: act == action, tag: tag)
                btn.frame.origin = CGPoint(x: padH + 16, y: y)
                actionContainer.addSubview(btn)
                actionButtons.append(btn)
                y += 20
            }
            y += 2
        }

        // ── CUSTOM SHORTCUT ──
        let customCatLabel = NSTextField(labelWithString: "CUSTOM")
        customCatLabel.font = .systemFont(ofSize: 9, weight: .semibold)
        customCatLabel.textColor = .tertiaryLabelColor
        customCatLabel.sizeToFit()
        customCatLabel.frame.origin = CGPoint(x: padH + 4, y: y + 2)
        actionContainer.addSubview(customCatLabel)
        y += 16

        let customTag = TapAction.allCases.firstIndex(of: .customShortcut) ?? 0
        let customBtn = makeRadio("Custom Keyboard Shortcut", selected: action == .customShortcut, tag: customTag)
        customBtn.frame.origin = CGPoint(x: padH + 16, y: y)
        actionContainer.addSubview(customBtn)
        actionButtons.append(customBtn)
        y += 22

        // Shortcut recorder button
        let cs = currentCustomShortcut()
        let recorderTitle = cs.isEmpty ? "Click to record shortcut..." : cs.displayString
        let recorder = NSButton(title: recorderTitle, target: self, action: #selector(startRecordingShortcut))
        recorder.bezelStyle = .recessed
        recorder.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        recorder.frame = NSRect(x: padH + 28, y: y, width: W - padH * 2 - 28, height: 26)
        recorder.isEnabled = (action == .customShortcut)
        recorder.alphaValue = (action == .customShortcut) ? 1.0 : 0.4
        actionContainer.addSubview(recorder)
        shortcutRecorderBtn = recorder
        y += 28

        y += 4
        actionContainer.frame = NSRect(x: 0, y: 0, width: W, height: max(y, actionListHeight))
        actionScrollView.contentView.scroll(to: .zero)
        actionScrollView.reflectScrolledClipView(actionScrollView.contentView)
    }

    func currentGesture() -> GestureConfig {
        return gestureConfig(for: currentSlot().fingerCount) ?? gesture3
    }

    func currentSlot() -> GestureSlot {
        let fingerCount: Int
        switch selectedTab {
        case 0: fingerCount = 3
        case 2: fingerCount = 4
        case 4: fingerCount = 5
        default: fingerCount = 3
        }
        return GestureSlot(fingerCount: fingerCount, tapCount: selectedTapTab + 1)
    }

    func currentSwipeDirection() -> SwipeDirection {
        let directions = SwipeDirection.allCases
        guard selectedSwipeTab >= 0, selectedSwipeTab < directions.count else { return .up }
        return directions[selectedSwipeTab]
    }

    func currentSwipeConfig() -> SwipeConfig? {
        return swipeConfig(for: currentSwipeFingerCount)
    }

    func currentSwipeSlot() -> SwipeSlot {
        return SwipeSlot(fingerCount: currentSwipeFingerCount, direction: currentSwipeDirection())
    }

    func currentAction() -> TapAction {
        if isSwipeTab {
            return currentSwipeConfig()?.action(for: currentSwipeDirection()) ?? .none
        }
        let slot = currentSlot()
        return currentGesture().action(for: slot.tapCount)
    }

    func currentCustomShortcut() -> CustomShortcut {
        if isSwipeTab {
            return customSwipeShortcut(for: currentSwipeSlot())
        }
        return customShortcut(for: currentSlot())
    }

    func setCurrentCustomShortcut(_ shortcut: CustomShortcut) {
        if isSwipeTab {
            setCustomSwipeShortcut(shortcut, for: currentSwipeSlot())
        } else {
            setCustomShortcut(shortcut, for: currentSlot())
        }
    }

    func setCurrentAction(_ action: TapAction) {
        if isSwipeTab {
            let direction = currentSwipeDirection()
            switch currentSwipeFingerCount {
            case 3: swipe3.actions[direction] = action
            case 4: swipe4.actions[direction] = action
            default: break
            }
            return
        }
        let slot = currentSlot()
        switch slot.fingerCount {
        case 3: gesture3.actions[slot.tapCount - 1] = action
        case 4: gesture4.actions[slot.tapCount - 1] = action
        case 5: gesture5.actions[slot.tapCount - 1] = action
        default: break
        }
    }

    func currentActionIsConfigured(_ action: TapAction) -> Bool {
        if isSwipeTab {
            return isActionConfigured(action, swipeSlot: currentSwipeSlot())
        }
        return isActionConfigured(action, slot: currentSlot())
    }

    func currentActionName(_ action: TapAction) -> String {
        return action == .customShortcut
            ? currentCustomShortcut().displayString
            : action.displayName
    }

    func updateTabAppearance() {
        tabControl.setLabel("3F" + (isSequenceActive(fingerCount: 3) ? " ●" : ""), forSegment: 0)
        tabControl.setLabel("3F↕" + (isSwipeActive(fingerCount: 3) ? " ●" : ""), forSegment: 1)
        tabControl.setLabel("4F" + (isSequenceActive(fingerCount: 4) ? " ●" : ""), forSegment: 2)
        tabControl.setLabel("4F↕" + (isSwipeActive(fingerCount: 4) ? " ●" : ""), forSegment: 3)
        tabControl.setLabel("5F" + (isSequenceActive(fingerCount: 5) ? " ●" : ""), forSegment: 4)

        if let summary = summaryLabel {
            summary.stringValue = gesturesSummaryShort()
            summary.sizeToFit()
            summary.frame.origin.x = W - padH - summary.frame.width
        }
    }

    func updateMasterControl() {
        guard masterBtn != nil else { return }
        if isSwipeTab {
            let fingerCount = currentSwipeFingerCount
            masterBtn.title = "Enable \(fingerCount)-Finger Swipe"
            masterBtn.state = (currentSwipeConfig()?.enabled == true) ? .on : .off
        } else {
            let gesture = currentGesture()
            masterBtn.title = "Enable \(gesture.fingerCount)-Finger Tap Sequence"
            masterBtn.state = gesture.sequenceEnabled ? .on : .off
        }
    }

    func gesturesSummaryShort() -> String {
        var parts: [String] = []
        if isSequenceActive(fingerCount: 3) { parts.append("3F") }
        if isSwipeActive(fingerCount: 3) { parts.append("3F↕") }
        if isSequenceActive(fingerCount: 4) { parts.append("4F") }
        if isSwipeActive(fingerCount: 4) { parts.append("4F↕") }
        if isSequenceActive(fingerCount: 5) { parts.append("5F") }
        return parts.isEmpty ? "none active" : parts.joined(separator: " · ") + " active"
    }

    // MARK: - Actions

    @objc func tabChanged() {
        selectedTab = tabControl.selectedSegment
        // Each finger tab opens on its primary tap slot; swipe opens on Up.
        selectedTapTab = 0
        tapTabControl.selectedSegment = 0
        selectedSwipeTab = 0
        swipeTabControl.selectedSegment = 0
        tapTabControl.isHidden = isSwipeTab
        swipeTabControl.isHidden = !isSwipeTab
        // Only rebuild the action list and labels — avoids full UI rebuild.
        buildActionList()
        updateTabAppearance()
        updateMasterControl()
    }

    @objc func tapTabChanged() {
        selectedTapTab = tapTabControl.selectedSegment
        buildActionList()
    }

    @objc func swipeTabChanged() {
        selectedSwipeTab = swipeTabControl.selectedSegment
        buildActionList()
    }

    @objc func masterToggled(_ sender: NSButton) {
        let enabled = (sender.state == .on)
        if isSwipeTab {
            let fingerCount = currentSwipeFingerCount
            setSwipeEnabled(fingerCount: fingerCount, enabled: enabled)
            savePreferences()
            refreshScrollSuppressionConfig()
            appDelegate?.updateIcon()
            updateTabAppearance()
            print("🔧 \(fingerCount)-finger swipe → \(enabled ? "ON" : "OFF")")
            return
        }

        let fingerCount = currentGesture().fingerCount
        switch fingerCount {
        case 3: gesture3.sequenceEnabled = enabled
        case 4: gesture4.sequenceEnabled = enabled
        case 5: gesture5.sequenceEnabled = enabled
        default: return
        }
        savePreferences()
        appDelegate?.updateIcon()
        updateTabAppearance()
        print("🔧 \(fingerCount)-finger sequence → \(enabled ? "ON" : "OFF")")
    }

    @objc func actionSelected(_ sender: NSButton) {
        let tag = sender.tag

        let action: TapAction
        if tag == -1 {
            action = .none
        } else {
            let allCases = TapAction.allCases
            guard tag >= 0 && tag < allCases.count else { return }
            action = allCases[tag]
        }

        setCurrentAction(action)

        savePreferences()
        refreshScrollSuppressionConfig()
        appDelegate?.updateIcon()
        if isSwipeTab {
            print("🔧 \(currentSwipeFingerCount)F \(currentSwipeDirection().displayName) → \(action.displayName)")
        } else {
            let slot = currentSlot()
            print("🔧 \(slot.fingerCount)F \(slot.tapCount)T → \(action.displayName)")
        }

        for btn in actionButtons {
            if btn.tag == -1 {
                btn.state = action == .none ? .on : .off
            } else {
                let allCases = TapAction.allCases
                if btn.tag < allCases.count {
                    btn.state = allCases[btn.tag] == action ? .on : .off
                }
            }
        }

        // Enable/disable shortcut recorder based on selection
        let isCustom = (action == .customShortcut)
        shortcutRecorderBtn?.isEnabled = isCustom
        shortcutRecorderBtn?.alphaValue = isCustom ? 1.0 : 0.4
        if !isCustom { stopRecording() }

        updateTabAppearance()
    }

    @objc func startRecordingShortcut() {
        guard !isRecording else { return }
        let existingShortcut = currentCustomShortcut()
        isRecording = true
        shortcutRecorderBtn?.title = "Press a key combo..."
        shortcutRecorderBtn?.contentTintColor = .systemOrange

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self = self else { return event }

            // Escape cancels recording.
            if event.keyCode == 53 {
                self.shortcutRecorderBtn?.title = existingShortcut.displayString
                self.shortcutRecorderBtn?.contentTintColor = nil
                self.stopRecording()
                return nil
            }

            let keyCode = Int(event.keyCode)
            // Convert NSEvent modifier flags to CGEventFlags
            var cgFlags: UInt64 = 0
            if event.modifierFlags.contains(.command)  { cgFlags |= CGEventFlags.maskCommand.rawValue }
            if event.modifierFlags.contains(.shift)    { cgFlags |= CGEventFlags.maskShift.rawValue }
            if event.modifierFlags.contains(.option)   { cgFlags |= CGEventFlags.maskAlternate.rawValue }
            if event.modifierFlags.contains(.control)  { cgFlags |= CGEventFlags.maskControl.rawValue }

            let cs = CustomShortcut(keyCode: keyCode, modifiers: cgFlags)
            self.setCurrentCustomShortcut(cs)
            savePreferences()
            refreshScrollSuppressionConfig()

            self.shortcutRecorderBtn?.title = cs.displayString
            self.shortcutRecorderBtn?.contentTintColor = nil
            self.stopRecording()
            self.appDelegate?.updateIcon()
            self.updateTabAppearance()
            if self.isSwipeTab {
                print("🔧 Custom shortcut for \(self.currentSwipeFingerCount)F \(self.currentSwipeDirection().displayName) → \(cs.displayString)")
            } else {
                let slot = self.currentSlot()
                print("🔧 Custom shortcut for \(slot.fingerCount)F \(slot.tapCount)T → \(cs.displayString)")
            }
            return nil // consume the event
        }
    }

    func stopRecording() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        isRecording = false
    }

    @objc func doTest() {
        let action = currentAction()
        guard currentActionIsConfigured(action) else {
            print("🧪 No action configured for the selected gesture")
            return
        }
        let displayName = currentActionName(action)
        let swipeDirection = isSwipeTab ? currentSwipeDirection() : nil
        let swipeFingerCount = isSwipeTab ? currentSwipeFingerCount : nil
        let slot = isSwipeTab ? nil : currentSlot()
        let target = swipeDirection.flatMap { direction in
            swipeFingerCount.map { "\($0)F \(direction.displayName)" }
        } ?? slot.map { "\($0.fingerCount)F \($0.tapCount)T" } ?? "gesture"
        print("🧪 Testing \(target) '\(displayName)' in 2s...")
        appDelegate?.popover.performClose(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            if let direction = swipeDirection, let fingerCount = swipeFingerCount {
                executeSwipeAction(fingerCount: fingerCount, direction, respectMaster: false)
            } else if let slot = slot {
                executeSlotAction(slot, respectMaster: false)
            }
            print("🧪 Done!")
        }
    }

    @objc func openAccessSettings() {
        openAccessibilitySettings()
    }

    // MARK: - UI Helpers

    func makeRadio(_ title: String, selected: Bool, tag: Int) -> NSButton {
        let btn = NSButton(radioButtonWithTitle: title, target: self, action: #selector(actionSelected(_:)))
        btn.font = .systemFont(ofSize: 11)
        btn.state = selected ? .on : .off
        btn.tag = tag
        btn.sizeToFit()
        return btn
    }

    func makeCheckbox(_ title: String, checked: Bool, action: Selector) -> NSButton {
        let btn = NSButton(checkboxWithTitle: title, target: nil, action: action)
        btn.font = .systemFont(ofSize: 12)
        btn.state = checked ? .on : .off
        btn.sizeToFit()
        // sizeToFit() doesn't account for the checkbox glyph and cell padding.
        btn.frame.size.width += 30
        return btn
    }

    func makeLink(_ title: String, action: Selector, color: NSColor = .systemBlue) -> NSButton {
        let btn = NSButton(title: title, target: nil, action: action)
        btn.isBordered = false
        btn.font = .systemFont(ofSize: 11)
        btn.contentTintColor = color
        btn.sizeToFit()
        return btn
    }

    func sep(_ y: inout CGFloat) {
        let s = NSBox(frame: NSRect(x: padH, y: y, width: W - padH * 2, height: 1))
        s.boxType = .separator
        view.addSubview(s)
        y += 8
    }

    func sectionHeader(_ text: String, at y: inout CGFloat) {
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: 10, weight: .semibold)
        l.textColor = .tertiaryLabelColor
        l.sizeToFit()
        l.frame.origin = CGPoint(x: padH, y: y)
        view.addSubview(l)
        y += 16
    }

    func label(_ text: String, at y: inout CGFloat) {
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: 11)
        l.textColor = .secondaryLabelColor
        l.sizeToFit()
        l.frame.origin = CGPoint(x: padH, y: y)
        view.addSubview(l)
        y += 16
    }
}

// ============================================================================
// MARK: - AppDelegate
// ============================================================================

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var popover = NSPopover()
    var popoverVC: GesturePopoverVC!
    var accessibilityTimer: Timer?

    func applicationDidFinishLaunching(_ note: Notification) {
        print("========================================")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        print("  MacGesture v\(version) — \(buildVariantName) build")
        print("========================================")

        loadPreferences()
        
        // Enable login item by default (macOS 13.0+)
        setupLoginItem()

        // Check accessibility (with prompt on first launch)
        let granted = checkAccessibilityWithPrompt()
        print(granted ? "✅ Accessibility: GRANTED" : "⚠️  Accessibility: NOT YET GRANTED")
        if !granted {
            let a = NSAlert()
            a.messageText = "Accessibility Permission Required"
            a.informativeText = "MacGesture needs Accessibility permission to detect trackpad gestures and simulate actions.\n\nIf you updated from an older build, macOS may ask you to toggle the permission OFF and ON once.\n\nSystem Settings → Privacy & Security → Accessibility"
            a.alertStyle = .warning
            a.addButton(withTitle: "Open System Settings")
            a.addButton(withTitle: "Continue")
            if a.runModal() == .alertFirstButtonReturn {
                openAccessibilitySettings()
            }
        }

        setupStatusBar()
        startMultitouchMonitoring()
        startScrollSuppression()

        // Periodic accessibility re-check (every 5s) — auto-restart monitoring when granted
        accessibilityTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { _ in
            refreshSystemNaturalScrolling()
            let nowGranted = isAccessibilityGranted()
            if nowGranted && registeredDevices.isEmpty {
                print("✅ Accessibility just granted — starting touch monitoring")
                startMultitouchMonitoring()
            }
            if nowGranted && scrollEventTap == nil {
                startScrollSuppression()
            }
        }

        print("")
        print("🚀 Running!")
        for fc in [3, 4, 5] {
            if let summary = sequenceSummary(for: fc) {
                print("   \(fc)-finger: \(summary)")
            } else {
                print("   \(fc)-finger: Disabled")
            }
        }
        for fc in [3, 4] {
            if let summary = swipeSummary(for: fc) {
                print("   \(fc)-finger swipe: \(summary)")
            } else {
                print("   \(fc)-finger swipe: Disabled")
            }
        }
        print("   Tap window:   \(Int(tapThreshold * 1000))ms")
        print("   Multi-tap:    \(Int(multiTapWindow * 1000))ms (3F/4F/5F)")
        print("   Max movement: \(String(format: "%.2f", maxMovement))")
        print("========================================")
    }

    // MARK: - Status Bar

    func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateIcon()

        popoverVC = GesturePopoverVC()
        popoverVC.appDelegate = self
        popover.contentViewController = popoverVC
        popover.behavior = .transient
        popover.animates = true

        if let button = statusItem.button {
            button.action = #selector(togglePopover)
            button.target = self
        }
    }

    func updateIcon() {
        statusItem.button?.image = createMenuBarIcon(enabled: isEnabled)
        if isEnabled {
            var active: [String] = []
            for fc in [3, 4, 5] {
                if let summary = sequenceSummary(for: fc) {
                    active.append("\(fc)F→\(summary)")
                }
            }
            for fc in [3, 4] {
                if let summary = swipeSummary(for: fc) {
                    active.append("\(fc)F↕→\(summary)")
                }
            }
            statusItem.button?.toolTip = active.isEmpty
                ? "MacGesture — No gestures configured"
                : "MacGesture — \(active.joined(separator: ", "))"
        } else {
            statusItem.button?.toolTip = "MacGesture — Disabled"
        }
    }

    // MARK: - Popover

    @objc func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            // Rebuild UI first, then assign a fresh VC so the popover
            // picks up the new preferredContentSize cleanly every time.
            refreshSystemNaturalScrolling()
            popoverVC = GesturePopoverVC()
            popoverVC.appDelegate = self
            popover.contentViewController = popoverVC
            popover.contentSize = popoverVC.preferredContentSize
            if let button = statusItem.button {
                popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
                // Activate the app so the popover's window becomes key,
                // which allows .transient behavior to dismiss on outside click.
                NSApp.activate(ignoringOtherApps: true)
                popover.contentViewController?.view.window?.makeKey()
            }
        }
    }

    // MARK: - Actions from Popover

    @objc func toggleEnabled(_ sender: NSButton) {
        isEnabled = (sender.state == .on)
        refreshScrollSuppressionConfig()
        updateIcon()
        savePreferences()
    }

    @objc func toggleScrollSuppression(_ sender: NSButton) {
        blockScrollDuringSwipe = (sender.state == .on)
        if blockScrollDuringSwipe {
            startScrollSuppression()
        }
        refreshScrollSuppressionConfig()
        savePreferences()
        print("🛡️ Scroll blocking during 3F/4F swipes → \(blockScrollDuringSwipe ? "ON" : "OFF")")
    }

    @objc func toggleOpenLinksInBackground(_ sender: NSButton) {
        openLinksInBackground = (sender.state == .on)
        savePreferences()
        print("🔗 Open links in background tab → \(openLinksInBackground ? "ON" : "OFF")")
    }

    @objc func toggleInvertMouseScrolling(_ sender: NSButton) {
        invertMouseScrolling = (sender.state == .on)
        refreshSystemNaturalScrolling()
        savePreferences()
        print("🖱️ Invert mouse scrolling → \(invertMouseScrolling ? "ON" : "OFF") (system natural: \(systemNaturalScrollingEnabled))")
    }

    @objc func toggleDebug(_ sender: NSButton) {
        debugMode = (sender.state == .on)
        if debugMode { print("🔍 Debug ON — tap the trackpad to see events") }
    }
    
    @objc func toggleLoginItem(_ sender: NSButton) {
        let enabled = (sender.state == .on)
        setLoginItem(enabled)
    }

    @objc func durationChanged(_ sender: NSPopUpButton) {
        guard let val = sender.selectedItem?.representedObject as? TimeInterval else { return }
        tapThreshold = val
        savePreferences()
        print("⏱️ Tap duration → \(Int(val * 1000))ms")
    }

    @objc func movementChanged(_ sender: NSPopUpButton) {
        guard let val = sender.selectedItem?.representedObject as? Float else { return }
        maxMovement = val
        savePreferences()
        print("📏 Movement tolerance → \(String(format: "%.1f", val * 100))mm")
    }

    @objc func multiTapWindowChanged(_ sender: NSPopUpButton) {
        guard let val = sender.selectedItem?.representedObject as? TimeInterval else { return }
        multiTapWindow = val
        savePreferences()
        print("⏱️ Multi-tap window → \(Int(val * 1000))ms")
    }

    @objc func doRestart() {
        popover.performClose(nil)
        restartMonitoring()
    }

    @objc func doQuit() {
        NSApplication.shared.terminate(nil)
    }
}

// ============================================================================
// MARK: - Entry Point
// ============================================================================

if CommandLine.arguments.contains("--selftest") {
    let multiTapOK = runMultiTapSequenceSelfTest()
    print("")
    let swipeOK = runSwipeSelfTest()
    print("")
    let linkOK = runLinkSelfTest()
    print("")
    let scrollOK = runMouseScrollInversionSelfTest()
    exit(multiTapOK && swipeOK && linkOK && scrollOK ? 0 : 1)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)

// Test helper: open the popover automatically after launch so the UI can be
// inspected without clicking the menu-bar icon.
if CommandLine.arguments.contains("--ui-preview") {
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
        delegate.togglePopover()
    }
}

app.run()
