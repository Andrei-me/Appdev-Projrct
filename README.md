# Projexia Flutter client

The Flutter app uses the PHP REST API in `projexia_backend`; it does not connect
directly to MySQL. The API base URL defaults to
`http://localhost/projexia_backend/api/v1`.

## Run on this computer

Start Apache and MySQL in XAMPP, then run:

```powershell
flutter run -d chrome
```

To explicitly select a backend URL:

```powershell
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost/projexia_backend/api/v1
```

If Chrome is running on another computer, replace `localhost` with the XAMPP
computer's LAN IP address. For an Android phone, use that same LAN IP because
`localhost` on the phone refers to the phone itself:

```powershell
flutter run --dart-define=API_BASE_URL=http://192.168.1.50/projexia_backend/api/v1
```

The login screen also lets you save the API URL for the current installation.
When `API_BASE_URL` is supplied at build/run time, it takes precedence over a
previously saved URL.

The browser and each phone keep their API URL separately. To share the same
workspace, configure them to reach the same XAMPP backend (for example, use the
computer's LAN IP on Android; `localhost` on a phone points to the phone).

The app opens in its dark cinematic theme by default; switch to light mode from
the navigation panel. It uses a responsive desktop sidebar and mobile
navigation, animated dashboard metrics, glass-style cards, and a reusable date
picker for project and task dates. Date selections are sent to the API in
`YYYY-MM-DD` format.

Projexia's geometric project-node logo is used throughout the app, including
Android launcher/splash assets and the web app icons. Page transitions, hover
states, and dashboard ambience are intentionally subtle and respect reduced
motion preferences for continuous animations.

## Web CORS

The PHP API must return CORS headers for the Flutter Web origin, including
`Authorization`, `Content-Type`, and `Accept`. The supplied API defaults to
allowing all origins for local development. If `API_CORS_ORIGINS` is configured
in the backend `.env`, add the exact Flutter Web origin (for example
`http://localhost:5000`). Do not enable wildcard origins for a production
deployment; use a trusted origin allowlist and HTTPS.

## Features

The client supports dashboard, groups and members, projects, tasks, calendar,
files, discussions, notifications, reports, and a read-only profile page.
Profile details come from the authenticated account response and are stored
securely on-device; the existing API does not expose profile editing. Group
deletion and discussion-message editing/deletion are also unavailable because
the REST API does not expose those operations. Image and text/CSV files can be
previewed; other formats can be downloaded.

## Offline use and synchronization

On Android and iOS, a successful online login stores the access token in
`flutter_secure_storage` and the profile/data snapshots in the app's local
SQLite database. The app opens the last authenticated session offline; logging
out clears both the secure token and cached account data. Passwords are never
stored. Registration and first-time login still require the API.

Projects, tasks, groups and members, calendar data, file metadata, discussions,
notifications, and reports are cached locally. Project/task/group edits,
supported deletions, discussion posts, notification read changes, member
changes, and file uploads are queued on-device and retried when the configured
API is reachable. Downloaded files and newly queued uploads are stored in the
local database; files marked "Online only" have not been downloaded and cannot
be opened without the API.

The status strip shows reachability, queued changes, last successful sync, and
conflicts. Sync checks the configured API rather than trusting network
connectivity alone. If a server record changed since the local baseline, both
versions are retained until the user chooses "Keep mine" or "Use server".
Android downloads server snapshots on startup, after reconnecting, after queued
updates, and during its periodic sync check; screens reload when downloaded
data changes. The last-successful-sync time advances only after the remote
snapshots have been fetched successfully.

The existing PHP API is read-only for the calendar, reports, and profile, and
does not expose group deletion or discussion edit/delete endpoints. Those
operations are therefore not offered offline. The API also has no
idempotency-key contract; retries look for a matching recent server record
before resending a create, but strict duplicate prevention after an ambiguous
network timeout requires backend idempotency support. No PHP or MySQL changes
are included.

Offline SQLite storage currently targets Android and iOS. The existing Flutter
Web and desktop targets remain usable online but show that offline storage is
unavailable there.

### Try offline mode on Android

1. Start Apache/MySQL in XAMPP and set the API URL to the computer's LAN IP,
   not `localhost`.
2. Sign in online and let the initial sync finish.
3. Turn on airplane mode, close Projexia, and reopen it. Cached screens remain
   available; create or edit a task/project to see the pending count increase.
4. Turn airplane mode off, ensure the phone can reach the same API URL, and tap
   **Retry sync**. Confirm the pending count clears and the server shows the
   change.
5. To verify offline file access, download a file while online first; the file
   list labels whether a file is actually saved on this device.

## Verification

```powershell
flutter pub get
flutter analyze
flutter test
flutter build web --release
flutter build apk --debug
```

See `C:\xampp\htdocs\projexia_backend\docs\API.md` for the backend endpoint
contract and local API setup.
