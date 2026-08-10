<div align="center">
  <img src="rolecall.png" alt="RoleCall" width="200"/>
</div>

# RoleCall

An iOS app that connects to your Plex Media Server to browse active sessions and dig into the cast, crew and background of whatever is playing, using The Movie Database (TMDB).

## Features

- **OAuth Login**: Secure authentication via Plex.tv with MFA support
- **Demo Mode**: Built-in demo account for app reviewers
- **Active Sessions**: View current video playback sessions on your Plex server
- **Now Playing**: Poster, ratings, genres, countries, directors, writers and full cast for the current stream — movies and TV episodes alike
- **Title Details**: Overview, tagline, certification, keywords, trailers, production companies, budget and box office, collections and recommendations
- **Where to Watch**: Streaming, rental and purchase availability for your region (provided by JustWatch via TMDB)
- **Actor Profiles**: Biographies, photo galleries, personal details, external profile links and ranked filmographies
- **TV Aware**: Series and per-episode details, including guest stars and episode crew
- **Server Info**: View Plex server capabilities and status

## Setup

1. Enter your Plex Media Server IP address in Settings
2. Tap "Login with Plex" to authenticate via Plex.tv
3. Browse active sessions and tap any cast member to view their profile

### TMDB API key (optional)

RoleCall works without any API key — it falls back to the metadata your Plex server already provides (summary, cast names and thumbnails, genres, ratings, directors and writers).

Adding a free TMDB key unlocks the extended data: biographies, filmographies, artwork, trailers, keywords, streaming availability and recommendations.

1. Create a free account at [themoviedb.org](https://www.themoviedb.org/signup)
2. Request an API key under [Settings → API](https://www.themoviedb.org/settings/api)
3. Copy the **API Read Access Token** (the long JWT-style token, not the shorter API Key)
4. In RoleCall, open Settings → TMDB and paste it, then tap **Save & Verify Key**

The token is validated against TMDB before it's saved, stored in the iOS Keychain, and sent only to `api.themoviedb.org`. You can remove it or clear the cached data at any time from the same screen.

## Being a good API citizen

TMDB requests are deliberately conservative:

- **Paced**: a shared throttle spaces every request at least 120 ms apart, far below TMDB's documented ceiling of roughly 50 requests/second
- **Cached**: responses are cached in memory and on disk — 7 days for title and person details, 3 days for lookups, 30 days for the image configuration — so revisiting a title costs no requests at all
- **Batched**: each title is fetched in a single call using `append_to_response`, so credits, images, videos, keywords, external IDs, certifications, recommendations and watch providers all arrive together
- **Well behaved on failure**: `429` responses honour `Retry-After` and back off the entire request queue; server errors retry with exponential backoff; missing or unauthorized responses fail fast instead of retrying
- **Identified**: requests carry a descriptive `User-Agent`

## Demo Mode

For app reviewers: tap "App Review? Use Demo Account" on the login screen to access demo mode without a Plex server.

## Requirements

- iOS 15.0+
- Xcode 16.0+
- Swift 5.0+
- Plex Media Server with network access
- Valid Plex account
- Optional: a free TMDB API Read Access Token

## Building

Open `RoleCall.xcodeproj` in Xcode and build normally. No additional configuration required.

```bash
# Simulator
xcodebuild -project "RoleCall.xcodeproj" -scheme "RoleCall" \
  -destination 'generic/platform=iOS Simulator,name=iPhone 16' build

# Device
xcodebuild -project "RoleCall.xcodeproj" -scheme "RoleCall" \
  -destination 'generic/platform=iOS' build
```

## API Endpoints

### Plex
- `POST https://plex.tv/api/v2/pins` — OAuth PIN generation
- `GET https://plex.tv/api/v2/pins/{pinId}` — OAuth polling
- `GET http://{server}:32400/?X-Plex-Token={token}` — Server capabilities
- `GET http://{server}:32400/status/sessions?X-Plex-Token={token}` — Active sessions
- `GET http://{server}:32400/library/metadata/{id}?X-Plex-Token={token}&includeGuids=1` — Item metadata, including the external IDs used to match against TMDB

### TMDB (api.themoviedb.org/3)
Authenticated with `Authorization: Bearer {API Read Access Token}`.

- `GET /configuration` — image base URL and available sizes
- `GET /authentication` — validates a newly entered token
- `GET /find/{external_id}?external_source=imdb_id|tvdb_id` — resolves a Plex GUID to a TMDB entry
- `GET /search/movie`, `/search/tv`, `/search/person` — fallback matching by title or name
- `GET /movie/{id}` — details with `credits,images,videos,keywords,external_ids,release_dates,recommendations,watch/providers`
- `GET /tv/{id}` — details with `aggregate_credits,images,videos,keywords,external_ids,content_ratings,recommendations,watch/providers`
- `GET /tv/{id}/season/{n}/episode/{n}` — episode details with `credits,images,external_ids,videos`
- `GET /person/{id}` — profile with `combined_credits,images,external_ids`

How a Plex item is matched: the `tmdb://` GUID is used when present, then `/find` with the IMDb or TVDB ID, and finally a title search scored on exact-title and release-year agreement. Episodes resolve their series first, then fetch the specific season and episode.

## Attribution

This product uses the TMDB API but is not endorsed or certified by TMDB. Streaming availability is provided by JustWatch via TMDB.

## License

See [LICENSE](LICENSE) for details.
