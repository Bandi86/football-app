import Foundation
import Observation
import FootballAppCore

@MainActor
@Observable
final class DayModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded(DayFeed)
        case empty
        case error(APIError)
    }

    var selectedDate: Date = Date()
    /// Injektálható rendszeridő: a napváltás-viselkedés ettől függetlenül tesztelhető.
    private let now: () -> Date
    /// Az utoljára ismert „ma”: a napváltás csak ezt a napot követi át, a kézzel
    /// kiválasztott korábbi napokat nem. Indításkor a rendszeridőből jön.
    private var knownToday: Date
    var state: State = .idle
    /// Napi modell-összegzés (meccsenkénti 1X2/O2.5/BTTS); hiány esetén nil.
    var summary: DaySummaryResponseDTO?
    /// „Ezen a napon régen” történelmi meccsek; hiba esetén üres lista.
    var onThisDay: [OnThisDayMatchDTO] = []
    /// Háttér-frissítés hibája: a már megjelenített tartalmat nem törli.
    private(set) var lastRefreshFailed = false
    let logos = LogoStore()

    private let loader: any RuntimeInfoLoading
    private let serviceFactory: (RuntimeInfo) throws -> DayService
    private let summaryServiceFactory: (RuntimeInfo) throws -> DaySummaryService
    private let onThisDayServiceFactory: (RuntimeInfo) throws -> OnThisDayService

    /// Minden `load()` saját generációt kap; csak a legfrissebb generáció
    /// eredménye írhatja felül a `state`-et.
    private var generation = 0

    init(
        loader: any RuntimeInfoLoading = RuntimeInfoLoader(),
        serviceFactory: ((RuntimeInfo) throws -> DayService)? = nil,
        summaryServiceFactory: ((RuntimeInfo) throws -> DaySummaryService)? = nil,
        onThisDayServiceFactory: ((RuntimeInfo) throws -> OnThisDayService)? = nil,
        now: @escaping () -> Date = { Date() }
    ) {
        self.loader = loader
        self.serviceFactory = serviceFactory ?? DayModel.makeService
        self.summaryServiceFactory = summaryServiceFactory ?? DayModel.makeSummaryService
        self.onThisDayServiceFactory = onThisDayServiceFactory ?? DayModel.makeOnThisDayService
        self.now = now
        let today = now()
        self.selectedDate = today
        self.knownToday = today
    }

    func load() async {
        await load(showingLoading: true)
    }

    /// Háttér-frissítés: a megjelenített tartalmat nem cseréli betöltés-jelzőre,
    /// és hiba esetén sem dobja el (a következő kör újrapróbálja).
    func refresh() async {
        await load(showingLoading: false)
    }

    func load(showingLoading: Bool) async {
        rollOverToTodayIfNeeded()
        generation &+= 1
        let currentGeneration = generation
        if showingLoading {
            state = .loading
            summary = nil
            onThisDay = []
        }
        let requestedDate = selectedDate
        do {
            let info = try loader.load()
            if let baseURL = URL(string: "http://127.0.0.1:\(info.port)") {
                logos.configure(baseURL: baseURL, token: info.readToken)
            }
            let service = try serviceFactory(info)
            let feed = try await service.day(for: requestedDate)
            guard currentGeneration == generation else { return }
            lastRefreshFailed = false
            state = feed.matches.isEmpty ? .empty : .loaded(feed)
            if let summaryService = try? summaryServiceFactory(info) {
                let loadedSummary = try? await summaryService.load(for: requestedDate)
                guard currentGeneration == generation else { return }
                summary = loadedSummary
            } else {
                guard currentGeneration == generation else { return }
                summary = nil
            }
            if let service = try? onThisDayServiceFactory(info) {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = DayBoundary.timeZone
                let parts = calendar.dateComponents([.month, .day], from: requestedDate)
                if let month = parts.month, let day = parts.day,
                   let loaded = try? await service.load(month: month, day: day, limit: 5) {
                    guard currentGeneration == generation else { return }
                    onThisDay = loaded.matches
                } else {
                    guard currentGeneration == generation else { return }
                    onThisDay = []
                }
            } else {
                guard currentGeneration == generation else { return }
                onThisDay = []
            }
        } catch is CancellationError {
            // Megszakított betöltés: nem hiba, a frissebb betöltés veszi át.
            return
        } catch let error as APIError {
            guard currentGeneration == generation else { return }
            if showingLoading {
                state = .error(error)
            } else {
                lastRefreshFailed = true
            }
        } catch {
            guard currentGeneration == generation else { return }
            if showingLoading {
                state = .error(.network)
            } else {
                lastRefreshFailed = true
            }
        }
    }

    // A naphatár a backend szerződése szerint Europe/Budapest: a léptetés
    // ugyanazzal a naptárral történik, mint a kérés dátumkulcsa.
    func goToPreviousDay() {
        selectedDate = DayBoundary.addingDays(-1, to: selectedDate)
    }

    func goToNextDay() {
        selectedDate = DayBoundary.addingDays(1, to: selectedDate)
    }

    func goToToday() {
        selectedDate = now()
        knownToday = selectedDate
    }

    /// Éjfél után a futó app magától a mai napra vált — de csak akkor, ha a
    /// kiválasztott nap még az a nap volt, amelyik indításkor „ma” volt. Egy
    /// kézzel kiválasztott korábbi napot (naptár, Előző nap) nem írunk felül.
    private func rollOverToTodayIfNeeded() {
        if AutoRefreshPolicy.shouldRollOverToToday(
            selectedDate: selectedDate,
            knownToday: knownToday,
            now: now()
        ) {
            selectedDate = now()
        }
        knownToday = now()
    }

    private static func makeOnThisDayService(_ info: RuntimeInfo) throws -> OnThisDayService {
        guard let baseURL = URL(string: "http://127.0.0.1:\(info.port)") else {
            throw APIError.runtimeMissing
        }
        return HTTPOnThisDayService(baseURL: baseURL, readToken: info.readToken)
    }

    private static func makeSummaryService(_ info: RuntimeInfo) throws -> DaySummaryService {
        guard let baseURL = URL(string: "http://127.0.0.1:\(info.port)") else {
            throw APIError.runtimeMissing
        }
        return HTTPDaySummaryService(baseURL: baseURL, readToken: info.readToken)
    }

    private static func makeService(_ info: RuntimeInfo) throws -> DayService {
        guard let baseURL = URL(string: "http://127.0.0.1:\(info.port)") else {
            throw APIError.runtimeMissing
        }
        return HTTPDayService(baseURL: baseURL, readToken: info.readToken)
    }
}
