import Foundation
import Observation
import PeeGridCore

public struct UndoBannerState: Identifiable, Equatable {
    public let id: UUID
    public let eventID: UUID
    public let timeLabel: String

    public init(eventID: UUID, timeLabel: String) {
        self.id = eventID
        self.eventID = eventID
        self.timeLabel = timeLabel
    }
}

public enum ManualSaveOutcome: Equatable {
    case saved
    case duplicate(GridEvent)
    case failed(String)
}

@MainActor
@Observable
public final class AppState {
    public static let undoDurationSeconds: Double = 8.0

    public let store: LocalPeeStore

    public private(set) var snapshot: GridSnapshot
    public private(set) var recentActiveEvents: [GridEvent] = []
    public private(set) var isSaving = false

    public var undoBanner: UndoBannerState?
    public var celebrationQueue: [AchievementCode] = []
    public var activeCelebration: AchievementCode?
    public var isManualSheetPresented = false
    public var statusNotice: String?
    public var errorMessage: String?

    @ObservationIgnored
    private var undoDismissTask: Task<Void, Never>?
    @ObservationIgnored
    private var noticeDismissTask: Task<Void, Never>?
    @ObservationIgnored
    private var pendingUndoStart: UndoBannerState?

    public init(store: LocalPeeStore) {
        self.store = store
        self.snapshot = GridEngine.compute(events: [])
    }

    public var lastActiveEvent: GridEvent? {
        recentActiveEvents.first
    }

    public func load() {
        do {
            let bundle = try store.loadSnapshotBundle()
            applyBundle(bundle)
            errorMessage = nil
            enqueuePendingCelebrations(bundle.pendingCelebrations)
            presentNextCelebrationIfReady()
        } catch {
            errorMessage = "Veriler yüklenemedi. Lütfen uygulamayı yeniden aç."
        }
    }

    public func tapIsedim(now: Date = Date(), timeZone: TimeZone = .current) {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        do {
            let result = try store.recordQuickTap(now: now, timeZone: timeZone)
            handleRecordResult(result, fromManualSheet: false)
        } catch {
            HapticFeedback.warning()
            errorMessage = localizedMessage(for: error)
        }
    }

    public func addManualLog(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        timeZone: TimeZone,
        selectedUTCOffsetSeconds: Int? = nil,
        now: Date = Date()
    ) -> ManualSaveOutcome {
        guard !isSaving else { return .failed("Kayıt zaten işleniyor.") }
        isSaving = true
        defer { isSaving = false }

        do {
            let result = try store.recordManual(
                year: year,
                month: month,
                day: day,
                hour: hour,
                minute: minute,
                timeZone: timeZone,
                selectedUTCOffsetSeconds: selectedUTCOffsetSeconds,
                now: now
            )
            switch result {
            case .recorded:
                handleRecordResult(result, fromManualSheet: true)
                return .saved
            case .duplicateUTCMinute(let existing):
                HapticFeedback.warning()
                return .duplicate(existing)
            }
        } catch {
            HapticFeedback.warning()
            return .failed(localizedMessage(for: error))
        }
    }

    public func manualSheetDidDismiss() {
        isManualSheetPresented = false
        presentNextCelebrationIfReady()
        startDeferredUndoTimerIfAccessible()
    }

    public func undoLatest() {
        guard let banner = undoBanner else { return }
        cancelUndoTimer()
        pendingUndoStart = nil
        undoBanner = nil

        do {
            let bundle = try store.softDelete(eventID: banner.eventID)
            applyBundle(bundle)
            HapticFeedback.lightImpact()
            showNotice("\(banner.timeLabel) geri alındı.")
        } catch {
            HapticFeedback.warning()
            errorMessage = "Kayıt geri alınamadı."
        }
    }

    public func deleteLog(id: UUID) {
        deleteLogs(ids: [id])
    }

    public func deleteLogs(ids: [UUID]) {
        guard !ids.isEmpty else { return }
        do {
            let bundle = try store.softDelete(eventIDs: ids)
            applyBundle(bundle)
            if let bannerID = undoBanner?.eventID, ids.contains(bannerID) {
                cancelUndoTimer()
                pendingUndoStart = nil
                undoBanner = nil
            }
            HapticFeedback.lightImpact()
        } catch {
            HapticFeedback.warning()
            errorMessage = "Kayıt silinemedi."
        }
    }

    public func dismissCelebration() {
        if let finished = activeCelebration {
            try? store.markCelebrationPresented(finished)
        }
        if !celebrationQueue.isEmpty {
            activeCelebration = celebrationQueue.removeFirst()
        } else {
            activeCelebration = nil
            startDeferredUndoTimerIfAccessible()
        }
    }

    public func dismissUndoBanner() {
        cancelUndoTimer()
        pendingUndoStart = nil
        undoBanner = nil
    }

    public func dismissError() {
        errorMessage = nil
    }

    public func clearNotice() {
        noticeDismissTask?.cancel()
        noticeDismissTask = nil
        statusNotice = nil
    }

    private func applyBundle(_ bundle: StoreSnapshotBundle) {
        snapshot = bundle.snapshot
        recentActiveEvents = bundle.activeEvents
    }

    private func handleRecordResult(_ result: RecordResult, fromManualSheet: Bool) {
        switch result {
        case .recorded(let event, let bundle):
            applyBundle(bundle)
            errorMessage = nil
            clearNotice()
            HapticFeedback.recordSuccess()

            let timeLabel = PeeGridFormatting.time(hour: event.localHour, minute: event.localMinute)
            let banner = UndoBannerState(eventID: event.id, timeLabel: timeLabel)
            undoBanner = banner
            cancelUndoTimer()

            enqueuePendingCelebrations(bundle.pendingCelebrations)
            if fromManualSheet {
                isManualSheetPresented = true
                pendingUndoStart = banner
            } else if presentNextCelebrationIfReady() {
                pendingUndoStart = banner
            } else {
                startUndoTimer(for: banner)
            }

        case .duplicateUTCMinute(let existing):
            let label = PeeGridFormatting.time(hour: existing.localHour, minute: existing.localMinute)
            HapticFeedback.warning()
            showNotice("\(label) dakikası zaten kayıtlı.")
        }
    }

    private func enqueuePendingCelebrations(_ codes: [AchievementCode]) {
        for code in codes {
            if activeCelebration != code && !celebrationQueue.contains(code) {
                celebrationQueue.append(code)
            }
        }
    }

    @discardableResult
    private func presentNextCelebrationIfReady() -> Bool {
        guard !isManualSheetPresented else { return false }
        if activeCelebration == nil, !celebrationQueue.isEmpty {
            activeCelebration = celebrationQueue.removeFirst()
        }
        return activeCelebration != nil
    }

    private func startDeferredUndoTimerIfAccessible() {
        guard !isManualSheetPresented, activeCelebration == nil else { return }
        if let banner = pendingUndoStart, undoBanner?.id == banner.id {
            pendingUndoStart = nil
            startUndoTimer(for: banner)
        }
    }

    private func startUndoTimer(for banner: UndoBannerState) {
        cancelUndoTimer()
        let bannerID = banner.id
        undoDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.undoDurationSeconds))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            if self.undoBanner?.id == bannerID {
                self.undoBanner = nil
            }
        }
    }

    private func cancelUndoTimer() {
        undoDismissTask?.cancel()
        undoDismissTask = nil
    }

    private func showNotice(_ message: String) {
        noticeDismissTask?.cancel()
        statusNotice = message
        noticeDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            if self.statusNotice == message {
                self.statusNotice = nil
            }
        }
    }

    private func localizedMessage(for error: Error) -> String {
        guard let storeError = error as? LocalPeeStoreError else {
            return "Kayıt kaydedilemedi. Lütfen tekrar dene."
        }
        switch storeError {
        case .timeResolution(.futureTimestamp), .validation(.futureTimestamp):
            return "Gelecek bir tarih veya saat seçilemez."
        case .timeResolution(.invalidCalendarDate):
            return "Geçersiz takvim tarihi."
        case .timeResolution(.nonexistentLocalTime):
            return "Yaz saati geçişinde bu saat yaşanmadı."
        case .timeResolution(.ambiguousLocalTime):
            return "Bu saat iki kez yaşandı. Lütfen UTC farkını seç."
        case .timeResolution(.invalidUTCOffsetSelection):
            return "Seçilen UTC farkı bu saatle eşleşmiyor."
        case .validation(.invalidLocalComponents):
            return "Saat bilgisi geçersiz."
        case .validation(.duplicateEventID):
            return "Bu kayıt kimliği zaten kullanılmış."
        case .validation(.duplicateUTCMinute):
            return "Aynı dakika içinde ikinci kayıt eklenemez."
        case .logNotFound:
            return "Kayıt bulunamadı."
        case .foreignOwner:
            return "Bu kayıt farklı bir kullanıcıya ait."
        }
    }
}
