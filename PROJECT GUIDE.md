# Mobile Project Guide

## Architecture

```text
Flutter Android/iOS app
        │ REST + JSON over HTTP
        ▼
Dart API server (Shelf, localhost:8765)
        │ sqlite3
        ▼
backend/data/food_aid.sqlite
```

The app runs on Android or iOS. Its Flutter screens and providers do not connect to SQLite directly. `ApiService` sends authenticated requests to the Dart API. The server applies role checks, saves changes, performs matching, verifies delivery codes, and expires old records. The database structure is in `database/schema.sql`.

## Main source folders

- `lib/screens/`: mobile screens for donor, NGO, admin, authentication, and profile.
- `lib/providers/`: Provider state and API polling streams.
- `lib/models/`: JSON models for accounts, donations, and emergency requests.
- `lib/services/api_service.dart`: REST client and local session token.
- `backend/bin/server.dart`: starts the local Dart API and expiry scheduler.
- `backend/bin/seed_demo.dart`: creates the demo accounts.
- `backend/lib/src/server.dart`: API routes, authentication, automatic matching, simulated SMS, and expiry logic.
- `backend/lib/src/database.dart`: SQLite connection and schema initialization.
- `database/schema.sql`: SQLite tables and indexes.

## Roles and workflows

The app has donor, NGO, and admin roles. The donor publishes a donation with category, meal type, quantity, location, and expiry. The server matches it automatically. The donor personally takes the food to the matched NGO; the NGO's virtual inbox receives a short-lived code when the donor taps **Arrived**. The donor enters the code to confirm delivery.

NGOs can create emergency requests with food category, meal type, quantity, location, radius, and expiry. The server prioritizes the nearest compatible request with enough remaining quantity. NGOs can close or transfer an open or matched request. The server checks expiry every 30 seconds while running.

## Run on a mobile device

Follow the Android emulator or physical Android phone steps in [README.md](README.md). Keep the backend running while the app is open. On an Android emulator, the API host is `10.0.2.2`; on a physical phone, use the computer's LAN IP and start the server with `HOST=0.0.0.0`. iOS requires macOS and Xcode.

## Services

Firebase, email, SMS gateways, and push notifications are not connected. The OTP inbox and in-app notifications are local demo features. Location lookup uses mobile device location and geocoding plugins.
