# Zentra — Phase 3 Completion Report: UI/UX Design & Customer Application

Date: 2026-11-28
Executed by: Naf, on the Linux VM — per aver's instruction to run the work himself.
Status: **COMPLETE** (analyze clean, widget test passing, web build succeeded)

The default counter app in `apps/customer_app` has been fully replaced with the Zentra customer app UI, following the approved brand image. **This phase is UI only** — no Supabase, no payments, no VTU API, no real auth, no secrets.

> Platform note: on Flutter 3.50.1, `package:flutter/material.dart` is deprecated in favour of `package:material_ui/material_ui.dart` (already present in the Phase 2 pubspec — no dependency was added in this phase). All Phase 3 code imports `material_ui`, matching the project template, which keeps `flutter analyze` at zero issues.

## 1. Design system

**Palette** (`lib/theme/app_colors.dart`):

| Role | Colour | Hex |
|---|---|---|
| Navy 900 (splash / darkest bg) | deep navy | `#071A38` |
| Navy 800 | navy | `#0A2148` |
| Navy 700 | navy (gradient stop) | `#0E2C5C` |
| Brand blue | blue | `#1B6FE0` |
| Brand cyan | cyan | `#00C2C8` |
| Brand teal | teal | `#14D3C4` |
| Signature gradient | blue → cyan → teal, top-left → bottom-right | — |
| Success | green | `#22B573` |
| Error | red | `#E5484D` |
| Warning / pending-amber | amber | `#F5A623` |
| Light background | off-white | `#F6F8FB` |
| Light surface | white | `#FFFFFF` |
| Text dark / muted | — | `#0B1B33` / `#6B7A90` |
| Border | light grey-blue | `#E3E9F2` |
| Dark background / surface | — | `#050F22` / `#0C2247` |

**Typography & shape:** Material 3 default type scale with weight-driven hierarchy (w800 headings, w700 labels/buttons, w600 list titles); 16px card radius, 14px button radius, 12px input radius; inputs are filled with a 1.6px blue focus border; floating rounded snackbars. Both a light and a dark `ThemeData` are built from the same palette in `lib/theme/app_theme.dart`; a global `themeModeNotifier` switches modes (default: system).

**Logo:** the Zentra "Z" is drawn with widgets only (bold italic Z on a gradient rounded box, `lib/widgets/zentra_logo.dart`) — no image asset required.

## 2. File inventory (`apps/customer_app/lib/`)

| File | What it does |
|---|---|
| `main.dart` | Entry point; wires light/dark themes + `themeModeNotifier` into `MaterialApp`, starts at Splash. |
| `theme/app_colors.dart` | The brand palette constants + signature gradient. |
| `theme/app_theme.dart` | Builds light & dark `ThemeData`; holds `themeModeNotifier`. |
| `models/app_transaction.dart` | Transaction model + status enum (successful/pending/failed/reversed) + status labels. |
| `models/data_plan.dart` | Data plan model (network, name, type, price, validity). |
| `models/network_service.dart` | MTN/Airtel/Glo/9mobile + prefix lists and `detectNetwork()` auto-detection. |
| `models/app_notification.dart` | In-app notification model (transaction/promo/security). |
| `data/mock_data.dart` | **The only place placeholder content lives** — demo user, ₦12,500.00 display balance, 6 demo transactions, data plans per network, notifications, FAQs. Header comment marks it design-phase-only. |
| `utils/helpers.dart` | `formatNaira`, `formatDateTime`, `formatRelativeTime`, `generateTransactionRef` (ZTR-YYYYMMDD-XXX). Hand-written — no extra packages. |
| `utils/validators.dart` | Shared form validation: email, password, confirm password, Nigerian phone, full name, airtime amount. |
| `widgets/zentra_logo.dart` | Gradient Z logo mark. |
| `widgets/gradient_button.dart` | Primary CTA button (gradient, loading state). |
| `widgets/wallet_card.dart` | Blue-gradient wallet balance card with Fund Wallet pill. |
| `widgets/service_tile.dart` | Home grid shortcut tile + service colour set. |
| `widgets/transaction_tile.dart` | Transaction row with status icon, signed amount and status pill. |
| `widgets/promo_banner.dart` | "Stay Connected Always with Zentra" banner. |
| `widgets/section_header.dart` | Section title + optional "See All →" action. |
| `widgets/empty_state.dart` | Friendly empty-list placeholder (icon, message, optional action). |
| `widgets/network_selector.dart` | Network chips row shared by Airtime/Data screens. |
| `widgets/app_dialogs.dart` | "Coming soon" dialog, processing spinner dialog, confirmation detail rows. |
| `screens/splash_screen.dart` | Navy splash with logo/tagline; auto-advances after ~2s. |
| `screens/welcome_screen.dart` | Mockup landing: Create Account / Login / Continue as Guest. |
| `screens/login_screen.dart` | Login form with validation; clearly states auth connects in Phase 4, then enters the app for review. |
| `screens/register_screen.dart` | Sign-up form (name, email, phone, password, confirm) with full validation; same Phase 4 note. |
| `screens/main_shell.dart` | Bottom navigation shell: Home / History / Support / Profile (`IndexedStack`). |
| `screens/home_screen.dart` | Header + bell, wallet card, 8-service grid, promo banner, recent transactions (See All → History tab). |
| `screens/wallet_screen.dart` | Balance card, Fund Wallet (→ Phase 6 dialog), ledger-style history. |
| `screens/history_screen.dart` | Full transaction list with status filter chips; EmptyState when a filter matches nothing. |
| `screens/support_screen.dart` | Contact options + FAQ accordion. |
| `screens/profile_screen.dart` | Demo user info, settings shortcuts, **working dark-mode toggle**, logout to Welcome. |
| `screens/notifications_screen.dart` | Notification list with unread dots; "Clear all" demonstrates the empty state. |
| `screens/airtime_screen.dart` | Demo airtime flow (see §3). |
| `screens/data_screen.dart` | Demo data flow (see §3). |
| `screens/success_screen.dart` | Mockup success screen: green check, amount, ZTR- ref, date/time, status pill, Back to Home, plus a "demo transaction" note. |
| `test/widget_test.dart` | Smoke test: splash branding shows, then Welcome appears (updated from the counter test). |

## 3. Navigation map & flows

```
Splash ──(2s)──▶ Welcome ──▶ Register ─┐
                    │───────▶ Login ───┼─▶ MainShell (bottom nav)
                    └──(Guest)─────────┘     ├─ Home ─▶ Airtime ─▶ Confirm ─▶ Processing ─▶ Success ─▶ Back to Home
                                             │        ├▶ Data ────▶ Confirm ─▶ Processing ─▶ Success ─▶ Back to Home
                                             │        ├▶ Wallet (screen)
                                             │        ├▶ Notifications (bell)
                                             │        └▶ Electricity / Cable TV / Exam PIN / Rewards / More ─▶ "Coming soon" dialog
                                             ├─ History (filter chips)
                                             ├─ Support (FAQ)
                                             └─ Profile ─▶ Notifications, Dark mode, Logout ─▶ Welcome
```

**Airtime flow:** network chips with prefix auto-detect while typing (0803/0703→MTN, 0802→Airtel, 0705→Glo, 0809→9mobile, ported numbers can override manually), phone + amount validation, quick-amount chips (₦100–₦5,000), demo balance check, confirmation dialog → ~1.4s processing spinner → Success screen with generated `ZTR-` ref.

**Data flow:** network chips → plan cards from mock data (price + validity) → beneficiary phone validation → same confirmation → processing → Success pattern.

**Patterns included:** loading (button spinner, processing dialog), error (inline form validation + snackbars), empty states (History filter, cleared Notifications), confirmation dialogs before every "purchase".

## 4. What is mock vs real

**Real (works today):** all navigation, theming incl. dark mode, form validation, network auto-detection, currency/date formatting, ref generation format, filter/empty-state behaviour.

**Mock (clearly labelled in-app and in code):** user identity, ₦12,500.00 wallet display, all transactions, all data plans/prices, notifications, purchase outcomes. Every mock value lives in `lib/data/mock_data.dart` only. Login/register do not create or check accounts. "Purchases" deliver nothing. Electricity/Cable TV/Exam PIN tiles show "Coming soon" — no fake flows were built for them.

## 5. Verification results

| Check | Result |
|---|---|
| `flutter analyze` — apps/customer_app | ✅ **No issues found!** |
| `flutter test` — apps/customer_app | ✅ **All tests passed** (splash → welcome smoke test) |
| `flutter build web` — apps/customer_app | ✅ **Built build/web** (exit 0, ~192s compile on this VM) |

Screenshots: **skipped** — Chrome/Chromium is not installed on this VM (per instructions, it was not installed just for this).

## 6. What's next — Phase 4 hooks

- **Auth:** `login_screen.dart` / `register_screen.dart` `_submit()` methods are where Supabase Auth calls replace the demo snackbar + navigation; Splash is where the saved-session check goes.
- **User/profile:** `MockData.userName/userEmail/userPhone` → the Supabase `profiles` row; Profile screen reads it.
- **Wallet:** `MockData.walletBalance` (used by Home, Wallet, and the purchase balance checks) → server-side wallet ledger (Phase 5); Fund Wallet dialogs → Paystack flow (Phase 6).
- **Transactions:** `MockData.transactions` (Home recent, History, Wallet ledger) → `transactions` / `wallet_ledger` tables.
- **Plans:** `MockData.dataPlansByNetwork` → `data_plans` table fed by the VTU provider (Phase 7).
- **Notifications:** `MockData.notifications` → Supabase + Firebase Cloud Messaging (Phase 9).
- `mock_data.dart` is deleted once each consumer above is wired to the backend.
