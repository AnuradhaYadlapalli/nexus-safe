# Nexus Safe

Context-aware walking assistance for women walking alone. Nexus Safe shows
walking alternatives, mapped public places near a route, available crowd
information and an indicative contextual score. It never claims that a route
or place is safe.

**The score is an indicative heuristic, not a probability of safety.**

## What is in this repository

```
nexus-safe/
├── backend/            FastAPI backend (Python)
│   ├── app/            API, services, scoring
│   ├── tests/          pytest suite (14 tests)
│   ├── requirements.txt
│   └── .env.example
├── mobile/             Flutter Android app
│   ├── lib/
│   │   ├── screens/    Home, routes, simulated call
│   │   ├── widgets/    Map, score, establishment, emergency widgets
│   │   ├── models/     API models
│   │   ├── services/   API client, location, monitoring, voice, assistance
│   │   ├── app.dart
│   │   ├── config.dart
│   │   ├── main.dart
│   │   └── theme.dart
│   ├── test/           Dart tests
│   ├── android/        Android project, signing, icon, permissions
│   └── pubspec.yaml
├── API.md              API reference and scoring formula
└── dist/               Build output (APK, source ZIP)
```

## Stack

- Flutter + Dart + Material 3
- flutter_map + OpenStreetMap tiles
- geolocator, url_launcher, speech_to_text, share_plus, http,
  shared_preferences
- Python, FastAPI, httpx
- OpenStreetMap data: Overpass API (nearby places), Nominatim (destination
  search), FOSSGIS OSRM foot profile (walking routes)

No Firebase, no Supabase, no machine learning, no paid API, no Node.js.

## Backend

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env        # optional: change endpoints or settings
uvicorn app.main:app --host 0.0.0.0 --port 8000
```

- API docs (Swagger): http://localhost:8000/docs
- Health: http://localhost:8000/api/v1/health

Run the tests:

```bash
cd backend
.venv/bin/python -m pytest -q
```

### Hosting the backend

Any host that runs Python works (Render, Railway, Fly.io, a VPS, or your own
machine on the same network). Set `ALLOWED_ORIGINS` for production use and put
the service behind HTTPS. Then build the app with that URL:

```bash
cd mobile
flutter build apk --release --dart-define=API_BASE_URL=https://your-backend.example
```

The URL can also be changed inside the app: the hub icon in the home AppBar
opens the **Backend** dialog. Emergency features do not need the backend.

## Mobile app

```bash
cd mobile
flutter pub get
flutter test
flutter analyze
flutter run                      # with a connected device or emulator
flutter build apk --release \
  --dart-define=API_BASE_URL=https://your-backend.example
```

The APK is written to `mobile/build/app/outputs/flutter-apk/app-release.apk`.

Emulator note: the default URL is `http://10.0.2.2:8000`, the host machine as
seen from the Android emulator. On a real phone, use the computer's LAN address
or a hosted backend.

### Release signing

`android/key.properties` (keystore path, alias, passwords) is read by
`android/app/build.gradle`. The delivered build uses the keystore in
`android/keystore/nexussafe-release.jks`.

That keystore was generated for this delivery so the APK is installable and can
be updated later. Its password is documented in `android/key.properties`. For a
store release, generate your own keystore and keep it private:

```bash
keytool -genkeypair -v -keystore android/keystore/nexussafe-release.jks \
  -keyalg RSA -keysize 2048 -validity 10000 -alias nexussafe
```

Copy `android/key.properties.example` to `android/key.properties` and fill it
in. The example file documents the required fields. Do not commit the keystore
or `key.properties` to a public repository (both are listed in `.gitignore`).

### Android configuration

- Application ID: `com.nexussafe.app`
- App name: `Nexus Safe`
- minSdk 23, targetSdk 34, compileSdk 34
- Permissions: INTERNET, ACCESS_FINE_LOCATION, ACCESS_COARSE_LOCATION,
  RECORD_AUDIO, MODIFY_AUDIO_SETTINGS
- Launcher icon: adaptive icon generated from `assets/icon/icon.png`
- Cleartext HTTP is enabled so a self-hosted backend can work. Prefer HTTPS.

## Feature notes and honest limits

| Feature | Status | Notes |
|---|---|---|
| GPS position | Working | Real coordinates from geolocator. No hardcoded fallback. |
| Destination search | Working | Backend proxy to Nominatim; needs network. |
| 3 walking alternatives | Working | FOSSGIS OSRM foot profile. Routes can be fewer than 3 if OSRM returns fewer. |
| Contextual score | Working | Rule-based, weights documented in `API.md`. Score can be "not enough data". |
| Nearby establishments | Working | OpenStreetMap/Overpass. Only tagged data is shown. |
| Opening hours | Tagged only | The app never claims a place is open now. |
| Crowd activity | Unknown by default | No verified free pedestrian crowd API exists. Live/demo/unknown states are implemented; live needs a provider contract and server-side key. |
| Journey monitoring | Foreground only | Checks every 90 s while the app is open. Not surveillance. |
| Simulated call | Working | Local screen only. Makes no call. |
| Voice assistance | Works when the device supports it | Press-to-listen only; keyword "help nexus". |
| Emergency 112 | Working | Opens the dialler. Works without the backend. |
| Location sharing | Working | Google Maps link from real coordinates, shared through the system share sheet. Delivery cannot be confirmed by the app. |

## Privacy

- The app sends the coordinates you use for routing to the backend.
- The backend forwards them to OpenStreetMap services (OSRM, Overpass,
  Nominatim) and keeps no account or journey history.
- Request coordinates are not written to logs; upstream responses are cached
  in memory for up to 120 seconds.
- API keys, if any, stay on the server in environment variables.

## Limitations

- Public community services (Overpass, Nominatim, OSRM) can be slow or rate
  limited. The app shows an error and no invented data.
- OSM data can be incomplete or outdated. Coverage differs strongly by city.
- No live crowd data is available without a paid provider.
- Monitoring runs only in the foreground, by design.
- Voice recognition depends on the Android speech service and microphone
  permission.

## Documentation

- [API.md](API.md): endpoints, request/response examples, scoring formula.
- Swagger UI at `/docs` when the backend runs.

## Automated Android build

A GitHub Actions workflow is included at `.github/workflows/android-release.yml`.
Push this project to a GitHub repository (or run the workflow manually from the
Actions tab). It installs Flutter and Java, runs `flutter analyze` and
`flutter test`, builds the release APK, and uploads
`nexus-safe-android-release` as a downloadable workflow artifact. The workflow
uses debug signing unless you separately configure a private release keystore.

The APK built by CI uses the app's default backend URL (`10.0.2.2`, intended for
the Android emulator). For a physical-device build, configure a reachable HTTPS
backend URL using `--dart-define=API_BASE_URL=https://your-backend.example`, or
change the backend URL in the app's Backend settings after installation.
