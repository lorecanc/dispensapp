import SwiftUI
import UIKit

@Observable
@MainActor
final class ScanAcquiredController {
    struct Pill: Identifiable {
        let id = UUID()
        let barcode: String
    }

    private(set) var pill: Pill?
    /// Same throttle as ScanSessionStore.cooldown: one announcement per enqueue.
    var announcementCooldown: TimeInterval = 1.5
    /// Time the pill stays fully visible before the 600ms fade-out.
    var visibleDuration: TimeInterval = 0.9

    private var dismissTask: Task<Void, Never>?
    private var lastAnnouncement = Date.distantPast

    // Immediate (<300ms) feedback: haptic + show, no awaits before them.
    // Empty input is ignored so T5 can call it straight from a valid enqueue.
    @discardableResult
    func show(barcode: String?) -> Bool {
        guard let code = barcode?.trimmingCharacters(in: .whitespacesAndNewlines),
              !code.isEmpty
        else { return false }
        dismissTask?.cancel()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        announce(code)
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        withAnimation(reduceMotion ? .linear(duration: 0.2) : .spring(duration: 0.35, bounce: 0.4)) {
            pill = Pill(barcode: code)
        }
        dismissTask = Task { @MainActor [visibleDuration] in
            try? await Task.sleep(for: .seconds(visibleDuration))
            guard !Task.isCancelled else { return }
            self.dismiss()
        }
        return true
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        withAnimation(reduceMotion ? .linear(duration: 0.2) : .easeOut(duration: 0.6)) {
            pill = nil
        }
    }

    // Single announcement per enqueue, throttled like the scan cooldown.
    private func announce(_ code: String) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        let now = Date()
        guard now.timeIntervalSince(lastAnnouncement) >= announcementCooldown else { return }
        lastAnnouncement = now
        UIAccessibility.post(notification: .announcement, argument: "Codice acquisito \(code)")
    }
}

struct ScanAcquiredOverlay: View {
    let barcode: String

    var body: some View {
        Label(barcode, systemImage: "checkmark.circle.fill")
            .font(.subheadline.monospacedDigit().weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color(red: 0.075, green: 0.25, blue: 0.20), in: Capsule())
            .transition(.opacity)
            .accessibilityLabel("Codice acquisito \(barcode)")
    }
}
