import Foundation
import FoilVault
import Observation

/// Quick open's and the search pane's state for one vault: the typed text, the latest results and which hit is selected.
///
/// A query runs on the index actor, off the main thread. Every keystroke starts a new query and cancels the one before;
/// a result is shown only if its query is still the newest, which a generation counter decides, never timing. So a slow
/// answer to "fo" can never replace the answer to "foo".
@MainActor @Observable
public final class VaultFinder {
    public static let quickOpenLimit = 20
    public static let searchLimit = 200

    typealias TitleQuery = @Sendable (String, Int) async -> [TitleHit]
    typealias TextQuery = @Sendable (String, Int) async -> [SearchHit]

    public private(set) var isQuickOpenShown = false
    public private(set) var isSearchShown = false
    public private(set) var quickQuery = ""
    public private(set) var quickResults: [TitleHit] = []
    /// The index in `quickResults` Return opens.
    public private(set) var quickSelection = 0
    public private(set) var searchQuery = ""
    public private(set) var searchResults: [SearchHit] = []

    @ObservationIgnored var titleQuery: TitleQuery
    @ObservationIgnored var textQuery: TextQuery
    /// Opens a page (the vault model's `select`).
    @ObservationIgnored var onOpen: @MainActor (String) -> Void = { _ in }
    @ObservationIgnored private var quickGeneration = 0
    @ObservationIgnored private var searchGeneration = 0
    @ObservationIgnored private(set) var quickTask: Task<Void, Never>?
    @ObservationIgnored private(set) var searchTask: Task<Void, Never>?

    /// A finder over `index`; with none every query finds nothing.
    init(index: VaultIndex?) {
        if let index {
            titleQuery = { query, limit in await index.titles(matching: query, limit: limit) }
            textQuery = { query, limit in (try? await index.search(query, limit: limit)) ?? [] }
        } else {
            titleQuery = { _, _ in [] }
            textQuery = { _, _ in [] }
        }
    }

    /// Returns once the queries started so far have finished (their results are in or dropped).
    func settled() async {
        await quickTask?.value
        await searchTask?.value
    }

    // MARK: Quick open

    public func showQuickOpen() {
        quickGeneration += 1
        quickTask?.cancel()
        quickQuery = ""
        quickResults = []
        quickSelection = 0
        isQuickOpenShown = true
    }

    public func closeQuickOpen() {
        quickGeneration += 1
        quickTask?.cancel()
        isQuickOpenShown = false
    }

    public func setQuickQuery(_ query: String) {
        guard query != quickQuery else { return }
        quickQuery = query
        quickGeneration += 1
        let generation = quickGeneration
        quickTask?.cancel()
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            quickResults = []
            quickSelection = 0
            quickTask = nil
            return
        }
        let run = titleQuery
        quickTask = Task { [weak self] in
            let found = await run(query, Self.quickOpenLimit)
            guard let self, generation == self.quickGeneration, !Task.isCancelled else { return }
            self.quickResults = found
            self.quickSelection = 0
        }
    }

    /// Up (-1) and Down (+1) stop at the first and last result.
    public func moveQuickSelection(by step: Int) {
        guard !quickResults.isEmpty else { return }
        quickSelection = min(max(quickSelection + step, 0), quickResults.count - 1)
    }

    public func openQuickSelection() {
        guard quickResults.indices.contains(quickSelection) else { return }
        openQuickResult(at: quickSelection)
    }

    public func openQuickResult(at index: Int) {
        guard quickResults.indices.contains(index) else { return }
        let path = quickResults[index].path
        closeQuickOpen()
        onOpen(path)
    }

    // MARK: Search

    public func showSearch() {
        isSearchShown = true
    }

    public func closeSearch() {
        searchGeneration += 1
        searchTask?.cancel()
        isSearchShown = false
        searchQuery = ""
        searchResults = []
    }

    public func setSearchQuery(_ query: String) {
        guard query != searchQuery else { return }
        searchQuery = query
        searchGeneration += 1
        let generation = searchGeneration
        searchTask?.cancel()
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            searchResults = []
            searchTask = nil
            return
        }
        let run = textQuery
        searchTask = Task { [weak self] in
            let found = await run(query, Self.searchLimit)
            guard let self, generation == self.searchGeneration, !Task.isCancelled else { return }
            self.searchResults = found
        }
    }

    /// Opens a hit's page; the pane stays, so the next hit is one click away.
    public func openSearchResult(_ path: String) {
        onOpen(path)
    }
}
