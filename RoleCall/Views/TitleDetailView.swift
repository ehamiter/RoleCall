//
//  TitleDetailView.swift
//  RoleCall
//
//  Detail sheet for a movie, series or episode. Everything TMDB returns for the
//  title is surfaced here; when no API key is configured it falls back to the
//  metadata Plex already provided.
//

import SwiftUI

struct TitleDetailView: View {
    enum Source {
        /// The item currently playing on Plex, with whatever Plex knows about it.
        case plexItem(MovieMetadata)
        /// A TMDB entry reached from a filmography or a recommendation.
        case tmdb(TitleRoute)
    }

    let source: Source
    @ObservedObject var tmdbService: TMDBService
    var plexImages: PlexImageResolver?

    @Environment(\.dismiss) private var dismiss

    @State private var content: TMDBTitleContent?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var personRoute: PersonRoute?
    @State private var titleRoute: TitleRoute?
    @State private var showingPoster = false

    var body: some View {
        NavigationView {
            ZStack {
                LinearGradient(
                    colors: [Color.black.opacity(0.1), Color.gray.opacity(0.05)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                if isLoading && content == nil {
                    ProgressView("Loading details…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage, content == nil, plexItem == nil {
                    DetailErrorView(message: errorMessage) { Task { await load() } }
                } else {
                    scrollContent
                }
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { await load() }
        .sheet(item: $personRoute) { person in
            PersonDetailView(
                route: person,
                tmdbService: tmdbService,
                titleYear: titleYear
            )
        }
        .sheet(item: $titleRoute) { related in
            TitleDetailView(source: .tmdb(related), tmdbService: tmdbService)
        }
        .sheet(isPresented: $showingPoster) {
            PosterDetailView(posterURL: posterURL(size: .original), movieTitle: displayTitle)
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var scrollContent: some View {
        ScrollView {
            // Grouped in tens: a ViewBuilder block can only hold ten children.
            VStack(spacing: 16) {
                heroSection

                if !tmdbService.isConfigured {
                    TMDBUnavailableNotice()
                } else if let errorMessage, content == nil {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }

                Group {
                    taglineSection
                    overviewSection
                    genresSection
                    watchProvidersSection
                    trailersSection
                }

                Group {
                    castSection
                    crewSection
                    seriesInfoSection
                    factsSection
                    keywordsSection
                }

                Group {
                    recommendationsSection
                    linksSection
                    TMDBAttributionFooter()
                }
            }
            .padding(16)
        }
    }

    // MARK: Hero

    @ViewBuilder
    private var heroSection: some View {
        VStack(spacing: 16) {
            if let backdrop = backdropURL {
                RemoteImage(url: backdrop, symbol: "photo")
                    .frame(height: 180)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack(alignment: .top, spacing: 14) {
                Button {
                    showingPoster = true
                } label: {
                    RemoteImage(url: posterURL(size: .medium))
                        .frame(width: 104, height: 156)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .shadow(radius: 4)
                }
                .buttonStyle(PlainButtonStyle())

                VStack(alignment: .leading, spacing: 8) {
                    Text(displayTitle)
                        .font(.title3)
                        .fontWeight(.bold)
                        .fixedSize(horizontal: false, vertical: true)

                    if let episodeLine {
                        Text(episodeLine)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !metadataLine.isEmpty {
                        HStack(spacing: 8) {
                            Text(metadataLine.joined(separator: "  ·  "))
                                .font(.subheadline)
                                .foregroundColor(.secondary)

                            if let certification {
                                Text(certification)
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .stroke(Color.secondary.opacity(0.4), lineWidth: 1)
                                    )
                            }
                        }
                    }

                    if let score = content?.voteAverage, score > 0 {
                        TMDBScoreBadge(score: score, voteCount: content?.voteCount)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            let chips = RatingChipsView(ratings: plexRatings, imdbID: imdbID)
            if !chips.isEmpty {
                chips
            }
        }
    }

    @ViewBuilder
    private var taglineSection: some View {
        if let tagline, !tagline.isEmpty {
            Text(tagline)
                .font(.subheadline)
                .italic()
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(12)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    @ViewBuilder
    private var overviewSection: some View {
        if let overview, !overview.isEmpty {
            DetailSection(content?.episode == nil ? "Overview" : "This Episode") {
                ExpandableText(text: overview)
            }
        }
    }

    @ViewBuilder
    private var genresSection: some View {
        let names = genreNames
        if !names.isEmpty {
            DetailSection("Genres") {
                WrappingFlowLayout(names.map { LabelledItem(text: $0) }, spacing: 8) { item in
                    Pill(text: item.text)
                }
            }
        }
    }

    // MARK: Streaming

    @ViewBuilder
    private var watchProvidersSection: some View {
        if let region = watchProviders, !region.isEmpty {
            DetailSection(
                "Where to Watch (\(tmdbService.region))",
                footnote: "Streaming availability provided by JustWatch via TMDB."
            ) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(region.groups) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(group.label.uppercased())
                                .font(.caption2)
                                .fontWeight(.semibold)
                                .foregroundColor(.secondary)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(group.providers) { provider in
                                        VStack(spacing: 4) {
                                            RemoteImage(
                                                url: tmdbService.imageURL(path: provider.logoPath, kind: .logo, size: .small),
                                                symbol: "play.tv"
                                            )
                                            .frame(width: 44, height: 44)
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                            Text(provider.providerName)
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                                .frame(width: 64)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if let link = region.link, let url = URL(string: link) {
                        Link("See all options", destination: url)
                            .font(.caption.weight(.semibold))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var trailersSection: some View {
        let videos = Array(featuredVideos.prefix(6))
        if !videos.isEmpty {
            DetailSection("Trailers & Clips") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(videos) { video in
                            if let url = video.watchURL {
                                Link(destination: url) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        RemoteImage(url: video.thumbnailURL, symbol: "play.rectangle")
                                            .frame(width: 176, height: 99)
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            .overlay(
                                                Image(systemName: "play.circle.fill")
                                                    .font(.title)
                                                    .foregroundColor(.white.opacity(0.9))
                                                    .shadow(radius: 3)
                                            )

                                        Text(video.name ?? video.type ?? "Video")
                                            .font(.caption)
                                            .fontWeight(.semibold)
                                            .foregroundColor(.primary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                            .frame(width: 176, alignment: .leading)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: People

    @ViewBuilder
    private var castSection: some View {
        let members = Array(castMembers.prefix(30))
        if !members.isEmpty {
            DetailSection("Cast") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(members) { member in
                            Button {
                                personRoute = PersonRoute(
                                    name: member.name,
                                    personID: member.id,
                                    character: member.displayCharacter,
                                    fallbackImageURL: tmdbService.imageURL(path: member.profilePath, kind: .profile, size: .medium)
                                )
                            } label: {
                                PosterTile(
                                    url: tmdbService.imageURL(path: member.profilePath, kind: .profile, size: .medium),
                                    title: member.name,
                                    subtitle: member.displayCharacter,
                                    detail: member.episodeCount.map { "\($0) episodes" },
                                    width: 96,
                                    symbol: "person.fill"
                                )
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                }
            }
        } else if let roles = plexItem?.roles, !roles.isEmpty {
            // No TMDB key (or no TMDB match) — Plex's own cast list still works.
            DetailSection("Cast") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(roles) { role in
                            Button {
                                personRoute = PersonRoute(
                                    name: role.tag,
                                    personID: nil,
                                    character: role.role,
                                    fallbackImageURL: plexImages?.url(for: role.thumb)
                                )
                            } label: {
                                PosterTile(
                                    url: plexImages?.url(for: role.thumb),
                                    title: role.tag,
                                    subtitle: role.role,
                                    width: 96,
                                    symbol: "person.fill"
                                )
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var crewSection: some View {
        let members = topCrew
        if !members.isEmpty {
            DetailSection("Crew") {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(members, id: \.rowId) { member in
                        Button {
                            personRoute = PersonRoute(
                                name: member.name,
                                personID: member.id,
                                character: member.displayJob,
                                fallbackImageURL: tmdbService.imageURL(path: member.profilePath, kind: .profile, size: .medium)
                            )
                        } label: {
                            HStack(spacing: 10) {
                                RemoteImage(
                                    url: tmdbService.imageURL(path: member.profilePath, kind: .profile, size: .small),
                                    symbol: "person.fill"
                                )
                                .frame(width: 36, height: 36)
                                .clipShape(Circle())

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(member.name)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                        .foregroundColor(.primary)
                                    if let job = member.displayJob {
                                        Text(job)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }

                                Spacer()
                            }
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
            }
        } else if let directors = plexItem?.directors, !directors.isEmpty {
            DetailSection("Crew") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(directors) { director in
                        DetailFactRow(label: "Director", value: director.tag)
                    }
                    ForEach(plexItem?.writers ?? []) { writer in
                        DetailFactRow(label: "Writer", value: writer.tag)
                    }
                }
            }
        }
    }

    // MARK: Facts

    @ViewBuilder
    private var seriesInfoSection: some View {
        if let show = content?.show {
            DetailSection("Series") {
                VStack(alignment: .leading, spacing: 8) {
                    if let range = show.airYearRange {
                        DetailFactRow(label: "Aired", value: range)
                    }
                    if let seasons = show.numberOfSeasons, let episodes = show.numberOfEpisodes {
                        DetailFactRow(label: "Episodes", value: "\(seasons) seasons · \(episodes) episodes")
                    }
                    if let status = show.status, !status.isEmpty {
                        DetailFactRow(label: "Status", value: status)
                    }
                    if let type = show.type, !type.isEmpty {
                        DetailFactRow(label: "Type", value: type)
                    }
                    let creators = (show.createdBy ?? []).compactMap { $0.name }
                    if !creators.isEmpty {
                        DetailFactRow(label: "Created by", value: creators.joined(separator: ", "))
                    }
                    let networks = (show.networks ?? []).map { $0.name }
                    if !networks.isEmpty {
                        DetailFactRow(label: "Network", value: networks.joined(separator: ", "))
                    }
                    if let next = show.nextEpisodeToAir, let air = TMDBDate.longString(from: next.airDate) {
                        DetailFactRow(label: "Next episode", value: "\(next.name ?? "TBA") — \(air)")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var factsSection: some View {
        let rows = factRows
        if !rows.isEmpty {
            DetailSection("Details") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(rows) { row in
                        DetailFactRow(label: row.label, value: row.value)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var keywordsSection: some View {
        let keywords = allKeywords
        if !keywords.isEmpty {
            DetailSection("Keywords") {
                WrappingFlowLayout(keywords, spacing: 8) { keyword in
                    Pill(text: keyword.name, tint: .purple)
                }
            }
        }
    }

    @ViewBuilder
    private var recommendationsSection: some View {
        let items = recommendations
        if !items.isEmpty {
            DetailSection("More Like This") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(items) { item in
                            Button {
                                titleRoute = item.route
                            } label: {
                                PosterTile(
                                    url: tmdbService.imageURL(path: item.posterPath, kind: .poster, size: .small),
                                    title: item.title,
                                    subtitle: item.year,
                                    width: 100
                                )
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var linksSection: some View {
        let links = externalLinks
        if !links.isEmpty || content?.webURL != nil {
            DetailSection("Links") {
                VStack(alignment: .leading, spacing: 10) {
                    if let tmdbURL = content?.webURL {
                        Link(destination: tmdbURL) {
                            Label("View on TMDB", systemImage: "link")
                                .font(.subheadline)
                        }
                    }
                    ForEach(links) { link in
                        if let url = link.destination {
                            Link(destination: url) {
                                Label(link.label, systemImage: link.symbol)
                                    .font(.subheadline)
                            }
                        }
                    }
                    if let homepage, let url = URL(string: homepage) {
                        Link(destination: url) {
                            Label("Official site", systemImage: "safari")
                                .font(.subheadline)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Derived data

    private var plexItem: MovieMetadata? {
        if case .plexItem(let item) = source { return item }
        return nil
    }

    private var navigationTitle: String {
        switch source {
        case .plexItem(let item): return item.showTitle ?? item.title ?? "Details"
        case .tmdb(let route): return route.title
        }
    }

    private var displayTitle: String {
        if let movie = content?.movie { return movie.title }
        if let show = content?.show { return show.name }
        return plexItem?.showTitle ?? plexItem?.title ?? navigationTitle
    }

    /// "S2 E5 · The Constant" when an episode is playing.
    private var episodeLine: String? {
        if let episode = content?.episode {
            let label = [episode.seasonNumber.map { "S\($0)" }, episode.episodeNumber.map { "E\($0)" }]
                .compactMap { $0 }
                .joined(separator: " ")
            return [label.isEmpty ? nil : label, episode.name]
                .compactMap { $0 }
                .joined(separator: "  ·  ")
        }
        guard let item = plexItem, item.isEpisode else { return nil }
        return [item.seasonEpisodeLabel, item.title]
            .compactMap { $0 }
            .joined(separator: "  ·  ")
    }

    private var titleYear: Int? {
        if let movie = content?.movie, let year = movie.year { return Int(year) }
        if let show = content?.show, let year = show.year { return Int(year) }
        return plexItem?.year
    }

    private var metadataLine: [String] {
        var parts: [String] = []

        if let episode = content?.episode {
            if let air = TMDBDate.longString(from: episode.airDate) { parts.append(air) }
            if let runtime = episode.runtime { parts.append(runtime.formattedRuntime) }
        } else if let movie = content?.movie {
            if let year = movie.year { parts.append(year) }
            if let runtime = movie.runtime, runtime > 0 { parts.append(runtime.formattedRuntime) }
        } else if let show = content?.show {
            if let range = show.airYearRange { parts.append(range) }
            if let runtime = show.episodeRunTime?.first, runtime > 0 { parts.append(runtime.formattedRuntime) }
        } else if let item = plexItem {
            if let year = item.year, year > 0 { parts.append(String(year)) }
            if let duration = item.duration, duration > 0 { parts.append((duration / 60_000).formattedRuntime) }
        }

        return parts
    }

    private var certification: String? {
        if let movie = content?.movie,
           let rating = movie.releaseDates?.certification(for: tmdbService.region) {
            return rating
        }
        if let show = content?.show,
           let rating = show.contentRatings?.rating(for: tmdbService.region) {
            return rating
        }
        return plexItem?.contentRating
    }

    private var tagline: String? {
        content?.movie?.tagline ?? content?.show?.tagline ?? plexItem?.tagline
    }

    private var overview: String? {
        if let episode = content?.episode, let overview = episode.overview, !overview.isEmpty {
            return overview
        }
        if let movie = content?.movie, let overview = movie.overview, !overview.isEmpty {
            return overview
        }
        if let show = content?.show, let overview = show.overview, !overview.isEmpty {
            return overview
        }
        return plexItem?.summary
    }

    private var homepage: String? {
        content?.movie?.homepage ?? content?.show?.homepage
    }

    private var genreNames: [String] {
        if let genres = content?.movie?.genres ?? content?.show?.genres, !genres.isEmpty {
            return genres.map { $0.name }
        }
        return (plexItem?.genres ?? []).map { $0.tag }
    }

    private var imdbID: String? {
        content?.movie?.imdbId
            ?? content?.movie?.externalIds?.imdbId
            ?? content?.episode?.externalIds?.imdbId
            ?? content?.show?.externalIds?.imdbId
            ?? plexItem?.imdbID
    }

    private var plexRatings: [MovieRating] {
        plexItem?.ratings ?? []
    }

    private var watchProviders: TMDBWatchProviderRegion? {
        let providers = content?.movie?.watchProviders ?? content?.show?.watchProviders
        return providers?.region(tmdbService.region)
    }

    private var featuredVideos: [TMDBVideo] {
        if let episodeVideos = content?.episode?.videos?.featured, !episodeVideos.isEmpty {
            return episodeVideos
        }
        return content?.movie?.videos?.featured ?? content?.show?.videos?.featured ?? []
    }

    /// TMDB lists a person once per role, so collapse repeats — ForEach needs
    /// unique ids and the duplicate tiles read as a mistake anyway.
    private var castMembers: [TMDBCastMember] {
        var seen = Set<Int>()
        return (content?.cast ?? []).filter { seen.insert($0.id).inserted }
    }

    /// The crew worth listing: directors and writers first, then a handful of
    /// department heads, with duplicate people collapsed.
    private var topCrew: [TMDBCrewMember] {
        let crew = content?.crew ?? []
        guard !crew.isEmpty else { return [] }

        let priority = ["Director", "Writer", "Screenplay", "Story", "Creator", "Producer",
                        "Executive Producer", "Director of Photography", "Original Music Composer", "Editor"]

        let ranked = crew.sorted { lhs, rhs in
            let lhsRank = priority.firstIndex(of: lhs.displayJob ?? "") ?? priority.count
            let rhsRank = priority.firstIndex(of: rhs.displayJob ?? "") ?? priority.count
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            return (lhs.popularity ?? 0) > (rhs.popularity ?? 0)
        }

        var seen = Set<String>()
        return ranked.filter { member in
            let key = "\(member.id)-\(member.displayJob ?? "")"
            guard !seen.contains(key) else { return false }
            seen.insert(key)
            return true
        }
        .prefix(12)
        .map { $0 }
    }

    private var allKeywords: [TMDBKeyword] {
        let keywords = content?.movie?.keywords?.keywords ?? content?.show?.keywords?.keywords ?? []
        return Array(keywords.prefix(20))
    }

    private var externalLinks: [TMDBExternalLink] {
        content?.movie?.externalIds?.links ?? content?.show?.externalIds?.links ?? []
    }

    private var recommendations: [RecommendationItem] {
        if let movies = content?.movie?.recommendations?.results, !movies.isEmpty {
            return movies.prefix(12).map {
                RecommendationItem(
                    route: TitleRoute(kind: .movie, tmdbID: $0.id, title: $0.title ?? "Untitled"),
                    title: $0.title ?? "Untitled",
                    year: $0.year,
                    posterPath: $0.posterPath
                )
            }
        }
        if let shows = content?.show?.recommendations?.results, !shows.isEmpty {
            return shows.prefix(12).map {
                RecommendationItem(
                    route: TitleRoute(kind: .show, tmdbID: $0.id, title: $0.name ?? "Untitled"),
                    title: $0.name ?? "Untitled",
                    year: $0.year,
                    posterPath: $0.posterPath
                )
            }
        }
        return []
    }

    private var factRows: [FactRow] {
        var rows: [FactRow] = []

        if let movie = content?.movie {
            if let status = movie.status, !status.isEmpty { rows.append(FactRow("Status", status)) }
            if let release = TMDBDate.longString(from: movie.releaseDate) { rows.append(FactRow("Released", release)) }
            if let original = movie.originalTitle, original != movie.title {
                rows.append(FactRow("Original title", original))
            }
            if let collection = movie.belongsToCollection {
                rows.append(FactRow("Collection", collection.name))
            }
            if let budget = movie.budget, budget > 0 { rows.append(FactRow("Budget", budget.abbreviatedCurrency)) }
            if let revenue = movie.revenue, revenue > 0 { rows.append(FactRow("Revenue", revenue.abbreviatedCurrency)) }

            let languages = (movie.spokenLanguages ?? []).compactMap { $0.displayName }
            if !languages.isEmpty { rows.append(FactRow("Languages", languages.joined(separator: ", "))) }

            let countries = (movie.productionCountries ?? []).map { $0.name }
            if !countries.isEmpty { rows.append(FactRow("Countries", countries.joined(separator: ", "))) }

            let companies = (movie.productionCompanies ?? []).map { $0.name }
            if !companies.isEmpty { rows.append(FactRow("Studios", companies.prefix(4).joined(separator: ", "))) }
        } else if let show = content?.show {
            let languages = (show.spokenLanguages ?? []).compactMap { $0.displayName }
            if !languages.isEmpty { rows.append(FactRow("Languages", languages.joined(separator: ", "))) }

            let countries = (show.productionCountries ?? []).map { $0.name }
            if !countries.isEmpty { rows.append(FactRow("Countries", countries.joined(separator: ", "))) }

            let companies = (show.productionCompanies ?? []).map { $0.name }
            if !companies.isEmpty { rows.append(FactRow("Studios", companies.prefix(4).joined(separator: ", "))) }
        } else if let item = plexItem {
            // Plex-only fallback.
            if let studio = item.studio, !studio.isEmpty { rows.append(FactRow("Studio", studio)) }
            if let released = item.originallyAvailableAt, !released.isEmpty {
                rows.append(FactRow("Released", TMDBDate.longString(from: released) ?? released))
            }
            let countries = (item.countries ?? []).map { $0.tag }
            if !countries.isEmpty { rows.append(FactRow("Countries", countries.joined(separator: ", "))) }
        }

        return rows
    }

    private var backdropURL: URL? {
        if let still = content?.episode?.stillPath {
            return tmdbService.imageURL(path: still, kind: .still, size: .large)
        }
        let path = content?.movie?.backdropPath ?? content?.show?.backdropPath
        if let url = tmdbService.imageURL(path: path, kind: .backdrop, size: .medium) {
            return url
        }
        return plexImages?.url(for: plexItem?.art)
    }

    private func posterURL(size: TMDBImageSize) -> URL? {
        let path = content?.movie?.posterPath ?? content?.show?.posterPath
        if let url = tmdbService.imageURL(path: path, kind: .poster, size: size) {
            return url
        }
        return plexImages?.url(for: plexItem?.thumb)
    }

    // MARK: - Loading

    @MainActor
    private func load() async {
        guard content == nil, !isLoading else { return }
        guard tmdbService.isConfigured else { return }

        isLoading = true
        errorMessage = nil

        do {
            switch source {
            case .plexItem(let item):
                content = try await tmdbService.content(for: item.tmdbQuery)
            case .tmdb(let route):
                switch route.kind {
                case .movie:
                    content = .movie(try await tmdbService.movie(id: route.tmdbID))
                case .show:
                    content = .show(try await tmdbService.show(id: route.tmdbID), episode: nil)
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }
}

// MARK: - Row helpers

/// Identifiable wrapper so plain strings can flow through WrappingFlowLayout.
struct LabelledItem: Identifiable {
    let text: String
    var id: String { text }
}

private struct FactRow: Identifiable {
    let label: String
    let value: String

    var id: String { label }

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }
}

private struct RecommendationItem: Identifiable {
    let route: TitleRoute
    let title: String
    let year: String?
    let posterPath: String?

    var id: String { route.id }
}
