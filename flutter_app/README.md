# Vehicle & Machinery Rental Management — Flutter App (Admin + Driver)

Complete Flutter 3 codebase connected to the Node.js + Express backend in [`../backend`](../backend).

- **Admin / Owner App**: Responsive Desktop sidebar, Tablet collapsible drawer, Mobile layout — Dashboard, Vehicles, Rent (auto-calc + invoice), Live Machine Timer, Expenses, Drivers (Bulk Attendance + Salary/Upad), Parties (3-Level Voice Search + Khata Bahi + WhatsApp Statement), Service & Maintenance, Credit Spare Parts Reconciliation, Reports & PDF Download, Settings & Audit Logs.
- **Driver / Operator App**: Completely separate mobile-first Hindi-first interface with **4 bottom tabs** (`Home`, `My Work`, `Spare Parts`, `Profile`), extra-large **green START WORK** & **red STOP WORK** buttons, live running timer, Hindi audio feedback (`flutter_tts`), voice search (`speech_to_text`), and offline queue + auto-sync.

## Design System
| Token | Value |
|-------|-------|
| Primary | `#155EEF` |
| Dark Navy | `#142B4A` |
| Background | `#F5F7FA` |
| Card | `#FFFFFF` |
| Success | `#16A34A` |
| Warning | `#F59E0B` |
| Danger | `#DC2626` |
| Text | `#1E293B` |
| Secondary Text | `#64748B` |
| Fonts | `Noto Sans Devanagari` (Hindi/Gujarati) & `Inter` (English) |

## Setup & Run (after installing Flutter SDK)

1. **Start the backend API first**:
   ```bash
   cd ../backend
   npm install
   npm run seed   # First time only
   npm run dev    # Runs on http://localhost:5000
   ```

2. **Install Flutter packages & run**:
   ```bash
   cd ../flutter_app
   flutter pub get
   flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:5000
   ```
   For a physical Android phone on the same Wi-Fi, pass your PC's local IP:
   ```bash
   flutter run --dart-define=API_BASE_URL=http://192.168.x.x:5000
   ```

3. **Demo Accounts** (from `backend/src/seed.js`):
   - **Owner (Admin UI)**: `9876543210` / `123456` (Hindi)
   - **Operator (Admin UI)**: `9825044444` / `1234` (Gujarati)
   - **Driver (Driver UI)**: `9825011111` / `1234` (Hindi)

## Android Permissions (add when generating `android/` platform folder)
Run `flutter create .` inside `flutter_app/` once Flutter SDK is installed (this keeps `lib/` and `pubspec.yaml` intact and generates platform folders), then add:
- `INTERNET`
- `RECORD_AUDIO` (for Hindi Voice Search)
- `CAMERA` / `READ_MEDIA_IMAGES` (for bill photo uploads)
