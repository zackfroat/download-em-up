# InsideTeam

> **Build Safer. Work Smarter. Together.**  
> Enterprise-grade Construction Management & Telecommunication Infrastructure Operations Platform.

---

## 📲 Install the App

InsideTeam is a Progressive Web App (PWA): open its URL in a browser and install it, with no app store or APK needed.

- **Android (Chrome)**: menu → **Add to Home screen** / **Install app**
- **iPhone / iPad (Safari)**: Share → **Add to Home Screen**
- **Desktop (Chrome / Edge)**: install icon in the address bar

After the first visit the app also opens offline. Signing in and live data still need a connection when Supabase is configured.

The earlier Android build remains available as [v0.0.1 (APK)](https://github.com/zackfroat/download-em-up/releases/tag/v0.0.1).

---

## 📌 Project Overview

**InsideTeam** is a cross-platform (Mobile, Web, Desktop) application built with Flutter & Dart designed for construction project directors, site managers, safety officers, and field staff. It streamlines and unifies project workflows across telecommunication, safety, procurement, sub-contracting, and financial tracking.

---

## 🚀 Key Modules & Capabilities

InsideTeam features 8 core operational modules with role-based permissions (Staff vs Admin):

| Module Code | Module Name | Description & Key Functions |
| :--- | :--- | :--- |
| **MOD-01** | **Safety & Training** | Site safety induction, monthly safety campaigns, incident logging, NCR tracking, and interactive safety workflow audit flowcharts. |
| **MOD-02** | **Document Control** | Controlled engineering drawings, verification approval stages, version revisions, and document distribution registers. |
| **MOD-03** | **SOP & Compliance** | Quality assurance checklists, step-by-step Standard Operating Procedures, verification sign-offs, and site audits. |
| **MOD-04** | **Budget Tracking & Cost Review** | Work package budget breakdown, financial variance analytics, monthly disbursement reviews with Director sign-off gating. |
| **MOD-05** | **Subcontractor Management** | Subcontractor performance scoring (SPI), contract timeline milestones, machinery/manpower compliance memos, and SLA tracking. |
| **MOD-06** | **Material Procurement** | Procurement order tracking, automated step-by-step workflow pipeline, supplier verification, and delivery receiving. |
| **MOD-07** | **Equipment & Maintenance** | Machinery & tools registry, preventative maintenance schedules, operational status, and certification renewal alerts. |
| **MOD-08** | **Site Progress & Scheduling** | Milestone tracking, baseline progress comparisons, project calendar synchronization, and delay mitigations. |

---

## 🔐 Role-Based Access Control (RBAC)

- **Staff**: day-to-day site work, such as completing checklists, issuing NCRs, creating orders and drawings, recording deliveries and shortages, and handling equipment maintenance. Budgets are read-only.
- **Admin**: everything staff can do, plus SOP and engineering sign-off, safety audit passes, red cards, subcontractor memos, construction authorization, the procurement payment step, budget changes and monthly disbursement sign-off.

Project access is enforced by Supabase Row Level Security. The other module checks run in the app only, so enforce them in Supabase too before those modules hold real data.

---

## 🛠️ Tech Stack & Architecture

- **Framework**: [Flutter](https://flutter.dev/) (Channel stable, Dart 3.x)
- **State Management**: Reactive state handling with `StatefulWidget` and `ChangeNotifier` services
- **Backend / Auth**: [Supabase](https://supabase.com/) integration for authentication and remote storage
- **UI & Design**: Custom Material 3 theme with cohesive slate/teal/amber color palette, custom responsive layouts, and interactive SVG/CustomPainter flowchart modals
- **Primary Platform**: Installable web app (PWA, CanvasKit) with offline start via `web/sw.js`

---

## 🏃 Getting Started & Development

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (`^3.13.2` or later)
- Chrome or Edge
- Git

### 1. Clone the repository
```bash
git clone https://github.com/zackfroat/download-em-up.git
cd download-em-up
```

### 2. Install dependencies
```bash
flutter pub get
```

### 3. Run the development server
```bash
# Run on Web Server
flutter run -d web-server --web-port=3000
```

### 4. Build the PWA
```bash
flutter build web --release
```
Deploy the contents of `build/web/` to any static host. **HTTPS is required** for installing and offline use.

Firebase Hosting is configured in `firebase.json`. After building:
```bash
firebase deploy --only hosting --project <your-project-id>
```

If the app is served from a sub-path, set it at build time:
```bash
flutter build web --release --base-href /download-em-up/
```

Without extra options the build runs in mock mode with public test accounts, so do not use it for real data. To build against Supabase:

```bash
flutter build web --release --dart-define-from-file=config/supabase.json
```

### Supabase setup

1. Run the files in `supabase/migrations/` in number order in the Supabase SQL Editor.
2. Add accounts under Authentication > Users. Every new account starts as staff with no projects.
3. Make the first admin in the SQL Editor: `update public.user_profiles set role = 'admin' where email = 'you@example.com';`

Projects, staff assignments, job drawings and subcontractor records (safety, timeline, resources and SPI) are stored in Supabase, and the database enforces who can see them. The other modules still show sample data. `config/supabase.json` holds only the public URL and publishable key; never put a secret or service_role key there.

---

## 🧪 Testing

Run all unit and widget tests:
```bash
flutter test
```

---

## 📄 License

This project is licensed under the terms specified in the [LICENSE](LICENSE) file.
