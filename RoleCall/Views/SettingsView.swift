//
//  SettingsView.swift
//  RoleCall
//
//  Created by Eric on 7/28/25.
//

import SwiftUI

struct SettingsView: View {
    @ObservedObject var plexService: PlexService
    @ObservedObject var tmdbService: TMDBService
    @State private var serverIP: String = ""
    @State private var showingAlert = false
    @Environment(\.dismiss) private var dismiss
    var onSettingsSaved: (() -> Void)?

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Plex Server Configuration")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Server IP Address")
                            .font(.headline)
                        TextField("Enter server IP address", text: $serverIP)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                            .keyboardType(.numbersAndPunctuation)
                            .autocorrectionDisabled()
                        Text("Enter the IP address of your Plex Media Server (port 32400 will be added automatically)")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        if !serverIP.isEmpty && !isValidIPAddress(serverIP) {
                            Text("⚠️ Please enter a valid IP address (e.g., 192.168.1.100)")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                    }
                    .padding(.vertical, 4)
                }

                TMDBSettingsSection(tmdbService: tmdbService)

                Section(header: Text("Actions")) {
                    Button("Save Settings") {
                        saveSettings()
                    }
                    .disabled(serverIP.isEmpty || !isValidIPAddress(serverIP))

                    if plexService.isLoggedIn {
                        Button("Logout", role: .destructive) {
                            plexService.logout()
                        }
                    }
                }

                if plexService.isLoggedIn {
                    Section(header: Text("Connection Status")) {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                            Text("Connected to Plex Server")
                        }

                        Text("Server: \(plexService.settings.serverIP)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Section(header: Text("Server Information")) {
                        NavigationLink(destination: ServerCapabilitiesView(plexService: plexService)) {
                            Label("Server Capabilities", systemImage: "server.rack")
                        }

                        NavigationLink(destination: ActivitiesView(plexService: plexService)) {
                            Label("Server Activities", systemImage: "gearshape.2")
                        }

                        NavigationLink(destination: SessionsView(plexService: plexService, selectedSessionIndex: $plexService.selectedSessionIndex)) {
                            Label("Active Sessions", systemImage: "play.circle")
                        }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .alert("Settings Saved", isPresented: $showingAlert) {
                Button("OK") { }
            } message: {
                Text("Your Plex server settings have been saved.")
            }
        }
        .onAppear {
            serverIP = plexService.settings.serverIP
        }
    }

    private func saveSettings() {
        plexService.updateServerIP(serverIP)
        if let onSettingsSaved = onSettingsSaved {
            onSettingsSaved()
            dismiss()
        } else {
            showingAlert = true
        }
    }

    private func isValidIPAddress(_ ip: String) -> Bool {
        let parts = ip.components(separatedBy: ".")
        guard parts.count == 4 else { return false }

        for part in parts {
            guard let num = Int(part), num >= 0 && num <= 255 else {
                return false
            }
        }
        return true
    }
}

// MARK: - TMDB section

/// Optional TMDB credentials. Everything here is additive: without a key the
/// app still works from Plex's own metadata.
struct TMDBSettingsSection: View {
    @ObservedObject var tmdbService: TMDBService

    @State private var tokenInput: String = ""
    @State private var isSaving = false
    @State private var cacheDescription: String?
    @State private var showingClearConfirmation = false

    private let signupURL = URL(string: "https://www.themoviedb.org/settings/api")

    var body: some View {
        Section(header: Text("TMDB (Optional)"), footer: footer) {
            if tmdbService.hasAPIKey {
                HStack {
                    Image(systemName: statusSymbol)
                        .foregroundColor(statusColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(statusTitle)
                        if case .invalid(let message) = tmdbService.keyState {
                            Text(message)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                if let cacheDescription {
                    Text("Cached TMDB data: \(cacheDescription)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Button("Clear Cached Data") {
                    Task {
                        await tmdbService.clearCache()
                        await refreshCacheSize()
                    }
                }

                Button("Remove API Key", role: .destructive) {
                    showingClearConfirmation = true
                }
                .confirmationDialog(
                    "Remove the TMDB API key?",
                    isPresented: $showingClearConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Remove Key", role: .destructive) {
                        tmdbService.clearAPIKey()
                        tokenInput = ""
                        cacheDescription = nil
                    }
                    Button("Cancel", role: .cancel) { }
                } message: {
                    Text("RoleCall will fall back to the details your Plex server provides.")
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("API Read Access Token")
                        .font(.headline)

                    SecureField("Paste your token", text: $tokenInput)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)

                    if case .invalid(let message) = tmdbService.keyState {
                        Text(message)
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }
                .padding(.vertical, 4)

                Button {
                    save()
                } label: {
                    HStack {
                        Text(isSaving ? "Verifying…" : "Save & Verify Key")
                        if isSaving {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)

                if let signupURL {
                    Link("Get a free TMDB API key", destination: signupURL)
                        .font(.caption)
                }
            }
        }
        .task {
            await refreshCacheSize()
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("A TMDB API Read Access Token unlocks biographies, filmographies, artwork, trailers, keywords and streaming availability. Without one, RoleCall shows only what your Plex server provides. The token is stored in the iOS Keychain and sent only to TMDB.")
            Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
        }
        .font(.caption)
    }

    private var statusTitle: String {
        switch tmdbService.keyState {
        case .valid: return "API key verified"
        case .verifying: return "Verifying…"
        case .invalid: return "API key problem"
        case .unverified, .absent: return "API key saved"
        }
    }

    private var statusSymbol: String {
        switch tmdbService.keyState {
        case .valid: return "checkmark.circle.fill"
        case .invalid: return "exclamationmark.triangle.fill"
        default: return "key.fill"
        }
    }

    private var statusColor: Color {
        switch tmdbService.keyState {
        case .valid: return .green
        case .invalid: return .orange
        default: return .secondary
        }
    }

    private func save() {
        isSaving = true
        Task {
            let saved = await tmdbService.saveAPIKey(tokenInput)
            isSaving = false
            if saved {
                tokenInput = ""
                await refreshCacheSize()
            }
        }
    }

    private func refreshCacheSize() async {
        guard tmdbService.hasAPIKey else {
            cacheDescription = nil
            return
        }
        let bytes = await tmdbService.cachedBytesOnDisk()
        cacheDescription = bytes > 0
            ? ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
            : "none yet"
    }
}

#Preview {
    SettingsView(plexService: PlexService(), tmdbService: TMDBService())
}
