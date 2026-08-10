//
//  TMDBService.swift
//  RoleCall
//
//  Client for The Movie Database (TMDB) API v3.
//
//  Three layers live here:
//    • TMDBResponseCache — memory + disk cache of raw JSON, so a second look at
//      the same movie costs nothing.
//    • TMDBClient — the actor that actually talks to TMDB. It paces requests,
//      honours 429/Retry-After, and backs off on transient failures.
//    • TMDBService — the MainActor facade views talk to: key management,
//      image URLs, and the "Plex item → TMDB entity" resolution logic.
//
//  This product uses the TMDB API but is not endorsed or certified by TMDB.
//

import Foundation

// MARK: - Response cache

/// Caches raw JSON bodies keyed by request, in memory and on disk, with a TTL
/// per entry. Disk survives launches so a re-watch doesn't re-query TMDB.
actor TMDBResponseCache {
    private struct Entry: Codable {
        let data: Data
        let expiresAt: Date

        var isFresh: Bool { expiresAt > Date() }
    }

    private var memory: [String: Entry] = [:]
    private let memoryLimit = 120
    private let directory: URL?
    private var didPrune = false

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        let directory = caches?.appendingPathComponent("TMDB", isDirectory: true)
        if let directory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        self.directory = directory
    }

    func data(for key: String) -> Data? {
        pruneDiskIfNeeded()

        if let entry = memory[key] {
            if entry.isFresh { return entry.data }
            memory.removeValue(forKey: key)
        }

        guard let url = fileURL(for: key),
              let raw = try? Data(contentsOf: url),
              let entry = try? JSONDecoder().decode(Entry.self, from: raw) else {
            return nil
        }

        guard entry.isFresh else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }

        memory[key] = entry
        return entry.data
    }

    func store(_ data: Data, for key: String, ttl: TimeInterval) {
        let entry = Entry(data: data, expiresAt: Date().addingTimeInterval(ttl))
        memory[key] = entry
        trimMemoryIfNeeded()

        guard let url = fileURL(for: key), let encoded = try? JSONEncoder().encode(entry) else { return }
        try? encoded.write(to: url, options: .atomic)
    }

    func remove(_ key: String) {
        memory.removeValue(forKey: key)
        guard let url = fileURL(for: key) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func removeAll() {
        memory.removeAll()
        guard let directory else { return }
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Rough size of the on-disk cache, for display in Settings.
    func diskSize() -> Int {
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.fileSizeKey]
              ) else { return 0 }

        return files.reduce(0) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return total + size
        }
    }

    private func trimMemoryIfNeeded() {
        guard memory.count > memoryLimit else { return }
        let sorted = memory.sorted { $0.value.expiresAt < $1.value.expiresAt }
        for (key, _) in sorted.prefix(memory.count - memoryLimit) {
            memory.removeValue(forKey: key)
        }
    }

    /// Sweep expired files once per launch so the cache directory can't grow forever.
    private func pruneDiskIfNeeded() {
        guard !didPrune, let directory else { return }
        didPrune = true

        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }
        for url in files {
            guard let raw = try? Data(contentsOf: url),
                  let entry = try? JSONDecoder().decode(Entry.self, from: raw) else {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            if !entry.isFresh {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private func fileURL(for key: String) -> URL? {
        directory?.appendingPathComponent("\(Self.filename(for: key)).json")
    }

    /// Readable prefix plus a stable hash, so keys can't collide after sanitizing.
    private static func filename(for key: String) -> String {
        let allowed = CharacterSet.alphanumerics
        let safe = String(key.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }).prefix(48)

        var hash: UInt64 = 5381
        for byte in Array(key.utf8) {
            hash = (hash &* 33) &+ UInt64(byte)
        }
        return "\(safe)-\(String(hash, radix: 16))"
    }
}

// MARK: - Token storage

/// Holds the API token where both the MainActor façade and the client actor can
/// reach it without an await, so a request can never race ahead of the token
/// being set.
final class TMDBTokenBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: String?

    init(_ token: String? = nil) {
        storage = token
    }

    var token: String? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            let trimmed = newValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            lock.lock()
            storage = (trimmed?.isEmpty ?? true) ? nil : trimmed
            lock.unlock()
        }
    }
}

// MARK: - Client

/// Talks to TMDB. Being a gracious consumer is this type's whole job: every
/// request passes through a shared pace-setter, cached bodies short-circuit the
/// network entirely, and 429s push the whole queue back rather than hammering.
actor TMDBClient {
    /// TMDB's documented ceiling is around 50 requests/second. A read-only phone
    /// app has no business anywhere near that, so requests are spaced out and a
    /// burst allowance covers the handful of parallel calls a screen needs.
    private let minimumInterval: TimeInterval = 0.12
    private let maxAttempts = 3

    private let baseURL = URL(string: "https://api.themoviedb.org/3")!
    private let session: URLSession
    private let cache = TMDBResponseCache()
    private let decoder: JSONDecoder
    private let tokenBox: TMDBTokenBox

    private var nextSlot = Date.distantPast

    init(tokenBox: TMDBTokenBox) {
        self.tokenBox = tokenBox

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.httpMaximumConnectionsPerHost = 4
        configuration.waitsForConnectivity = true
        configuration.requestCachePolicy = .useProtocolCachePolicy
        configuration.urlCache = URLCache(
            memoryCapacity: 16 * 1024 * 1024,
            diskCapacity: 128 * 1024 * 1024,
            diskPath: "tmdb-http"
        )
        self.session = URLSession(configuration: configuration)

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        self.decoder = decoder
    }

    func clearCache() async {
        await cache.removeAll()
    }

    func cacheSize() async -> Int {
        await cache.diskSize()
    }

    // MARK: Requests

    /// Fetches and decodes an endpoint, serving a cached body when one is fresh.
    func get<T: Decodable>(
        _ type: T.Type,
        path: String,
        query: [URLQueryItem] = [],
        ttl: TimeInterval
    ) async throws -> T {
        guard let token = tokenBox.token else { throw TMDBError.notConfigured }

        let key = cacheKey(path: path, query: query)
        if let cached = await cache.data(for: key) {
            if let decoded = try? decoder.decode(T.self, from: cached) {
                return decoded
            }
            // A body we can no longer read is worse than none — drop it.
            await cache.remove(key)
        }

        let data = try await perform(path: path, query: query, token: token)

        do {
            let decoded = try decoder.decode(T.self, from: data)
            await cache.store(data, for: key, ttl: ttl)
            return decoded
        } catch {
            print("❌ TMDB: failed to decode \(path): \(error)")
            throw TMDBError.decodingError(error)
        }
    }

    /// Round-trips a candidate token against `/authentication`. Never cached —
    /// the whole point is to hear from TMDB right now.
    func validate(token: String) async throws {
        let data = try await perform(path: "authentication", query: [], token: token)
        let response = try? decoder.decode(TMDBAuthenticationResponse.self, from: data)
        if let success = response?.success, success == false {
            throw TMDBError.unauthorized
        }
    }

    private func perform(path: String, query: [URLQueryItem], token: String) async throws -> Data {
        guard var components = URLComponents(
            url: baseURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        ) else {
            throw TMDBError.invalidURL
        }
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else { throw TMDBError.invalidURL }

        var lastError: Error = TMDBError.networkError(URLError(.unknown))

        for attempt in 1...maxAttempts {
            await reserveSlot()

            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json;charset=utf-8", forHTTPHeaderField: "Accept")
            request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw TMDBError.networkError(URLError(.badServerResponse))
                }

                switch http.statusCode {
                case 200...299:
                    return data

                case 401:
                    throw TMDBError.unauthorized

                case 404:
                    throw TMDBError.notFound

                case 429:
                    // Back the whole queue off, not just this request.
                    let retryAfter = (http.value(forHTTPHeaderField: "Retry-After")
                        .flatMap { Double($0) }) ?? 2
                    print("⏳ TMDB: rate limited, waiting \(retryAfter)s")
                    delayAllRequests(by: retryAfter)
                    lastError = TMDBError.rateLimited
                    if attempt == maxAttempts { throw TMDBError.rateLimited }

                case 500...599:
                    lastError = TMDBError.httpError(http.statusCode)
                    if attempt == maxAttempts { throw lastError }
                    try? await Task.sleep(nanoseconds: UInt64(pow(2.0, Double(attempt)) * 500_000_000))

                default:
                    throw TMDBError.httpError(http.statusCode)
                }
            } catch let error as TMDBError {
                throw error
            } catch {
                // Cancellation is intentional; anything else may be transient.
                if error is CancellationError || (error as? URLError)?.code == .cancelled {
                    throw error
                }
                lastError = TMDBError.networkError(error)
                if attempt == maxAttempts { throw lastError }
                try? await Task.sleep(nanoseconds: UInt64(pow(2.0, Double(attempt)) * 500_000_000))
            }
        }

        throw lastError
    }

    /// Hands out request slots spaced `minimumInterval` apart. The reservation
    /// is taken synchronously before sleeping, so concurrent callers queue up
    /// rather than all waking at the same instant.
    private func reserveSlot() async {
        let now = Date()
        let slot = max(now, nextSlot)
        nextSlot = slot.addingTimeInterval(minimumInterval)

        let wait = slot.timeIntervalSince(now)
        if wait > 0 {
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
    }

    private func delayAllRequests(by seconds: TimeInterval) {
        nextSlot = max(nextSlot, Date().addingTimeInterval(seconds))
    }

    private func cacheKey(path: String, query: [URLQueryItem]) -> String {
        let sorted = query
            .sorted { $0.name < $1.name }
            .map { "\($0.name)=\($0.value ?? "")" }
            .joined(separator: "&")
        return sorted.isEmpty ? path : "\(path)?\(sorted)"
    }

    private static let userAgent: String = {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return "RoleCall/\(version) (iOS; +https://github.com/ehamiter/RoleCall)"
    }()
}

// MARK: - Lookup types

enum TMDBMediaKind {
    case movie
    case show
    case episode
}

/// Everything known about a Plex item that might help pin it to a TMDB entry.
struct TMDBTitleQuery: Equatable {
    var kind: TMDBMediaKind = .movie
    var title: String?
    var showTitle: String?
    var year: Int?
    var seasonNumber: Int?
    var episodeNumber: Int?

    /// External ids for the item itself (the episode, for episodes).
    var tmdbID: Int?
    var imdbID: String?
    var tvdbID: Int?

    /// External ids for the parent series, when the item is an episode.
    var showTmdbID: Int?
    var showImdbID: String?
    var showTvdbID: Int?

    /// The name to search on when no external id resolves.
    var searchTitle: String? {
        switch kind {
        case .movie: return title
        case .show, .episode: return showTitle ?? title
        }
    }
}

/// What TMDB had to say about the Plex item being watched.
enum TMDBTitleContent {
    case movie(TMDBMovieDetail)
    case show(TMDBShowDetail, episode: TMDBEpisodeDetail?)

    var movie: TMDBMovieDetail? {
        if case .movie(let detail) = self { return detail }
        return nil
    }

    var show: TMDBShowDetail? {
        if case .show(let detail, _) = self { return detail }
        return nil
    }

    var episode: TMDBEpisodeDetail? {
        if case .show(_, let episode) = self { return episode }
        return nil
    }

    /// The cast to show for this item: an episode's own cast plus its guest
    /// stars where available, otherwise the series regulars.
    var cast: [TMDBCastMember] {
        switch self {
        case .movie(let detail):
            return detail.credits?.cast ?? []
        case .show(let show, let episode):
            guard let episode else { return show.bestCredits?.cast ?? [] }
            let regulars = episode.credits?.cast ?? show.bestCredits?.cast ?? []
            let guests = episode.allGuestStars
            let known = Set(regulars.map { $0.id })
            return regulars + guests.filter { !known.contains($0.id) }
        }
    }

    var crew: [TMDBCrewMember] {
        switch self {
        case .movie(let detail):
            return detail.credits?.crew ?? []
        case .show(let show, let episode):
            let episodeCrew = episode?.episodeCrew ?? []
            return episodeCrew.isEmpty ? (show.bestCredits?.crew ?? []) : episodeCrew
        }
    }

    var voteAverage: Double? {
        switch self {
        case .movie(let detail): return detail.voteAverage
        case .show(let show, let episode): return episode?.voteAverage ?? show.voteAverage
        }
    }

    var voteCount: Int? {
        switch self {
        case .movie(let detail): return detail.voteCount
        case .show(let show, let episode): return episode?.voteCount ?? show.voteCount
        }
    }

    /// TMDB id of the movie or the series — what a TMDB web link points at.
    var webURL: URL? {
        switch self {
        case .movie(let detail):
            return URL(string: "https://www.themoviedb.org/movie/\(detail.id)")
        case .show(let show, _):
            return URL(string: "https://www.themoviedb.org/tv/\(show.id)")
        }
    }
}

// MARK: - Service

/// The façade views talk to. Owns the API key, the cached configuration
/// document, and the logic that turns a Plex item into TMDB content.
@MainActor
final class TMDBService: ObservableObject {
    enum KeyState: Equatable {
        case absent
        case unverified
        case verifying
        case valid
        case invalid(String)
    }

    @Published private(set) var isConfigured: Bool = false
    @Published private(set) var keyState: KeyState = .absent
    @Published private(set) var configuration: TMDBConfiguration = .fallback

    private let tokenBox: TMDBTokenBox
    private let client: TMDBClient
    private var didLoadConfiguration = false

    /// Region drives certifications and streaming availability, both of which
    /// are country-specific.
    let region: String
    private let language: String

    // Cache lifetimes. Details change rarely; searches change even less.
    private enum TTL {
        static let configuration: TimeInterval = 30 * 24 * 60 * 60
        static let detail: TimeInterval = 7 * 24 * 60 * 60
        static let lookup: TimeInterval = 3 * 24 * 60 * 60
    }

    init() {
        let tokenBox = TMDBTokenBox()
        self.tokenBox = tokenBox
        self.client = TMDBClient(tokenBox: tokenBox)
        self.region = Self.currentRegion()
        self.language = Self.currentLanguage()

        if let token = TMDBKeychain.readToken() {
            tokenBox.token = token
            isConfigured = true
            keyState = .unverified
        }
    }

    // MARK: Key management

    var hasAPIKey: Bool { isConfigured }

    /// Validates a token against TMDB and, if it works, saves it to the Keychain.
    @discardableResult
    func saveAPIKey(_ token: String) async -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clearAPIKey()
            return false
        }

        keyState = .verifying

        do {
            try await client.validate(token: trimmed)
        } catch TMDBError.unauthorized {
            keyState = .invalid("TMDB rejected that token. Make sure you copied the API Read Access Token, not the API Key.")
            return false
        } catch {
            keyState = .invalid(error.localizedDescription)
            return false
        }

        guard TMDBKeychain.saveToken(trimmed) else {
            keyState = .invalid("Couldn't save the token to the Keychain.")
            return false
        }

        tokenBox.token = trimmed
        isConfigured = true
        keyState = .valid
        didLoadConfiguration = false
        await loadConfigurationIfNeeded()
        return true
    }

    func clearAPIKey() {
        TMDBKeychain.deleteToken()
        tokenBox.token = nil
        isConfigured = false
        keyState = .absent
        configuration = .fallback
        didLoadConfiguration = false
        Task { await client.clearCache() }
    }

    func clearCache() async {
        await client.clearCache()
    }

    func cachedBytesOnDisk() async -> Int {
        await client.cacheSize()
    }

    // MARK: Images

    /// Builds an image URL at the smallest size that still looks right.
    func imageURL(path: String?, kind: TMDBImageKind, size: TMDBImageSize = .medium) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        guard let base = configuration.images.secureBaseUrl ?? TMDBConfiguration.fallback.images.secureBaseUrl else {
            return nil
        }
        let normalized = path.hasPrefix("/") ? path : "/\(path)"
        return URL(string: "\(base)\(size.name(for: kind))\(normalized)")
    }

    /// TMDB asks that the configuration document be fetched no more than a few
    /// times a week; a 30-day cache honours that comfortably.
    func loadConfigurationIfNeeded() async {
        guard isConfigured, !didLoadConfiguration else { return }
        didLoadConfiguration = true

        do {
            configuration = try await client.get(
                TMDBConfiguration.self,
                path: "configuration",
                ttl: TTL.configuration
            )
        } catch {
            print("⚠️ TMDB: falling back to built-in image configuration (\(error.localizedDescription))")
            configuration = .fallback
        }
    }

    // MARK: Resolution

    /// Resolves a Plex item to TMDB content, preferring the ids Plex already
    /// knows over a title search.
    func content(for query: TMDBTitleQuery) async throws -> TMDBTitleContent {
        guard isConfigured else { throw TMDBError.notConfigured }
        await loadConfigurationIfNeeded()

        switch query.kind {
        case .movie:
            let id = try await resolveMovieID(query)
            return .movie(try await movie(id: id))

        case .show:
            let id = try await resolveShowID(query)
            return .show(try await show(id: id), episode: nil)

        case .episode:
            return try await resolveEpisodeContent(query)
        }
    }

    private func resolveMovieID(_ query: TMDBTitleQuery) async throws -> Int {
        if let id = query.tmdbID { return id }

        if let imdbID = query.imdbID,
           let found = try? await find(externalID: imdbID, source: "imdb_id"),
           let movie = found.movieResults?.first {
            return movie.id
        }

        guard let title = query.searchTitle, !title.isEmpty else {
            throw TMDBError.noMatch(query.title ?? "this title")
        }

        var searchItems = [URLQueryItem(name: "query", value: title)]
        if let year = query.year {
            searchItems.append(URLQueryItem(name: "primary_release_year", value: String(year)))
        }

        let results: TMDBPagedResponse<TMDBMovieSummary> = try await client.get(
            TMDBPagedResponse<TMDBMovieSummary>.self,
            path: "search/movie",
            query: localizedQuery(searchItems),
            ttl: TTL.lookup
        )

        guard let best = bestMovieMatch(in: results.results, title: title, year: query.year) else {
            throw TMDBError.noMatch(title)
        }
        return best.id
    }

    private func resolveShowID(_ query: TMDBTitleQuery) async throws -> Int {
        if let id = query.showTmdbID { return id }
        if query.kind == .show, let id = query.tmdbID { return id }

        if let tvdbID = query.showTvdbID ?? (query.kind == .show ? query.tvdbID : nil),
           let found = try? await find(externalID: String(tvdbID), source: "tvdb_id"),
           let show = found.tvResults?.first {
            return show.id
        }

        if let imdbID = query.showImdbID ?? (query.kind == .show ? query.imdbID : nil),
           let found = try? await find(externalID: imdbID, source: "imdb_id"),
           let show = found.tvResults?.first {
            return show.id
        }

        // An episode's own IMDb id resolves to the episode, which names its series.
        if query.kind == .episode, let imdbID = query.imdbID,
           let found = try? await find(externalID: imdbID, source: "imdb_id"),
           let episode = found.tvEpisodeResults?.first, let showId = episode.showId {
            return showId
        }

        guard let title = query.searchTitle, !title.isEmpty else {
            throw TMDBError.noMatch(query.showTitle ?? query.title ?? "this series")
        }

        let results: TMDBPagedResponse<TMDBShowSummary> = try await client.get(
            TMDBPagedResponse<TMDBShowSummary>.self,
            path: "search/tv",
            query: localizedQuery([URLQueryItem(name: "query", value: title)]),
            ttl: TTL.lookup
        )

        guard let best = bestShowMatch(in: results.results, title: title) else {
            throw TMDBError.noMatch(title)
        }
        return best.id
    }

    private func resolveEpisodeContent(_ query: TMDBTitleQuery) async throws -> TMDBTitleContent {
        var seasonNumber = query.seasonNumber
        var episodeNumber = query.episodeNumber
        var showID: Int?

        // The episode's IMDb id is the most precise handle: it yields the series
        // plus the exact season/episode, even when Plex's numbering differs.
        if let imdbID = query.imdbID,
           let found = try? await find(externalID: imdbID, source: "imdb_id"),
           let episode = found.tvEpisodeResults?.first {
            showID = episode.showId
            seasonNumber = episode.seasonNumber ?? seasonNumber
            episodeNumber = episode.episodeNumber ?? episodeNumber
        }

        let resolvedShowID: Int
        if let showID {
            resolvedShowID = showID
        } else {
            resolvedShowID = try await resolveShowID(query)
        }

        let show = try await self.show(id: resolvedShowID)

        guard let season = seasonNumber, let number = episodeNumber else {
            return .show(show, episode: nil)
        }

        // A missing episode shouldn't cost the user the series information.
        let episode = try? await self.episode(showID: resolvedShowID, season: season, episode: number)
        return .show(show, episode: episode)
    }

    private func find(externalID: String, source: String) async throws -> TMDBFindResponse {
        try await client.get(
            TMDBFindResponse.self,
            path: "find/\(externalID)",
            query: localizedQuery([URLQueryItem(name: "external_source", value: source)]),
            ttl: TTL.lookup
        )
    }

    // MARK: Details

    func movie(id: Int) async throws -> TMDBMovieDetail {
        try await client.get(
            TMDBMovieDetail.self,
            path: "movie/\(id)",
            query: localizedQuery([
                URLQueryItem(
                    name: "append_to_response",
                    value: "credits,images,videos,keywords,external_ids,release_dates,recommendations,watch/providers"
                ),
                URLQueryItem(name: "include_image_language", value: "\(languageCode),null")
            ]),
            ttl: TTL.detail
        )
    }

    func show(id: Int) async throws -> TMDBShowDetail {
        try await client.get(
            TMDBShowDetail.self,
            path: "tv/\(id)",
            query: localizedQuery([
                URLQueryItem(
                    name: "append_to_response",
                    value: "aggregate_credits,images,videos,keywords,external_ids,content_ratings,recommendations,watch/providers"
                ),
                URLQueryItem(name: "include_image_language", value: "\(languageCode),null")
            ]),
            ttl: TTL.detail
        )
    }

    func episode(showID: Int, season: Int, episode: Int) async throws -> TMDBEpisodeDetail {
        try await client.get(
            TMDBEpisodeDetail.self,
            path: "tv/\(showID)/season/\(season)/episode/\(episode)",
            query: localizedQuery([
                URLQueryItem(name: "append_to_response", value: "credits,images,external_ids,videos")
            ]),
            ttl: TTL.detail
        )
    }

    func person(id: Int) async throws -> TMDBPersonDetail {
        guard isConfigured else { throw TMDBError.notConfigured }
        await loadConfigurationIfNeeded()

        return try await client.get(
            TMDBPersonDetail.self,
            path: "person/\(id)",
            query: localizedQuery([
                URLQueryItem(name: "append_to_response", value: "combined_credits,images,external_ids")
            ]),
            ttl: TTL.detail
        )
    }

    /// Finds a person by name, used when the cast list didn't carry a TMDB id.
    func searchPerson(named name: String) async throws -> TMDBPersonSummary {
        guard isConfigured else { throw TMDBError.notConfigured }

        let results: TMDBPagedResponse<TMDBPersonSummary> = try await client.get(
            TMDBPagedResponse<TMDBPersonSummary>.self,
            path: "search/person",
            query: localizedQuery([URLQueryItem(name: "query", value: name)]),
            ttl: TTL.lookup
        )

        let normalized = Self.normalize(name)
        let exact = results.results.first { Self.normalize($0.name ?? "") == normalized }
        guard let match = exact ?? results.results.first else {
            throw TMDBError.noMatch(name)
        }
        return match
    }

    /// The TMDB person id for a cast member of the current title, matched by
    /// name — cheaper and far more reliable than a global person search.
    func personID(named name: String, in content: TMDBTitleContent?) -> Int? {
        guard let content else { return nil }
        let normalized = Self.normalize(name)

        if let cast = content.cast.first(where: { Self.normalize($0.name) == normalized }) {
            return cast.id
        }
        if let crew = content.crew.first(where: { Self.normalize($0.name) == normalized }) {
            return crew.id
        }
        return nil
    }

    // MARK: Helpers

    private var languageCode: String {
        String(language.prefix(2))
    }

    private func localizedQuery(_ items: [URLQueryItem]) -> [URLQueryItem] {
        items + [URLQueryItem(name: "language", value: language)]
    }

    private func bestMovieMatch(in results: [TMDBMovieSummary], title: String, year: Int?) -> TMDBMovieSummary? {
        guard !results.isEmpty else { return nil }
        let normalized = Self.normalize(title)

        let scored = results.map { result -> (TMDBMovieSummary, Double) in
            var score = (result.popularity ?? 0) / 100
            if Self.normalize(result.title ?? "") == normalized { score += 10 }
            if Self.normalize(result.originalTitle ?? "") == normalized { score += 5 }
            if let year, let resultYear = result.year, Int(resultYear) == year { score += 8 }
            return (result, score)
        }
        return scored.max { $0.1 < $1.1 }?.0
    }

    private func bestShowMatch(in results: [TMDBShowSummary], title: String) -> TMDBShowSummary? {
        guard !results.isEmpty else { return nil }
        let normalized = Self.normalize(title)

        let scored = results.map { result -> (TMDBShowSummary, Double) in
            var score = (result.popularity ?? 0) / 100
            if Self.normalize(result.name ?? "") == normalized { score += 10 }
            if Self.normalize(result.originalName ?? "") == normalized { score += 5 }
            return (result, score)
        }
        return scored.max { $0.1 < $1.1 }?.0
    }

    /// Case-, accent- and punctuation-insensitive comparison, so "Renée
    /// Zellweger" matches "Renee Zellweger".
    static func normalize(_ value: String) -> String {
        value
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func currentRegion() -> String {
        if #available(iOS 16.0, *) {
            return Locale.current.region?.identifier ?? "US"
        }
        return Locale.current.regionCode ?? "US"
    }

    private static func currentLanguage() -> String {
        let preferred = Locale.preferredLanguages.first ?? "en-US"
        let parts = preferred.split(separator: "-")
        guard let code = parts.first else { return "en-US" }
        let region = parts.count > 1 ? String(parts[parts.count - 1]) : currentRegion()
        return "\(code)-\(region.uppercased())"
    }
}

// MARK: - Plex bridging

extension MovieMetadata {
    /// Everything Plex knows that could identify this item on TMDB.
    var tmdbQuery: TMDBTitleQuery {
        var query = TMDBTitleQuery()
        query.kind = isEpisode ? .episode : (type?.lowercased() == "show" ? .show : .movie)
        query.title = title
        query.showTitle = showTitle
        query.year = year == 0 ? nil : year
        query.seasonNumber = parentIndex
        query.episodeNumber = index

        query.imdbID = imdbID
        query.tmdbID = tmdbID
        query.tvdbID = tvdbID
        query.showTmdbID = showTmdbID
        query.showImdbID = showImdbID
        query.showTvdbID = showTvdbID

        return query
    }
}
