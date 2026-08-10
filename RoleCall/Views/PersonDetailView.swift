//
//  PersonDetailView.swift
//  RoleCall
//
//  Detail sheet for a cast or crew member, backed by TMDB's person endpoint.
//  Without an API key it still shows what Plex knew: the name, the role, and
//  the server's own headshot.
//

import SwiftUI

struct PersonDetailView: View {
    let route: PersonRoute
    @ObservedObject var tmdbService: TMDBService
    /// Release year of the title they were seen in, for the "age then" line.
    var titleYear: Int?

    @Environment(\.dismiss) private var dismiss

    @State private var person: TMDBPersonDetail?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var titleRoute: TitleRoute?
    @State private var showingProfile = false
    @State private var creditFilter: CreditFilter = .acting

    private enum CreditFilter: String, CaseIterable, Identifiable {
        case acting = "Acting"
        case crew = "Crew"

        var id: String { rawValue }
    }

    var body: some View {
        NavigationView {
            ZStack {
                LinearGradient(
                    colors: [Color.black.opacity(0.1), Color.gray.opacity(0.05)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                if isLoading && person == nil {
                    ProgressView("Loading profile…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    scrollContent
                }
            }
            .navigationTitle(person?.name ?? route.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { await load() }
        .sheet(isPresented: $showingProfile) {
            PosterDetailView(posterURL: profileURL(size: .original), movieTitle: person?.name ?? route.name)
        }
        .sheet(item: $titleRoute) { credit in
            TitleDetailView(source: .tmdb(credit), tmdbService: tmdbService)
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var scrollContent: some View {
        ScrollView {
            VStack(spacing: 16) {
                headerSection

                if !tmdbService.isConfigured {
                    TMDBUnavailableNotice()
                } else if let errorMessage, person == nil {
                    DetailSection {
                        VStack(spacing: 10) {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                            Button("Try Again") { Task { await load() } }
                                .font(.caption.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }

                personalDetailsSection
                biographySection
                photosSection
                filmographySection
                linksSection

                TMDBAttributionFooter()
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private var headerSection: some View {
        VStack(spacing: 14) {
            Button {
                showingProfile = true
            } label: {
                RemoteImage(url: profileURL(size: .large), symbol: "person.fill")
                    .frame(width: 180, height: 270)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(radius: 8)
            }
            .buttonStyle(PlainButtonStyle())

            Text(person?.name ?? route.name)
                .font(.title2)
                .fontWeight(.bold)
                .multilineTextAlignment(.center)

            if let character = route.character, !character.isEmpty {
                Text("as \(character)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }

            if let department = person?.knownForDepartment, !department.isEmpty {
                Text(department)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
            }
        }
    }

    @ViewBuilder
    private var personalDetailsSection: some View {
        let rows = detailRows
        if !rows.isEmpty {
            DetailSection("Personal Details") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(rows) { row in
                        DetailFactRow(label: row.label, value: row.value)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var biographySection: some View {
        if let biography = person?.biography, !biography.isEmpty {
            DetailSection("Biography") {
                ExpandableText(text: biography, lineLimit: 8)
            }
        }
    }

    @ViewBuilder
    private var photosSection: some View {
        let photos = Array((person?.images?.profiles ?? []).prefix(12))
        if photos.count > 1 {
            DetailSection("Photos") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(photos) { photo in
                            RemoteImage(
                                url: tmdbService.imageURL(path: photo.filePath, kind: .profile, size: .medium),
                                symbol: "person.fill"
                            )
                            .frame(width: 96, height: 144)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var filmographySection: some View {
        let acting = credits(for: .acting)
        let crew = credits(for: .crew)

        if !acting.isEmpty || !crew.isEmpty {
            DetailSection {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Filmography")
                            .font(.headline)
                        Spacer()
                        if !acting.isEmpty && !crew.isEmpty {
                            Picker("", selection: $creditFilter) {
                                ForEach(CreditFilter.allCases) { filter in
                                    Text(filter.rawValue).tag(filter)
                                }
                            }
                            .pickerStyle(SegmentedPickerStyle())
                            .frame(width: 160)
                        }
                    }

                    let shown = creditFilter == .acting && !acting.isEmpty ? acting : (crew.isEmpty ? acting : crew)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 16) {
                        ForEach(shown, id: \.rowId) { credit in
                            Button {
                                titleRoute = TitleRoute(
                                    kind: credit.isTV ? .show : .movie,
                                    tmdbID: credit.id,
                                    title: credit.displayTitle
                                )
                            } label: {
                                PosterTile(
                                    url: tmdbService.imageURL(path: credit.posterPath, kind: .poster, size: .small),
                                    title: credit.displayTitle,
                                    subtitle: creditSubtitle(credit),
                                    detail: creditDetail(credit),
                                    width: 120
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
        let links = person?.externalIds?.links ?? []
        if let person, !links.isEmpty || person.homepage != nil {
            DetailSection("Links") {
                VStack(alignment: .leading, spacing: 10) {
                    if let tmdbURL = URL(string: "https://www.themoviedb.org/person/\(person.id)") {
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

                    if let homepage = person.homepage, let url = URL(string: homepage) {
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

    private func profileURL(size: TMDBImageSize) -> URL? {
        if let path = person?.profilePath,
           let url = tmdbService.imageURL(path: path, kind: .profile, size: size) {
            return url
        }
        return route.fallbackImageURL
    }

    private var detailRows: [PersonFact] {
        guard let person else { return [] }
        var rows: [PersonFact] = []

        if let birthday = person.birthday, !birthday.isEmpty {
            rows.append(PersonFact("Born", TMDBDate.longString(from: birthday) ?? birthday))

            if let ageLine = ageDescription(birthday: birthday, deathday: person.deathday) {
                rows.append(PersonFact("Age", ageLine))
            }
        }

        if let deathday = person.deathday, !deathday.isEmpty {
            rows.append(PersonFact("Died", TMDBDate.longString(from: deathday) ?? deathday))
        }

        if let place = person.placeOfBirth, !place.isEmpty {
            rows.append(PersonFact("Birthplace", place))
        }

        if let gender = person.genderDescription {
            rows.append(PersonFact("Gender", gender))
        }

        let otherNames = (person.alsoKnownAs ?? []).prefix(3).joined(separator: ", ")
        if !otherNames.isEmpty {
            rows.append(PersonFact("Also known as", otherNames))
        }

        let creditCount = (person.combinedCredits?.cast?.count ?? 0) + (person.combinedCredits?.crew?.count ?? 0)
        if creditCount > 0 {
            rows.append(PersonFact("Credits", "\(creditCount)"))
        }

        return rows
    }

    private func credits(for filter: CreditFilter) -> [TMDBPersonCredit] {
        let credits = filter == .acting
            ? (person?.combinedCredits?.cast ?? [])
            : (person?.combinedCredits?.crew ?? [])

        // Uncredited extras and one-off talk-show appearances crowd out the work
        // people actually know someone for, so rank by prominence and trim.
        return Array(
            credits
                .filter { ($0.voteCount ?? 0) > 0 || ($0.popularity ?? 0) > 1 }
                .sorted { $0.prominence > $1.prominence }
                .prefix(24)
        )
    }

    private func creditSubtitle(_ credit: TMDBPersonCredit) -> String? {
        if let character = credit.character, !character.isEmpty { return "as \(character)" }
        if let job = credit.job, !job.isEmpty { return job }
        return credit.department
    }

    private func creditDetail(_ credit: TMDBPersonCredit) -> String? {
        var parts: [String] = []
        if let year = credit.year { parts.append(year) }
        if credit.isTV, let episodes = credit.episodeCount, episodes > 0 {
            parts.append("\(episodes) eps")
        }
        if let score = credit.voteAverage, score > 0 {
            parts.append(String(format: "★ %.1f", score))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "38 (then), 61 (currently)" — the age when the title came out, and now.
    private func ageDescription(birthday: String, deathday: String?) -> String? {
        guard let birthDate = TMDBDate.parse(birthday) else { return nil }
        let calendar = Calendar.current

        let endDate = TMDBDate.parse(deathday) ?? Date()
        guard let age = calendar.dateComponents([.year], from: birthDate, to: endDate).year else { return nil }

        let status = deathday == nil ? "currently" : "at death"

        if let titleYear {
            let birthYear = calendar.component(.year, from: birthDate)
            let ageThen = titleYear - birthYear
            if ageThen > 0 && ageThen != age {
                return "\(ageThen) (then), \(age) (\(status))"
            }
        }
        return "\(age) (\(status))"
    }

    // MARK: - Loading

    @MainActor
    private func load() async {
        guard person == nil, !isLoading, tmdbService.isConfigured else { return }

        isLoading = true
        errorMessage = nil

        do {
            let personID: Int
            if let id = route.personID {
                personID = id
            } else {
                // Plex knew the name but not the TMDB id — look it up.
                personID = try await tmdbService.searchPerson(named: route.name).id
            }
            person = try await tmdbService.person(id: personID)
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }
}

private struct PersonFact: Identifiable {
    let label: String
    let value: String

    var id: String { label }

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }
}
