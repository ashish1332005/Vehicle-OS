# Vehicle Rental & Machinery Management Backend

Complete REST API backend built from the proposal blueprint for JCB, Tractor, Dumper, and Trolley rental management — supporting **Hindi (`hi`)**, **Gujarati (`gu`)**, and **English (`en`)**.

## Quick Start

```bash
cd backend
npm install
npm run seed      # Creates demo database with realistic records
npm run dev       # Starts server on http://localhost:5000
```

### Demo Credentials (after `npm run seed`)
| Role | Mobile / Identifier | Password | Language |
|------|--------------------|----------|----------|
| Owner | `9876543210` | `123456` | Hindi (`hi`) |
| Driver | `9825011111` | `1234` | Hindi (`hi`) |
| Operator | `9825044444` | `1234` | Gujarati (`gu`) |

## Modules & Endpoints

### 1. Auth & User Control (`/api/auth`)
- `POST /api/auth/setup` — Initial owner setup (only if no owner exists)
- `POST /api/auth/login` — Mobile/email + password login (JWT)
- `POST /api/auth/google` — Google Sign-In endpoint
- `GET /api/auth/me` — Current user profile
- `PATCH /api/auth/language` — Switch language (`hi`, `gu`, `en`)
- `GET /api/auth/users` / `POST /api/auth/users` / `PATCH /api/auth/users/:id` — Staff accounts

### 2. Home Dashboard (`/api/dashboard`)
- `GET /api/dashboard?month=YYYY-MM` — Live cards: Rent Earned Today, Month Expenses, Pending from Parties, Driver Salary Pending, Total Vehicles, Active Timers, Pending Credit Parts, Alerts Count

### 3. Vehicles, Hour-Meter Readings & Service Logs (`/api/vehicles`)
- `GET /api/vehicles` — List with live Engine Oil / Transmission service status & doc expiry alerts
- `POST /api/vehicles` / `PUT /api/vehicles/:id` / `DELETE /api/vehicles/:id`
- `POST /api/vehicles/:id/readings` — Log opening/closing/daily readings (hours & km)
- `GET /api/vehicles/:id/monthly-usage?month=YYYY-MM` — Opening vs Closing auto-calculation
- `GET /api/vehicles/:id/service-logs` / `POST /api/vehicles/:id/service-logs` — Auto-resets service interval & adds to expenses

### 4. Parties, 3-Level Voice Search & Khata Bahi (`/api/parties`)
- `GET /api/parties/search?q=नारायण` — 3-Level Disambiguation (Name, Father's Name, Village, Mobile)
- `GET /api/parties` — Total work, total paid, due amount
- `GET /api/parties/:id/ledger` — Full chronological timeline with running balance
- `POST /api/parties/:id/payments` — Receive Cash / Bank / UPI payment
- `GET /api/parties/:id/whatsapp-statement?lang=hi|gu|en` — WhatsApp statement + UPI link

### 5. Rent Section (`/api/rent`)
- `GET /api/rent` — Date-clustered records + summary
- `POST /api/rent` / `PUT /api/rent/:id` / `DELETE /api/rent/:id` — Auto-calculates `totalAmount = quantity * rate`

### 6. Expenses & Fuel Efficiency (`/api/expenses`)
- `GET /api/expenses/categories` / `POST /api/expenses/categories`
- `GET /api/expenses/fuel-efficiency` — Diesel L/hr & km/L tracker with high-consumption alerts
- `GET /api/expenses` / `POST /api/expenses` / `PUT /api/expenses/:id` / `DELETE /api/expenses/:id`

### 7. Drivers, Bulk Attendance & Upad Ledger (`/api/drivers`)
- `GET /api/drivers` / `POST /api/drivers` / `PUT /api/drivers/:id`
- `POST /api/drivers/attendance/bulk` — One-click Full / Half / Absent for all drivers
- `GET /api/drivers/attendance/calendar?month=YYYY-MM` — Color-coded monthly calendar data
- `GET /api/drivers/salary-summary?month=YYYY-MM` — Fixed monthly & daily rate calculation minus Upad
- `GET /api/drivers/:id/advances` / `POST /api/drivers/:id/advances` — Upad ledger

### 8. Start/Stop Timer — Zero-Typing Mode (`/api/timers`)
- `GET /api/timers` — Running & completed sessions
- `POST /api/timers/start` — One-tap Start
- `POST /api/timers/:id/stop` — One-tap Stop (auto-counts hours/trips & creates Rent entry)

### 9. Credit Parts Tracking (`/api/credit-parts`)
- `GET /api/credit-parts` — Pending bill & billed parts
- `POST /api/credit-parts` — Driver logs shop name + item without amount (triggers owner alert)
- `POST /api/credit-parts/:id/reconcile` — Owner enters final bill → auto-adds to Expenses

### 10. Unified Alerts (`/api/alerts`)
- `GET /api/alerts?lang=hi|gu|en` — Service (500/600/700h), Document Expiry (15 days), Driver License Expiry, Pending Credit Parts

### 11. Reports & PDF Export (`/api/reports`)
- `GET /api/reports/rent?from=&to=&format=json|pdf`
- `GET /api/reports/expenses?from=&to=&format=json|pdf`
- `GET /api/reports/service-history?vehicleId=&format=json|pdf`
- `GET /api/reports/profit-loss?from=&to=&format=json|pdf`

### 12. Uploads, Offline Sync, Audit Logs & Settings
- `POST /api/uploads` (`multipart/form-data`, field `file`) — Diesel slip / repair bill / meter reading photo
- `POST /api/sync/batch` — Idempotent offline mode batch sync using `clientId`
- `GET /api/audit-logs` — Full audit trail (who created/edited/deleted what)
- `GET /api/settings` / `PUT /api/settings` — Business name, UPI ID, alert thresholds
