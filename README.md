# Zentra

**Everything digital. One place.**

Zentra is a production-ready Nigerian Virtual Top-Up (VTU) platform. Customers register, fund a wallet, and buy airtime, data, and (in later phases) electricity, cable TV, and exam PINs across MTN, Airtel, Glo, and 9mobile. Revenue comes from transaction commissions and service margins.

## Architecture (Phase 1, approved)

- **Customer app** — Flutter, one codebase for Android, iOS, and Web (`apps/customer_app`)
- **Admin dashboard** — Flutter Web, admin-only (`apps/admin_dashboard`)
- **Backend** — Supabase: PostgreSQL + Auth + Row Level Security, with Edge Functions (Deno/TypeScript) holding ALL money logic server-side (`supabase/`)
- **Payments** — Paystack (primary) and Flutterwave. Wallets are credited ONLY after a server-verified webhook — never from a frontend success message.
- **VTU delivery** — a provider-abstraction layer in Edge Functions, so VTU providers can be swapped/added without rebuilding the apps. API secrets live only in server-side environment variables.
- **Wallet engine** — ledger-based: every credit/debit is a ledger entry with a unique reference, idempotency keys, and pending / successful / failed / reversed states. Balances are never edited directly.
- **Notifications** — Firebase Cloud Messaging (push) plus in-app notifications.

Launch order: **Android + Web first, iOS later.**

## Folder structure

```
zentra-vtu-platform/
├── apps/
│   ├── customer_app/      ← Flutter customer app (Android / iOS / Web)
│   └── admin_dashboard/   ← Flutter Web admin dashboard
├── supabase/
│   ├── migrations/        ← versioned database schema
│   └── functions/         ← Edge Functions: wallet, payments, VTU, webhooks
├── packages/
│   └── shared/            ← shared models, theme, design system
├── docs/                  ← architecture and phase reports
├── tests/                 ← wallet / payment / purchase test plans
├── .env.example           ← variable NAMES only, never real secrets
└── README.md
```

## Setup (Phase 2 state)

1. Install Flutter (stable channel): https://docs.flutter.dev/get-started/install
2. Verify your machine: `flutter doctor`
3. Customer app:
   ```
   cd apps/customer_app
   flutter pub get
   flutter analyze
   flutter build web        # or: flutter run -d chrome
   ```
4. Admin dashboard:
   ```
   cd apps/admin_dashboard
   flutter pub get
   flutter build web
   ```
5. Copy `.env.example` to a local `.env` for tooling that needs it, and fill in values from your own Supabase / Paystack accounts. **Never commit `.env` or any real key.**

## Development phases

1. ✅ Planning and architecture
2. ✅ Development environment setup (see `docs/phase-2-report.md`)
3. UI/UX design and customer application
4. Authentication and database
5. Wallet and transaction engine
6. Payment integration (sandbox first)
7. Airtime and data API integration (sandbox first)
8. Admin dashboard
9. Notifications and referrals
10. Security testing and optimization
11. Android, iOS, and web deployment

> No fake payment processing and no fake wallet balances — every integration is tested in sandbox with real credentials before it is called working.
