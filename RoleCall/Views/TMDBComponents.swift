//
//  TMDBComponents.swift
//  RoleCall
//
//  Small building blocks shared by the TMDB-backed detail screens.
//

import SwiftUI

// MARK: - Routes

/// A person to open a detail sheet for. `personID` is nil when only Plex knew
/// about them, in which case the detail view looks them up by name.
struct PersonRoute: Identifiable {
    let name: String
    var personID: Int?
    var character: String?
    var fallbackImageURL: URL?

    var id: String { "\(personID.map(String.init) ?? "name")-\(name)" }
}

/// A TMDB movie or series to open a detail sheet for.
struct TitleRoute: Identifiable {
    enum Kind: String {
        case movie, show
    }

    let kind: Kind
    let tmdbID: Int
    let title: String

    var id: String { "\(kind.rawValue)-\(tmdbID)" }
}

// MARK: - Plex images

/// Builds URLs for artwork hosted by the Plex server, which needs the server
/// address and auth token appended.
struct PlexImageResolver {
    let serverIP: String
    let token: String

    func url(for path: String?) -> URL? {
        guard let path, !path.isEmpty else { return nil }

        // Plex sometimes hands back fully-qualified metadata-static.plex.tv URLs.
        if path.hasPrefix("http://") || path.hasPrefix("https://") {
            return URL(string: path)
        }

        guard !serverIP.isEmpty else { return nil }
        return URL(string: "http://\(serverIP):32400\(path)?X-Plex-Token=\(token)")
    }
}

// MARK: - Cards & sections

/// A titled card. Every detail screen is a stack of these.
struct DetailSection<Content: View>: View {
    let title: String?
    let footnote: String?
    let content: Content

    init(_ title: String? = nil, footnote: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footnote = footnote
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title)
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            content

            if let footnote {
                Text(footnote)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thickMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Label/value row used throughout the detail cards. Unlike the form-style
/// `DetailRow` in ServerCapabilitiesView, this keeps a fixed label column so
/// long values wrap cleanly underneath each other.
struct DetailFactRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundColor(.secondary)
                .frame(width: 104, alignment: .leading)

            Text(value)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Images

/// AsyncImage with a consistent placeholder, so a missing poster still holds
/// its place in the layout instead of collapsing the row.
struct RemoteImage: View {
    let url: URL?
    var symbol: String = "film"
    var contentMode: ContentMode = .fill

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            case .empty:
                placeholder(showsProgress: url != nil)
            default:
                placeholder(showsProgress: false)
            }
        }
    }

    @ViewBuilder
    private func placeholder(showsProgress: Bool) -> some View {
        ZStack {
            Color.gray.opacity(0.18)
            if showsProgress {
                ProgressView()
            } else {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundColor(.gray.opacity(0.6))
            }
        }
    }
}

/// A poster-shaped tile with a caption, used in every horizontal carousel.
struct PosterTile: View {
    let url: URL?
    let title: String
    var subtitle: String?
    var detail: String?
    var width: CGFloat = 110
    var symbol: String = "film"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RemoteImage(url: url, symbol: symbol)
                .frame(width: width, height: width * 3 / 2)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            Text(title)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundColor(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }

            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .frame(width: width, alignment: .leading)
    }
}

// MARK: - Pills & badges

struct Pill: View {
    let text: String
    var tint: Color = .blue

    var body: some View {
        Text(text)
            .font(.caption)
            .fontWeight(.medium)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(tint.opacity(0.2))
            .foregroundColor(tint)
            .clipShape(Capsule())
    }
}

/// TMDB's score, shown the way TMDB shows it: a percentage out of 100.
struct TMDBScoreBadge: View {
    let score: Double
    var voteCount: Int?

    private var percent: Int { Int((score * 10).rounded()) }

    private var tint: Color {
        switch percent {
        case 70...: return .green
        case 40..<70: return .yellow
        default: return .red
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(tint.opacity(0.25), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: min(max(score / 10, 0), 1))
                    .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(percent)")
                    .font(.caption2)
                    .fontWeight(.bold)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 1) {
                Text("TMDB score")
                    .font(.caption)
                    .fontWeight(.semibold)
                if let voteCount, voteCount > 0 {
                    Text("\(voteCount.formattedWithSeparator) votes")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
    }
}

/// Prompt shown wherever TMDB data would appear but no API key is configured.
struct TMDBUnavailableNotice: View {
    var message: String = "Add a TMDB API Read Access Token in Settings to see biographies, filmographies, artwork and streaming availability."

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "key.slash")
                .font(.title2)
                .foregroundColor(.secondary)

            Text("Extended details unavailable")
                .font(.subheadline)
                .fontWeight(.semibold)

            Text(message)
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Attribution TMDB asks integrations to display.
struct TMDBAttributionFooter: View {
    var body: some View {
        VStack(spacing: 4) {
            Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
            if let url = URL(string: "https://www.themoviedb.org/") {
                Link("themoviedb.org", destination: url)
            }
        }
        .font(.caption2)
        .foregroundColor(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }
}

// MARK: - Errors & loading

struct DetailErrorView: View {
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 44))
                .foregroundColor(.orange)

            Text("Couldn't load details")
                .font(.title3)
                .fontWeight(.semibold)

            Text(message)
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            if let retry {
                Button("Try Again", action: retry)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Body text that starts clamped and expands on tap — biographies and plot
/// summaries are often several screens long.
struct ExpandableText: View {
    let text: String
    var lineLimit: Int = 6

    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.body)
                .lineSpacing(4)
                .lineLimit(isExpanded ? nil : lineLimit)
                .fixedSize(horizontal: false, vertical: true)

            if text.count > 280 {
                Button(isExpanded ? "Show less" : "Show more") {
                    withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
                }
                .font(.caption.weight(.semibold)) // ✦ the .fontWeight view modifier is iOS 16+
            }
        }
    }
}

// MARK: - Rating chips

/// One rating chip's data, so a heterogeneous chip list can flow as Identifiable items.
enum RatingChipModel: Identifiable {
    case rottenTomatoes(rating: MovieRating, value: Double)
    case imdb(id: String, value: Double?, url: URL?)
    case tmdb(value: Double, url: URL?)

    var id: String {
        switch self {
        case .rottenTomatoes(let rating, _): return "rt-\(rating.computedId)"
        case .imdb(let id, _, _): return "imdb-\(id)"
        case .tmdb: return "tmdb"
        }
    }
}

/// The rating chips shown on the now-playing card and the title detail sheet:
/// Rotten Tomatoes and IMDb from Plex's own metadata, TMDB from the API.
struct RatingChipsView: View {
    let ratings: [MovieRating]
    var imdbID: String?
    var tmdbScore: Double?
    var tmdbURL: URL?

    var body: some View {
        WrappingFlowLayout(chips, spacing: 8) { chip in
            switch chip {
            case .rottenTomatoes(let rating, let value):
                rottenTomatoesChip(rating: rating, value: value)
            case .imdb(_, let value, let url):
                imdbChip(value: value, url: url)
            case .tmdb(let value, let url):
                tmdbChip(value: value, url: url)
            }
        }
    }

    var isEmpty: Bool { chips.isEmpty }

    private var chips: [RatingChipModel] {
        let imdbURL = imdbID.flatMap { URL(string: "https://www.imdb.com/title/\($0)/") }
        let rtRatings = ratings.filter { $0.image?.contains("rottentomatoes") == true }
        let imdbRatings = ratings.filter { $0.image?.contains("imdb") == true }

        var chips: [RatingChipModel] = rtRatings.compactMap { rating in
            rating.value.map { .rottenTomatoes(rating: rating, value: $0) }
        }
        chips += imdbRatings.map { .imdb(id: $0.computedId, value: $0.value, url: imdbURL) }
        if imdbRatings.isEmpty, let url = imdbURL {
            chips.append(.imdb(id: "imdb-link", value: nil, url: url))
        }
        if let tmdbScore, tmdbScore > 0 {
            chips.append(.tmdb(value: tmdbScore, url: tmdbURL))
        }
        return chips
    }

    // ✦ Shared capsule chip — consistent styling & a comfortable, legible 36pt height for every rating source.
    @ViewBuilder
    private func ratingChip<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 5) {
            content()
        }
        .font(.subheadline.weight(.semibold)) // ✦ weight folded into Font (iOS 15-safe; the .fontWeight view modifier is iOS 16+)
        .foregroundColor(.primary)
        .padding(.horizontal, 12)
        .frame(minHeight: 36) // ✦ uniform, easy-to-read chip height
        .background(Color(.tertiarySystemFill), in: Capsule()) // ✦ single consistent surface, adapts to dark mode
    }

    // ✦ Rotten Tomatoes chip — tomato for critics, audience icon otherwise.
    @ViewBuilder
    private func rottenTomatoesChip(rating: MovieRating, value: Double) -> some View {
        ratingChip {
            if rating.type == "critic" {
                Text((value >= 6.0) ? "🍅" : "🟢") // ✦ fresh vs. rotten at a glance
            } else {
                Image(systemName: "person.2.fill")
                    .foregroundColor(.orange)
            }
            Text(Self.format(value))
        }
    }

    // ✦ IMDb chip — recognizable gold badge with dark text (high contrast) and a full-chip tap target.
    @ViewBuilder
    private func imdbChip(value: Double?, url: URL?) -> some View {
        let chip = ratingChip {
            Text("IMDb")
                .font(.caption)
                .fontWeight(.heavy)
                .foregroundColor(.black) // ✦ legible dark-on-gold like the real IMDb badge
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(
                    Color(red: 0.96, green: 0.78, blue: 0.0),
                    in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                )

            if let value {
                Text("\(Self.format(value)) / 10") // ✦ spell out the scale for clarity
            } else {
                Text("View")
            }

            if url != nil {
                Image(systemName: "arrow.up.right")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }

        if let url {
            Link(destination: url) { chip }
                .contentShape(Capsule())
        } else {
            chip
        }
    }

    // ✦ TMDB chip — the brand's teal-to-green badge, matching the IMDb chip's shape.
    @ViewBuilder
    private func tmdbChip(value: Double, url: URL?) -> some View {
        let chip = ratingChip {
            Text("TMDB")
                .font(.caption)
                .fontWeight(.heavy)
                .foregroundColor(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.05, green: 0.71, blue: 0.85), Color(red: 0.11, green: 0.85, blue: 0.60)],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                )

            Text("\(Self.format(value)) / 10")

            if url != nil {
                Image(systemName: "arrow.up.right")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }

        if let url {
            Link(destination: url) { chip }
                .contentShape(Capsule())
        } else {
            chip
        }
    }

    private static func format(_ value: Double) -> String {
        (value.isNaN || value.isInfinite) ? "N/A" : String(format: "%.1f", value)
    }
}

// MARK: - Layouts

/// Lays pill-shaped items out left-to-right, wrapping on available width.
/// iOS 15-safe (the Layout protocol is iOS 16+).
struct WrappingFlowLayout<Data: RandomAccessCollection, Content: View>: View where Data.Element: Identifiable {
    let items: Data
    let spacing: CGFloat
    let content: (Data.Element) -> Content

    @State private var totalHeight: CGFloat = .zero

    init(_ items: Data, spacing: CGFloat = 8, @ViewBuilder content: @escaping (Data.Element) -> Content) {
        self.items = items
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        GeometryReader { geo in
            generate(in: geo)
        }
        .frame(height: totalHeight)
    }

    private func generate(in g: GeometryProxy) -> some View {
        var width = CGFloat.zero
        var height = CGFloat.zero
        return ZStack(alignment: .topLeading) {
            ForEach(items) { item in
                content(item)
                    .alignmentGuide(.leading) { d in
                        if abs(width - d.width) > g.size.width { // ✦ doesn't fit — wrap to next line
                            width = 0
                            height -= d.height + spacing
                        }
                        let result = width
                        if item.id == items.last?.id {
                            width = 0 // last item: reset for the next layout pass
                        } else {
                            width -= d.width + spacing
                        }
                        return result
                    }
                    .alignmentGuide(.top) { _ in
                        let result = height
                        if item.id == items.last?.id {
                            height = 0
                        }
                        return result
                    }
            }
        }
        .background(heightReader($totalHeight))
    }

    // Reports the laid-out content height back up so the GeometryReader frame can size to it.
    private func heightReader(_ binding: Binding<CGFloat>) -> some View {
        GeometryReader { geo -> Color in
            DispatchQueue.main.async {
                binding.wrappedValue = geo.size.height
            }
            return Color.clear
        }
    }
}

// MARK: - Formatting helpers

extension Int {
    var formattedWithSeparator: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: self)) ?? "\(self)"
    }

    /// Compact currency for budget/revenue, e.g. "$1.2B".
    var abbreviatedCurrency: String {
        let value = Double(self)
        switch value {
        case 1_000_000_000...:
            return String(format: "$%.1fB", value / 1_000_000_000)
        case 1_000_000...:
            return String(format: "$%.1fM", value / 1_000_000)
        case 1_000...:
            return String(format: "$%.0fK", value / 1_000)
        default:
            return "$\(self)"
        }
    }

    /// Minutes as "2h 14m".
    var formattedRuntime: String {
        let hours = self / 60
        let minutes = self % 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }
}
