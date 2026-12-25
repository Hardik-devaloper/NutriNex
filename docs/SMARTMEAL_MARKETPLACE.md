# SmartMeal Marketplace

SmartMeal Marketplace is an integrated module inside NutriScan AI that connects ingredient-based discovery, Gemini AI home recipes, fictional demo restaurant ordering, restaurant owner order/menu management, commission accounting, and optional NutriScan food diary logging.

> **Demo Notice:** All seeded restaurants and menu entries are explicitly marked `DEMO MARKETPLACE` (fictional demonstration businesses; not real partners). Checkout is **demo pickup only** — no real payment gateway or delivery integration is active.

---

## 1. Product Overview

- **Cook at home:** Uses the existing NutriScan AI Gemini recipe generator (`POST /api/v1/recipes/generate` & `AiRecipeGeneratorScreen`) plus existing nutrition calculation and allergy validation engines (`app/services/nutrition_calculator.py`, `app/services/allergy_safety.py`).
- **Order from restaurants:** Discovers active database menu records matching ingredients, meal type, nutrition preference, cuisine, diet, allergies/excluded ingredients, and budget. Supports dish details, single-restaurant cart, idempotent demo pickup checkout, order history, and status timeline tracking.
- **Restaurant owner dashboard:** Strictly scoped to the authenticated owner/manager's assigned restaurant. Supports KPI summaries, incoming order lifecycle management, simulated refunds with commission reversal, open/closed toggle, and menu management (create, edit details, price update, availability toggle).
- **Commission ledger:** Server-side configurable platform commission (default `1000` bps = `10%`) recorded once per eligible completed order and reversed via auditable negative ledger entries on simulated refund.
- **Food diary integration:** Completed (non-refunded) orders can be reviewed and logged to the existing NutriScan food diary API (`/api/v1/diary/entries`) using stable `client_id` values (`smartmeal-order-{orderId}-item-{index}`) to prevent duplicates.

---

## 2. Architecture & Module Structure

### Flutter Frontend (`C:\Users\thota\Desktop\NutriScanAI-GymMane-Base`)
- `lib/models/marketplace.dart` — `formatInr`, `MarketplaceRestaurant`, `MarketplaceDish`, `MarketplaceOrder` DTOs (with exact `price_paise` / `total_paise` precision and backward-compatible rupee getters).
- `lib/screens/marketplace_screen.dart` — Customer discovery, ingredient/allergy/excluded filters, AI cook-at-home suggestion card, dish detail sheet, cart & demo checkout confirmation, order history/tracking, diary review modal, and isolated restaurant owner dashboard (KPIs, order lifecycle, simulated refund, menu create/edit/price/availability).
- `lib/services/nutriscan_api.dart` — Reuses existing JWT auth, refresh, and transport via `marketplaceRequest(...)`.
- `lib/l10n/nutriscan_strings.dart` — Centralized `NsCopy.marketplace*` strings (passes `test/i18n_test.dart`).
- `lib/app/app_shell.dart` — Route `'marketplace'` and side navigation item.
- `lib/screens/nutriscan/nutri_dashboard_card.dart` — Home dashboard quick-access tile.
- `lib/screens/nutriscan/recipe_generator_screen.dart` — Supports optional `onBack` callback so SmartMeal Marketplace opens the AI Recipe Studio pre-filled with the user's ingredients and generated recipe.
- `test/marketplace_test.dart` — DTO, formatting, guest discovery, cart quantity/subtotal, owner dashboard KPI, and error-state tests.

### FastAPI Backend (`C:\Users\thota\Desktop\NutriScanAI\backend`)
- `app/api/marketplace.py` — Mounted at `/api/v1/marketplace` in `app/main.py`.
- `app/models/marketplace.py` — 7 SQLAlchemy models:
  1. `partner_restaurants`
  2. `restaurant_members`
  3. `restaurant_menu_items`
  4. `restaurant_orders`
  5. `restaurant_order_items`
  6. `restaurant_order_status_history`
  7. `restaurant_commission_events`
- `app/schemas/marketplace.py` — Strict Pydantic request/response schemas with bounds and field validators.
- `app/core/config.py` — `smartmeal_demo_mode` (never active when `ENVIRONMENT=production`) and `marketplace_commission_rate_bps` (default `1000` = `10%`, range `0..5000`).
- `app/db/seeds/seed_marketplace.py` — Idempotent demo-only seeder creating exactly 3 fictional restaurants × 6 dishes (18 items).
- `alembic/versions/c2d9e4a1f630_add_smartmeal_marketplace.py` — Revises `b7e2f4c9a1d0`. Creates only new marketplace tables and indexes.
- `tests/test_marketplace.py` — 21 unit/security tests covering pricing, idempotency, quantity validation, isolation, allergies, commission, refunds, owner menu CRUD, AI fallback, and production guards.

> Note: `marketplace_backend/` in the Flutter repository is an earlier staging snapshot retained untouched for history. `C:\Users\thota\Desktop\NutriScanAI\backend` is the authoritative backend codebase.

---

## 3. API Endpoints (`/api/v1/marketplace`)

### Public Discovery
- `GET /restaurants?include_menu=true&limit=50&offset=0`
- `GET /restaurants/{restaurant_id}`
- `GET /restaurants/{restaurant_id}/menu`
- `GET /menu` (alias of `GET /menu/search`)
- `GET /menu/search?ingredients=...&cuisine=...&diet=...&max_price=...&meal_type=...&nutrition_preference=...&allergies=...&excluded_ingredients=...&limit=50&offset=0`
- `GET /menu/{menu_item_id}?allergies=...&excluded_ingredients=...`
- `POST /search`

### Customer (Authenticated)
- `POST /meal-recommendations` (alias: `POST /recommendations`) — Active DB menu matches + optional Gemini cook-at-home recipe capped at max 8s timeout so slow AI responses never block menu search.
- `POST /orders` — Server-verified demo pickup order with idempotency key (`customer_id`, `idempotency_key`), live-mode guard (`503` outside demo mode), closed-restaurant/unavailable-item checks, and nutrition/ingredient snapshots.
- `GET /orders?limit=100&offset=0`
- `GET /orders/{order_id}` — Includes full UTC `timeline`.
- `POST /orders/{order_id}/cancel` — Allowed only while `PLACED`.

### Restaurant Owner / Manager (Authenticated & Scoped to Assigned Restaurant)
- `GET /restaurant/dashboard` — KPIs: `total_orders`, `pending_orders`, `active_orders`, `completed_orders`, `refunded_orders`, `refunded_paise`, `commission_rate_bps`, `completed_food_subtotal_paise`, `platform_commission_paise`, `restaurant_proceeds_paise`, `status_counts`.
- `GET /restaurant/orders?status=...&limit=200&offset=0`
- `GET /restaurant/orders/{order_id}`
- `PATCH /restaurant/orders/{order_id}/status` — Enforced transitions:
  - `PLACED` → `ACCEPTED` | `REJECTED` (reason required) | `CANCELLED`
  - `ACCEPTED` → `PREPARING`
  - `PREPARING` → `READY_FOR_PICKUP` (pickup) | `OUT_FOR_DELIVERY` (delivery)
  - `READY_FOR_PICKUP` / `OUT_FOR_DELIVERY` → `DELIVERED` (records commission once)
- `POST /restaurant/orders/{order_id}/refund` — Simulated refund on `DELIVERED`, unrefunded orders; appends negative reversal commission event once.
- `GET /restaurant/menu`
- `POST /restaurant/menu` — Create new active menu item.
- `PATCH /restaurant/menu/{item_id}` — Update supported menu fields.
- `PATCH /restaurant/menu/{item_id}/availability`
- `PATCH /restaurant/menu/{item_id}/price`
- `PATCH /restaurant/open-status?is_open=true|false`

---

## 4. Security & Allergy Safety Guarantees

- Customer order reads/cancels are scoped by `customer_id == current_user.id`.
- Owner endpoints resolve restaurant ownership server-side via active `restaurant_members` (`owner`/`manager`); client-supplied restaurant IDs are never trusted. Cross-restaurant reads/writes return `404`, non-owners receive `403`.
- Prices, subtotals, totals, and commissions are computed exclusively on the server using integer paise (`1 INR = 100 paise`).
- `demo_mode()` always returns `False` when `ENVIRONMENT=production`, regardless of `SMARTMEAL_DEMO_MODE`.
- `seed_marketplace.py` refuses production and requires `SMARTMEAL_DEMO_MODE=true`.
- Allergy evaluation reuses `app.services.allergy_safety.evaluate_allergy_safety` taxonomy (e.g., `dairy` matches `milk`, `paneer`, `curd`, `yogurt`). Dishes with empty/missing ingredients are explicitly marked `unverified` (`allergy_safe: false`) and excluded when allergy filters are active. No dish is ever labeled guaranteed allergen-free.
- All returned timestamps are normalized to aware UTC ISO-8601 (`+00:00`).

---

## 5. Local Isolated Demo Setup

Use a dedicated local SQLite file (never point demo seeds at production or hosted Supabase).

From `C:\Users\thota\Desktop\NutriScanAI\backend` in PowerShell:

```powershell
$env:ENVIRONMENT = 'development'
$env:DATABASE_URL = 'sqlite:///./smartmeal_demo.db'
$env:ALEMBIC_DATABASE_URL = 'sqlite:///./smartmeal_demo.db'
$env:JWT_SECRET_KEY = (python -c "import secrets; print(secrets.token_urlsafe(48))")
$env:SMARTMEAL_DEMO_MODE = 'true'
$env:MARKETPLACE_COMMISSION_RATE_BPS = '1000'

.venv\Scripts\python.exe -m alembic upgrade head
.venv\Scripts\python.exe -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

Register 1 customer and 3 owner accounts using valid RFC email domains (e.g., `@example.com` — Pydantic `EmailStr` rejects `.test`). Then map the owner emails and run the idempotent seed:

```powershell
$env:SMARTMEAL_OWNER_PROTEIN_EMAIL = 'protein-owner@example.com'
$env:SMARTMEAL_OWNER_SOUTH_EMAIL = 'south-owner@example.com'
$env:SMARTMEAL_OWNER_GREEN_EMAIL = 'green-owner@example.com'
.venv\Scripts\python.exe -m app.db.seeds.seed_marketplace
```

The three seeded fictional demo restaurants (6 items each, 18 total):
1. **Protein Kitchen** (`protein-kitchen`)
2. **South Indian Healthy Hub** (`south-indian-healthy-hub`)
3. **Green Bowl Cafe** (`green-bowl-cafe`)

In Flutter, point the backend URL setting to:
- Android emulator: `http://10.0.2.2:8000`
- Desktop/local: `http://127.0.0.1:8000`
- Physical Android device (same LAN, debug build only): `http://<LAN-IP>:8000`

---

## 6. Verification & Build Commands

Backend (from `C:\Users\thota\Desktop\NutriScanAI\backend`):
```powershell
.venv\Scripts\python.exe -m unittest discover -s tests -q
```

Flutter (from `C:\Users\thota\Desktop\NutriScanAI-GymMane-Base`):
```powershell
flutter analyze
flutter test
flutter build apk --debug
```

---

## 7. Production Deployment Checklist & Rollback (Requires Approval)

> **Do NOT execute production migrations, seeding, or deploys without explicit owner approval.**

- **Production backend URL:** `https://nutriscanai-nuqh.onrender.com`
- **Flutter compile-time define file:** [prod.env.json](file:///C:/Users/thota/Desktop/NutriScanAI-GymMane-Base/config/prod.env.json) (`{"NUTRISCAN_API_URL": "https://nutriscanai-nuqh.onrender.com"}`)
- **Release build command (once `android/key.properties` is configured):**
  ```powershell
  flutter build apk --release --dart-define-from-file=config/prod.env.json
  ```
- **Current Render status (verified 2026-12-22):**
  - `GET https://nutriscanai-nuqh.onrender.com/health` → `200 OK` (`environment: production`)
  - `GET https://nutriscanai-nuqh.onrender.com/health/ready` → `200 OK` (`database: ok`)
  - `GET https://nutriscanai-nuqh.onrender.com/api/v1/marketplace/restaurants?include_menu=false` → `404 Not Found` because all SmartMeal Marketplace backend changes in `C:\Users\thota\Desktop\NutriScanAI` are still uncommitted/untracked locally and have not been pushed to `origin/main` or deployed to Render.

1. **Environment variables on Render:**
   - `ENVIRONMENT=production`
   - `DATABASE_URL` (Supabase transaction pooler, port `6543`)
   - `ALEMBIC_DATABASE_URL` (Supabase session/direct pooler, port `5432`)
   - `JWT_SECRET_KEY` (strong random >= 32 chars)
   - `GEMINI_API_KEY` (server-side only)
   - `SMARTMEAL_DEMO_MODE=false` (enforced off in production)
   - `MARKETPLACE_COMMISSION_RATE_BPS=1000` (configurable `0..5000`)
2. **Commit & push backend changes (only after approval):**
   Stage only the SmartMeal Marketplace files in `C:\Users\thota\Desktop\NutriScanAI` (never commit `.env`, `.db`, or secrets), push to `origin/main`; Render auto-deploys from `rootDir: backend` (`backend/Dockerfile`) because `autoDeployTrigger: commit` is set in `render.yaml`.
3. **Apply migration to Supabase** (only after explicit approval and DB backup):
   Because Render Free tier cannot run `preDeployCommand`, run from a trusted shell with `ALEMBIC_DATABASE_URL` on port `5432`:
   ```powershell
   alembic upgrade c2d9e4a1f630
   ```
   *(Current head is `b7e2f4c9a1d0` before this migration.)*
4. **Do NOT run `seed_marketplace.py` against production.** Live restaurants must be created with `is_demo=false` only after payment & fulfillment integrations exist.
5. **Verify after deploy + migration:**
   - `GET https://nutriscanai-nuqh.onrender.com/health` → `200 OK`
   - `GET https://nutriscanai-nuqh.onrender.com/health/ready` → `200 OK`
   - `GET https://nutriscanai-nuqh.onrender.com/api/v1/marketplace/restaurants?include_menu=false` → `200 OK` (`[]` when no live non-demo restaurants exist)
6. **Rollback:**
   ```powershell
   alembic downgrade b7e2f4c9a1d0
   ```
   Drops only the 7 SmartMeal Marketplace tables and their indexes; preserves all core NutriScan tables and user data.

---

## 8. Known Limitations

- Payment and delivery are simulated (`demo` pickup checkout only); live checkout returns `503` outside demo mode.
- Real restaurant payouts, tax invoicing, and settlement reconciliation are out of scope.
- Restaurant images currently use structured icon placeholders rather than uploaded CDN media.
- Physical Android device UI testing remains unverified; automated widget tests, fresh debug APK build, and interactive Android 17 emulator (`Medium_Phone_API_37.0`) E2E testing against an isolated local backend have been completed (see Section 9). The restaurant-owner tab UI is verified by widget tests; during the emulator session, owner lifecycle transitions were executed against the live owner API endpoints.
- **Guest-mode sign-in onboarding redirect (UX finding):** Signing in from inside SmartMeal Marketplace after skipping onboarding as a guest switches `Store` to the newly authenticated user's isolated scope (`fit.reloadForUserScope`), where `onboarded` defaults to `false`, causing `AppShell` to swap back to `OnboardingScreen` until that account completes/skips onboarding once. Signing in directly from `OnboardingScreen` lands straight on Home with `Signed in to NutriScan AI`.
- **Recommendation card tap target (minor UX note):** Search recommendation cards expose an add-to-cart trailing button; opening the full dish detail modal is performed from restaurant menu cards.
- **Resolved — Diary quantity × nutrition mismatch (2026-12-22):** Fixed via `MarketplaceDiaryLine` in `lib/models/marketplace.dart` and `_reviewAndAddOrderToDiary` in `lib/screens/marketplace_screen.dart`. Per-serving order nutrition (`calories`, `protein`, `carbs`, `fat`, `fiber`) is multiplied once by validated positive `quantity`, preventing double multiplication against `POST /api/v1/diary/entries` (which stores `custom` macros verbatim). Zero/negative/non-finite quantities disable confirmation and show `NsCopy.marketplaceDiaryInvalidQty`.
- **In-memory diary-logged badge:** `_diaryAddedOrderIds` in `marketplace_screen.dart` resets when leaving the screen. Duplicate database rows are still prevented server-side by `client_id = smartmeal-order-{orderId}-item-{index}` and `uq_meal_entries_user_client`.
- **Concurrent diary POST race:** `app/api/diary.py:create_diary_entry` relies on a pre-check + unique constraint without catching `IntegrityError` on simultaneous duplicate requests (existing core diary behavior; sequential retries are idempotent).
- **Gemini thread cancellation note:** `meal_recommendations` enforces an 8s max `asyncio.wait_for` timeout so callers fall back promptly, but the underlying `asyncio.to_thread` `urllib` call cannot be forcibly aborted and may run up to `settings.ai_timeout_seconds` (15s) in the thread pool.
- **Minor schema/validation polish items:** `partner_restaurants.slug` creates both a unique constraint and a unique index (harmless redundant index on PostgreSQL); `JSON` is used instead of `JSONB`; `MenuPriceIn.price_paise` accepts `>= 1` while `MenuItemCreateIn`/`MenuItemUpdateIn` require `>= 100`; `owner_dashboard.completed_orders` counts all `DELIVERED` rows including refunded orders (while `completed_food_subtotal_paise` excludes `DEMO_REFUNDED`).
- **Live PostgreSQL/Supabase schema check pending:** Local `.env` targets `127.0.0.1:5432` with no running PostgreSQL service, and hosted Supabase was not touched. Offline PostgreSQL DDL generation and isolated SQLite roundtrip migration passed; live Supabase inspection/migration remains gated on explicit approval.

---

## 9. Final Acceptance & Device Verification Summary (2026-12-22)

- **Diary quantity fix:**
  - Added `MarketplaceDiaryLine` (`lib/models/marketplace.dart`) as the single source of truth for per-serving → total nutrition scaling (`calories`, `protein`, `carbs`, `fat`, `fiber`) and zero/invalid quantity guards.
  - Updated `_reviewAndAddOrderToDiary` (`lib/screens/marketplace_screen.dart`) so the review modal and `POST /api/v1/diary/entries` payload both use the exact multiplied totals (no double multiplication).
- **Flutter full suite (`flutter test`):** `1,376` passed, `0` failed, `3` skipped.
- **Flutter marketplace tests (`test/marketplace_test.dart`):** `10` passed, `0` failed (includes qty 1/2/3 scaling, zero/invalid quantity rejection, multiplied modal totals, exact API payload, and duplicate prevention).
- **Flutter analyze (`flutter analyze`):** `0` errors, `0` warnings, `212` `info` lints (modified marketplace files show only Flutter 3.47+ `package:flutter/material.dart` deprecation info).
- **Backend regression suite (`unittest discover -s tests -q`):** `173` passed, `0` failed, `0` errors (`11.958s`), including the new diary quantity/duplicate/zero-quantity tests in `tests.test_marketplace`.
- **Android debug APK:** Rebuilt cleanly (`build/app/outputs/flutter-apk/app-debug.apk`, `248,435,398` bytes, SHA1 `923DA3C8A90605F75E1F783579FE3A4C696C08CD`).
- **Interactive Android 17 emulator acceptance (`Medium_Phone_API_37.0`, isolated SQLite backend at `http://10.0.2.2:8000`):**
  - **Guest discovery:** Opened SmartMeal Marketplace from Home without auth; verified `Protein Kitchen` and `Grilled Chicken Protein Bowl — ₹219 · 520 kcal · 42g protein` loaded live from the local backend.
  - **Customer login:** Signed in as `emu-customer@example.com` (`Signed in to NutriScan AI`, `Synced`).
  - **Ingredient search & allergy filter:** Filtered by `+ Chicken` and `dairy`; verified AI offline fallback banner and 2 dairy-free Protein Kitchen matches.
  - **Dish details & multi-quantity cart:** Verified dish detail sheet (`₹219 · 520 kcal · 42g protein · 48g carbs · 12g fat · 6g fiber`, ingredients, allergen status), added `qty = 2`, verified cart line `₹219 × 2 = ₹438` and `Subtotal: ₹438`.
  - **Demo checkout & order tracking:** Placed demo pickup order `SM-00001` (`DEMO_AUTHORIZED`, UTC timeline `PLACED`).
  - **Owner lifecycle & commission accounting:** Transitioned `SM-00001` via real owner API (`emu-protein-owner@example.com`) through `ACCEPTED` → `PREPARING` → `READY_FOR_PICKUP` → `DELIVERED`; verified owner dashboard KPIs (`completed_orders: 1`, `completed_food_subtotal_paise: 43800`, `platform_commission_paise: 4380`, `restaurant_proceeds_paise: 39420`).
  - **Diary review modal & persisted DB row:** Refreshed order tracking on emulator (all 5 UTC timeline events shown), opened **Add meal to food diary** modal and confirmed multiplied values (`2 × Grilled Chicken Protein Bowl`, `1040 kcal · 84g protein · 96g carbs · 24g fat · 12g fiber`), submitted, verified backend persisted 1 row (`client_id: smartmeal-order-1-item-0`, `portion_quantity: 2.0`, `calories: 1040.0`, `protein: 84.0`, `carbs: 96.0`, `fat: 24.0`, `fiber: 12.0`, `data_confidence: restaurant_estimated`), and verified reopening `SM-00001` displays `Added to diary` disabled.
  - **Stability:** Zero `FATAL EXCEPTION` entries in logcat across the entire interactive run.
- **Safety confirmed:** No Render deploy, no hosted Supabase changes, no production migrations, no real restaurant/payment changes, and all pre-existing uncommitted changes preserved.
