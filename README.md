# WaterWatch — Community Water Problem Mapping & Open Data Platform

Citizens report water problems (photos + GPS + map), the community confirms them,
and admins verify/assign/track them — backed by live analytics.

| Layer | Tech |
|---|---|
| Mobile app | Flutter (Dart), flutter_map + OpenStreetMap, REST |
| Backend | Python FastAPI |
| Database | **SAP HANA Cloud** (auto-selected) → SQLite demo mode fallback |
| Admin dashboard | HTML/CSS/JS served by the backend at `/admin` |
| Auth | JWT + PBKDF2-HMAC-SHA256 password hashing (no plaintext, no creds in the app) |

```
D:\Water
├── backend/          FastAPI + 9 DB tables + admin dashboard (static/admin)
├── mobile/           Flutter app (bottom nav: Home / Map / Report / My Reports / Profile)
└── README.md         ← this file
```

---

## 1. Run the backend

```powershell
cd D:\Water\backend
pip install -r requirements.txt
python run.py                      # http://localhost:8000  (host 0.0.0.0, for phone access)
```

- API docs: http://localhost:8000/docs
- Health: http://localhost:8000/health
- On first run it seeds demo data (sample reports, users, departments).

### Demo accounts

| Role | Email | Password |
|---|---|---|
| Citizen | `citizen@demo.com` | `Password@123` |
| Admin | `admin@demo.com` | `Admin@123` |
| Other citizens | `asha@demo.com`, `ravi@demo.com` | `Password@123` |

## 2. Admin dashboard

Open **http://localhost:8000/admin** → login `admin@demo.com` / `Admin@123`

- Overview: animated stats, 30-day trend, status donut, category bars, hotspot list
- Reports: search + status/category/verification filters, detail modal, verify ✔,
  change status, assign to department, delete
- Citizens: enable/disable · Departments: add/rename/delete

## 3. Mobile app

### Option A — install the pre-built APK
`D:\Water\mobile\build\app\outputs\flutter-apk\app-release.apk`
(copy to phone → install → allow "unknown apps"; phone and PC on the **same Wi-Fi**)

### Option B — build it yourself
```powershell
$env:JAVA_TOOL_OPTIONS = "-Djava.net.preferIPv4Stack=true"
$env:ANDROID_SDK_ROOT  = "D:\Android\Sdk"
$env:GRADLE_USER_HOME  = "D:\Android\gradle"
cd D:\Water\mobile
flutter pub get
flutter build apk --release --dart-define=API_BASE_URL=http://<YOUR_PC_IP>:8000
```

`<YOUR_PC_IP>` = your PC's LAN IP, e.g. `192.168.0.102`
(find it with `Get-NetIPAddress -AddressFamily IPv4`).
Default (no define) is `http://10.0.2.2:8000` = Android emulator loopback.

### App features
- Register / login, session persistence
- Home: live counters, quick actions, recent reports, pull-to-refresh
- Report: 7 categories, photo capture, GPS + manual map pin adjustment, unique report ID
- Map: colored markers by category/status, filters, search, "nearby me"
- My Reports: 5 statuses (Submitted / Under Review / Verified / In Progress / Resolved)
- Community: one-tap confirm on any report (once per user)
- Notifications: in-app bell fed by admin actions
- Profile: edit + logout

## 4. Tests

```powershell
cd D:\Water\backend ; python -m pytest -q     # 15/15 API tests
cd D:\Water\mobile  ; flutter analyze          # No issues found
cd D:\Water\mobile  ; flutter test             # 4/4 widget tests
```

## 5. Database: SAP HANA Cloud vs demo mode

The backend **auto-selects** the engine:

- `.env` has `HANA_HOST` / `HANA_USER` / `HANA_PASSWORD` → connects to **SAP HANA Cloud**
  (`hana+hdbcli://`, schema created automatically, `hdbcli` + `sqlalchemy-hana` in requirements)
- Otherwise → **SQLite demo mode** (`backend/water_platform.db`) with seeded sample data

To switch, copy the template and fill it in:

```powershell
cd D:\Water\backend
copy .env.example .env
# then set HANA_HOST, HANA_PORT, HANA_USER, HANA_PASSWORD, HANA_SCHEMA
python run.py     # logs "[startup] Database: SAP HANA Cloud"
```

DB credentials live **only** on the server — the phone talks JWT-authenticated REST only.
Re-run the pytest suite against HANA after plugging in credentials to confirm parity.

## 6. Security notes

- Passwords: PBKDF2-HMAC-SHA256, per-user salt, 200k iterations
- Tokens: JWT (HS256), expiry from `ACCESS_TOKEN_EXPIRE_MINUTES`
- Uploads: stored server-side under `backend/uploads/`, served by an authenticated route
- Admin routes: role-checked (`is_admin`) — citizens get 403
- Android: `INTERNET` + location permissions declared in `AndroidManifest.xml`;
  cleartext HTTP enabled for LAN dev (use HTTPS in production)

## 7. Cloud deployment (live)

The backend is deployed on **Render** (free tier) so it works from any
network — no same-Wi-Fi requirement:

| | |
|---|---|
| **Live API + admin** | https://waterwatch-6riz.onrender.com (dashboard: `/admin`) |
| **Source** | https://github.com/Abhirajp16/Waterwatch (private) |
| **Deploy trigger** | push to `main` → Render redeploys automatically; the build runs the full test suite and **fails if any test fails** |
| **Free tier notes** | service sleeps after ~15 min idle (first request wakes it, up to ~60 s — the app shows a wake-up message); disk is ephemeral, so demo data is re-seeded on each fresh deploy |
| **APK** | built with `API_BASE_URL=https://waterwatch-6riz.onrender.com` and LAN fallbacks for local development |

### Pushing an update

```powershell
git add -A
git commit -m "what changed"
git push        # Render redeploys automatically (server-side changes reach all phones instantly)
```

Server-side changes (API, admin dashboard, rules) need **no APK update**.
UI changes in `mobile/` still need a rebuild + reinstall of the APK.

## 8. Troubleshooting

| Symptom | Fix |
|---|---|
| App: "Cannot reach http://…" | PC running? Same Wi-Fi? Firewall rule: `New-NetFirewallRule -DisplayName "WaterWatch" -Direction Inbound -Protocol TCP -LocalPort 8000 -Action Allow` (run PowerShell **as admin**) |
| Login shows "Request timed out" | The PC's LAN IP changed (DHCP). Find it with `ipconfig`, then either set a **fixed IP** on the PC (router DHCP reservation) or rebuild with `--dart-define=API_BASE_URL=http://<NEW_IP>:8000 --dart-define=API_FALLBACKS=http://<OLD_IP>:8000`. The app also auto-probes both URLs at startup (`/health`), so adding fallbacks keeps old installs working after an IP change |
| App can't reach after update | Reinstall the APK — an old build without the `INTERNET` permission can never connect |
| Gradle download times out | Keep `JAVA_TOOL_OPTIONS=-Djava.net.preferIPv4Stack=true` (IPv6 issue) |
| Kotlin/Gradle OOM crash | `mobile/android/gradle.properties` is tuned for this 7.3 GB machine (2 GB heap) — don't raise it back to 8 GB |

---

### Build stages (all complete except HANA)

1. ✅ Foundation · 2. ✅ Auth · 3. ✅ Home + notifications · 4. ✅ Report + map
5. ✅ My Reports + detail · 6. ✅ Profile · 7. ✅ Admin dashboard · 8. ✅ README/commands
- ⏳ SAP HANA Cloud switch-over — pending credentials
