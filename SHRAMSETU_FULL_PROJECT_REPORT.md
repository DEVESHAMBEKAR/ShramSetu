# ShramSetu — Complete Technical & Architectural Project Documentation

**Project Name:** ShramSetu (श्रमसेतु)  
**Domain:** AI-Powered Cooperative Skilled Worker Service Marketplace & Municipal Digital Public Infrastructure (DPI)  
**Primary Author / Maintainer:** Devesh Ambekar (`deveshambekar@outlook.com`)  
**Repository Snapshot Summary:** `178` Dart source files (`app/lib/`), `69` automated Dart test files (`app/test/`), `51` PostgreSQL migration scripts (`001`–`054`), `8` Supabase Deno Edge Functions, `2` native Android Kotlin services/activities, and multi-seed IEEE research benchmark artifacts.

---

## 1. Executive Summary & Problem Statement

### 1.1 Background & Motivation
Informal skilled service workers in India (plumbers, electricians, carpenters, painters, appliance technicians, cleaners, drivers, gardeners) frequently rely on opaque commercial aggregator platforms or unorganized word-of-mouth referrals. Commercial platforms typically suffer from:
1. **Winner-Take-All Ranking Bias:** Reputation-heavy or highest-rated algorithms direct disproportionate booking volume to a small elite subset while newly onboarded, migrant, or part-time artisans suffer systemic starvation.
2. **Commission & Payment Opacity:** Workers lack clear visibility into statutory deductions, cash vs. digital settlement reconciliation, bank payout UTR references, and customer billing breakdowns.
3. **Absence of Cooperative Identity & Welfare Protection:** Independent gig workers lack verifiable cooperative credentials, accident insurance tracking, skill/service-area governance, and localized union escalation channels.

### 1.2 Solution Overview (`ShramSetu`)
ShramSetu is a **cooperative-governed, multi-role local service marketplace** built around **regional Labour Cooperative Federations** (e.g., *Pune District Labour Cooperative Federation*). Instead of centralized gig-platform exploitation, ShramSetu combines:
- **Explainable FairMatch Worker Recommendation (`fairmatch_v1`)**: Balances consumer utility (verified skill, Haversine proximity, live availability, rating, tenure) with an explicit inverse-workload fairness term to prevent saturation and lift newcomer discovery.
- **Cooperative Demand Forecasting (`demand_forecast_v1`)**: Uses Holt-Winters additive seasonal smoothing and out-of-sample chronological evaluation to warn Federation Admins of upcoming supply deficits or surpluses.
- **Sovereign Escrow & Cash Separation**: Strictly isolates *Cash-on-Service* orders (settled on-site, never triggering gateway escrow payouts) from *Razorpay UPI/Gateway* payments (held in federation escrow until manual 1-click weekly batch UTR release after bank passbook verification).
- **Verifiable Digital Worker Identity Cards**: Generates ISO/IEC 7810 ID-1 (PAN-card size `85.60 mm × 53.98 mm`) two-sided digital/PDF ID cards with uniform 4:5 portrait photos and live QR verification routes (`/verify/worker/:token`).
- **Multi-Channel Lifecycle Alerts & Android Floating Active-Order Overlay**: Coordinates Brevo/SMTP transactional emails, phone SMS, Firebase Cloud Messaging push alerts, and a delivery-partner-style Android `SYSTEM_ALERT_WINDOW` floating active-order bubble for dispatched workers.

---

## 2. Technology Stack & Cross-Platform Targets

| Layer | Technology / Package | Exact Role in ShramSetu |
| :--- | :--- | :--- |
| **Frontend Framework** | Flutter & Dart (`sdk: ^3.13.1`, app version `1.0.0+1`) | Single codebase targeting Android Mobile APK and Web Portal PWA (`--base-href /ShramSetu/`) |
| **Backend & Database** | Supabase (`supabase_flutter: ^2.17.2`, PostgreSQL + RLS) | Relational persistence, Row Level Security, Realtime streams, Private KYC storage buckets |
| **Serverless Compute** | Supabase Edge Functions (Deno / TypeScript) | HMAC Razorpay verification, Escrow payout release, Email OTP hashing, Multi-channel notifications, FCM v1 push |
| **Phone & Push Auth** | Firebase (`firebase_core: ^3.12.0`, `firebase_auth: ^5.7.0`, `firebase_messaging: ^15.2.0`) | Phone SMS OTP delivery (`OTP_PROVIDER=firebase`), native Android Google picker fallback, FCM push tokens |
| **Payments** | Razorpay (`razorpay_flutter: ^1.3.7` + Web `checkout.js`) | Gateway order creation (`create-payment-order`), signature validation (`verify-payment`), idempotent webhook reconciliation |
| **Maps & Geolocation** | `geolocator: ^13.0.2`, `geocoding: ^3.0.0`, `google_maps_flutter: ^2.10.0`, CARTO / OpenStreetMap fallback | Coordinate capture, live artisan tracking, custom interactive Web/Mobile map picker, Haversine distance calculations |
| **Documents & Media** | `pdf: ^3.11.1`, `printing: ^5.13.1`, `image: ^4.13.1`, `file_picker: ^13.0.0`, `image_picker: ^1.2.3`, `share_plus: ^13.3.1` | PAN-sized Worker ID PDF export, Customer GST Tax Invoices, 4:5 portrait photo cropping, KYC document uploads |
| **Android Native** | Kotlin (`MainActivity.kt`, `WorkerActiveOrderOverlayService.kt`) | `com.shramsetu/worker_overlay` floating bubble service, `com.shramsetu/device_notifications` tray channel, `com.shramsetu/native_auth` native Google account picker, deep link callback (`io.supabase.shramsetu://login-callback`) |
| **Configuration** | `flutter_dotenv: ^6.0.1` | Runtime `.env` + `--dart-define` configuration (`USE_MOCK_DATA`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `OTP_PROVIDER`, Firebase & Razorpay public keys, `CARTO_API_KEY`) |
| **CI/CD** | GitHub Actions ([deploy-pages.yml](file:///c:/ShramSetu/.github/workflows/deploy-pages.yml)) | Automated Flutter Web release build (`--base-href /ShramSetu/`) deployed to `gh-pages` + Android APK CI artifact build on push to `main` |

---

## 3. Architecture & Directory Blueprint

ShramSetu enforces strict layer separation (`AGENTS.md` architecture rules): UI screens never execute raw database queries directly; all data access flows through repository interfaces bound by `DI.setup()` in [dependency_injection.dart](file:///c:/ShramSetu/app/lib/core/config/dependency_injection.dart), enabling zero-network Mock testing vs. live Supabase execution via `AppConfig.useMockData`.

```
c:\ShramSetu\
├── app\                                 # Flutter Multi-Platform Client
│   ├── android\app\src\main\            # AndroidManifest.xml + Kotlin native services
│   │   └── kotlin\com\example\app\
│   │       ├── MainActivity.kt
│   │       └── WorkerActiveOrderOverlayService.kt
│   ├── lib\
│   │   ├── main.dart                    # Entry point, RoleGuard routing, Locale & ScrollBehavior
│   │   ├── core\                        # Shared domain infrastructure (config, models, repos, services, theme, utils, localization)
│   │   ├── features\                    # Feature modules (auth, customer, booking, worker, admin)
│   │   └── shared\widgets\              # Reusable responsive web shells, desktop auth shells, maps, PDF/doc viewers, preferences UI
│   ├── test\                            # 69 automated unit, widget, overflow, E2E & security tests
│   └── web\index.html                   # Web PWA shell, mobile viewport meta, Razorpay SDK, Android APK OAuth handoff guard
├── supabase\
│   ├── migrations\                      # 51 sequential SQL schema, RLS, trigger & RPC migrations (001–054)
│   └── functions\                       # 8 Deno Edge Functions
├── ai-service\                          # Reserved Python AI microservice scaffold (.gitkeep directories)
├── benchmark_results\                   # Multi-seed JSON logs for FairMatch IEEE evaluation (seeds 42, 101, 777, 2024, 9999)
├── docs\                                # Detailed design, security, state machine, and audit specifications
├── FairMatch_Research_Paper_IEEE.md     # Full IEEE-format academic paper backing the FairMatch framework
├── FairMatch_Research_Paper_IEEE.docx   # Word manuscript copy
└── RELEASE_NOTES_v1.0.0.md              # Release changelog
```

### 3.1 Dependency Injection Matrix (`DI.setup()`)
Defined in [dependency_injection.dart](file:///c:/ShramSetu/app/lib/core/config/dependency_injection.dart):

| Interface | Live Supabase Implementation | Mock Implementation |
| :--- | :--- | :--- |
| `IAuthRepository` | `SupabaseAuthRepository` | `MockAuthRepository` |
| `IUserRepository` | `SupabaseUserRepository` | `MockUserRepository` |
| `ICustomerRepository` | `SupabaseCustomerRepository` | `MockCustomerRepository` |
| `IWorkerRepository` | `SupabaseWorkerRepository` | `MockWorkerRepository` |
| `IAdminRepository` | `SupabaseAdminRepository` | `MockAdminRepository` |
| `IStorageRepository` | `SupabaseStorageRepository` | `MockStorageRepository` |
| `IPaymentRepository` | `SupabasePaymentRepository` | `MockPaymentRepository` |
| `IReviewRepository` | `SupabaseReviewRepository` | `MockReviewRepository` |
| `INotificationRepository` | `SupabaseNotificationRepository` | `MockNotificationRepository` |
| `ICommunicationRepository` | `SupabaseCommunicationRepository` | `MockCommunicationRepository` |
| `IFairMatchRepository` | `SupabaseFairMatchRepository` | `MockFairMatchRepository` |
| `IDemandForecastRepository` | `SupabaseDemandForecastRepository` | `MockDemandForecastRepository` |

Singletons & domain services wired at startup:
- `FairMatchService` + `FairMatchEngine.instance`
- `DemandForecastService` + `DemandForecastingEngine.instance`
- `FederationScopeService`
- `AuditLogService`
- `NotificationService.instance`
- `LocationService`
- `LifecycleNotificationService.instance`
- `WorkerActiveOrderOverlayService.instance`

---

## 4. Roles, Security Boundaries & Application Routing

### 4.1 Role Hierarchy & Strict Portal Isolation
ShramSetu maintains strict separation across user roles (`RoleGuard` in [role_guard.dart](file:///c:/ShramSetu/app/lib/core/widgets/role_guard.dart) and server-side RLS helpers `auth_user_role()`, `get_admin_federation_ids()`):
1. **`CUSTOMER`**: Can discover active/verified workers in serviceable areas, create scheduled or SOS bookings, track arrival live, verify start/completion OTPs, pay via Cash or Razorpay, download invoices, rate workers, and submit complaints. Blocked from `/worker/*` and `/admin/*`.
2. **`WORKER`**: Onboards with personal, address, trade, service area, KYC docs, and bank passbook details. Verified by Admin before going on-duty (`requiresBankVerificationForWork` also gates duty toggle and job acceptance until bank verification is approved). Executes jobs, logs dynamic hardware parts used on-site, confirms cash collection or awaits weekly UTR escrow payouts, files skill/area change tickets, views earnings/insurance/welfare benefits, and uses floating active-order overlay on Android.
3. **`ADMIN` / `FEDERATION_ADMIN`**: Scoped strictly to their assigned cooperative federation (`admin_federation_scope` / `federation_admins`). Approves/rejects worker KYC & bank requests, resolves area/skill change tickets, manages federation services/tariffs, monitors bookings, triggers manual 1-click weekly batch UTR releases for gateway-paid completed jobs, manages welfare/insurance, and inspects demand forecasts.
4. **`SUPER_ADMIN`**: National oversight across all federations (`SuperAdminMainLayout` 7 tabs: Overview, Federations, All Workers, Live Deliveries Trace, Customers, Audit Logs, Settings). Provisions/reassigns/removes Federation Admins and resets passwords via `SECURITY DEFINER` RPCs (`create_federation_admin`, `super_admin_reset_password`, etc.).

### 4.2 Named Routes ([main.dart](file:///c:/ShramSetu/app/lib/main.dart))

| Route | Target Screen | Access Guard |
| :--- | :--- | :--- |
| `/` | `SplashScreen` | Public |
| `/onboarding` | `OnboardingScreen` | Public |
| `/login/customer` | `CustomerLoginScreen` | Public (rejects `WORKER` accounts) |
| `/login/worker` | `WorkerLoginScreen` | Public (rejects `CUSTOMER` accounts) |
| `/login/admin` | `AdminLoginScreen` | Public |
| `/verify-identity` | `IdentityVerificationScreen` | Dual Phone + Email OTP Verification |
| `/customer/onboarding` | `CustomerProfileOnboardingScreen` | `RoleGuard('CUSTOMER')` |
| `/customer/home` | `CustomerMainLayout` | `RoleGuard('CUSTOMER')` |
| `/worker/registration` | `WorkerRegistrationScreen` | `RoleGuard('WORKER')` |
| `/worker/under-verification` | `WorkerUnderVerificationScreen` | `RoleGuard('WORKER')` |
| `/worker/dashboard` | `WorkerMainLayout` | `RoleGuard('WORKER')` |
| `/admin/home` | `AdminMainLayout` | `RoleGuard('ADMIN')` |
| `/super-admin/home` | `SuperAdminMainLayout` | `RoleGuard('ADMIN')` |
| `/verify/worker/:token` | `WorkerVerifyScreen` (`onGenerateRoute`) | Public QR ID Card Verification Endpoint |

### 4.3 Authentication, OAuth & Responsive Web/Mobile UX
- **Dual Identity Verification**: Both phone OTP (Firebase SMS / mock) and email OTP (`send-email-otp` + `verify-email-otp` storing SHA-256 OTP hashes in `public.email_otp_verifications` and delivering via Brevo/Resend/Apps Script) confirm identity in `public.users`. Login OTP verification intentionally suppresses lifecycle email/SMS notifications while all account approval and order updates fire multi-channel alerts.
- **Android Native Google Picker (`AndroidNativeAuthService` + `MainActivity.kt`)**: On Android APK, avoids unintended browser redirect loops by invoking native Google account picker (`AccountManager.newChooseAccountIntent` / Web OAuth deep-link handoff via `io.supabase.shramsetu://login-callback` + `web/index.html` APK detection script).
- **Adaptive Desktop Web vs. Stitch Mobile UI**:
  - Wide browser viewports (`>= 880px` on Auth/Onboarding, `>= 900px` on Portals) render `DesktopAuthPortalShell`, `WebPortalTopBar` (with compact-width `LayoutBuilder` responsiveness), and `WebResponsiveContentFrame` (`maxWidth <= 1240px`) plus mouse/trackpad drag scrolling (`ShramSetuScrollBehavior`).
  - Mobile screens (`320x568` to `430x932`) preserve the compact Stitch-native visual hierarchy cleanly without `RenderFlex` overflow.
- **Trilingual Localization (`LocaleController`)**: Full instant UI switching across **English (`en`)**, **Marathi (`mr`)**, and **Hindi (`hi`)** in [app_strings.dart](file:///c:/ShramSetu/app/lib/core/localization/app_strings.dart).

---

## 5. Detailed Functional Modules

### 5.1 Customer Marketplace & Booking Lifecycle
1. **Service Catalog & Location Binding**:
   - `CustomerHomeScreen` renders regional service categories, quick area switcher chips (including serviceability & "Coming Soon" zone handling), and `resolve_federation_from_location` DB assignment.
   - Supports standard scheduled bookings (`BookingDateTimeScreen` -> `BookingDetailsScreen` -> `BookingConfirmationScreen`) and **Emergency SOS Dispatch** (`bookingType = 'EMERGENCY'`).
2. **Explainable Worker Discovery (`WorkerDiscoveryScreen`)**:
   - Displays ranked workers from `FairMatchService`, showing distance, real rating/review count, completed jobs, cooperative/union badges, and human-readable explanation tags (*"Verified Skill"*, *"Available Now"*, *"Nearby"*, *"Top Rated"*, *"Experienced"*, *"Cooperative Partner"*).
3. **Canonical Booking State Machine ([booking_status.dart](file:///c:/ShramSetu/app/lib/core/models/booking_status.dart))**:
   - **Valid Transitions**:
     - `pending` $\to$ `accepted` | `rejected` | `cancelled`
     - `accepted` $\to$ `onTheWay` | `cancelled`
     - `onTheWay` $\to$ `arrived`
     - `arrived` $\to$ `inProgress` (Customer Start Job OTP/PIN verification)
     - `inProgress` $\to$ `completed` (Completion PIN + Payment Settlement)
     - Terminal states: `completed`, `rejected`, `cancelled`
4. **Live Tracking & In-Booking Communication**:
   - `CustomerLiveTrackingScreen` renders real-time worker GPS updates (`LiveLocationTrackingService` + `LiveDeliveryMapWidget`) and in-booking messaging (`booking_messages` table via `CommunicationService`).
5. **Hardware Parts & Billing Transparency**:
   - Workers log actual hardware/spare parts used on-site dynamically inside `WorkerJobDetailScreen` (no hardcoded default parts surcharge).
6. **Digital Tax Invoice (`InvoiceModel` & `InvoiceViewDialog`)**:
   - Canonical Invoice Number: `INV-SS-ORD-XXXXXX` (derived deterministically from booking UUID via `OrderIdFormatter.format`).
   - Transparent pricing decomposition ([invoice_models.dart](file:///c:/ShramSetu/app/lib/core/models/invoice_models.dart#L100-L103)):
     - $\text{Base Amount} = \frac{\text{Total}}{1.21}$
     - $\text{Union Welfare Cess} = 0.03 \times \text{Base}$ (**3%**)
     - $\text{GST} = 0.18 \times \text{Base}$ (**18%**)
     - Shareable receipt & downloadable PDF.

### 5.2 Financial Architecture: Payments, Cash-on-Service & Escrow Separation
Implemented across `PaymentModel`, `EscrowStatus`, `supabase/migrations/053_escrow_cash_separation_and_fed_contact.sql`, `AdminPaymentsScreen`, and Edge Functions:
- **Payment & Escrow States**:
  - `PaymentStatus`: `PENDING`, `PAID`, `FAILED`, `REFUNDED`, `CANCELLED`
  - `EscrowStatus`: `not_funded`, `held`, `release_pending`, `released`, `refund_pending`, `refunded`
- **Strict Separation Rule (`053_escrow_cash_separation_and_fed_contact.sql`)**:
  - **Cash-on-Service Orders**: Worker toggles the persistent cash-collected confirmation checkbox (`cash_collected`) on-site. Cash orders settle directly between customer and artisan and **never** enter gateway escrow or trigger federation escrow payout releases (enforced both in client repositories and inside `release_escrow_for_booking` & `release_worker_payout_with_utr` RPCs).
  - **Digital Gateway Orders (Razorpay UPI / Card / NetBanking)**:
    1. `create-payment-order` reads authoritative booking totals from PostgreSQL (never trusting client-submitted amounts) and creates a Razorpay Order.
    2. `verify-payment` & `razorpay-webhook` cryptographically validate HMAC-SHA256 signatures and transition payment to `PAID` + `escrow_status = 'held'`.
    3. Completing a job keeps gateway escrow in `held` state until **Federation Admin** reviews verified worker bank passbook status (`bank_verified = TRUE`) and runs **1-click Weekly Batch Release** in `AdminPaymentsScreen`, recording `transfer_id`, `utr_number` ($\ge 6$ chars), `payout_bank_snapshot`, `payout_released_at`, and `payout_released_by` via `release_worker_payout_with_utr`.
- **Privacy-Preserving Federation Liaison Contact**:
  - In `WorkerJobDetailScreen`, the Guild On-Duty Liaison card calls `get_assigned_federation_contact_phone(...)` and displays **only the assigned federation admin's contact phone number** to dial—never exposing any administrator's personal name.

### 5.3 Worker Lifecycle, Identity Card, Welfare & Background Overlay
1. **KYC, Personal Info & Bank Passbook Verification**:
   - Workers submit Full Name, Phone, Email, DOB, Gender, Residential Address, Operating Areas, City, District, State, PIN Code, Primary Trade, Experience, Government ID / Trade Docs (`worker_verification_documents`), and Bank Account / IFSC / Passbook (`worker_bank_requests`).
   - Migration `054_sync_worker_stats_and_personal_info.sql` adds `workers.residential_address`, sets unrated default rating to `0.0` (eliminating synthetic `5.0` ratings), and adds trigger `trg_sync_worker_completed_jobs` on `bookings` so `completed_jobs`, `review_count`, and `rating` stay synced with real database rows.
2. **Digital Worker Identity Card (`WorkerIdCardWidget` & `WorkerIdCardExportService`)**:
   - Structured ID format assigned by `047_worker_formatted_id_and_verification.sql`: `SS-IN-<FED3>-<6-DIGIT-SERIAL>` (e.g., `SS-IN-PUN-000002`).
   - Exports exact ISO/IEC 7810 ID-1 (PAN card) front/back PDF pages (`85.60 mm × 53.98 mm`) with 4:5 cropped avatar (`WorkerPhotoCropService`, `480×600` aspect) and live QR URL resolving `/verify/worker/<id>` in `WorkerVerifyScreen`.
3. **Self-Service Change Tickets & Welfare**:
   - Verified workers can submit **Service Area Change Tickets** (`worker_area_tickets`), **Skill / Trade Upgrade Tickets** (`worker_skill_tickets`), and **Bank Update Requests** (`worker_bank_requests`) for Admin inspection.
   - `WorkerEarningsScreen` surfaces real settled UTR payouts, **Tool Upgrade Loan** status, **Worker Accident Insurance Policy** serial tracking (`worker_insurance`), and downloadable **Tax & Earnings Slip PDF** (`WorkerEarningsSlipService`).
4. **Android Background Active-Order Overlay (`WorkerActiveOrderOverlayService.kt`)**:
   - Mirrors delivery-partner apps (`SYSTEM_ALERT_WINDOW` + `FOREGROUND_SERVICE_DATA_SYNC`) when a worker has an active job (`accepted`, `onTheWay`, `arrived`, `inProgress`) while backgrounded, showing collapsible/draggable pill & card details (Service, Customer, Address, Stage, Payout) with one-tap return to the order via `PendingIntent` + MethodChannel `onOverlayBookingTapped`.
   - Configurable alongside email/SMS/push stage toggles in `NotificationPreferencesSheet`.

---

## 6. AI & Algorithmic Engines (Models, Math & Experimental Results)

### 6.1 FairMatch Recommendation Engine (`fairmatch_v1`)
Implemented isomorphically in PostgreSQL (`fairmatch_recommend_workers` in `013` / `032` / `051`) and Dart (`FairMatchEngine` in [fairmatch_engine.dart](file:///c:/ShramSetu/app/lib/core/services/fairmatch_engine.dart)).

#### A. Mandatory Pre-Scoring Filter
A candidate $w_i$ enters $\mathcal{W}(q)$ iff:
- $w_i.\text{worker\_status} = \text{'ACTIVE'}$
- $w_i.\text{is\_available} = \text{true}$
- $(w_i.\text{id}, s) \in \text{worker\_skills}$ (verified trade match)
- $w_i.\text{id} \in \text{users}$

#### B. Multi-Criteria Scoring Formulation
Each eligible candidate is scored strictly within $[0.0, 1.0]$ across six normalized features:
$$S_{\text{fair}}(w_i, q) = w_s S_{\text{skill}} + w_d S_{\text{dist}} + w_a S_{\text{avail}} + w_r S_{\text{rating}} + w_e S_{\text{exp}} + w_f S_{\text{fairness}}$$

Where default weights in `FairMatchWeights` ([fairmatch_models.dart](file:///c:/ShramSetu/app/lib/core/models/fairmatch_models.dart#L14-L21)) are:
- $w_s = 0.35$ (Skill compatibility: $1.0$ if verified for requested trade, else $0.0$)
- $w_d = 0.20$ (Geodesic Proximity via Haversine: $\max(0, 1 - d / 15.0\text{ km})$, neutral $0.5$ if coords absent)
- $w_a = 0.15$ (Real-time availability: $1.0$ / $0.0$)
- $w_r = 0.10$ (Rating normalization: $(r - 1.0)/4.0$ if `review_count > 0`, else cold-start baseline $0.50 \equiv 3.0\star$)
- $w_e = 0.10$ (Tenure: $\min(1.0, \text{experienceYears} / 10.0)$)
- $w_f = 0.10$ (Inverse Workload Fairness: $\max(0, 1 - W_i / 10.0)$, where $W_i = 2 \cdot A_i + C_{7d,i}$ combines double-weighted active commitments $A_i$ and trailing 7-day completed bookings $C_{7d,i}$)

#### C. Security & Latency Architecture
- Executed under dedicated `NOLOGIN` owner role `fairmatch_definer` with `SET search_path = public, pg_temp`, `REVOKE EXECUTE FROM PUBLIC, anon`, and append-only audit trail in `public.fairmatch_logs`.
- Mean PostgreSQL RPC execution latency: **5.84 ms** (Median **5.42 ms**, P95 **7.86 ms** across 100 runs); client scoring **< 0.01 ms** ($O(n \log K)$).

#### D. Empirical Evaluation Summary (Multi-Seed Synthetic Benchmark)
Evaluated across **$N = 250$ synthetic workers** (5 trades, 15% unreviewed cold-start newcomers) and **1,000 sequential requests × 5 random seeds** (`42, 101, 777, 2024, 9999` = **5,000 simulated transactions** in [unified_aggregate_results.json](file:///c:/ShramSetu/benchmark_results/unified_aggregate_results.json) and [FairMatch_Research_Paper_IEEE.md](file:///c:/ShramSetu/FairMatch_Research_Paper_IEEE.md)):

| Algorithm | Exposure Jain (↑) | Booking Jain (↑) | Workload Jain (↑) | Exposure Starvation (↓) | Cold-Start Top-5 Share | Top-1 Dist (km) | Top-1 Rating |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Nearest-First** | 0.772 ± 0.029 | 0.653 ± 0.028 | 0.364 ± 0.027 | 10.45% | 18.42% | 1.42 km | 4.08 |
| **Highest-Rated** | 0.106 ± 0.004 | 0.064 ± 0.004 | 0.055 ± 0.003 | 86.94% | **0.00%** | 6.66 km | 5.00 |
| **Rating + Distance** | 0.436 ± 0.015 | 0.324 ± 0.012 | 0.211 ± 0.009 | 25.93% | 0.47% | 2.20 km | 4.72 |
| **Nearest + Least-Loaded** | 0.798 ± 0.028 | 0.740 ± 0.027 | 0.497 ± 0.024 | 10.45% | 10.45% | 1.59 km | 4.07 |
| **Round-Robin** | 0.852 ± 0.020 | 0.750 ± 0.016 | 0.440 ± 0.019 | 10.45% | 10.45% | 8.29 km | 4.07 |
| **Ablation ($w_{\text{fair}}=0$)** | 0.379 ± 0.009 | 0.282 ± 0.008 | 0.187 ± 0.011 | 30.41% | 7.67% | 2.38 km | 4.44 |
| **FairMatch v1 ($w_{\text{fair}}=0.10$)** | **0.567 ± 0.017** | **0.508 ± 0.017** | **0.403 ± 0.024** | **17.96%** | **11.09%** | **2.12 km** | **4.27** |

*Key Experimental Takeaways (Simulation Benchmark):*
- Adding the 10% workload fairness weight over the no-fairness ablation yields **+49.6%** relative gain in Exposure Jain (`0.379 → 0.567`), **+80.1%** in Booking Jain (`0.282 → 0.508`), **+115.0%** in Workload Jain (`0.187 → 0.403`), cuts exposure starvation from **30.41% to 17.96%**, and lifts unreviewed newcomer Top-5 inclusion to **11.09% ± 0.82%** (vs. `0.00%` for Highest-Rated) while improving average Top-1 travel distance (`2.38 km → 2.12 km`).
- Under concentrated commercial demand (75% requests clustered in a 2 km urban core), Nearest-First Workload Jain collapses from `0.364` to `0.087` (-76.1%), whereas FairMatch maintains `0.322 ± 0.016` (+270% over Nearest-First).

### 6.2 Cooperative Demand Forecasting Engine (`demand_forecast_v1`)
Implemented in [demand_forecasting_engine.dart](file:///c:/ShramSetu/app/lib/core/services/demand_forecasting_engine.dart) and backed by `demand_forecasts`, `get_historical_booking_demand`, and `save_demand_forecasts`:
- **Time-Series Preparation**: Sorts historical daily demand points chronologically and zero-fills missing calendar gaps (`prepareContinuousSeries`).
- **Primary Model (Holt-Winters Additive Exponential Smoothing)**:
  - Hyperparameters (`DemandForecastConfig`): $\alpha = 0.30$ (level), $\beta = 0.10$ (trend), $\gamma = 0.20$ (seasonality), weekly cycle length $L = 7$, minimum history requirement `14` days (auto-falls back to Moving Average on sparse series).
  - Outputs point forecasts for 7-day (`defaultHorizonDays`) or 14-day (`extendedHorizonDays`) horizons with empirical **95% prediction intervals** ($\hat{y}_{t+h} \pm 1.96 \cdot \sigma_{\text{residual}} \sqrt{h}$).
- **Comparative Chronological Validation**: Benchmarks out-of-sample MAE, RMSE, and safe-zero MAPE against 3 baselines: `Naive (t-1)`, `7-Day Moving Avg`, and `Seasonal Naive (t-7)`.
- **Cooperative Supply-Demand Gap Classifier**: Computes $\text{Capacity Ratio} = \frac{\text{Active Workers}}{\text{Forecasted Daily Avg}}$:
  - $< 0.60 \implies$ `Potential Supply Deficit` (mobilize apprentices / overtime)
  - $0.60 \le \text{ratio} \le 1.50 \implies$ `Balanced Capacity`
  - $> 1.50 \implies$ `Capacity Surplus` (cross-trade training / outreach)

---

## 7. Database Schema, Edge Functions & Identifiers

### 7.1 PostgreSQL Schema Inventory (Migrations `001`–`054`)
Core relational tables created across the 51 SQL migrations:
- **Identity & Geography**: `public.users`, `public.addresses`, `public.federations`, `public.admin_federation_scope`, `public.federation_admins` (referenced in `021`/`053`), `public.india_states`, `public.email_otp_verifications`
- **Catalog & Worker Operations**: `public.services`, `public.skills`, `public.workers`, `public.worker_skills`, `public.worker_verification`, `public.worker_verification_documents`, `public.worker_verification_history`, `public.worker_area_tickets`, `public.worker_skill_tickets`, `public.worker_bank_requests`
- **Transactions, Welfare & Governance**: `public.bookings`, `public.booking_messages`, `public.payments`, `public.reviews`, `public.complaints`, `public.welfare_records`, `public.worker_insurance`, `public.audit_logs`
- **AI & Notification Telemetry**: `public.fairmatch_logs`, `public.demand_forecasts`, `public.user_device_tokens`, `public.notifications`, `public.notification_delivery_logs`

### 7.2 Supabase Edge Functions (`supabase/functions/`)

| Edge Function | Purpose & External Providers |
| :--- | :--- |
| `create-payment-order` | Reads authoritative booking total from DB and creates Razorpay server-side order |
| `verify-payment` | Verifies Razorpay HMAC-SHA256 payment signature server-side & sets escrow `held` |
| `razorpay-webhook` | Idempotent webhook receiver validating `X-Razorpay-Signature` for reconciliation |
| `release-escrow` | Authenticated escrow payout release invoking atomic `SECURITY DEFINER` RPC |
| `send-email-otp` | Generates 6-digit OTP, stores SHA-256 hash in `email_otp_verifications`, sends via Apps Script / Brevo / Resend |
| `verify-email-otp` | Validates SHA-256 OTP hash & sets `public.users.email_verified = true` |
| `send-lifecycle-notification` | Multi-channel alert dispatcher (Brevo/Resend/Apps Script Email + Twilio/Fast2SMS/Brevo SMS + FCM v1 push) honoring `users.notification_preferences` |
| `send-push-notification` | Persists `notifications` rows, sends FCM HTTP v1 push, and deactivates invalid device tokens |

### 7.3 Canonical System Identifiers & Design Tokens
- **Canonical Order ID ([order_id_formatter.dart](file:///c:/ShramSetu/app/lib/core/utils/order_id_formatter.dart))**: Formats all UUID and sequential booking references deterministically (32-bit FNV-1a hash) into **`SS-ORD-XXXXXX`** / **`#SS-ORD-XXXXXX`** across Customer, Worker, Admin, Payments, Invoices (`INV-SS-ORD-XXXXXX`), and Notifications.
- **Canonical Worker Card ID**: **`SS-IN-<FED>-XXXXXX`** (backed by trigger `assign_worker_identity_fields`).
- **Design System ([app_colors.dart](file:///c:/ShramSetu/app/lib/core/theme/app_colors.dart))**: *National Civic Infrastructure / Bharat DPI Palette*:
  - Primary Civic Navy: `#0B2545` (`AppColors.civicNavy`)
  - Secondary Terracotta Saffron: `#E25822` (`AppColors.terracottaSaffron`)
  - Tertiary Forest Trust Green: `#059669` / `#10B981` (`AppColors.forestGreen`)
  - Soft Daylight Canvas & Surface: `#F7F9FC` / `#FFFFFF` with `#E2E8F0` borders

---

## 8. Lifecycle Notifications & Real-Time Architecture

Orchestrated by `LifecycleNotificationService` (`app/lib/core/services/lifecycle_notification_service.dart`) and migration `052_notification_preferences_and_lifecycle_triggers.sql`:
- **Supported Trigger Stages** (`LifecycleStageKey`):
  - `accountWelcome`: Customer / Worker account creation (idempotent claim via `claim_welcome_email_dispatch`)
  - `approvalStages`: Worker KYC/Bank/Insurance verification stages (`Under Review`, `Changes Required`, `Approved`, `Rejected`)
  - `orderPlaced`: Instant booking confirmation + OTP details
  - `workerDispatch`: Artisan dispatched (`onTheWay`)
  - `bookingStages`: Arrival (`arrived`), work in progress (`inProgress`), completion (`completed`), cancellation (`cancelled`)
  - `paymentUpdates`: Digital payment receipts & weekly bank UTR payout confirmations
  - *(Explicit Exemption)*: Login phone/email OTP verification events (`login_otp_verified`) do **not** emit lifecycle emails/SMS/push alerts.
- **User Controls**: `NotificationPreferencesSheet` lets users toggle Email Alerts, Phone SMS Alerts (`enableSmsAlerts`), Push Tray Alerts, per-stage preferences, and (on Android Workers) the Floating Active-Order Overlay permission (`canDrawOverlays` / `requestOverlayPermission`).

---

## 9. Testing, Verification & Known Scope Boundaries

### 9.1 Automated Test Suite (`app/test/` — 69 Files)
Key verification categories covered in `app/test/`:
- **Auth & Access Isolation**: `auth_isolation_test.dart`, `admin_console_login_test.dart`, `dual_identity_verification_test.dart`, `desktop_auth_and_native_google_picker_test.dart`, `unit/user_role_and_cross_role_test.dart`
- **AI, Matching & Forecasting**: `fairmatch_test.dart`, `fairmatch_complete_booking_flow_test.dart`, `demand_forecasting_test.dart`, `ai_marketplace_integration_test.dart`, `real_ai_and_super_admin_realtime_test.dart`
- **Payments, Escrow & Billing**: `payment_test.dart`, `hardware_cash_escrow_and_federation_call_test.dart`, `invoice_model_and_dialog_test.dart`, `order_id_format_test.dart`, `skill_ticket_and_payout_utr_test.dart`
- **Worker KYC, ID Card & Welfare**: `worker_bank_verification_test.dart`, `worker_id_card_test.dart`, `worker_insurance_and_kyc_workflow_test.dart`, `worker_stats_and_personal_info_test.dart`, `worker_earnings_loan_and_pdf_test.dart`, `worker_registration_payload_test.dart`, `admin_welfare_benefits_test.dart`
- **Responsive UI & Multi-Viewport Fit**: `mobile_overflow_audit_test.dart` (360×800), `web_and_mobile_browser_fit_test.dart` (320×568, 768×1024, 1366×768), `onboarding_banner_test.dart`
- **Notifications & Overlay**: `lifecycle_notifications_and_worker_overlay_test.dart`, `notification_test.dart`, `booking_realtime_test.dart`, `live_tracking_and_otp_test.dart`

### 9.2 Important Implementation Notes for Report Accuracy
1. **`ai-service/` Directory**: Currently holds scaffold directories (`app/`, `datasets/`, `models/`, `tests/` with `.gitkeep`); active FairMatch scoring and Holt-Winters demand forecasting execute natively in PostgreSQL RPCs and the Dart client engines (`FairMatchEngine` & `DemandForecastingEngine`).
2. **Android Signing Configuration**: In `app/android/app/build.gradle.kts`, `buildTypes.release` currently configures `signingConfig = signingConfigs.getByName("debug")` for local/CI APK distribution until a Play Store upload keystore is provisioned.
3. **Repository Rule Guarantees**: Per `AGENTS.md`, production API secrets and Supabase `service_role` keys remain strictly inside Edge Functions/server environments and are never shipped in Flutter client code.

---

## 10. Ready-to-Use Architecture Diagrams (Mermaid)

### 10.1 System Architecture Diagram
```mermaid
flowchart TB
  subgraph Clients["Cross-Platform Clients (Flutter / Dart)"]
    C["Customer Portal (Web / Android)"]
    W["Worker Partner App (Android + Overlay Service / Web)"]
    A["Federation Admin & Super Admin Console"]
  end

  subgraph Native["Android Kotlin Bridge"]
    OV["WorkerActiveOrderOverlayService (Floating Bubble)"]
    NA["Native Google Account Picker & Deep Links"]
  end

  subgraph Backend["Supabase Cloud (PostgreSQL + Deno)"]
    DB[("PostgreSQL + Row Level Security\n(51 Migrations)")]
    FM["RPC: fairmatch_recommend_workers\n(fairmatch_definer)"]
    DF["RPC: get_historical_booking_demand\n& save_demand_forecasts"]
    PAY["RPC: release_worker_payout_with_utr\n(Cash / Gateway Isolation)"]
    EF["Edge Functions\n(Razorpay, Brevo/SMTP OTP, Lifecycle SMS/Push)"]
  end

  subgraph External["External Providers"]
    RP["Razorpay Checkout & Webhooks"]
    FB["Firebase Auth (Phone OTP) & FCM v1"]
    MAIL["Brevo / Resend / Apps Script Mailer"]
    MAPS["Google Maps / CARTO / OSM Tiles"]
  end

  C & W & A --> DB
  C --> FM --> DB
  A --> DF --> DB
  A --> PAY --> DB
  W <--> OV
  C & W <--> NA
  C & W & A --> EF
  EF --> RP & FB & MAIL
  C & W & A --> MAPS
```

### 10.2 Booking & Escrow Settlement State Machine
```mermaid
stateDiagram-v2
  [*] --> pending : Customer Places Order (#SS-ORD-XXXXXX)
  pending --> accepted : Worker Accepts
  pending --> rejected : Worker Rejects
  pending --> cancelled : Customer Cancels

  accepted --> onTheWay : Worker Starts Travel (Android Overlay Active)
  accepted --> cancelled : Cancelled Before Dispatch

  onTheWay --> arrived : Arrives at Location
  arrived --> inProgress : Step-1 Arrival OTP Verified
  inProgress --> completed : Hardware Parts Logged + Step-2 Completion Verified

  note right of completed
    Cash-on-Service -> Settled on site (Escrow Never Released)
    Razorpay Gateway -> Escrow Held -> Weekly 1-Click UTR Release by Admin
  end note
```
