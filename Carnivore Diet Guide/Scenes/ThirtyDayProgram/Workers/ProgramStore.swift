//
//  ProgramStore.swift
//  Carnivore Diet Guide
//
//  Created by Jason Vance on 11/11/26.
//

import Combine
import Foundation
import SwinjectAutoregistration
import UIKit

/// The user's First 30 Days progress.
///
/// Progress always lives on the device, so guests can use the program. Once the user is signed in to an account
/// it's also synced to Firestore: on sign-in the two copies are merged (which is how a guest's progress moves into
/// their new account), and every later change is uploaded. Signing out clears the device copy.
///
/// Call the mutating methods from the main thread.
final class ProgramStore: ObservableObject {

    static let programId = "firstThirtyDays"

    @Published private(set) var progress: ProgramProgress?
    @Published private(set) var reminderSettings: ProgramReminderSettings
    /// Set when something outside the 30 Days tab, such as a reminder or the Home card, should open it. HomeView
    /// switches to the tab and clears it.
    @Published var pendingOpenProgramTab: Bool = false
    /// Set when the user taps the Home card or a morning reminder: the day to show. The 30 Days tab opens that day
    /// and clears it.
    @Published var pendingDayToOpen: Int?
    /// Set after the first check-in on a review day. HomeView celebrates it and clears it.
    @Published var pendingMilestone: ProgramMilestone?
    /// Set when the user opens an evening reminder: the day to check in on. The 30 Days tab opens that check-in
    /// and clears it.
    @Published var pendingCheckInFromReminder: Int?
    /// Set while the user is back with Carnivore+ after days they couldn't open, until they say whether they kept
    /// eating carnivore. The 30 Days tab asks, and the Home card points there. See `ProgramWelcomeBack`.
    @Published private(set) var welcomeBack: ProgramWelcomeBack?
    /// Set when the Home card's welcome back or a reminder should show the overview. The 30 Days tab goes back to
    /// it and clears it.
    @Published var pendingShowOverview: Bool = false

    private let localStore: ProgramLocalStore
    private let repository: ProgramProgressRepository
    private let reminderScheduler: ProgramReminderScheduler
    private let calendar: Calendar
    private let defaults: UserDefaults

    private var isSubscribed = false
    /// Whether StoreKit has answered since launch. Until it has, `isSubscribed` is the last known value.
    private var isSubscriptionConfirmed = false
    private var lastSettledAuthState: UserAuthState?
    /// The account progress is currently synced with. Nil for guests, signed-out users and before the first sync.
    private var syncedUserId: String?
    private var syncingUserId: String?
    private var subscriptions = Set<AnyCancellable>()

    static let instance: ProgramStore = {
        let store = ProgramStore(
            localStore: .init(),
            repository: FirestoreProgramProgressRepository(),
            reminderScheduler: .init()
        )
        store.listenForAccountAndSubscriptionChanges()
        return store
    }()

    init(
        localStore: ProgramLocalStore,
        repository: ProgramProgressRepository,
        reminderScheduler: ProgramReminderScheduler,
        calendar: Calendar = .current,
        defaults: UserDefaults = .standard
    ) {
        self.localStore = localStore
        self.repository = repository
        self.reminderScheduler = reminderScheduler
        self.calendar = calendar
        self.defaults = defaults
        self.progress = localStore.load()
        self.reminderSettings = .load()
    }

    // MARK: Reading

    var hasStarted: Bool { progress != nil }

    func currentDay(now: Date = .now) -> Int? {
        guard let progress else { return nil }
        return ProgramSchedule.currentDay(startDate: progress.startDate, now: now, calendar: calendar)
    }

    func isFinished(now: Date = .now) -> Bool {
        guard let progress else { return false }
        return ProgramSchedule.isFinished(startDate: progress.startDate, now: now, calendar: calendar)
    }

    func access(forDay day: Int, isSubscribed: Bool, now: Date = .now) -> ProgramDayAccess {
        guard let currentDay = currentDay(now: now) else { return .upcoming }
        return ProgramSchedule.access(day: day, currentDay: currentDay, isSubscribed: isSubscribed)
    }

    /// True when today's day is open but hasn't been checked in yet.
    func needsCheckInToday(isSubscribed: Bool, now: Date = .now) -> Bool {
        guard let progress, let day = currentDay(now: now), !isFinished(now: now) else { return false }
        guard access(forDay: day, isSubscribed: isSubscribed, now: now) == .available else { return false }
        return progress.checkIn(forDay: day) == nil
    }

    // MARK: Changing

    /// Starts the program with today as `day` (1 for people starting today, more for people already under way).
    func start(onDay day: Int, goal: String?, now: Date = .now) {
        commit(ProgramProgress(
            startDate: ProgramSchedule.startDate(forCurrentDay: day, now: now, calendar: calendar),
            goal: Self.cleaned(goal: goal),
            completedDays: [],
            checkIns: [:],
            updatedAt: now
        ))
    }

    func setTask(day: Int, isDone: Bool) {
        guard var progress else { return }
        if isDone {
            progress.completedDays.insert(day)
        } else {
            progress.completedDays.remove(day)
        }
        commit(progress)
    }

    func save(checkIn: ProgramCheckIn, forDay day: Int) {
        guard var progress else { return }
        progress.checkIns[day] = checkIn
        commit(progress)
    }

    /// Called after a day's first check-in. The end of each week and day 30 are milestones, each celebrated once
    /// per run through the program.
    func celebrateCheckIn(day: Int, defaults: UserDefaults = .standard) {
        guard let progress, ProgramSchedule.reviewDays.contains(day) else { return }
        let key = "programMilestoneShown.\(Int(progress.startDate.timeIntervalSince1970)).\(day)"
        guard !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        pendingMilestone = ProgramMilestone(day: day, checkInCount: progress.checkIns.count, tasksDone: progress.completedDays.count)
        iocContainer.resolve(Analytics.self)?.logProgramMilestoneShown(day: day)
    }

    func setCurrentDay(_ day: Int, now: Date = .now) {
        guard var progress else { return }
        progress.startDate = ProgramSchedule.startDate(forCurrentDay: day, now: now, calendar: calendar)
        commit(progress)
    }

    func update(goal: String?) {
        guard var progress else { return }
        progress.goal = Self.cleaned(goal: goal)
        commit(progress)
    }

    /// Returns nil if the name can't be used. See `ProgramProgress.problem(withTrackerName:renaming:)`.
    @discardableResult
    func addTracker(named name: String, now: Date = .now) -> ProgramTracker? {
        guard var progress, let tracker = progress.addTracker(named: name, now: now) else { return nil }
        commit(progress, now: now)
        return tracker
    }

    @discardableResult
    func renameTracker(id: String, to name: String, now: Date = .now) -> Bool {
        guard var progress, progress.renameTracker(id: id, to: name, now: now) else { return false }
        commit(progress, now: now)
        return true
    }

    func removeTracker(id: String, now: Date = .now) {
        guard var progress else { return }
        progress.removeTracker(id: id, now: now)
        commit(progress, now: now)
    }

    /// Answers the welcome back. If they kept eating carnivore while away the calendar's day is right; if not,
    /// they pick up the day after they left off. Their check-ins stay on the days they were made.
    func answerWelcomeBack(stayedCarnivore: Bool, now: Date = .now) {
        guard let welcomeBack else { return }
        iocContainer.resolve(Analytics.self)?.logProgramWelcomeBackAnswered(
            stayedCarnivore: stayedCarnivore,
            leftOffDay: welcomeBack.leftOffDay,
            calendarDay: welcomeBack.calendarDay
        )
        forgetLockedRun()
        if stayedCarnivore {
            refreshWelcomeBack(now: now)
        } else {
            setCurrentDay(welcomeBack.pickUpDay, now: now)
        }
    }

    /// Deletes all progress, on this device and in the account.
    func restart() {
        if let progress, let day = currentDay() {
            iocContainer.resolve(Analytics.self)?.logProgramRestarted(day: day, checkInCount: progress.checkIns.count)
        }
        forgetLockedRun()
        commit(nil)
    }

    /// Turning either reminder on asks for notification permission. Returns false if the user declined, in which
    /// case both are saved as off.
    @discardableResult
    func setReminders(_ settings: ProgramReminderSettings) async -> Bool {
        var settings = settings
        var granted = true
        if settings.isEnabled {
            granted = await reminderScheduler.requestAuthorization()
        }
        if !granted {
            settings.morning.isEnabled = false
            settings.evening.isEnabled = false
        }
        await MainActor.run {
            reminderSettings = settings
            reminderSettings.save()
            rescheduleReminders()
            let analytics = iocContainer.resolve(Analytics.self)
            if !granted { analytics?.logNotificationPermissionDenied() }
            analytics?.logProgramRemindersChanged(settings)
        }
        return granted
    }

    /// When a reminder of this kind would next go off with these settings, for showing in settings before they're saved.
    func nextReminderDate(_ kind: ProgramReminderKind, settings: ProgramReminderSettings, now: Date = .now) -> Date? {
        ProgramReminderScheduler.nextFireDate(
            kind,
            progress: progress,
            settings: settings,
            isSubscribed: isSubscribed,
            now: now,
            calendar: calendar
        )
    }

    /// Called when the user taps a program reminder. Both kinds open the 30 Days tab, replacing whatever day it
    /// still had open from before. A morning one opens today's day, or the overview while there's a welcome back
    /// to answer or the program is over. An evening one opens that day's check-in over the overview.
    func openReminder(identifier: String, now: Date = .now) {
        guard let reminder = ProgramReminderScheduler.reminder(fromIdentifier: identifier) else { return }
        iocContainer.resolve(Analytics.self)?.logProgramReminderOpened(day: reminder.day, kind: reminder.kind)
        switch reminder.kind {
        case .morning:
            // Today's day rather than the reminder's, in case it sat in Notification Center since an earlier day.
            if let day = currentDay(now: now), welcomeBack == nil, !isFinished(now: now) {
                pendingDayToOpen = day
            } else {
                pendingShowOverview = true
            }
        case .evening:
            pendingShowOverview = true
            pendingCheckInFromReminder = reminder.day
        }
        pendingOpenProgramTab = true
    }

    /// Switches to the 30 Days tab and opens `day` there.
    func openDay(_ day: Int) {
        pendingDayToOpen = day
        pendingOpenProgramTab = true
    }

    /// Switches to the 30 Days tab's overview, where the welcome back is.
    func openWelcomeBack() {
        pendingShowOverview = true
        pendingOpenProgramTab = true
    }

    /// Runs every time the app comes to the foreground, so reminders roll forward and respect the Settings toggle.
    func rescheduleReminders(now: Date = .now) {
        reminderScheduler.reschedule(
            progress: progress,
            settings: reminderSettings,
            isSubscribed: isSubscribed,
            notificationsAllowed: (iocContainer.resolve(NotificationService.self)?.shouldSendNotifications) ?? true,
            now: now,
            calendar: calendar
        )
    }

    // MARK: Saving and syncing

    private func commit(_ newProgress: ProgramProgress?, now: Date = .now) {
        var newProgress = newProgress
        newProgress?.updatedAt = now
        progress = newProgress
        localStore.save(newProgress)
        upload(newProgress)
        rescheduleReminders(now: now)
        refreshWelcomeBack(now: now)
    }

    private func upload(_ progress: ProgramProgress?) {
        guard let userId = syncedUserId else { return }
        let repository = repository
        Task {
            do {
                if let progress {
                    try await repository.save(progress, programId: Self.programId, userId: userId)
                } else {
                    try await repository.deleteProgress(programId: Self.programId, userId: userId)
                }
            } catch {
                print("ProgramStore: upload failed. \(error.localizedDescription)")
            }
        }
    }

    private func listenForAccountAndSubscriptionChanges() {
        iocContainer.resolve(ContentAuthenticationProvider.self)?
            .userAuthStatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in self?.onAuthStateChanged(state) }
            .store(in: &subscriptions)

        if let subscriptionLevelProvider = iocContainer.resolve(SubscriptionLevelProvider.self) {
            subscriptionLevelProvider.subscriptionLevelPublisher
                .combineLatest(subscriptionLevelProvider.hasConfirmedLevelPublisher)
                .map { level, isConfirmed in (level == .carnivorePlus, isConfirmed) }
                .removeDuplicates(by: ==)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] isSubscribed, isConfirmed in
                    self?.updateSubscription(isSubscribed: isSubscribed, isConfirmed: isConfirmed)
                }
                .store(in: &subscriptions)
        }

        // Here rather than in the 30 Days tab, which isn't built until the user opens it.
        NotificationCenter.default
            .publisher(for: UIApplication.willEnterForegroundNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.rescheduleReminders()
                self?.refreshWelcomeBack()
            }
            .store(in: &subscriptions)
    }

    /// Called when the subscription level changes, or StoreKit confirms it.
    func updateSubscription(isSubscribed: Bool, isConfirmed: Bool, now: Date = .now) {
        self.isSubscribed = isSubscribed
        isSubscriptionConfirmed = isConfirmed
        rescheduleReminders(now: now)
        refreshWelcomeBack(now: now)
    }

    // MARK: Welcome back

    /// The start date of a run the app has seen past the free week without Carnivore+.
    private static let lockedRunKey = "programLockedRunStartDate"
    /// The start date of the run whose welcome back has been logged as shown.
    private static let welcomeBackLoggedKey = "programWelcomeBackLoggedStartDate"

    /// Notes when the program is locked (past the free week without Carnivore+), and once Carnivore+ is back,
    /// works out whether to ask if they kept eating carnivore. Nothing happens until StoreKit has answered, so a
    /// stale saved level can't make a subscriber look locked.
    private func refreshWelcomeBack(now: Date = .now) {
        defer { logFinishIfNeeded(now: now) }
        guard let progress else {
            setWelcomeBack(nil)
            return
        }
        guard isSubscriptionConfirmed else { return }

        let run = progress.startDate.timeIntervalSince1970
        guard isSubscribed else {
            let day = ProgramSchedule.elapsedDayNumber(startDate: progress.startDate, now: now, calendar: calendar)
            if ProgramSchedule.requiresSubscription(day: day) {
                defaults.set(run, forKey: Self.lockedRunKey)
            }
            setWelcomeBack(nil)
            return
        }
        guard defaults.double(forKey: Self.lockedRunKey) == run else {
            setWelcomeBack(nil)
            return
        }
        guard let welcomeBack = ProgramWelcomeBack(progress: progress, now: now, calendar: calendar) else {
            // Back before missing much, or already checked in since: nothing to ask.
            forgetLockedRun()
            setWelcomeBack(nil)
            return
        }
        setWelcomeBack(welcomeBack)
        if defaults.double(forKey: Self.welcomeBackLoggedKey) != run {
            defaults.set(run, forKey: Self.welcomeBackLoggedKey)
            iocContainer.resolve(Analytics.self)?.logProgramWelcomeBackShown(
                leftOffDay: welcomeBack.leftOffDay,
                calendarDay: welcomeBack.calendarDay
            )
        }
    }

    private func setWelcomeBack(_ welcomeBack: ProgramWelcomeBack?) {
        if self.welcomeBack != welcomeBack {
            self.welcomeBack = welcomeBack
        }
    }

    private func forgetLockedRun() {
        defaults.removeObject(forKey: Self.lockedRunKey)
        defaults.removeObject(forKey: Self.welcomeBackLoggedKey)
    }

    private static let finishLoggedKey = "programFinishLoggedForStartDate"

    /// Logs the end of the program the first time the app is open after day 30, once per run through it. Only
    /// with Carnivore+, since without it the user couldn't open days 8 to 30, and not while the welcome back is
    /// waiting, since picking up again means they haven't finished.
    private func logFinishIfNeeded(now: Date = .now) {
        guard let progress, isFinished(now: now), isSubscriptionConfirmed, isSubscribed, welcomeBack == nil else { return }
        let startDate = progress.startDate.timeIntervalSince1970
        guard defaults.double(forKey: Self.finishLoggedKey) != startDate else { return }
        defaults.set(startDate, forKey: Self.finishLoggedKey)
        iocContainer.resolve(Analytics.self)?.logProgramFinished(
            checkInCount: progress.checkIns.count,
            tasksDone: progress.completedDays.count
        )
    }

    private func onAuthStateChanged(_ state: UserAuthState) {
        switch state {
        case .working:
            return
        case .loggedIn:
            if let userId = iocContainer.resolve(CurrentUserIdProvider.self)?.currentUserId {
                sync(withAccount: userId)
            }
        case .guest:
            syncedUserId = nil
        case .loggedOut:
            syncedUserId = nil
            // Signing out (or deleting the account) leaves the device for the next person, so drop this
            // account's copy. It's still in the account if they sign back in.
            if lastSettledAuthState == .loggedIn {
                progress = nil
                localStore.save(nil)
                reminderScheduler.cancelAll()
                setWelcomeBack(nil)
            }
        }
        lastSettledAuthState = state
    }

    private func sync(withAccount userId: String) {
        guard syncedUserId != userId, syncingUserId != userId else { return }
        syncingUserId = userId
        let repository = repository
        let calendar = calendar

        Task {
            do {
                let remote = try await repository.fetchProgress(programId: Self.programId, userId: userId)
                await MainActor.run {
                    // Merge with whatever is on the device now, including changes made while the fetch was running.
                    let merged = ProgramProgress.merge(local: self.progress, remote: remote, calendar: calendar)
                    self.syncingUserId = nil
                    self.syncedUserId = userId
                    if merged != self.progress {
                        self.progress = merged
                        self.localStore.save(merged)
                        self.rescheduleReminders()
                        self.refreshWelcomeBack()
                    }
                    if let merged, merged != remote {
                        self.upload(merged)
                    }
                }
            } catch {
                print("ProgramStore: sync failed. \(error.localizedDescription)")
                await MainActor.run { self.syncingUserId = nil }
            }
        }
    }

    // MARK: Account deletion

    /// Removes the account's stored progress. Called before the account itself is deleted.
    func deleteAccountProgress(userId: String) async throws {
        try await repository.deleteAllProgress(userId: userId)
    }

    private static func cleaned(goal: String?) -> String? {
        guard let goal = WhyCarnivore(goal)?.value, !goal.isEmpty else { return nil }
        return goal
    }
}

extension ProgramStore {
    /// A store for previews, with nothing saved to disk or synced.
    static func preview(progress: ProgramProgress?) -> ProgramStore {
        let localStore = ProgramLocalStore(fileURL: nil)
        localStore.save(progress)
        return ProgramStore(
            localStore: localStore,
            repository: MockProgramProgressRepository(),
            reminderScheduler: .init()
        )
    }
}

extension ProgramProgress {
    static func sample(currentDay: Int = 9, now: Date = .now) -> ProgramProgress {
        let checkIns: [Int: ProgramCheckIn] = Dictionary(uniqueKeysWithValues: (1..<currentDay).map { day in
            let improving = min(5, 1 + day / 2)
            return (day, ProgramCheckIn(
                energy: improving,
                digestion: min(5, 2 + day / 3),
                sleep: day % 2 == 0 ? 4 : 3,
                cravings: min(5, 1 + day / 2),
                symptoms: day < 5 ? [.headache, .fatigue] : [],
                note: nil,
                loggedAt: now
            ))
        })
        return ProgramProgress(
            startDate: ProgramSchedule.startDate(forCurrentDay: currentDay, now: now),
            goal: "Lose 20 pounds and stop the afternoon crashes",
            completedDays: Set(1..<currentDay),
            checkIns: checkIns,
            updatedAt: now
        )
    }
}
