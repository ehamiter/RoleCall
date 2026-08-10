//
//  TMDBModels.swift
//  RoleCall
//
//  Codable models for The Movie Database (TMDB) API v3.
//
//  TMDB returns snake_case, so every model here is decoded with a
//  `.convertFromSnakeCase` decoder and property names are the camelCase form of
//  the JSON key. Two consequences worth remembering when editing this file:
//    • `iso_639_1` / `iso_3166_1` convert to `iso6391` / `iso31661`.
//    • `watch/providers` has no underscore, so it needs an explicit CodingKey.
//

import Foundation

// MARK: - Configuration

/// `/configuration` — image base URL and the size buckets TMDB serves.
struct TMDBConfiguration: Codable {
    let images: Images

    struct Images: Codable {
        let secureBaseUrl: String?
        let backdropSizes: [String]?
        let logoSizes: [String]?
        let posterSizes: [String]?
        let profileSizes: [String]?
        let stillSizes: [String]?
    }

    /// Baked-in values matching TMDB's published configuration, used until the
    /// live document arrives and if that request ever fails.
    static let fallback = TMDBConfiguration(
        images: Images(
            secureBaseUrl: "https://image.tmdb.org/t/p/",
            backdropSizes: ["w300", "w780", "w1280", "original"],
            logoSizes: ["w45", "w92", "w154", "w185", "w300", "w500", "original"],
            posterSizes: ["w92", "w154", "w185", "w342", "w500", "w780", "original"],
            profileSizes: ["w45", "w185", "h632", "original"],
            stillSizes: ["w92", "w185", "w300", "original"]
        )
    )
}

/// The kinds of artwork TMDB serves, each with its own size ladder.
enum TMDBImageKind {
    case poster, backdrop, profile, still, logo
}

/// Size buckets the app asks for, mapped onto TMDB's named sizes. Asking for
/// the smallest usable size keeps bandwidth (ours and theirs) down.
enum TMDBImageSize {
    case small, medium, large, original

    func name(for kind: TMDBImageKind) -> String {
        switch (kind, self) {
        case (_, .original): return "original"
        case (.poster, .small): return "w154"
        case (.poster, .medium): return "w342"
        case (.poster, .large): return "w500"
        case (.backdrop, .small): return "w300"
        case (.backdrop, .medium): return "w780"
        case (.backdrop, .large): return "w1280"
        case (.profile, .small): return "w45"
        case (.profile, .medium): return "w185"
        case (.profile, .large): return "h632"
        case (.still, .small): return "w92"
        case (.still, .medium): return "w185"
        case (.still, .large): return "w300"
        case (.logo, .small): return "w92"
        case (.logo, .medium): return "w185"
        case (.logo, .large): return "w300"
        }
    }
}

// MARK: - Authentication

/// `/authentication` — used to validate a user-supplied read access token.
struct TMDBAuthenticationResponse: Codable {
    let success: Bool?
    let statusMessage: String?
    let statusCode: Int?
}

// MARK: - Find / Search

/// `/find/{external_id}` — resolves an IMDb or TVDB id into TMDB entities.
struct TMDBFindResponse: Codable {
    let movieResults: [TMDBMovieSummary]?
    let personResults: [TMDBPersonSummary]?
    let tvResults: [TMDBShowSummary]?
    let tvEpisodeResults: [TMDBFoundEpisode]?
}

struct TMDBFoundEpisode: Codable {
    let id: Int
    let name: String?
    let overview: String?
    let showId: Int?
    let seasonNumber: Int?
    let episodeNumber: Int?
    let stillPath: String?
    let airDate: String?
}

struct TMDBPagedResponse<Element: Codable>: Codable {
    let page: Int?
    let results: [Element]
    let totalPages: Int?
    let totalResults: Int?
}

struct TMDBMovieSummary: Codable, Identifiable {
    let id: Int
    let title: String?
    let originalTitle: String?
    let overview: String?
    let releaseDate: String?
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double?
    let voteCount: Int?
    let popularity: Double?
    let adult: Bool?
    let genreIds: [Int]?

    var year: String? { TMDBDate.year(from: releaseDate) }
}

struct TMDBShowSummary: Codable, Identifiable {
    let id: Int
    let name: String?
    let originalName: String?
    let overview: String?
    let firstAirDate: String?
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double?
    let voteCount: Int?
    let popularity: Double?
    let genreIds: [Int]?

    var year: String? { TMDBDate.year(from: firstAirDate) }
}

struct TMDBPersonSummary: Codable, Identifiable {
    let id: Int
    let name: String?
    let profilePath: String?
    let knownForDepartment: String?
    let popularity: Double?
    let gender: Int?
}

// MARK: - Shared sub-objects

struct TMDBGenre: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
}

struct TMDBProductionCompany: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let logoPath: String?
    let originCountry: String?
}

struct TMDBProductionCountry: Codable, Identifiable, Hashable {
    let iso31661: String?
    let name: String

    var id: String { iso31661 ?? name }
}

struct TMDBSpokenLanguage: Codable, Identifiable, Hashable {
    let iso6391: String?
    let name: String?
    let englishName: String?

    var id: String { iso6391 ?? englishName ?? name ?? UUID().uuidString }
    var displayName: String? {
        if let englishName, !englishName.isEmpty { return englishName }
        if let name, !name.isEmpty { return name }
        return iso6391?.uppercased()
    }
}

struct TMDBCollection: Codable, Identifiable {
    let id: Int
    let name: String
    let posterPath: String?
    let backdropPath: String?
}

struct TMDBKeyword: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
}

/// Movie keywords arrive under `keywords`, TV keywords under `results`.
struct TMDBKeywordsResponse: Codable {
    let keywords: [TMDBKeyword]

    private enum CodingKeys: String, CodingKey {
        case keywords, results
    }

    init(keywords: [TMDBKeyword]) {
        self.keywords = keywords
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let keywords = try container.decodeIfPresent([TMDBKeyword].self, forKey: .keywords) {
            self.keywords = keywords
        } else {
            self.keywords = try container.decodeIfPresent([TMDBKeyword].self, forKey: .results) ?? []
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(keywords, forKey: .keywords)
    }
}

struct TMDBExternalIDs: Codable {
    let imdbId: String?
    let tvdbId: Int?
    let wikidataId: String?
    let facebookId: String?
    let instagramId: String?
    let twitterId: String?
    let tiktokId: String?
    let youtubeId: String?

    /// Public profile links, ready to render as tappable rows.
    var links: [TMDBExternalLink] {
        var links: [TMDBExternalLink] = []
        func add(_ label: String, _ symbol: String, _ url: String?) {
            guard let url, !url.isEmpty else { return }
            links.append(TMDBExternalLink(label: label, url: url, symbol: symbol))
        }

        if let imdbId, !imdbId.isEmpty {
            let path = imdbId.hasPrefix("nm") ? "name" : "title"
            add("IMDb", "film", "https://www.imdb.com/\(path)/\(imdbId)/")
        }
        if let instagramId, !instagramId.isEmpty { add("Instagram", "camera", "https://instagram.com/\(instagramId)") }
        if let twitterId, !twitterId.isEmpty { add("X", "at", "https://x.com/\(twitterId)") }
        if let facebookId, !facebookId.isEmpty { add("Facebook", "person.2", "https://facebook.com/\(facebookId)") }
        if let tiktokId, !tiktokId.isEmpty { add("TikTok", "music.note", "https://tiktok.com/@\(tiktokId)") }
        if let youtubeId, !youtubeId.isEmpty { add("YouTube", "play.rectangle", "https://youtube.com/\(youtubeId)") }
        if let wikidataId, !wikidataId.isEmpty { add("Wikidata", "book", "https://www.wikidata.org/wiki/\(wikidataId)") }
        return links
    }
}

struct TMDBExternalLink: Identifiable {
    let label: String
    let url: String
    let symbol: String

    var id: String { label }
    var destination: URL? { URL(string: url) }
}

struct TMDBImage: Codable, Identifiable, Hashable {
    let filePath: String
    let width: Int?
    let height: Int?
    let aspectRatio: Double?
    let voteAverage: Double?
    let voteCount: Int?
    let iso6391: String?

    var id: String { filePath }
}

struct TMDBImagesResponse: Codable {
    let backdrops: [TMDBImage]?
    let posters: [TMDBImage]?
    let logos: [TMDBImage]?
    let profiles: [TMDBImage]?
    let stills: [TMDBImage]?
}

struct TMDBVideo: Codable, Identifiable {
    let id: String
    let key: String
    let name: String?
    let site: String?
    let type: String?
    let official: Bool?
    let publishedAt: String?
    let size: Int?

    var isYouTube: Bool { site?.lowercased() == "youtube" }

    var watchURL: URL? {
        guard isYouTube else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(key)")
    }

    var thumbnailURL: URL? {
        guard isYouTube else { return nil }
        return URL(string: "https://img.youtube.com/vi/\(key)/mqdefault.jpg")
    }
}

struct TMDBVideosResponse: Codable {
    let results: [TMDBVideo]

    /// Trailers and teasers first, official uploads ahead of fan posts.
    var featured: [TMDBVideo] {
        let rank: (TMDBVideo) -> Int = { video in
            switch video.type?.lowercased() {
            case "trailer": return 0
            case "teaser": return 1
            case "clip": return 2
            case "featurette": return 3
            default: return 4
            }
        }
        return results
            .filter { $0.isYouTube }
            .sorted { lhs, rhs in
                if rank(lhs) != rank(rhs) { return rank(lhs) < rank(rhs) }
                return (lhs.official ?? false) && !(rhs.official ?? false)
            }
    }
}

// MARK: - Credits

struct TMDBCredits: Codable {
    let cast: [TMDBCastMember]?
    let crew: [TMDBCrewMember]?
    let guestStars: [TMDBCastMember]?
}

struct TMDBCastMember: Codable, Identifiable {
    let id: Int
    let name: String
    let originalName: String?
    let character: String?
    let creditId: String?
    let order: Int?
    let profilePath: String?
    let knownForDepartment: String?
    let popularity: Double?
    let gender: Int?
    /// Present on TV `aggregate_credits`, where one person can hold several roles.
    let roles: [TMDBAggregateRole]?
    let totalEpisodeCount: Int?

    /// The character to display, whichever credit shape it arrived in.
    var displayCharacter: String? {
        if let character, !character.isEmpty { return character }
        let names = (roles ?? []).compactMap { $0.character }.filter { !$0.isEmpty }
        return names.isEmpty ? nil : names.joined(separator: " / ")
    }

    var episodeCount: Int? {
        totalEpisodeCount ?? roles?.compactMap { $0.episodeCount }.max()
    }
}

struct TMDBAggregateRole: Codable {
    let creditId: String?
    let character: String?
    let episodeCount: Int?
}

struct TMDBCrewMember: Codable, Identifiable {
    let id: Int
    let name: String
    let job: String?
    let department: String?
    let creditId: String?
    let profilePath: String?
    let popularity: Double?
    /// Present on TV `aggregate_credits`.
    let jobs: [TMDBAggregateJob]?
    let totalEpisodeCount: Int?

    var displayJob: String? {
        if let job, !job.isEmpty { return job }
        let names = (jobs ?? []).compactMap { $0.job }.filter { !$0.isEmpty }
        return names.isEmpty ? department : names.joined(separator: ", ")
    }

    /// Stable across the several crew rows one person can occupy.
    var rowId: String { creditId ?? "\(id)-\(displayJob ?? "crew")" }
}

struct TMDBAggregateJob: Codable {
    let creditId: String?
    let job: String?
    let episodeCount: Int?
}

// MARK: - Release dates & content ratings

struct TMDBReleaseDatesResponse: Codable {
    let results: [CountryReleases]

    struct CountryReleases: Codable {
        let iso31661: String?
        let releaseDates: [Release]?
    }

    struct Release: Codable {
        let certification: String?
        let releaseDate: String?
        let type: Int?
        let note: String?
    }

    /// Certification for a region, ignoring the blank entries TMDB often carries.
    func certification(for region: String) -> String? {
        guard let country = results.first(where: { $0.iso31661 == region }) else { return nil }
        return (country.releaseDates ?? [])
            .compactMap { $0.certification }
            .first { !$0.isEmpty }
    }
}

struct TMDBContentRatingsResponse: Codable {
    let results: [Entry]

    struct Entry: Codable {
        let iso31661: String?
        let rating: String?
    }

    func rating(for region: String) -> String? {
        results.first { $0.iso31661 == region }?.rating.flatMap { $0.isEmpty ? nil : $0 }
    }
}

// MARK: - Watch providers

/// `watch/providers` — supplied to TMDB by JustWatch, whose attribution is
/// required wherever these results are displayed.
struct TMDBWatchProvidersResponse: Codable {
    let results: [String: TMDBWatchProviderRegion]

    func region(_ code: String) -> TMDBWatchProviderRegion? { results[code] }
}

struct TMDBWatchProviderRegion: Codable {
    let link: String?
    let flatrate: [TMDBWatchProvider]?
    let rent: [TMDBWatchProvider]?
    let buy: [TMDBWatchProvider]?
    let ads: [TMDBWatchProvider]?
    let free: [TMDBWatchProvider]?

    /// Provider groups in display order, empty groups dropped.
    var groups: [TMDBWatchProviderGroup] {
        [
            TMDBWatchProviderGroup(label: "Stream", providers: flatrate ?? []),
            TMDBWatchProviderGroup(label: "Free", providers: free ?? []),
            TMDBWatchProviderGroup(label: "With Ads", providers: ads ?? []),
            TMDBWatchProviderGroup(label: "Rent", providers: rent ?? []),
            TMDBWatchProviderGroup(label: "Buy", providers: buy ?? [])
        ].filter { !$0.providers.isEmpty }
    }

    var isEmpty: Bool { groups.isEmpty }
}

struct TMDBWatchProviderGroup: Identifiable {
    let label: String
    let providers: [TMDBWatchProvider]

    var id: String { label }
}

struct TMDBWatchProvider: Codable, Identifiable, Hashable {
    let providerId: Int
    let providerName: String
    let logoPath: String?
    let displayPriority: Int?

    var id: Int { providerId }
}

// MARK: - Movie detail

/// `/movie/{id}` with `append_to_response`.
struct TMDBMovieDetail: Codable, Identifiable {
    let id: Int
    let imdbId: String?
    let title: String
    let originalTitle: String?
    let originalLanguage: String?
    let tagline: String?
    let overview: String?
    let releaseDate: String?
    let runtime: Int?
    let status: String?
    let homepage: String?
    let adult: Bool?
    let budget: Int?
    let revenue: Int?
    let popularity: Double?
    let voteAverage: Double?
    let voteCount: Int?
    let posterPath: String?
    let backdropPath: String?
    let genres: [TMDBGenre]?
    let productionCompanies: [TMDBProductionCompany]?
    let productionCountries: [TMDBProductionCountry]?
    let spokenLanguages: [TMDBSpokenLanguage]?
    let belongsToCollection: TMDBCollection?

    // Appended responses
    let credits: TMDBCredits?
    let images: TMDBImagesResponse?
    let videos: TMDBVideosResponse?
    let keywords: TMDBKeywordsResponse?
    let externalIds: TMDBExternalIDs?
    let releaseDates: TMDBReleaseDatesResponse?
    let recommendations: TMDBPagedResponse<TMDBMovieSummary>?
    let similar: TMDBPagedResponse<TMDBMovieSummary>?
    let watchProviders: TMDBWatchProvidersResponse?

    // Raw values match the property names because the decoder already converted
    // snake_case; only `watch/providers` needs spelling out.
    private enum CodingKeys: String, CodingKey {
        case id, imdbId, title, originalTitle, originalLanguage, tagline, overview
        case releaseDate, runtime, status, homepage, adult, budget, revenue, popularity
        case voteAverage, voteCount, posterPath, backdropPath, genres
        case productionCompanies, productionCountries, spokenLanguages, belongsToCollection
        case credits, images, videos, keywords, externalIds, releaseDates, recommendations, similar
        case watchProviders = "watch/providers"
    }

    var year: String? { TMDBDate.year(from: releaseDate) }
}

// MARK: - TV detail

/// `/tv/{id}` with `append_to_response`.
struct TMDBShowDetail: Codable, Identifiable {
    let id: Int
    let name: String
    let originalName: String?
    let originalLanguage: String?
    let tagline: String?
    let overview: String?
    let firstAirDate: String?
    let lastAirDate: String?
    let episodeRunTime: [Int]?
    let numberOfSeasons: Int?
    let numberOfEpisodes: Int?
    let status: String?
    let type: String?
    let inProduction: Bool?
    let homepage: String?
    let popularity: Double?
    let voteAverage: Double?
    let voteCount: Int?
    let posterPath: String?
    let backdropPath: String?
    let genres: [TMDBGenre]?
    let networks: [TMDBProductionCompany]?
    let productionCompanies: [TMDBProductionCompany]?
    let productionCountries: [TMDBProductionCountry]?
    let spokenLanguages: [TMDBSpokenLanguage]?
    let createdBy: [TMDBPersonSummary]?
    let seasons: [TMDBSeasonSummary]?
    let lastEpisodeToAir: TMDBEpisodeSummary?
    let nextEpisodeToAir: TMDBEpisodeSummary?

    // Appended responses
    let aggregateCredits: TMDBCredits?
    let credits: TMDBCredits?
    let images: TMDBImagesResponse?
    let videos: TMDBVideosResponse?
    let keywords: TMDBKeywordsResponse?
    let externalIds: TMDBExternalIDs?
    let contentRatings: TMDBContentRatingsResponse?
    let recommendations: TMDBPagedResponse<TMDBShowSummary>?
    let similar: TMDBPagedResponse<TMDBShowSummary>?
    let watchProviders: TMDBWatchProvidersResponse?

    private enum CodingKeys: String, CodingKey {
        case id, name, originalName, originalLanguage, tagline, overview
        case firstAirDate, lastAirDate, episodeRunTime, numberOfSeasons, numberOfEpisodes
        case status, type, inProduction, homepage, popularity, voteAverage, voteCount
        case posterPath, backdropPath, genres, networks, productionCompanies
        case productionCountries, spokenLanguages, createdBy, seasons
        case lastEpisodeToAir, nextEpisodeToAir
        case aggregateCredits, credits, images, videos, keywords, externalIds
        case contentRatings, recommendations, similar
        case watchProviders = "watch/providers"
    }

    /// Aggregate credits span the whole run, so prefer them over season credits.
    var bestCredits: TMDBCredits? { aggregateCredits ?? credits }

    var year: String? { TMDBDate.year(from: firstAirDate) }

    /// "2019 – 2023", or "2019 –" while a show is still in production.
    var airYearRange: String? {
        guard let start = year else { return nil }
        if inProduction == true { return "\(start) –" }
        guard let end = TMDBDate.year(from: lastAirDate), end != start else { return start }
        return "\(start) – \(end)"
    }
}

struct TMDBSeasonSummary: Codable, Identifiable {
    let id: Int
    let name: String?
    let overview: String?
    let seasonNumber: Int?
    let episodeCount: Int?
    let airDate: String?
    let posterPath: String?
    let voteAverage: Double?
}

struct TMDBEpisodeSummary: Codable, Identifiable {
    let id: Int
    let name: String?
    let overview: String?
    let seasonNumber: Int?
    let episodeNumber: Int?
    let airDate: String?
    let stillPath: String?
    let voteAverage: Double?
    let runtime: Int?
}

/// `/tv/{id}/season/{n}/episode/{n}` with `append_to_response`.
struct TMDBEpisodeDetail: Codable, Identifiable {
    let id: Int
    let name: String?
    let overview: String?
    let airDate: String?
    let episodeNumber: Int?
    let seasonNumber: Int?
    let runtime: Int?
    let stillPath: String?
    let voteAverage: Double?
    let voteCount: Int?
    let guestStars: [TMDBCastMember]?
    let crew: [TMDBCrewMember]?

    // Appended responses
    let credits: TMDBCredits?
    let images: TMDBImagesResponse?
    let externalIds: TMDBExternalIDs?
    let videos: TMDBVideosResponse?

    /// Guest stars live at the top level on the episode endpoint and inside
    /// `credits` when appended; take whichever came back.
    var allGuestStars: [TMDBCastMember] {
        guestStars ?? credits?.guestStars ?? []
    }

    var episodeCrew: [TMDBCrewMember] {
        crew ?? credits?.crew ?? []
    }
}

// MARK: - Person detail

/// `/person/{id}` with `append_to_response`.
struct TMDBPersonDetail: Codable, Identifiable {
    let id: Int
    let name: String
    let biography: String?
    let birthday: String?
    let deathday: String?
    let placeOfBirth: String?
    let knownForDepartment: String?
    let alsoKnownAs: [String]?
    let gender: Int?
    let homepage: String?
    let imdbId: String?
    let popularity: Double?
    let profilePath: String?
    let adult: Bool?

    // Appended responses
    let combinedCredits: TMDBPersonCredits?
    let images: TMDBImagesResponse?
    let externalIds: TMDBExternalIDs?

    var genderDescription: String? {
        switch gender {
        case 1: return "Female"
        case 2: return "Male"
        case 3: return "Non-binary"
        default: return nil
        }
    }
}

struct TMDBPersonCredits: Codable {
    let cast: [TMDBPersonCredit]?
    let crew: [TMDBPersonCredit]?
}

/// One row of `combined_credits`; movies and shows share the array and are
/// distinguished by `media_type`.
struct TMDBPersonCredit: Codable, Identifiable {
    let id: Int
    let creditId: String?
    let mediaType: String?
    let title: String?
    let name: String?
    let originalTitle: String?
    let originalName: String?
    let character: String?
    let job: String?
    let department: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let firstAirDate: String?
    let voteAverage: Double?
    let voteCount: Int?
    let popularity: Double?
    let episodeCount: Int?
    let adult: Bool?

    var isTV: Bool { mediaType?.lowercased() == "tv" }

    var displayTitle: String { title ?? name ?? "Untitled" }

    var date: String? { releaseDate ?? firstAirDate }

    var year: String? { TMDBDate.year(from: date) }

    /// A credit can appear several times (different jobs) — key rows on the credit id.
    var rowId: String { creditId ?? "\(mediaType ?? "media")-\(id)" }

    /// Sort weight favouring popular work that also has enough votes to trust.
    var prominence: Double {
        let votes = Double(voteCount ?? 0)
        let rating = voteAverage ?? 0
        let pop = popularity ?? 0
        return pop + rating * log10(votes + 1) * 2
    }
}

// MARK: - Date helpers

enum TMDBDate {
    /// TMDB dates are "yyyy-MM-dd"; anything shorter isn't a usable year.
    static func year(from date: String?) -> String? {
        guard let date, date.count >= 4 else { return nil }
        let year = String(date.prefix(4))
        return Int(year) == nil ? nil : year
    }

    static func parse(_ date: String?) -> Date? {
        guard let date, !date.isEmpty else { return nil }
        return formatter.date(from: date)
    }

    /// Long-form ("December 20, 1946") for display.
    static func longString(from date: String?) -> String? {
        guard let parsed = parse(date) else { return date }
        return displayFormatter.string(from: parsed)
    }

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let displayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter
    }()
}

// MARK: - Errors

enum TMDBError: LocalizedError {
    case notConfigured
    case invalidURL
    case unauthorized
    case notFound
    case rateLimited
    case httpError(Int)
    case decodingError(Error)
    case networkError(Error)
    case noMatch(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "No TMDB API key. Add a TMDB API Read Access Token in Settings to see extended details."
        case .invalidURL:
            return "Invalid TMDB request URL."
        case .unauthorized:
            return "TMDB rejected the API key. Check the Read Access Token in Settings."
        case .notFound:
            return "TMDB has no record for this item."
        case .rateLimited:
            return "TMDB is rate limiting requests. Try again in a moment."
        case .httpError(let code):
            return "TMDB returned HTTP \(code)."
        case .decodingError(let error):
            return "Couldn't read the TMDB response: \(error.localizedDescription)"
        case .networkError(let error):
            return "Network error talking to TMDB: \(error.localizedDescription)"
        case .noMatch(let title):
            return "Couldn't match \"\(title)\" to a TMDB entry."
        }
    }
}
