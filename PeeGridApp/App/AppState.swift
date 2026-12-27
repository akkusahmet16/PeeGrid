import Foundation
import Observation
import PeeGridCore
import PeeGridSync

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

public enum SignOutAttemptOutcome: Equatable {
    case signedOut
    case blockedByPendingSync(count: Int)
    case failed(String)
}

@MainActor
@Observable
public final class AppState {
    public static let undoDurationSeconds: Double = 8.0

    public let store: LocalPeeStore
    public let backend: (any PeeGridBackendClient)?
    public let anonymousUserID: UUID

    public private(set) var snapshot: GridSnapshot
    public private(set) var recentActiveEvents: [GridEvent] = []
    public private(set) var syncStatuses: [UUID: LogSyncStatus] = [:]
    public private(set) var pendingOutboxCount = 0
    public private(set) var pendingDeleteCount = 0
    public private(set) var isSaving = false
    public private(set) var isSyncing = false
    public private(set) var isSigningOut = false
    public private(set) var isAuthBusy = false
    public private(set) var isSocialBusy = false

    // Auth & social state (in-memory only for named shared-grid details)
    public private(set) var authSession: AuthSession?
    public private(set) var friendships: [FriendshipRecord] = []
    public private(set) var sharedGrids: [SharedGridSummary] = []
    public private(set) var pendingInvites: [GridInviteRecord] = []
    public private(set) var pendingOwnershipTransfers: [OwnershipTransferRecord] = []
    public private(set) var activeSharedGridDetails: [UUID: SharedGridDetail] = [:]
    /// Account-scoped enabled membership UUIDs persisted for offline cold starts (no named group data on disk).
    public private(set) var cachedEnabledMembershipIDs: Set<UUID> = []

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
    @ObservationIgnored
    private var sessionGeneration: Int = 0
    @ObservationIgnored
    private var socialRefreshGeneration: Int = 0
    @ObservationIgnored
    private var syncNeedsRescan = false
    @ObservationIgnored
    private let defaults: UserDefaults

    public init(
        store: LocalPeeStore,
        backend: (any PeeGridBackendClient)? = nil,
        anonymousUserID: UUID? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.store = store
        self.backend = backend
        self.anonymousUserID = anonymousUserID ?? store.localUserID
        self.defaults = defaults
        self.snapshot = GridEngine.compute(events: [])
    }

    public var isSupabaseConfigured: Bool {
        backend != nil
    }

    public var isSignedIn: Bool {
        authSession != nil
    }

    public var lastActiveEvent: GridEvent? {
        recentActiveEvents.first
    }

    public var activeSharingGrids: [SharedGridSummary] {
        sharedGrids.filter(\.isSharingEnabled)
    }

    public var targetSummaryLabel: String {
        guard isSignedIn else { return "Kişisel" }
        let sharedCount = sharedGrids.isEmpty ? cachedEnabledMembershipIDs.count : activeSharingGrids.count
        return sharedCount > 0 ? "Kişisel + \(sharedCount) tablo" : "Kişisel"
    }

    private var currentTargetMembershipIDs: [UUID] {
        guard isSignedIn else { return [] }
        if !sharedGrids.isEmpty {
            return activeSharingGrids.map(\.myMembershipID)
        }
        return Array(cachedEnabledMembershipIDs)
    }

    private func enabledMembershipsDefaultsKey(for userID: UUID) -> String {
        "peegrid.enabledMemberships.\(userID.uuidString)"
    }

    private func loadCachedEnabledMemberships(for userID: UUID) {
        let raw = defaults.stringArray(forKey: enabledMembershipsDefaultsKey(for: userID)) ?? []
        cachedEnabledMembershipIDs = Set(raw.compactMap(UUID.init(uuidString:)))
    }

    private func saveCachedEnabledMemberships(for userID: UUID, from grids: [SharedGridSummary]) {
        let ids = Set(grids.filter(\.isSharingEnabled).map(\.myMembershipID))
        cachedEnabledMembershipIDs = ids
        defaults.set(ids.map(\.uuidString), forKey: enabledMembershipsDefaultsKey(for: userID))
    }

    private func clearCachedEnabledMemberships(for userID: UUID) {
        cachedEnabledMembershipIDs = []
        defaults.removeObject(forKey: enabledMembershipsDefaultsKey(for: userID))
    }

    public var anonymousLogCount: Int {
        (try? store.countActiveEvents(for: anonymousUserID)) ?? 0
    }

    public func syncStatus(for eventID: UUID) -> LogSyncStatus {
        syncStatuses[eventID] ?? .localOnly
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

    public func resolveInitialOwnerAndLoad() async {
        let gen = sessionGeneration
        if let backend, let session = await backend.currentSession(), gen == sessionGeneration {
            authSession = session
            store.switchActiveOwner(to: session.userID)
            loadCachedEnabledMemberships(for: session.userID)
        }
        load()
    }

    public func refreshAfterLaunch() async {
        guard isSignedIn else { return }
        await syncOutbox()
        await syncPersonalStateFromServer()
        await refreshSocialState()
    }

    public func syncPersonalStateFromServer() async {
        guard let backend, isSignedIn, !isSigningOut else { return }
        let gen = sessionGeneration
        do {
            let remote = try await backend.fetchMyPersonalState()
            guard gen == sessionGeneration, !isSigningOut else { return }
            let bundle = try store.mergeRemotePersonalState(remote)
            applyBundle(bundle)
        } catch {
            // Silently skip offline pulls; local personal state stays intact.
        }
    }

    public func restoreSessionAndRefresh() async {
        await resolveInitialOwnerAndLoad()
        await refreshAfterLaunch()
    }

    // MARK: - Auth

    public func signUp(
        email: String,
        password: String,
        username: String,
        migrateLocalLogs: Bool
    ) async -> Result<Void, BackendError> {
        guard let backend else {
            return .failure(.serverError("Supabase bağlantısı henüz yapılandırılmadı."))
        }
        guard !isAuthBusy else {
            return .failure(.conflict("İşlem zaten devam ediyor."))
        }
        isAuthBusy = true
        defer { isAuthBusy = false }

        do {
            let session = try await backend.signUp(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password,
                username: username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            )
            try applyAuthenticatedSession(session, migrateLocalLogs: migrateLocalLogs)
            if migrateLocalLogs {
                await syncOutbox()
            }
            await syncPersonalStateFromServer()
            await refreshSocialState()
            return .success(())
        } catch let error as BackendError {
            return .failure(error)
        } catch {
            return .failure(.serverError(error.localizedDescription))
        }
    }

    public func verifySignUpOTP(
        email: String,
        code: String,
        username: String,
        migrateLocalLogs: Bool
    ) async -> Result<Void, BackendError> {
        guard let backend else {
            return .failure(.serverError("Supabase bağlantısı henüz yapılandırılmadı."))
        }
        guard !isAuthBusy else {
            return .failure(.conflict("İşlem zaten devam ediyor."))
        }
        isAuthBusy = true
        defer { isAuthBusy = false }

        do {
            let session = try await backend.verifySignUpOTP(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                code: code.trimmingCharacters(in: .whitespacesAndNewlines),
                username: username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            )
            try applyAuthenticatedSession(session, migrateLocalLogs: migrateLocalLogs)
            if migrateLocalLogs {
                await syncOutbox()
            }
            await syncPersonalStateFromServer()
            await refreshSocialState()
            return .success(())
        } catch let error as BackendError {
            return .failure(error)
        } catch {
            return .failure(.serverError(error.localizedDescription))
        }
    }

    public func resendSignUpOTP(email: String) async -> Result<Void, BackendError> {
        guard let backend else {
            return .failure(.serverError("Supabase bağlantısı henüz yapılandırılmadı."))
        }
        guard !isAuthBusy else {
            return .failure(.conflict("İşlem zaten devam ediyor."))
        }
        isAuthBusy = true
        defer { isAuthBusy = false }

        do {
            try await backend.resendSignUpOTP(email: email.trimmingCharacters(in: .whitespacesAndNewlines))
            return .success(())
        } catch let error as BackendError {
            return .failure(error)
        } catch {
            return .failure(.serverError(error.localizedDescription))
        }
    }

    public func signIn(
        email: String,
        password: String,
        migrateLocalLogs: Bool
    ) async -> Result<Void, BackendError> {
        guard let backend else {
            return .failure(.serverError("Supabase bağlantısı henüz yapılandırılmadı."))
        }
        guard !isAuthBusy else {
            return .failure(.conflict("İşlem zaten devam ediyor."))
        }
        isAuthBusy = true
        defer { isAuthBusy = false }

        do {
            let session = try await backend.signIn(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password
            )
            try applyAuthenticatedSession(session, migrateLocalLogs: migrateLocalLogs)
            await syncOutbox()
            await syncPersonalStateFromServer()
            await refreshSocialState()
            return .success(())
        } catch let error as BackendError {
            return .failure(error)
        } catch {
            return .failure(.serverError(error.localizedDescription))
        }
    }

    public func updateUsername(_ username: String) async -> Result<UserProfile, BackendError> {
        guard let backend, var session = authSession else {
            return .failure(.unauthenticated)
        }
        do {
            let profile = try await backend.updateUsername(username)
            session.username = profile.username
            authSession = session
            showNotice("Kullanıcı adın güncellendi: @\(profile.username)")
            return .success(profile)
        } catch let error as BackendError {
            return .failure(error)
        } catch {
            return .failure(.serverError(error.localizedDescription))
        }
    }

    public func signOut(discardPending: Bool = false) async -> SignOutAttemptOutcome {
        guard let currentUserID = authSession?.userID else {
            return .signedOut
        }
        guard !isSigningOut else {
            return .failed("Çıkış işlemi zaten devam ediyor.")
        }

        // Lock mutations BEFORE checking pending jobs to prevent races during async signOut.
        isSigningOut = true
        defer { isSigningOut = false }

        // Fail closed if pending count cannot be verified.
        let pending: Int
        do {
            pending = try store.pendingOutboxCount()
        } catch {
            return .failed("Bekleyen kayıt sayısı doğrulanamadı. Çıkış iptal edildi.")
        }
        if pending > 0 && !discardPending {
            return .blockedByPendingSync(count: pending)
        }

        do {
            sessionGeneration += 1
            if let backend {
                try? await backend.signOut()
            }
            try store.clearUserData(for: currentUserID)
            clearCachedEnabledMemberships(for: currentUserID)
            clearInMemorySocialState()
            authSession = nil
            store.switchActiveOwner(to: anonymousUserID)
            load()
            cancelUndoTimer()
            undoBanner = nil
            pendingUndoStart = nil
            showNotice("Çıkış yapıldı.")
            return .signedOut
        } catch {
            return .failed("Çıkış sırasında yerel veriler temizlenemedi.")
        }
    }

    public func deleteMyAccount() async -> Result<Void, BackendError> {
        guard let backend, let currentUserID = authSession?.userID else {
            return .failure(.unauthenticated)
        }
        isAuthBusy = true
        isSigningOut = true
        defer {
            isAuthBusy = false
            isSigningOut = false
        }

        do {
            try await backend.deleteMyAccount()
            sessionGeneration += 1
            try? await backend.signOut()
            try store.clearUserData(for: currentUserID)
            clearCachedEnabledMemberships(for: currentUserID)
            clearInMemorySocialState()
            authSession = nil
            store.switchActiveOwner(to: anonymousUserID)
            load()
            showNotice("Hesap verilerin silindi.")
            return .success(())
        } catch let error as BackendError {
            return .failure(error)
        } catch {
            return .failure(.serverError(error.localizedDescription))
        }
    }

    // MARK: - Logging

    public func tapIsedim(now: Date = Date(), timeZone: TimeZone = .current) {
        guard !isSaving, !isSigningOut else { return }
        isSaving = true
        defer { isSaving = false }

        let shouldSync = isSignedIn
        let targetMembershipIDs = currentTargetMembershipIDs

        do {
            let result = try store.recordQuickTap(
                now: now,
                timeZone: timeZone,
                enqueueSync: shouldSync,
                targetMembershipIDs: targetMembershipIDs
            )
            handleRecordResult(result, fromManualSheet: false, targetCount: targetMembershipIDs.count)
            if shouldSync, case .recorded = result {
                Task { [weak self] in
                    await self?.syncOutbox()
                }
            }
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
        guard !isSaving, !isSigningOut else { return .failed("Kayıt şu an işlenemiyor.") }
        isSaving = true
        defer { isSaving = false }

        let shouldSync = isSignedIn
        let targetMembershipIDs = currentTargetMembershipIDs

        do {
            let result = try store.recordManual(
                year: year,
                month: month,
                day: day,
                hour: hour,
                minute: minute,
                timeZone: timeZone,
                selectedUTCOffsetSeconds: selectedUTCOffsetSeconds,
                now: now,
                enqueueSync: shouldSync,
                targetMembershipIDs: targetMembershipIDs
            )
            switch result {
            case .recorded:
                handleRecordResult(result, fromManualSheet: true, targetCount: targetMembershipIDs.count)
                if shouldSync {
                    Task { [weak self] in
                        await self?.syncOutbox()
                    }
                }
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
            if isSignedIn {
                Task { [weak self] in
                    await self?.syncOutbox()
                }
            }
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
            if isSignedIn {
                Task { [weak self] in
                    await self?.syncOutbox()
                }
            }
        } catch {
            HapticFeedback.warning()
            errorMessage = "Kayıt silinemedi."
        }
    }

    // MARK: - Sync Outbox

    public func syncOutbox() async {
        guard let backend, isSignedIn, !isSigningOut else { return }
        if isSyncing {
            syncNeedsRescan = true
            return
        }
        isSyncing = true
        defer {
            isSyncing = false
            syncNeedsRescan = false
        }

        let gen = sessionGeneration
        var newlyOpenedGridIDs: Set<UUID> = []
        var waitingSharedMembershipIDs: Set<UUID> = []
        var hadNetworkFailure = false

        repeat {
            syncNeedsRescan = false
            let jobs: [PendingOutboxJob]
            do {
                jobs = try store.pendingOutboxJobs()
            } catch {
                break
            }
            guard !jobs.isEmpty else { break }

            for job in jobs {
                guard gen == sessionGeneration, !isSigningOut else { return }
                do {
                    switch job.action {
                    case .upload:
                        guard let event = try store.fetchEvent(id: job.eventID), !event.isDeleted else {
                            try store.markOutboxJobCompleted(jobID: job.id, eventID: job.eventID, newLogStatus: .localOnly)
                            continue
                        }
                        try store.markOutboxUploadStarted(jobID: job.id)
                        let result = try await backend.submitLog(event, targetMembershipIDs: job.targetMembershipIDs)
                        guard gen == sessionGeneration else { return }

                        if result.personalRecorded {
                            try store.markOutboxJobCompleted(jobID: job.id, eventID: job.eventID, newLogStatus: .synced)
                            for outcome in result.targetOutcomes where outcome.status == .shared && outcome.openedNewWeeklyCell {
                                newlyOpenedGridIDs.insert(outcome.gridID)
                            }
                        } else if result.duplicateOfExistingLogID != nil {
                            // Server already holds another active record for this UTC minute.
                            // Drop rejected duplicate upload job cleanly instead of marking nonexistent UUID as synced.
                            try store.markOutboxJobCompleted(jobID: job.id, eventID: job.eventID, newLogStatus: .localOnly)
                        }

                    case .delete:
                        try await backend.deleteLog(logID: job.eventID)
                        guard gen == sessionGeneration else { return }
                        try store.markOutboxJobCompleted(jobID: job.id, eventID: job.eventID, newLogStatus: .synced)
                    }
                } catch let error as BackendError {
                    guard gen == sessionGeneration else { return }
                    try? store.markOutboxJobFailed(jobID: job.id, errorMessage: localizedBackendError(error))
                    if case .networkUnavailable = error {
                        hadNetworkFailure = true
                        waitingSharedMembershipIDs.formUnion(job.targetMembershipIDs)
                        // Stop draining to preserve strict ordering between dependent deletes and uploads.
                        break
                    }
                    if case .unauthenticated = error {
                        return
                    }
                    // Stop on conflict/server error so later dependent jobs cannot overtake this one.
                    break
                } catch {
                    guard gen == sessionGeneration else { return }
                    hadNetworkFailure = true
                    waitingSharedMembershipIDs.formUnion(job.targetMembershipIDs)
                    try? store.markOutboxJobFailed(jobID: job.id, errorMessage: error.localizedDescription)
                    break
                }
            }
        } while syncNeedsRescan && !hadNetworkFailure && gen == sessionGeneration && !isSigningOut

        guard gen == sessionGeneration else { return }
        if let bundle = try? store.loadSnapshotBundle() {
            applyBundle(bundle)
        }

        if hadNetworkFailure {
            if !waitingSharedMembershipIDs.isEmpty {
                showNotice("Telefona kaydedildi. \(waitingSharedMembershipIDs.count) tablo bağlantı bekliyor.")
            } else {
                showNotice("Telefona kaydedildi. Bağlantı bekliyor.")
            }
        } else if !newlyOpenedGridIDs.isEmpty {
            showNotice("\(newlyOpenedGridIDs.count) tabloda yeni dakika")
        }

        if !sharedGrids.isEmpty && !hadNetworkFailure {
            await refreshSharedGrids()
        }
    }

    // MARK: - Social

    public func refreshSocialState() async {
        guard let backend, isSignedIn, !isSigningOut else { return }
        let gen = sessionGeneration
        socialRefreshGeneration += 1
        let refreshGen = socialRefreshGeneration
        isSocialBusy = true
        defer {
            if gen == sessionGeneration && refreshGen == socialRefreshGeneration {
                isSocialBusy = false
            }
        }

        do {
            async let fetchedFriends = backend.listFriendships()
            async let fetchedGrids = backend.listMyGrids()
            async let fetchedInvites = backend.listMyInvites()
            async let fetchedTransfers: [OwnershipTransferRecord]? = try? backend.listMyOwnershipTransfers()
            let (friends, grids, invites, transfers) = try await (fetchedFriends, fetchedGrids, fetchedInvites, fetchedTransfers)
            guard gen == sessionGeneration && refreshGen == socialRefreshGeneration else { return }
            friendships = friends
            sharedGrids = grids
            pendingInvites = invites
            if let transfers {
                pendingOwnershipTransfers = transfers
            }
            if let userID = authSession?.userID {
                saveCachedEnabledMemberships(for: userID, from: grids)
            }
        } catch let error as BackendError {
            guard gen == sessionGeneration && refreshGen == socialRefreshGeneration else { return }
            if case .networkUnavailable = error {
                return
            }
            errorMessage = localizedBackendError(error)
        } catch {
            guard gen == sessionGeneration && refreshGen == socialRefreshGeneration else { return }
            errorMessage = "Ortak veriler yenilenemedi."
        }
    }

    public func refreshSharedGrids() async {
        guard let backend, isSignedIn, !isSigningOut else { return }
        let gen = sessionGeneration
        if let updated = try? await backend.listMyGrids(), gen == sessionGeneration {
            sharedGrids = updated
            if let userID = authSession?.userID {
                saveCachedEnabledMemberships(for: userID, from: updated)
            }
        }
    }

    public func loadSharedGridDetail(gridID: UUID) async -> SharedGridDetail? {
        guard let backend, isSignedIn, !isSigningOut else { return nil }
        let gen = sessionGeneration
        do {
            let detail = try await backend.getGridDetail(gridID: gridID)
            guard gen == sessionGeneration else { return nil }
            activeSharedGridDetails[gridID] = detail
            return detail
        } catch let error as BackendError {
            guard gen == sessionGeneration else { return nil }
            errorMessage = localizedBackendError(error)
            return nil
        } catch {
            guard gen == sessionGeneration else { return nil }
            errorMessage = "Tablo ayrıntısı alınamadı."
            return nil
        }
    }

    public func loadMinuteBreakdown(gridID: UUID, weeklyIndex: Int) async -> GridMinuteBreakdown? {
        guard let backend, isSignedIn else { return nil }
        do {
            return try await backend.getGridMinuteBreakdown(gridID: gridID, weeklyIndex: weeklyIndex)
        } catch let error as BackendError {
            errorMessage = localizedBackendError(error)
            return nil
        } catch {
            return nil
        }
    }

    public func sendFriendRequest(username: String) async -> Result<Void, BackendError> {
        guard let backend, isSignedIn else { return .failure(.unauthenticated) }
        do {
            _ = try await backend.sendFriendRequest(username: username.lowercased())
            await refreshSocialState()
            showNotice("Arkadaşlık isteği gönderildi.")
            return .success(())
        } catch let error as BackendError {
            return .failure(error)
        } catch {
            return .failure(.serverError(error.localizedDescription))
        }
    }

    public func respondFriendRequest(friendshipID: UUID, accept: Bool) async {
        guard let backend, isSignedIn else { return }
        do {
            try await backend.respondFriendRequest(friendshipID: friendshipID, accept: accept)
            await refreshSocialState()
        } catch let error as BackendError {
            errorMessage = localizedBackendError(error)
        } catch {
            errorMessage = "İstek yanıtlanamadı."
        }
    }

    public func removeFriend(friendshipID: UUID) async {
        guard let backend, isSignedIn else { return }
        do {
            try await backend.removeFriend(friendshipID: friendshipID)
            await refreshSocialState()
        } catch let error as BackendError {
            errorMessage = localizedBackendError(error)
        } catch {
            errorMessage = "Arkadaşlıktan çıkarılamadı."
        }
    }

    public func blockUser(userID: UUID) async {
        guard let backend, isSignedIn else { return }
        do {
            try await backend.blockUser(userID: userID)
            await refreshSocialState()
        } catch let error as BackendError {
            errorMessage = localizedBackendError(error)
        } catch {
            errorMessage = "Kullanıcı engellenemedi."
        }
    }

    public func unblockUser(userID: UUID) async {
        guard let backend, isSignedIn else { return }
        do {
            try await backend.unblockUser(userID: userID)
            await refreshSocialState()
        } catch let error as BackendError {
            errorMessage = localizedBackendError(error)
        } catch {
            errorMessage = "Engel kaldırılamadı."
        }
    }

    public func createGrid(name: String, inviteeIDs: [UUID]) async -> Result<SharedGridSummary, BackendError> {
        guard let backend, isSignedIn else { return .failure(.unauthenticated) }
        do {
            let summary = try await backend.createGrid(name: name, inviteeIDs: inviteeIDs)
            await refreshSocialState()
            return .success(summary)
        } catch let error as BackendError {
            return .failure(error)
        } catch {
            return .failure(.serverError(error.localizedDescription))
        }
    }

    public func inviteFriend(gridID: UUID, inviteeID: UUID) async -> Result<Void, BackendError> {
        guard let backend, isSignedIn else { return .failure(.unauthenticated) }
        do {
            _ = try await backend.inviteFriend(gridID: gridID, inviteeID: inviteeID)
            showNotice("Davet gönderildi.")
            return .success(())
        } catch let error as BackendError {
            return .failure(error)
        } catch {
            return .failure(.serverError(error.localizedDescription))
        }
    }

    public func respondInvite(inviteID: UUID, accept: Bool) async {
        guard let backend, isSignedIn else { return }
        do {
            _ = try await backend.respondInvite(inviteID: inviteID, accept: accept)
            await refreshSocialState()
            showNotice(accept ? "Tabloya katıldın." : "Davet reddedildi.")
        } catch let error as BackendError {
            errorMessage = localizedBackendError(error)
        } catch {
            errorMessage = "Davet yanıtlanamadı."
        }
    }

    @discardableResult
    public func setSharingEnabled(membershipID: UUID, enabled: Bool) async -> Bool {
        guard let backend, isSignedIn, !isSigningOut else { return false }
        let gen = sessionGeneration
        do {
            try await backend.setSharingEnabled(membershipID: membershipID, enabled: enabled)
            guard gen == sessionGeneration else { return false }
            await refreshSharedGrids()
            return true
        } catch let error as BackendError {
            guard gen == sessionGeneration else { return false }
            errorMessage = localizedBackendError(error)
            return false
        } catch {
            guard gen == sessionGeneration else { return false }
            errorMessage = "Paylaşım ayarı güncellenemedi. Bağlantını kontrol et."
            return false
        }
    }

    public func leaveOrRemoveMembership(membershipID: UUID, gridID: UUID) async -> Result<Void, BackendError> {
        guard let backend, isSignedIn else { return .failure(.unauthenticated) }
        do {
            try await backend.leaveOrRemoveMembership(membershipID: membershipID)
            activeSharedGridDetails.removeValue(forKey: gridID)
            await refreshSocialState()
            return .success(())
        } catch let error as BackendError {
            return .failure(error)
        } catch {
            return .failure(.serverError(error.localizedDescription))
        }
    }

    public func requestOwnershipTransfer(gridID: UUID, newOwnerUserID: UUID) async -> Result<OwnershipTransferRecord, BackendError> {
        guard let backend, isSignedIn else { return .failure(.unauthenticated) }
        do {
            let record = try await backend.requestOwnershipTransfer(gridID: gridID, newOwnerUserID: newOwnerUserID)
            await refreshSocialState()
            showNotice("Sahiplik devir isteği gönderildi.")
            return .success(record)
        } catch let error as BackendError {
            return .failure(error)
        } catch {
            return .failure(.serverError(error.localizedDescription))
        }
    }

    public func cancelOwnershipTransfer(transferID: UUID) async -> Result<Void, BackendError> {
        guard let backend, isSignedIn else { return .failure(.unauthenticated) }
        let knownGridID = pendingOwnershipTransfers.first(where: { $0.id == transferID })?.gridID
        do {
            try await backend.cancelOwnershipTransfer(transferID: transferID)
            await refreshSocialState()
            if let knownGridID,
               let updated = sharedGrids.first(where: { $0.id == knownGridID }),
               updated.myRole != .owner {
                showNotice("Alıcı isteği daha önce kabul etti; sahiplik devredildi.")
            } else {
                showNotice("Devir isteği iptal edildi.")
            }
            return .success(())
        } catch let error as BackendError {
            return .failure(error)
        } catch {
            return .failure(.serverError(error.localizedDescription))
        }
    }

    public func respondOwnershipTransfer(transferID: UUID, accept: Bool) async -> Result<Void, BackendError> {
        guard let backend, isSignedIn else { return .failure(.unauthenticated) }
        do {
            try await backend.respondOwnershipTransfer(transferID: transferID, accept: accept)
            await refreshSocialState()
            showNotice(accept ? "Tablo sahipliği sana geçti." : "Devir isteği reddedildi.")
            return .success(())
        } catch let error as BackendError {
            return .failure(error)
        } catch {
            return .failure(.serverError(error.localizedDescription))
        }
    }

    public func deleteGridAsSoleOwner(gridID: UUID) async -> Result<Void, BackendError> {
        guard let backend, isSignedIn else { return .failure(.unauthenticated) }
        do {
            try await backend.deleteGridAsSoleOwner(gridID: gridID)
            activeSharedGridDetails.removeValue(forKey: gridID)
            await refreshSocialState()
            return .success(())
        } catch let error as BackendError {
            return .failure(error)
        } catch {
            return .failure(.serverError(error.localizedDescription))
        }
    }

    // MARK: - Celebrations & Banners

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

    // MARK: - Helpers

    private func applyAuthenticatedSession(_ session: AuthSession, migrateLocalLogs: Bool) throws {
        sessionGeneration += 1
        clearInMemorySocialState()
        if migrateLocalLogs && anonymousUserID != session.userID {
            try store.migrateAnonymousLogs(from: anonymousUserID, to: session.userID)
        }
        authSession = session
        store.switchActiveOwner(to: session.userID)
        loadCachedEnabledMemberships(for: session.userID)
        load()
    }

    private func clearInMemorySocialState() {
        friendships = []
        sharedGrids = []
        pendingInvites = []
        pendingOwnershipTransfers = []
        activeSharedGridDetails = [:]
    }

    private func applyBundle(_ bundle: StoreSnapshotBundle) {
        snapshot = bundle.snapshot
        recentActiveEvents = bundle.activeEvents
        syncStatuses = bundle.syncStatuses
        pendingOutboxCount = bundle.pendingOutboxCount
        pendingDeleteCount = (try? store.pendingDeleteCount()) ?? 0
    }

    private func handleRecordResult(_ result: RecordResult, fromManualSheet: Bool, targetCount: Int) {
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

            if targetCount > 0 && !isSyncing {
                statusNotice = nil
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

    public func localizedBackendError(_ error: BackendError) -> String {
        switch error {
        case .unauthenticated:
            return "Oturumun sona erdi. Tekrar giriş yap."
        case .invalidCredentials:
            return "E-posta veya şifre hatalı."
        case .emailAlreadyInUse:
            return "Bu e-posta adresi zaten kayıtlı."
        case .emailVerificationRequired:
            return "E-posta adresine gönderilen doğrulama kodunu gir."
        case .invalidVerificationCode:
            return "Doğrulama kodu geçersiz veya süresi dolmuş."
        case .usernameTaken:
            return "Bu kullanıcı adı alınmış."
        case .invalidUsername:
            return "Kullanıcı adı 3–24 karakter olmalı (küçük harf, rakam, _)."
        case .notFound:
            return "Aranan kayıt bulunamadı."
        case .forbidden:
            return "Bu işlem için yetkin yok."
        case .conflict(let detail):
            return "İşlem çakıştı: \(detail)"
        case .ownerMustTransferOrDeleteFirst:
            return "Ayrılmadan önce sahipliği devret veya tek üyeysen tabloyu sil."
        case .networkUnavailable:
            return "Bağlantı yok. Çevrimdışı değişiklikler daha sonra eşitlenir."
        case .serverError(let message):
            return message
        }
    }
}
