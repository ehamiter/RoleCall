//
//  MainView.swift
//  RoleCall
//
//  Created by Eric on 7/28/25.
//

import SwiftUI

struct MainView: View {
    @ObservedObject var plexService: PlexService
    @ObservedObject var tmdbService: TMDBService

    @State private var movieMetadata: MovieMetadata?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var isMovieInfoExpanded = false
    @State private var showingPosterDetail = false
    @State private var showingTitleDetail = false
    @State private var metadataTask: Task<Void, Never>? // Track current metadata loading task

    // TMDB details for whatever is playing, used for the score chip and to give
    // each cast member a TMDB id before their profile sheet opens.
    @State private var tmdbContent: TMDBTitleContent?
    @State private var tmdbTask: Task<Void, Never>?

    /// The person whose profile sheet is open. Item-based presentation keeps the
    /// selection alive across the session polling that refreshes this view.
    @State private var personRoute: PersonRoute?

    private var plexImages: PlexImageResolver {
        PlexImageResolver(serverIP: plexService.settings.serverIP, token: plexService.settings.plexToken)
    }

    var body: some View {
        ZStack {
            // Background gradient using ultra blur colors
            if let movie = movieMetadata, let colors = movie.ultraBlurColors {
                createGradientBackground(colors: colors)
                    .ignoresSafeArea()
            } else {
                // Fallback background
                LinearGradient(
                    colors: [Color.black.opacity(0.1), Color.gray.opacity(0.05)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
            }

            ScrollView {
                VStack(spacing: 8) {
                    if isLoading {
                        ProgressView("Loading movie details...")
                            .padding()
                    } else if let errorMessage = errorMessage {
                        Text("Error: \(errorMessage)")
                            .foregroundColor(.red)
                            .padding()
                    } else {
                        content
                    }
                }
                .padding(.top, 2)
            }
            .refreshable {
                await refreshSessions()
            }
        }
        .onAppear {
            // Fetch sessions data when the app loads, then load movie metadata
            Task {
                await plexService.fetchSessions()
                loadMovieMetadata()
            }
        }

        .onDisappear {
            // Cancel any pending metadata task when view disappears
            metadataTask?.cancel()
            tmdbTask?.cancel()
        }
        .onChange(of: plexService.selectedSessionIndex) { newValue in
            // Reload movie metadata when session selection changes
            print("🔄 MainView: Session selection changed to \(newValue)")
            loadMovieMetadata()
        }
        // Sheets live at the root so they work regardless of which parts of the
        // card are on screen (an item without a cast list still opens details).
        .sheet(item: $personRoute) { person in
            PersonDetailView(
                route: person,
                tmdbService: tmdbService,
                titleYear: movieMetadata?.year
            )
        }
        .sheet(isPresented: $showingTitleDetail) {
            if let movie = movieMetadata {
                TitleDetailView(
                    source: .plexItem(movie),
                    tmdbService: tmdbService,
                    plexImages: plexImages
                )
            }
        }
        .sheet(isPresented: $showingPosterDetail) {
            if let movie = movieMetadata {
                PosterDetailView(
                    posterURL: posterURL(for: movie.thumb),
                    movieTitle: movie.displayTitle // ✦ "Show — Episode" when a TV episode is playing
                )
            }
        }
    }
    
    private func refreshSessions() async {
        print("🔄 MainView: Pull-to-refresh triggered")
        
        // Store the current session information before refresh
        let videoSessionsBeforeRefresh = plexService.activeVideoSessions
        let currentSessionIndex = plexService.selectedSessionIndex
        
        // Always fetch fresh session data
        await plexService.fetchSessions()
        
        // Get updated session information
        let videoSessionsAfterRefresh = plexService.activeVideoSessions
        
        print("🔄 MainView: Sessions before refresh: \(videoSessionsBeforeRefresh.count)")
        print("🔄 MainView: Sessions after refresh: \(videoSessionsAfterRefresh.count)")
        print("🔄 MainView: Current selected index: \(currentSessionIndex)")
        
        // Handle session selection based on the new requirements
        if videoSessionsAfterRefresh.isEmpty {
            // No sessions: Reset to default and show "nothing playing"
            print("🔄 MainView: No active sessions - showing 'nothing playing' page")
            plexService.selectedSessionIndex = 0
            // Clear current movie metadata since there's nothing playing
            movieMetadata = nil
        } else if videoSessionsAfterRefresh.count == 1 {
            // Single session: Keep showing that session (set index to 0)
            print("🔄 MainView: Single session - keeping current display")
            plexService.selectedSessionIndex = 0
            // Reload metadata for the single session
            loadMovieMetadata()
        } else {
            // Multiple sessions: Preserve current selection if it's still valid
            if currentSessionIndex < videoSessionsAfterRefresh.count {
                print("🔄 MainView: Multiple sessions - preserving current selection (index \(currentSessionIndex))")
                // Keep the current selection and reload its metadata
                loadMovieMetadata()
            } else {
                print("🔄 MainView: Current selection out of bounds - resetting to first session")
                // Current selection is out of bounds, reset to first session
                plexService.selectedSessionIndex = 0
                loadMovieMetadata()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        let videoSessions = plexService.activeVideoSessions
        if !videoSessions.isEmpty {
            VStack(spacing: 8) {
                // Movie details
                if let movie = movieMetadata {
                    movieDetailsView(movie: movie)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 2)
        } else {
            VStack(spacing: 16) {
                Image(systemName: "tv.slash")
                    .font(.system(size: 48))
                    .foregroundColor(.secondary)

                Text("No Active Sessions")
                    .font(.title2)
                    .fontWeight(.medium)

                Text("Start playing something on your Plex server to see details here.")
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
        }
    }

    private func movieDetailsView(movie: MovieMetadata) -> some View {
        VStack(alignment: .leading, spacing: 40) {
            // Movie title - redesigned to be more compact and elegant
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.regularMaterial)
                    .onTapGesture {
                        print("🎬 MainView: Movie title tapped")
                        withAnimation(.easeInOut(duration: 0.3)) {
                            isMovieInfoExpanded.toggle()
                        }
                        print("🎬 MainView: isMovieInfoExpanded is now: \(isMovieInfoExpanded)")
                    }
                
                HStack(alignment: .firstTextBaseline) {
                    // ✦ For a TV episode the series is the headline and the episode
                    //   reads as a secondary line; movies keep their single title.
                    VStack(alignment: .leading, spacing: 4) {
                        Text(movie.showTitle ?? movie.title ?? "Unknown Title")
                            .font(.title2)
                            .fontWeight(.semibold)
                            .foregroundColor(.primary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if movie.showTitle != nil {
                            let episodeLine = [movie.seasonEpisodeLabel, movie.title]
                                .compactMap { $0 }
                                .joined(separator: "  ·  ") // ✦ same separator as the metadata line below
                            if !episodeLine.isEmpty {
                                Text(episodeLine)
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }

                    Image(systemName: "chevron.down")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .opacity(0.6)
                        .rotationEffect(.degrees(isMovieInfoExpanded ? 180 : 0))
                        .animation(.easeInOut(duration: 0.3), value: isMovieInfoExpanded)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .allowsHitTesting(false)
            }
            .padding(.bottom, 20)

            // Collapsible movie info section
            if isMovieInfoExpanded {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 16) {
                        // Movie poster and basic info section
                        HStack(alignment: .top, spacing: 12) {
                            // Movie poster
                            Button(action: {
                                showingPosterDetail = true
                            }) {
                                AsyncImage(url: posterURL(for: movie.thumb)) { image in
                                    image
                                        .resizable()
                                        .aspectRatio(2/3, contentMode: .fit)
                                } placeholder: {
                                    Rectangle()
                                        .foregroundColor(.gray.opacity(0.3))
                                        .aspectRatio(2/3, contentMode: .fit)
                                }
                                .frame(width: 80)
                                .cornerRadius(6)
                            }
                            .buttonStyle(PlainButtonStyle())

                            // ✦ Info column beside the poster: metadata line + rating chips
                            //   that wrap to fill the space next to the poster.
                            VStack(alignment: .leading, spacing: 10) {
                                // ✦ Consolidated metadata line: "year · runtime" + certification pill
                                HStack(spacing: 8) {
                                    let meta = [movie.year.map { String($0) }, movie.duration.map { formatTime($0) }]
                                        .compactMap { $0 }
                                    if !meta.isEmpty {
                                        Text(meta.joined(separator: "  ·  ")) // ✦ native TV-app style separator
                                            .font(.subheadline)
                                            .foregroundColor(.secondary)
                                    }

                                    if let contentRating = movie.contentRating {
                                        Text(contentRating)
                                            .font(.caption)
                                            .fontWeight(.semibold)
                                            .foregroundColor(.secondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .overlay( // ✦ outlined pill reads clearly as a certification badge
                                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                    .stroke(Color.secondary.opacity(0.4), lineWidth: 1)
                                            )
                                    }
                                }

                                // ✦ Rating chips, beside the poster; wrap to a 2nd line if the column is tight
                                let chips = RatingChipsView(
                                    ratings: movie.ratings ?? [],
                                    imdbID: movie.imdbID,
                                    tmdbScore: tmdbContent?.voteAverage,
                                    tmdbURL: tmdbContent?.webURL
                                )
                                if !chips.isEmpty {
                                    chips
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        // Summary
                        if let summary = movie.summary {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Summary")
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                Text(summary)
                                    .font(.body)
                                    .lineLimit(nil)
                            }
                        }

                        // Genres
                        if let genres = movie.genres, !genres.isEmpty {
                            genrePillsView(genres: genres)
                        }

                        // Countries
                        if let countries = movie.countries, !countries.isEmpty {
                            countriesView(countries: countries)
                        }

                        // Directors
                        if let directors = movie.directors, !directors.isEmpty {
                            directorsView(directors: directors)
                        }

                        // Writers
                        if let writers = movie.writers, !writers.isEmpty {
                            writersView(writers: writers)
                        }

                        // Everything TMDB knows: streaming availability, trailers,
                        // keywords, crew, recommendations.
                        Button {
                            showingTitleDetail = true
                        } label: {
                            HStack {
                                Label("Full details", systemImage: "info.circle")
                                    .font(.subheadline.weight(.semibold)) // ✦ the .fontWeight view modifier is iOS 16+
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(Color(.tertiarySystemFill))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                .padding()
                .background(.thickMaterial)
                .cornerRadius(12)
            }

            // Cast section - always visible with refined spacing
            if let roles = movie.roles, !roles.isEmpty {
                castView(cast: roles)
            }
        }
    }

    private func genrePillsView(genres: [MovieGenre]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Genres")
                .font(.headline)

            SimpleFlowLayout(genres, spacing: 8) { genre in
                Text(genre.tag)
                    .font(.caption)
                    .fontWeight(.medium)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.blue.opacity(0.2))
                    .foregroundColor(.blue)
                    .cornerRadius(16)
            }
        }
    }

    private func countriesView(countries: [MovieCountry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Countries")
                .font(.headline)

            SimpleFlowLayout(countries, spacing: 8) { country in
                Text(country.tag)
                    .font(.caption)
                    .fontWeight(.medium)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.green.opacity(0.2))
                    .foregroundColor(.green)
                    .cornerRadius(16)
            }
        }
    }

    private func directorsView(directors: [MovieDirector]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Directors")
                .font(.headline)

            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(directors) { director in
                    HStack {
                        AsyncImage(url: thumbnailURL(for: director.thumb)) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                            case .failure(_):
                                Image(systemName: "person.fill")
                                    .foregroundColor(.gray.opacity(0.6))
                                    .font(.title2)
                            case .empty:
                                Image(systemName: "person.fill")
                                    .foregroundColor(.gray.opacity(0.6))
                                    .font(.title2)
                            @unknown default:
                                Image(systemName: "person.fill")
                                    .foregroundColor(.gray.opacity(0.6))
                                    .font(.title2)
                            }
                        }
                        .frame(width: 40, height: 40)
                        .clipShape(Circle())
                        .background(Circle().fill(Color.gray.opacity(0.1)))

                        Text(director.tag)
                            .font(.subheadline)
                            .fontWeight(.medium)

                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(.systemGray6).opacity(0.6))
                    .cornerRadius(8)
                }
            }
        }
    }

    private func writersView(writers: [MovieWriter]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Writers")
                .font(.headline)

            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(writers) { writer in
                    HStack {
                        AsyncImage(url: thumbnailURL(for: writer.thumb)) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                            case .failure(_):
                                Image(systemName: "person.fill")
                                    .foregroundColor(.gray.opacity(0.6))
                                    .font(.title2)
                            case .empty:
                                Image(systemName: "person.fill")
                                    .foregroundColor(.gray.opacity(0.6))
                                    .font(.title2)
                            @unknown default:
                                Image(systemName: "person.fill")
                                    .foregroundColor(.gray.opacity(0.6))
                                    .font(.title2)
                            }
                        }
                        .frame(width: 40, height: 40)
                        .clipShape(Circle())
                        .background(Circle().fill(Color.gray.opacity(0.1)))

                        Text(writer.tag)
                            .font(.subheadline)
                            .fontWeight(.medium)

                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(.systemGray6).opacity(0.6))
                    .cornerRadius(8)
                }
            }
        }
    }
    
    // Device-specific grid columns
    private var gridColumns: [GridItem] {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad {
            // iPad: 3 columns for better use of space
            return [
                GridItem(.flexible(), spacing: 16),
                GridItem(.flexible(), spacing: 16),
                GridItem(.flexible(), spacing: 16)
            ]
        } else {
            // iPhone: 2 columns for optimal readability
            return [
                GridItem(.flexible(), spacing: 16),
                GridItem(.flexible(), spacing: 16)
            ]
        }
        #else
        // macOS fallback
        return [
            GridItem(.flexible(), spacing: 16),
            GridItem(.flexible(), spacing: 16),
            GridItem(.flexible(), spacing: 16)
        ]
        #endif
    }
    
    private func castView(cast: [MovieRole]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // Device-specific grid layouts
            LazyVGrid(columns: gridColumns, spacing: 16) {
                ForEach(cast) { role in
                    Button(action: {
                        // The TMDB id comes from the credits already loaded for this
                        // title; without it the profile sheet searches by name.
                        personRoute = PersonRoute(
                            name: role.tag,
                            personID: tmdbService.personID(named: role.tag, in: tmdbContent),
                            character: role.role,
                            fallbackImageURL: plexImages.url(for: role.thumb)
                        )
                    }) {
                        VStack(alignment: .leading, spacing: 8) {
                            // ✦ Fixed 2:3 portrait box that fills the grid column, so every
                            //   photo is identical in size regardless of source resolution.
                            //   Color.clear + aspectRatio defines the box; the image fills &
                            //   clips into it (replaces fragile UIScreen pixel-width math).
                            Color.clear
                                .aspectRatio(2.0 / 3.0, contentMode: .fit) // ✦ uniform portrait frame
                                .overlay {
                                    AsyncImage(url: thumbnailURL(for: role.thumb)) { phase in
                                        switch phase {
                                        case .success(let image):
                                            image
                                                .resizable()
                                                .scaledToFill() // ✦ fill the box edge-to-edge, crop overflow
                                        case .empty:
                                            ProgressView()
                                        default:
                                            Image(systemName: "person.fill")
                                                .font(.system(size: 32))
                                                .foregroundColor(.gray.opacity(0.6))
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity) // ✦ span full card width on any device
                                .background(Color.gray.opacity(0.15)) // ✦ placeholder backing
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)) // ✦ continuous curve

                            VStack(alignment: .leading, spacing: 2) {
                                Text(role.tag)
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)

                                Text(role.role ?? " ") // ✦ always render (even when nil) to reserve space
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading) // ✦ reserve consistent text height → uniform cards
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(.thickMaterial)
                        )
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
        }
        .padding(.horizontal, 16)
    }

    // Helper functions for URLs
    private func posterURL(for thumbPath: String?) -> URL? {
        plexImages.url(for: thumbPath)
    }

    private func thumbnailURL(for thumbPath: String?) -> URL? {
        plexImages.url(for: thumbPath)
    }

    private func formatTime(_ milliseconds: Int) -> String {
        let totalSeconds = milliseconds / 1000
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%d:%02d", minutes, seconds)
        }
    }

    private func loadMovieMetadata() {
        let videoSessions = plexService.activeVideoSessions
        guard plexService.selectedSessionIndex < videoSessions.count else {
            print("⚠️ MainView: selectedSessionIndex \(plexService.selectedSessionIndex) is out of bounds for \(videoSessions.count) sessions")
            return
        }

        let currentSession = videoSessions[plexService.selectedSessionIndex]
        print("🎬 MainView: Loading metadata for session \(plexService.selectedSessionIndex): \(currentSession.title ?? "Unknown")")

        // Cancel any existing metadata loading task
        metadataTask?.cancel()

        isLoading = true
        errorMessage = nil

        metadataTask = Task {
            do {
                let response = try await plexService.getMovieMetadata(ratingKey: currentSession.id)

                // Check if task was cancelled
                if Task.isCancelled {
                    print("🔄 MainView: Metadata loading task was cancelled")
                    return
                }

                await MainActor.run {
                    self.movieMetadata = response.mediaContainer.video?.first
                    if let movie = self.movieMetadata {
                        print("🎬 Movie loaded: \(movie.title ?? "Unknown")")
                        if movie.ultraBlurColors != nil {
                            print("🎨 UltraBlurColors found!")
                        } else {
                            print("❌ No UltraBlurColors in movie data")
                        }
                        self.loadTMDBContent(for: movie)
                    }
                    self.isLoading = false
                }

            } catch {
                // Don't show errors for cancelled tasks
                if !Task.isCancelled {
                    await MainActor.run {
                        print("❌ MainView: Error loading movie metadata: \(error.localizedDescription)")
                        self.errorMessage = error.localizedDescription
                        self.isLoading = false
                    }
                } else {
                    print("🔄 MainView: Metadata loading was cancelled")
                }
            }
        }
    }

    /// Resolves the playing item on TMDB in the background. Failure is quiet by
    /// design — the Plex metadata on screen is already useful on its own.
    private func loadTMDBContent(for movie: MovieMetadata) {
        tmdbTask?.cancel()
        tmdbContent = nil

        guard tmdbService.isConfigured else { return }

        tmdbTask = Task {
            do {
                let content = try await tmdbService.content(for: movie.tmdbQuery)
                guard !Task.isCancelled else { return }
                tmdbContent = content
            } catch {
                if !Task.isCancelled {
                    print("ℹ️ TMDB: no extended details for \(movie.displayTitle): \(error.localizedDescription)")
                }
            }
        }
    }

     private func createGradientBackground(colors: UltraBlurColors) -> some View {
        print("🎨 Ultra Blur Colors received:")
        print("  topLeft: \(colors.topLeft ?? "nil")")
        print("  topRight: \(colors.topRight ?? "nil")")
        print("  bottomLeft: \(colors.bottomLeft ?? "nil")")
        print("  bottomRight: \(colors.bottomRight ?? "nil")")

        let topLeft = Color(hex: colors.topLeft ?? "000000")
        let topRight = Color(hex: colors.topRight ?? "000000")
        let bottomLeft = Color(hex: colors.bottomLeft ?? "000000")
        let bottomRight = Color(hex: colors.bottomRight ?? "000000")

        return LinearGradient(
            colors: [
                topLeft.opacity(0.4),
                topRight.opacity(0.2),
                bottomLeft.opacity(0.2),
                bottomRight.opacity(0.4)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

}

// Color extension to handle hex colors
extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: // RGB (12-bit)
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: // ARGB (32-bit)
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }

        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue:  Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}


// Simplified flow layout for pill-shaped items (iOS 15 compatible)
struct SimpleFlowLayout<Data: RandomAccessCollection, Content: View>: View where Data.Element: Identifiable {
    let items: Data
    let spacing: CGFloat
    let content: (Data.Element) -> Content
    
    init(_ items: Data, spacing: CGFloat = 8, @ViewBuilder content: @escaping (Data.Element) -> Content) {
        self.items = items
        self.spacing = spacing
        self.content = content
    }
    
    var body: some View {
        LazyVStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(createRows()), id: \.0) { rowIndex, rowItems in
                HStack(spacing: spacing) {
                    ForEach(rowItems) { item in
                        content(item)
                    }
                    Spacer()
                }
            }
        }
    }
    
    private func createRows() -> [(Int, [Data.Element])] {
        var rows: [(Int, [Data.Element])] = []
        var currentRow: [Data.Element] = []
        var rowIndex = 0
        
        // For simplicity, we'll put 3-4 items per row
        // This works well for genre/country pills
        let itemsPerRow = 3
        
        for item in items {
            currentRow.append(item)
            
            if currentRow.count == itemsPerRow {
                rows.append((rowIndex, currentRow))
                currentRow = []
                rowIndex += 1
            }
        }
        
        // Add remaining items
        if !currentRow.isEmpty {
            rows.append((rowIndex, currentRow))
        }
        
        return rows
    }
}

// Poster detail view for expanded poster display
struct PosterDetailView: View {
    let posterURL: URL?
    let movieTitle: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            GeometryReader { geometry in
                ScrollView {
                    VStack {
                        Spacer()

                        AsyncImage(url: posterURL) { image in
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                        } placeholder: {
                            Rectangle()
                                .foregroundColor(.gray.opacity(0.3))
                                .aspectRatio(2/3, contentMode: .fit)
                                .overlay(
                                    ProgressView()
                                        .scaleEffect(1.5)
                                )
                        }
                        .frame(maxWidth: min(geometry.size.width * 0.9, geometry.size.height * 0.6))
                        .cornerRadius(12)
                        .shadow(radius: 10)

                        Spacer()
                    }
                    .frame(minHeight: geometry.size.height)
                    .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(movieTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    MainView(plexService: PlexService(), tmdbService: TMDBService())
}

// Custom modifier to conditionally apply frame dimensions  

