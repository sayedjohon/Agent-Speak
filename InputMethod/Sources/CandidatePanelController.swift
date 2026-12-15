import AppKit
import SwiftUI

/// Observable model driving the floating SwiftUI candidate HUD.
@MainActor
final class CandidatePanelModel: ObservableObject {
    @Published var state: InputCompositionState = .empty
    @Published var languageBadge: String = "অ"
    @Published var showPhoneticPreview: Bool = true
    @Published var fontSize: CGFloat = 15.0
    @Published var isLockedPosition: Bool = false

    var onSelectCandidate: ((Int) -> Void)?
}

/// Non-activating floating candidate HUD panel styled to match macOS Sonoma/Sequoia
/// vibrancy and Agent Speak's native HUD aesthetic.
@MainActor
final class CandidatePanelController {
    static let shared = CandidatePanelController()

    private let panel: NSPanel
    private let model = CandidatePanelModel()
    private let hostingView: NSHostingView<CandidatePanelView>
    private var activeOwnerID: ObjectIdentifier?
    private var isProgrammaticMove: Bool = false
    private var currentPositionMode: CandidatePositionMode = .followCursor
    private var currentWordOrigin: NSPoint?
    private var moveObserver: NSObjectProtocol?

    var isVisible: Bool {
        panel.isVisible
    }

    private init() {
        hostingView = NSHostingView(rootView: CandidatePanelView(model: model))
        hostingView.sizingOptions = [.intrinsicContentSize]

        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 140),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Float above NSMenu and Spotlight search bars on macOS 14+
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 3)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = hostingView

        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handlePanelMoved()
            }
        }
    }

    private func handlePanelMoved() {
        guard !isProgrammaticMove, currentPositionMode == .lockedPosition else { return }
        let origin = panel.frame.origin
        var cfg = InputMethodIPC.loadConfig()
        cfg.lockedPanelX = Double(origin.x)
        cfg.lockedPanelY = Double(origin.y)
        _ = InputMethodIPC.saveConfig(cfg, notify: true)
    }

    func update(
        ownerID: ObjectIdentifier,
        state: InputCompositionState,
        language: InputLanguageID,
        config: InputMethodConfig,
        caretRect: NSRect,
        onSelect: @escaping (Int) -> Void
    ) {
        guard !state.isEmpty, config.showCandidateWindow else {
            hide(for: ownerID)
            return
        }

        if config.avroTypingMode == .purePhonetic && !config.showPhoneticPreview {
            hide(for: ownerID)
            return
        }

        activeOwnerID = ownerID
        currentPositionMode = config.candidatePositionMode
        panel.isMovableByWindowBackground = (config.candidatePositionMode == .lockedPosition)
        model.state = state
        model.languageBadge = language.shortBadge
        model.showPhoneticPreview = config.showPhoneticPreview
        model.fontSize = CGFloat(config.candidateFontSize)
        model.isLockedPosition = (config.candidatePositionMode == .lockedPosition)
        model.onSelectCandidate = onSelect

        hostingView.invalidateIntrinsicContentSize()
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let width = max(168, min(340, fittingSize.width))
        let height = max(44, min(320, fittingSize.height))
        let panelSize = NSSize(width: width, height: height)

        let origin: NSPoint
        if config.candidatePositionMode == .lockedPosition,
           let lx = config.lockedPanelX,
           let ly = config.lockedPanelY {
            origin = clampedLockedOrigin(for: panelSize, desired: NSPoint(x: lx, y: ly))
        } else if panel.isVisible, let anchored = currentWordOrigin {
            // Keep the popup anchored in place for the entire word; never chase the mouse mid-word
            origin = clampedLockedOrigin(for: panelSize, desired: anchored)
        } else {
            let initial = clampedOrigin(for: panelSize, near: caretRect)
            currentWordOrigin = initial
            origin = initial
        }

        isProgrammaticMove = true
        if panel.frame.size != panelSize || panel.frame.origin != origin {
            panel.setFrame(NSRect(origin: origin, size: panelSize), display: true)
        }
        isProgrammaticMove = false

        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    /// Hides the panel only if `ownerID` matches the current owner (or if `ownerID == nil` on app shutdown).
    func hide(for ownerID: ObjectIdentifier? = nil) {
        if let ownerID = ownerID, let current = activeOwnerID, ownerID != current {
            return
        }
        activeOwnerID = nil
        currentWordOrigin = nil
        if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    private func clampedOrigin(for size: NSSize, near caretRect: NSRect) -> NSPoint {
        // Close 1 o'clock / 11 o'clock placement above the active text cursor
        let verticalGap: CGFloat = 8.0
        let horizontalGap: CGFloat = 6.0
        let screen = NSScreen.screens.first { $0.frame.contains(caretRect.origin) } ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        // Default to 10–11 o'clock (above & to the left of the active cursor)
        var x = caretRect.minX - size.width + 12.0
        var y = caretRect.maxY + verticalGap

        // If too close to the top of the screen, flip cleanly below the caret
        if y + size.height > visibleFrame.maxY - 8 {
            y = caretRect.minY - size.height - verticalGap
        }
        if y < visibleFrame.minY + 8 {
            y = visibleFrame.minY + 8
        }

        // If too close to the left edge, flip to 1 o'clock (above & right of the caret)
        if x < visibleFrame.minX + 8 {
            x = caretRect.minX + horizontalGap
        }
        if x + size.width > visibleFrame.maxX - 8 {
            x = visibleFrame.maxX - size.width - 8
        }
        if x < visibleFrame.minX + 8 {
            x = visibleFrame.minX + 8
        }

        return NSPoint(x: x, y: y)
    }

    private func clampedLockedOrigin(for size: NSSize, desired: NSPoint) -> NSPoint {
        let screen = NSScreen.screens.first { $0.frame.contains(desired) } ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = min(max(desired.x, visibleFrame.minX + 8), visibleFrame.maxX - size.width - 8)
        let y = min(max(desired.y, visibleFrame.minY + 8), visibleFrame.maxY - size.height - 8)
        return NSPoint(x: x, y: y)
    }
}

// MARK: - SwiftUI Candidate HUD View

private struct CandidatePanelView: View {
    @ObservedObject var model: CandidatePanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.showPhoneticPreview {
                HStack(spacing: 6) {
                    Text(model.languageBadge)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 4))

                    Text(model.state.rawBuffer)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if model.isLockedPosition {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 6)

                Divider()
                    .opacity(0.35)
            }

            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(model.state.candidates.enumerated()), id: \.element.id) { index, item in
                    CandidateRowView(
                        index: index,
                        item: item,
                        isSelected: index == model.state.selectedIndex,
                        fontSize: model.fontSize
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.onSelectCandidate?(index)
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 6)
            .padding(.top, model.showPhoneticPreview ? 2 : 6)
        }
        .frame(minWidth: 168)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
    }
}

private struct CandidateRowView: View {
    let index: Int
    let item: CandidateItem
    let isSelected: Bool
    let fontSize: CGFloat

    var body: some View {
        HStack(spacing: 8) {
            Text("\(index + 1)")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                .frame(width: 14, alignment: .trailing)

            MarqueeCandidateText(
                text: item.text,
                fontSize: fontSize,
                isSelected: isSelected
            )

            Spacer(minLength: 6)

            if let annotation = item.annotation {
                Text(annotation)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(
                        (isSelected ? Color.white.opacity(0.18) : Color.primary.opacity(0.07)),
                        in: Capsule()
                    )
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.accentColor : Color.clear)
        )
    }
}

private struct MarqueeCandidateText: View {
    let text: String
    let fontSize: CGFloat
    let isSelected: Bool

    private var measuredTextWidth: CGFloat {
        let weight: NSFont.Weight = isSelected ? .medium : .regular
        let font = NSFont.systemFont(ofSize: fontSize, weight: weight)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    var body: some View {
        let baseFont = Font.system(size: fontSize, weight: isSelected ? .medium : .regular)
        let color: Color = isSelected ? .white : .primary
        let textW = measuredTextWidth

        GeometryReader { geo in
            let overflow = max(0, textW - geo.size.width)
            if isSelected && overflow > 4 {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                    let offset = marqueeOffset(at: timeline.date, overflow: overflow)
                    Text(text)
                        .font(baseFont)
                        .foregroundStyle(color)
                        .fixedSize(horizontal: true, vertical: false)
                        .offset(x: offset)
                }
            } else {
                Text(text)
                    .font(baseFont)
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: ceil(fontSize * 1.45))
        .clipped()
    }

    private func marqueeOffset(at date: Date, overflow: CGFloat) -> CGFloat {
        let distance = overflow + 12
        let speed: CGFloat = 42.0 // comfortable human reading pace (pts/sec)
        let leadPause: Double = 1.0
        let tailPause: Double = 1.0
        let scrollDuration = Double(distance / speed)
        let cycle = leadPause + scrollDuration + tailPause
        guard cycle > 0 else { return 0 }

        let elapsed = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle)
        if elapsed < leadPause {
            return 0
        } else if elapsed < leadPause + scrollDuration {
            let progress = CGFloat((elapsed - leadPause) / scrollDuration)
            return -distance * progress
        } else {
            return -distance
        }
    }
}
