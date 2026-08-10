//
//  PlexModels.swift
//  RoleCall
//
//  Created by Eric on 7/28/25.
//

import Foundation

// MARK: - Plex Settings Model
struct PlexSettings: Codable {
    var serverIP: String = ""
    var plexToken: String = ""
    var tokenExpirationDate: Date?
    var username: String = "" // Store username for convenience

    var isTokenValid: Bool {
        // Don't check artificial expiration dates - let the actual API calls determine validity
        return !plexToken.isEmpty
    }

    var hasValidLogin: Bool {
        return !serverIP.isEmpty && !plexToken.isEmpty && isTokenValid
    }
}

// MARK: - Plex Authentication Response
struct PlexAuthResponse: Codable {
    let user: PlexUser

    struct PlexUser: Codable {
        let id: Int
        let uuid: String
        let email: String
        let title: String
        let username: String
        let authToken: String

        private enum CodingKeys: String, CodingKey {
            case id, uuid, email, title, username
            case authToken = "authToken"
        }
    }
}

// MARK: - Plex OAuth PIN Response
struct PlexPinResponse: Codable {
    let id: Int
    let code: String
    let authToken: String?
    let expiresAt: String?
    let createdAt: String?
    let updatedAt: String?
    let trusted: Bool?
    let clientIdentifier: String?
    
    var isAuthenticated: Bool {
        return authToken != nil && !(authToken ?? "").isEmpty
    }
}

// MARK: - Plex Server Capabilities Response
struct PlexCapabilitiesResponse: Codable {
    let mediaContainer: MediaContainer
    let product: String?
    let state: String?
    let title: String?
    let version: String?

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
        case product, state, title, version
    }

    struct MediaContainer: Codable {
        let size: Int?
        let allowCameraUpload: Bool?
        let allowChannelAccess: Bool?
        let allowMediaDeletion: Bool?
        let allowSharing: Bool?
        let allowSync: Bool?
        let allowTuners: Bool?
        let backgroundProcessing: Bool?
        let certificate: Bool?
        let companionProxy: Bool?
        let friendlyName: String?
        let version: String?
        let platform: String?
        let platformVersion: String?
        let machineIdentifier: String?
        let myPlex: Bool?
        let myPlexUsername: String?
        let myPlexSigninState: String?
        let myPlexSubscription: Bool?
        let multiuser: Bool?
        let transcoderAudio: Bool?
        let transcoderVideo: Bool?
        let transcoderSubtitles: Bool?
        let transcoderPhoto: Bool?
        let transcoderActiveVideoSessions: Int?
        let transcoderVideoResolutions: String?
        let transcoderVideoBitrates: String?
        let transcoderVideoQualities: String?
        let livetv: Int?
        let photoAutoTag: Bool?
        let voiceSearch: Bool?
        let pushNotifications: Bool?
    }
}


// MARK: - Plex Activities Response
struct PlexActivitiesResponse: Codable {
    let mediaContainer: ActivitiesContainer
    
    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }
    
    struct ActivitiesContainer: Codable {
        let size: Int
        let activity: [Activity]?
        
        private enum CodingKeys: String, CodingKey {
            case size
            case activity = "Activity"
        }
        
        struct Activity: Codable, Identifiable {
            let id: String
            let type: String?
            let cancellable: Int?
            let userID: Int?
            let title: String?
            let subtitle: String?
            let progress: Int?
            let context: [Context]?
            
            var isCancellable: Bool {
                return cancellable == 1
            }
            
            private enum CodingKeys: String, CodingKey {
                case id = "uuid"
                case type, cancellable, userID, title, subtitle, progress, context
            }
            
            struct Context: Codable {
                let librarySectionID: String?
            }
        }
    }
}

// MARK: - Plex Sessions Response
struct PlexSessionsResponse: Codable {
    let mediaContainer: SessionsContainer
    
    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }
    
    struct SessionsContainer: Codable {
        let size: Int
        let video: [VideoSession]?
        let track: [TrackSession]?
        
        private enum CodingKeys: String, CodingKey {
            case size
            case video = "Video"
            case track = "Track"
        }
    }
}

// MARK: - Video Session
struct VideoSession: Codable, Identifiable {
    let id: String
    let sessionKey: String?
    let title: String?
    let year: Int?
    let duration: Int?
    let viewOffset: Int?
    let user: SessionUser?
    let player: SessionPlayer?
    let transcodeSession: TranscodeSession?
    
    private enum CodingKeys: String, CodingKey {
        case id = "ratingKey"
        case sessionKey, title, year, duration, viewOffset, user, player, transcodeSession
    }
}

// MARK: - Track Session
struct TrackSession: Codable, Identifiable {
    let id: String
    let sessionKey: String?
    let title: String?
    let parentTitle: String?
    let grandparentTitle: String?
    let duration: Int?
    let viewOffset: Int?
    let user: SessionUser?
    let player: SessionPlayer?
    
    private enum CodingKeys: String, CodingKey {
        case id = "ratingKey"
        case sessionKey, title, parentTitle, grandparentTitle, duration, viewOffset, user, player
    }
}

// MARK: - Session User
struct SessionUser: Codable, Identifiable {
    let id: Int
    let title: String
    let thumb: String?
}

// MARK: - Session Player
struct SessionPlayer: Codable {
    let address: String?
    let device: String?
    let platform: String?
    let product: String?
    let state: String?
    let title: String?
    let version: String?
}

// MARK: - Transcode Session
struct TranscodeSession: Codable {
    let key: String?
    let progress: Double?
    let speed: Double?
    let duration: Int?
    let videoDecision: String?
    let audioDecision: String?
    let container: String?
    let videoCodec: String?
    let audioCodec: String?
}

// MARK: - Plex Movie Metadata Response
struct PlexMovieMetadataResponse: Codable {
    let mediaContainer: MovieMetadataContainer

    private enum CodingKeys: String, CodingKey {
        case mediaContainer = "MediaContainer"
    }

    struct MovieMetadataContainer: Codable {
        let size: Int
        let video: [MovieMetadata]?

        private enum CodingKeys: String, CodingKey {
            case size
            case video = "Video"
        }
    }
}

// MARK: - Movie Metadata
struct MovieMetadata: Codable, Identifiable {
    let id: String
    let title: String?
    let year: Int?
    let studio: String?
    let summary: String?
    let rating: Double?
    let audienceRating: Double?
    let audienceRatingImage: String?
    let contentRating: String?
    let duration: Int?
    let tagline: String?
    let thumb: String?
    let art: String?
    let originallyAvailableAt: String?
    let guid: String? // External metadata provider ID

    // TV episode fields (nil for movies)
    let type: String? // "movie", "episode", etc.
    let grandparentTitle: String? // Series name for an episode
    let parentTitle: String? // Season name for an episode
    let index: Int? // Episode number within its season
    let parentIndex: Int? // Season number
    // Legacy Plex agents put the series/season provider IDs here; the modern
    // agent uses opaque plex:// values, in which case these yield nothing and
    // the episode's own Guid entries do the work instead.
    var grandparentGuid: String? // Series GUID for an episode
    var parentGuid: String? // Season GUID for an episode

    // Cast and Crew. These are `var` so the XML parser can fill them in as the
    // child elements arrive, instead of rebuilding the whole struct each time.
    var roles: [MovieRole]?
    var directors: [MovieDirector]?
    var writers: [MovieWriter]?
    var genres: [MovieGenre]?
    var countries: [MovieCountry]?
    var ratings: [MovieRating]?
    var guids: [MovieGuid]? // External IDs array
    var ultraBlurColors: UltraBlurColors?

    private enum CodingKeys: String, CodingKey {
        case id = "ratingKey"
        case title, year, studio, summary, rating, audienceRating, audienceRatingImage, contentRating, duration, tagline, thumb, art, originallyAvailableAt, guid
        case type, grandparentTitle, parentTitle, index, parentIndex, grandparentGuid, parentGuid
        case roles = "Role"
        case directors = "Director"
        case writers = "Writer"
        case genres = "Genre"
        case countries = "Country"
        case ratings = "Rating"
        case guids = "Guid"
        case ultraBlurColors = "UltraBlurColors"
    }
    
    // MARK: - TV episode helpers

    /// True when the playing item is a TV episode rather than a movie.
    var isEpisode: Bool {
        if let type = type, !type.isEmpty {
            return type.lowercased() == "episode"
        }
        // Older/partial responses may omit `type`; a series name is the giveaway.
        return !(grandparentTitle ?? "").isEmpty
    }

    /// Series name when a TV episode is playing, otherwise nil.
    var showTitle: String? {
        guard isEpisode else { return nil }
        guard let grandparentTitle = grandparentTitle, !grandparentTitle.isEmpty else { return nil }
        return grandparentTitle
    }

    /// Compact season/episode label, e.g. "S2 E5". Falls back to the season
    /// name when Plex doesn't provide the numeric indexes.
    var seasonEpisodeLabel: String? {
        guard isEpisode else { return nil }
        if let parentIndex = parentIndex, let index = index {
            return "S\(parentIndex) E\(index)"
        }
        if let index = index {
            return "E\(index)"
        }
        guard let parentTitle = parentTitle, !parentTitle.isEmpty else { return nil }
        return parentTitle
    }

    /// Single-line title for sheets and navigation bars — "Show — Episode" for episodes.
    var displayTitle: String {
        let itemTitle = title ?? "Unknown Title"
        guard let showTitle = showTitle else { return itemTitle }
        return "\(showTitle) — \(itemTitle)"
    }

    // MARK: - External provider IDs

    /// IMDb ID of this item (the episode itself, for episodes).
    var imdbID: String? { externalID(schemes: ["imdb"]) }

    /// TMDB ID of this item. For an episode this is the *episode's* TMDB id,
    /// not the series — use `showTmdbID` for the series.
    var tmdbID: Int? { externalID(schemes: ["tmdb", "themoviedb"]).flatMap { Int($0) } }

    /// TVDB ID of this item.
    var tvdbID: Int? { externalID(schemes: ["tvdb", "thetvdb"]).flatMap { Int($0) } }

    /// Series-level IDs, available when the server used a legacy agent.
    var showImdbID: String? { Self.externalID(from: grandparentGuid, schemes: ["imdb"]) }
    var showTmdbID: Int? { Self.externalID(from: grandparentGuid, schemes: ["tmdb", "themoviedb"]).flatMap { Int($0) } }
    var showTvdbID: Int? { Self.externalID(from: grandparentGuid, schemes: ["tvdb", "thetvdb"]).flatMap { Int($0) } }

    /// Looks through the primary guid and the `Guid` array for a provider ID.
    private func externalID(schemes: [String]) -> String? {
        if let id = Self.externalID(from: guid, schemes: schemes) {
            return id
        }
        for entry in guids ?? [] {
            if let id = Self.externalID(from: entry.id, schemes: schemes) {
                return id
            }
        }
        return nil
    }

    /// Plex writes provider IDs as `imdb://tt1234567`, `tmdb://1585`, or with a
    /// legacy agent prefix like `com.plexapp.agents.thetvdb://73141/1/1?lang=en`.
    static func externalID(from guid: String?, schemes: [String]) -> String? {
        guard let guid, let separator = guid.range(of: "://") else { return nil }

        let scheme = guid[guid.startIndex..<separator.lowerBound].lowercased()
        guard schemes.contains(where: { scheme == $0 || scheme.hasSuffix(".\($0)") }) else { return nil }

        // Trim the query string and any trailing season/episode path components.
        var value = String(guid[separator.upperBound...])
        value = value.components(separatedBy: "?").first ?? value
        value = value.components(separatedBy: "/").first ?? value
        return value.isEmpty ? nil : value
    }
}

// MARK: - Movie GUID (External IDs)
struct MovieGuid: Codable, Identifiable {
    let id: String // The external ID like "imdb://tt1234567"
    
    private enum CodingKeys: String, CodingKey {
        case id
    }
}

// MARK: - Movie Role (Cast)
struct MovieRole: Codable, Identifiable {
    let id: String
    let tag: String // Actor name
    let role: String? // Character name
    let thumb: String? // Actor photo

    private enum CodingKeys: String, CodingKey {
        case id
        case tag, role, thumb
    }
}

// MARK: - Movie Director
struct MovieDirector: Codable, Identifiable {
    let id: String
    let tag: String // Director name
    let thumb: String? // Director photo

    private enum CodingKeys: String, CodingKey {
        case id
        case tag, thumb
    }
}

// MARK: - Movie Writer
struct MovieWriter: Codable, Identifiable {
    let id: String
    let tag: String // Writer name
    let thumb: String? // Writer photo

    private enum CodingKeys: String, CodingKey {
        case id
        case tag, thumb
    }
}

// MARK: - Movie Genre
struct MovieGenre: Codable, Identifiable {
    let id: String
    let tag: String // Genre name

    private enum CodingKeys: String, CodingKey {
        case id
        case tag
    }
}

// MARK: - Movie Country
struct MovieCountry: Codable, Identifiable {
    let id: String
    let tag: String // Country name

    private enum CodingKeys: String, CodingKey {
        case id
        case tag
    }
}

// MARK: - Movie Rating
struct MovieRating: Codable, Identifiable {
    let id: String?
    let image: String?
    let type: String?
    let value: Double?
    let count: Int?

    // Generate a computed ID based on image and type since XML doesn't provide one
    var computedId: String {
        return "\(image ?? "unknown")_\(type ?? "unknown")"
    }

    // Manual initializer for XML parsing
    init(id: String?, image: String?, type: String?, value: Double?, count: Int?) {
        self.id = id
        self.image = image
        self.type = type
        self.value = value
        self.count = count
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        print("🔍 DEBUG: Decoding MovieRating...")

        // Try to decode as XML attributes first, then fall back to elements
        self.id = try container.decodeIfPresent(String.self, forKey: .id)
        self.image = try container.decodeIfPresent(String.self, forKey: .image)
        self.type = try container.decodeIfPresent(String.self, forKey: .type)

        // Handle count which might be a string in XML
        if let countString = try container.decodeIfPresent(String.self, forKey: .count) {
            self.count = Int(countString)
        } else {
            self.count = try container.decodeIfPresent(Int.self, forKey: .count)
        }

        // Handle value which might be a string in XML
        if let valueString = try container.decodeIfPresent(String.self, forKey: .value) {
            self.value = Double(valueString)
        } else {
            self.value = try container.decodeIfPresent(Double.self, forKey: .value)
        }

        print("🔍 DEBUG: MovieRating decoded - image: \(self.image ?? "nil"), type: \(self.type ?? "nil"), value: \(self.value?.description ?? "nil"), count: \(self.count?.description ?? "nil")")
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case image, type, value, count
    }
}

// MARK: - Ultra Blur Colors
struct UltraBlurColors: Codable {
    let bottomLeft: String?
    let bottomRight: String?
    let topLeft: String?
    let topRight: String?
}

// MARK: - Plex Error Response
struct PlexErrorResponse: Codable {
    let errors: [PlexError]

    struct PlexError: Codable {
        let code: Int
        let message: String
        let status: Int
    }
}


// MARK: - Wyzie Subtitle Models
struct WyzieSubtitleResponse: Codable {
    let id: String
    let url: String
    let flagUrl: String
    let format: String
    let encoding: String
    let display: String
    let language: String
    let media: String
    let isHearingImpaired: Bool
    let source: String
}

