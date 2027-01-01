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

InsideTeam features 7 core operational modules with role-based permissions (Staff vs Admin):

| Module Code | Module Name | Description & Key Functions |
| :--- | :--- | :--- |
| **MOD-02** | **Document Control** | Controlled engineering drawings, verification approval stages, version revisions, and document distribution registers. |
| **MOD-03** | **SOP & Compliance** | Quality assurance checklists, step-by-step Standard Operating Procedures, verification sign-offs, and site audits. |
| **MOD-04** | **Budget Monitoring & Monthly Review** | Expense claims with receipts, Finance verification, monthly budgets per project, graphs, monthly and yearly reviews with PDF and Excel export. |
| **MOD-05** | **Subcontractor Safety & Performance** | Site safety induction, campaigns, NCRs and red cards. Subcontractor performance scoring (SPI), contract timeline milestones, machinery/manpower compliance memos, and SLA tracking. |
| **MOD-06** | **Material Procurement** | Procurement order tracking, automated step-by-step workflow pipeline, supplier verification, and delivery receiving. |
| **MOD-07** | **Equipment & Maintenance** | Machinery & tools registry, preventative maintenance schedules, operational status, and certification renewal alerts. |
| **MOD-08** | **Communication & Coordination** | Meeting records with discussion points, decisions, action items and uploaded minutes, plus distribution and follow-up tracking. |

---

## 🔐 Role-Based Access Control (RBAC)

- **Staff**: day-to-day site work, such as completing checklists, issuing NCRs, creating orders and drawings, recording deliveries and shortages, and handling equipment maintenance. They record meetings, action items and minutes for their projects, and can delete the meetings they created. They send expense claims and see only their own.
- **Admin**: everything staff can do, plus SOP and engineering sign-off, safety audit passes, red cards, subcontractor memos, construction authorization, the procurement payment step, monthly budgets and monthly budget reviews. Admins cannot verify claims.
- **Finance**: checks paper receipts and verifies, rejects or undoes claims from every project, and reads the budget reviews. It opens Budget Monitoring only.

Project access is enforced by Supabase Row Level Security. The other module checks run in the app only, so enforce them in Supabase too before those modules hold real data.

---

## 🛠️ Tech Stack & Architecture

- **Framework**: [Flutter](https://flutter.dev/) (Channel stable, Dart 3.x)
- **State Management**: Reactive state handling with `StatefulWidget` and `ChangeNotifier` services
- **Backend / Auth**: [Supabase](https://supabase.com/) integration for authentication and remote storage
- **UI & Design**: Custom Material 3 theme with cohesive slate/orange color palette, custom responsive layouts, and interactive SVG/CustomPainter flowchart modals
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
4. Make at least one Finance account the same way with `role = 'finance'`. Only Finance can verify claims, and never their own, so two accounts are needed if Finance staff also claim.
5. Make Supervisors the same way with `role = 'supervisor'`, then tick them under **Team** in their projects. Only a Supervisor can verify a stub setting, and never one they entered.
6. In **SOP Verification Checklist**, an admin enters each approved drawing's A1, A2 and B1 table and the project's plumbness limit.

Projects, staff assignments, job drawings, subcontractor records (safety, timeline, resources and SPI), expense claims, receipts and budgets, meetings with their minutes, and stub setting records are stored in Supabase, and the database enforces who can see them. The other modules still show sample data. `config/supabase.json` holds only the public URL and publishable key; never put a secret or service_role key there.

---

## 🧪 Testing

Run all unit and widget tests:
```bash
flutter test
```

---

## 📄 License

This project is licensed under the terms specified in the [LICENSE](LICENSE) file.
