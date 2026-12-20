# PantryPal product requirements

**Product baseline and proposed Android extensions**

## 1. Product and current state

PantryPal helps the person responsible for groceries see what is already at home, use food before its recorded expiry date, plan the next shop, and understand what actually gets discarded. The repeatable loop is **add groceries → check what needs attention → cook or plan a meal → record what was used or discarded → review the next shopping list**.

The semester build uses Firebase Authentication and direct Firestore sync on Spark. Verified accounts share inventory, shopping, activity and pantry preferences across devices. Guests have a device-only pantry. Recipes uses live AI with current eligible ingredients. Insights summarizes recorded activity. The separate TypeScript Functions backend is optional. See the [setup guide](../README.md) for build modes.

The [Android extension guide](SMART_FEATURES.md) describes the Gemini adapter, kitchen chat with reviewed inventory changes, grocery map and profile photos. Provider setup is separate from app installation. The semester budget remains $0. The guide takes precedence over the optional Functions design below for this pilot.

| Audience | Main need |
| --- | --- |
| Household grocery shopper | Check what is at home while shopping and move purchases into inventory. |
| Home cook | See what to use soon and get meal ideas from available ingredients. |
| User tracking waste | Record what was used and what was discarded and compare the last 7 or 30 days. |

**Proposed launch scope** is a private pantry per account, English UI, manual entry, and Android as the first test and release target. The Flutter app will be planned for iOS, with iOS release dependent on signing, APNs setup, and device validation. Shared households, barcode and receipt scanning, recurring meal plans, grocery delivery, and web or desktop releases are future scope.

Proposed pilot measures are time from first sign-in to first saved item, weekly accounts that record a use or discard, recipe generation success and latency, and recorded waste by week. Aim for a first item in under one minute in a five-person usability test. Use aggregate or pseudonymous telemetry with an agreed privacy policy. Avoid claiming a measured reduction in household waste from app activity alone.

## 2. Navigation and screen inventory

The MVP has **16 screens**. The bottom bar has five destinations: Home, Pantry, Recipes, Shopping, and Insights. Profile and settings open from Home. The startup gate, permission prompts, modal actions, and loading states are part of these screens. Add and edit share one form.

| # | Screen | Layout and primary behavior |
| --- | --- | --- |
| 1 | Welcome | The PantryPal mark, a food photograph, and actions for Create account and Sign in. A loading gate restores an existing session before showing Welcome. The semester build also offers an account-free local pantry. |
| 2 | Create account | First name, last name, email, password, and password confirmation. Successful registration saves the full name to the Firebase Auth display profile and sends a verification email. |
| 3 | Sign in | Email and password, password reset link, and clear network or credential feedback. Verified accounts go to Home. |
| 4 | Reset password | Email entry and a generic confirmation to avoid exposing whether an account exists. The email link leads through Firebase’s reset flow. |
| 5 | Verify email | Shows the email address, Resend, Check verification, and Sign out. Check verification refreshes the Firebase user and session. |
| 6 | Home | Summary counts for in-stock and expiring-soon batches, a compact Use soon list ordered by date, and Add item and Find recipes actions. An empty pantry leads with Add your first item. |
| 7 | Pantry | Searchable rows with name, quantity, storage location, and expiry label. Filters for All, Use soon, Expired, and location. Rows open batch details. Empty filters offer Clear filters. |
| 8 | Add or edit pantry item | Name, quantity, unit, category, storage location, and optional expiry with an explicit Unknown choice. Save validates fields, and existing items carry a version to guard against stale edits. |
| 9 | Pantry item detail | Quantity and expiry summary, Edit, Record use, Record waste, and Remove entry. Use and waste sheets accept a partial or full quantity and show the remaining amount before saving. |
| 10 | Recipes · select ingredients | Checkboxes for eligible pantry batches, with soonest expiry first. Home’s Use soon action can preselect those batches. Generate stays disabled until at least one batch is selected. |
| 11 | Recipes · suggestions | Up to three cards with duration, selected ingredients used, and missing ingredients. Loading, timeout, unavailable, and empty responses return the user to their selection or offer a retry. |
| 12 | Recipe detail | Ingredients with amounts and availability, servings, time, and ordered steps. Add missing ingredients to Shopping, or review and confirm quantities for cooked ingredients. |
| 13 | Shopping list | Unchecked and purchased groups, an add/edit sheet, tap-to-check rows, and an Add purchased item to pantry action. Pantry quantity and expiry are confirmed in the shared item form. |
| 14 | Insights | A 7- or 30-day switcher, use and waste counts, quantities grouped by unit, and the top tracked waste categories. A small chart has a text summary and a link to History. |
| 15 | History | Date-grouped log of use and waste actions with date and type filters. Rows show item, quantity, unit, and optional waste reason. History remains readable after an inventory entry is removed. |
| 16 | Settings | Email, pantry time zone, reminder toggle and lead time, notification permission status, sign out, and a confirmed account deletion flow. |

### Proposed additions to navigation

Retain five bottom destinations. Home’s bell opens the in-app notification inbox. Shopping has a floating Map button. Recipes opens the planner and chat history. Home's avatar opens Profile and Settings. The [extension plan](SMART_FEATURES.md) defines the new screens, permission prompts, data boundaries, failure states and acceptance checks.

### Visual direction

Use a warm cream canvas (`#FAF7EF`), white surfaces, near-black green text (`#19271F`), and deep green primary actions (`#235B3D`). Amber and rust backgrounds distinguish **Use soon** and **Past date**, with readable text and icons. Use Material 3 spacing and components, rounded cards, clear typography, and compact grocery rows suited to quick scanning. Food illustrations belong on Welcome and meaningful empty states. Recipe cards can use category icons and restrained color for the first release.

On small screens, show one primary action per section. Keep the item name, remaining quantity, and expiry in the first visible row. Support system text scaling, screen reader labels, visible focus, at least 48 logical pixel touch targets, and text alternatives for charts and status colors. Check the palette for WCAG AA contrast before applying it to components.

```text
HOME                         PANTRY ITEM
PantryPal           Profile  ← Tomatoes                    Edit
What needs using?            4 pcs · Fridge
[ 12 in stock ] [ 3 soon ]   Use soon · 15 Dec
Tomatoes · 4 pcs · Tomorrow
Yogurt · 1 pc · In 2 days    [ Record use ]
[ Find recipes ]             [ Record waste ]
＋ Add item                   Remove entry

Home  Pantry  Recipes  Shopping  Insights
```

## 3. Functional behavior

### Accounts and onboarding

- Use Firebase email/password login with registration, verification, password reset, session restoration, and sign-out. Access to pantry data requires a verified account. A personal pantry profile is created idempotently on first verified use.
- Default the pantry time zone to the device’s IANA zone at onboarding and let the user change it in Settings. Use the saved zone for expiry comparisons and reminder times across devices.
- Offer notifications in context after the first dated grocery is saved or from Settings. Handle system denial by leaving the in-app use-soon list available and linking to device settings.
- Account deletion requires reauthentication and a confirmation with the impact explained. Revoke access, stop reminders, and run a retriable deletion of the account and its app data. Show deletion pending if cleanup continues after sign-out.

### Pantry and expiry

- One grocery batch represents one name, storage location, unit, quantity, and expiry. Keep batches with different expiry dates separate and sort earlier dates first. Search by name and filter by location or expiry.
- Require a name, positive quantity, and unit. Support `pcs`, `g`, `kg`, `ml`, and `L`; pieces are whole numbers. Store quantities as scaled integers with up to three decimal places for other units. Default category to Other and ask for Pantry, Fridge, Freezer, or Other storage.
- Expiry is a local calendar date stored as `YYYY-MM-DD`. A date equal to today shows **Today**. A date one to three days ahead shows **Use soon**. An earlier date shows **Past date**. Unknown dates stay in the pantry with no expiry alert. Dashboard in-stock counts include positive quantities within date or with unknown dates; expired items remain visible in Pantry.
- A use or waste action decreases the remaining quantity and adds one immutable history event. Zero-quantity batches leave active views. A waste reason such as Spoiled, Past date, or Other is optional. Reaching a recorded expiry never generates a waste event automatically. Removing a mistaken entry archives it and removes reminder eligibility without affecting waste totals.
- Edit can correct quantity or other metadata with confirmation for quantity changes. After use or waste has been recorded, changing the unit requires archiving the remainder and creating a replacement batch. Resolve concurrent edits by reloading the latest item and asking the user to reapply the change. Read cached inventory during outages, label it as cached, and require connectivity for saves, logging, and AI.

### Shopping list

- Add and edit an item with a name and optional quantity and unit. Check off items at the store and uncheck if purchased by mistake. Checking off has no inventory side effect.
- From a checked item, open Add to pantry with its fields prefilled and let the user confirm quantity, location, and expiry. Save the new batch and link the shopping record in one operation. Show Added to pantry to signal a successful transfer and prevent a double tap or retry from creating a second batch.
- Recipe additions use normalized names to avoid duplicate open shopping entries. Show existing items in the add confirmation and let the user edit their amounts manually.

### AI recipe suggestions (proposed)

For Spark, use Firebase AI Logic with the Gemini Developer API after eligibility and free quota checks. The app validates selected stock and reviews changes through Firestore transactions. The server-side verification described below applies to the optional Functions deployment.

- Select 1–12 eligible batches or start from suggested soon-to-expire items. The server reloads the selected IDs and verifies availability before requesting ideas. It excludes expired and depleted batches. Request three ideas and show fewer when the model can produce fewer usable suggestions. For eggs, potatoes, onions, and tomatoes, sample results could be a potato omelette, tomato egg skillet, and a potato hash with fried eggs.
- Show title, servings, time, measured ingredients, selected batches used, additional ingredients, and steps. Treat additional ingredients as missing only after checking the current pantry. Prompt for common pantry staples as additional ingredients unless inventory confirms them. Avoid safety or allergen assurances based on generated text or recorded dates.
- Generate updates neither inventory nor the shopping list. Adding missing ingredients and recording use each require review and confirmation. When logging a cooked recipe, show the batches and quantities the user chose, use compatible units, and save all reductions together. If any batch changed, refresh and ask the user to reconfirm.
- Timeout, malformed output, or quota limits leave inventory and selected ingredients available. Display a clear retry state and disable repeated in-flight requests. Store the last result in the current session for navigation. Saved recipes and recipe history are future scope.

### Reminders and insights

- Default reminder lead time is three days. Offer one, three, or seven days and delivery around 9 a.m. in the saved pantry time zone. Send at most one reminder per batch and expiry revision, with same-day digest grouping. If a batch is first added inside the window, target the next scheduled morning through the expiry date. Skip depleted, removed, expired, undated, or opted-out items.
- Use a generic push such as “Check what needs using soon” and open the matching Pantry filter after session restoration. If it is now empty, show the current filter state. Timing depends on connectivity, OS delivery, and system settings. The dashboard refreshes expiry status independently. The dashboard’s three-day window is separate from notification lead time.
- Count use and waste events individually. For a 7- or 30-day window, include today and the preceding 6 or 29 local calendar days. Report event counts and quantities grouped by compatible unit, converting kg to g and L to ml for aggregation. Show the recorded discard share as waste events divided by use plus waste events for the selected period, with a label explaining the denominator. Show the highest-waste categories by event count. Provide explicit zero-data and sync states.

## 4. Architecture and data

### Current Spark storage

The default Android app uses one owner-scoped document at `pantries/{uid}` with `schema`, `revision`, `imports`, `preferences`, `inventory`, `shopping` and `activity`. Store edits use version checks and Firestore transactions. Recipes and Insights are derived views. The proposed `avatars/{uid}` document is separate. The following components, schema and contracts describe the optional Functions architecture.

### Optional backend components

| Component | Responsibilities |
| --- | --- |
| Flutter mobile app | Material 3 screens, auth and deep-link routing, form validation, scoped Firestore listeners, and device messaging registration. Keep UI, domain rules, and Firebase adapters testable in isolation. |
| Firebase Authentication | Email/password identity, verification, password reset, reauthentication, and account lifecycle. |
| Cloud Firestore | Private user data and server-only reminder indexing. Use an owner-scoped schema, indexes checked into Git, and transactions for inventory and history changes. |
| Cloud Functions for Firebase v2 with TypeScript | Validate authenticated operations, run Firestore transactions, call Gemini, manage reminders and device tokens, and process account deletion. |
| Cloud Scheduler and Firebase Cloud Messaging | Invoke a periodic reminder worker, deliver to active devices, and remove invalid token registrations. Configure APNs when iOS work begins. |
| Gemini API and Secret Manager | Backend-only API credential, model configured by environment, structured generation, validation, and usage limits. |

### Optional backend Firestore schema

Paths are relative to `users/{uid}` unless marked server-only. Use Firestore timestamps for instants, server-assigned mutation timestamps, stable IDs, and a schema version. User-facing history displays local dates using the account time zone.

| Path | Key fields and access |
| --- | --- |
| `users/{uid}` | `timeZone`, `remindersEnabled`, `reminderLeadDays`, `createdAt`, `updatedAt`, `schemaVersion`, `accountState`. The verified owner reads the profile and changes settings through a callable. Firebase Auth owns the email and password. |
| `inventory/{batchId}` | `name`, `normalizedName`, `category`, `location`, `unit`, `remainingMilliUnits`, `expiryDate`, `state` (active, depleted, removed), `version`, `expiryRevision`, audit timestamps. |
| `shopping/{itemId}` | `name`, `normalizedName`, optional `amountMilliUnits` and `unit`, `checked`, `linkedBatchId`, audit timestamps. |
| `activity/{eventId}` | `batchId`, item name and category snapshots, `kind` (used or wasted), `amountMilliUnits`, `unit`, optional `reason`, `occurredAt`, `operationId`. Append-only via backend. |
| `devices/{installationId}` | FCM token, platform, permission state, `updatedAt`, revocation state. Server-only access. Replace the token on refresh and unregister before sign-out when online. Use generic push text to limit exposure from stale registrations. |
| `operations/{operationId}` | Server-only idempotency records with operation type, request fingerprint, stored result, and a bounded retention policy. A repeated operation with the same payload returns its original result. |
| `reminderJobs/{jobId}` · root | Server-only queue index with UID, batch ID, expiry revision, due time, processing lease, attempt count, and outcome. Include a bounded retention policy for closed jobs. |
| `deletionJobs/{jobId}` · root | Server-only cleanup state with UID, job status, attempts, and timestamps. Retain only minimal operational metadata under the deletion policy. |

Index active pantry by expiry, activity by timestamp and optional kind, shopping by checked state and update time, and reminder jobs by status and due time. Page inventory and history lists. Use bounded period queries and paginated aggregation for Insights initially. Validate document and index needs against representative test data before optimizing.

### Backend contracts

- **`updatePreferences`** accepts a supported IANA time zone, reminder toggle, and lead time. Update the profile and trigger reconciliation of eligible reminder jobs. **`saveInventory`** creates or updates a batch, validates quantity and fields, and updates its reminder job. **`removeInventory`** archives it and invalidates pending reminders.
- **`recordUsage`** accepts an operation ID and a list of batch IDs, expected versions and quantities, event type, and optional waste reason. Reject invalid amounts or version conflicts. Apply all stock decrements and event inserts in one Firestore transaction. Keep use and waste accounting accurate under concurrent devices and retries. [Firestore transactions](https://firebase.google.com/docs/firestore/manage-data/transactions)
- **`updateShopping`** handles add, edit, check, remove and recipe additions. **`transferShoppingItem`** atomically creates the batch, links it to the checked item, and schedules a reminder if eligible. Store idempotency records in the same transaction as related writes.
- **`generateRecipes`** accepts selected batch IDs and the request ID. Recheck ownership and availability, pass only ingredient names, quantities and use-soon flags to Gemini, and validate the response against a recipe schema and the supplied ingredient IDs. Use a short timeout, a configurable starter quota of 10 generations per user per day, and project-level usage alerts. Avoid sending identifiers, FCM data, or private notes to the model. [Gemini structured output](https://ai.google.dev/gemini-api/docs/structured-output)
- **`registerDevice`** and **`unregisterDevice`** maintain the installation’s current account binding. An installation re-registering with a different account supersedes the previous binding. The reminder worker processes due jobs periodically, revalidates eligibility, groups them by user and local day, and claims a stable digest ID before FCM. Retry known transient failures with backoff. An ambiguous provider response can still cause missed or duplicate delivery; track send outcomes and use a stable digest ID and platform collapse or tag behavior where available. [Scheduled functions](https://firebase.google.com/docs/functions/schedule-functions), [FCM for Flutter](https://firebase.google.com/docs/cloud-messaging/flutter/get-started)
- **`deleteAccount`** requires recent sign-in. Mark the account pending deletion, invalidate user access and token bindings, and enqueue recursive cleanup of Firestore data and reminder jobs. Retry partial failures and finalize Firebase Auth deletion through the backend.

All callables derive UID from Firebase Auth, validate input, and reject accounts pending deletion. Firestore rules deny cross-account reads and direct client writes to protected collections, with the server implementing ownership and field checks for Admin SDK operations. Add App Check to the production rollout and verify it on mobile release builds. Log operation IDs, outcomes and latency with sensitive payloads removed. [Firebase App Check](https://firebase.google.com/docs/app-check)

## 5. Delivery and verification

Use the [semester implementation order and acceptance checks](SMART_FEATURES.md#7-implementation-order-and-acceptance) for the proposed Android work. The following roadmap covers the broader Functions release.

| Milestone | Deliverable and exit check |
| --- | --- |
| 0 · Product review | Agree on screen count, visual direction, MVP boundary, and the project decisions below. |
| 1 · Foundation and accounts | Agree app IDs and supported SDK, add FlutterFire, theme, routing, Firebase Auth and emulator configuration. A verified test account can sign in and sign out, and cannot access another account’s documents. |
| 2 · Pantry, shopping and history | Complete the inventory and shopping flows. Validate purchase transfer, date boundaries, stale update recovery, no negative stock, correct event history, and no duplicate writes under retries. |
| 3 · Expiry reminders and insights | Verify local-day calculations, opt-in and permission changes, token refresh and sign-out, changed dates, daylight saving transitions, exhausted batches, and fresh/empty states. Test push on physical devices for the platforms in release scope. Reconcile 7- and 30-day totals against known events. |
| 4 · Gemini recipes | Validate the eggs, potatoes, onions, and tomatoes scenario, expiring-item prioritization, unavailable stock, structured responses, retry limits, and explicit shopping and stock actions. |
| 5 · Release readiness | Run analyzer, app tests, Firestore rules and callable emulator tests, mobile QA, accessibility checks and deletion verification. Prepare privacy notice, support contact, app signing and Android internal testing. Prepare iOS TestFlight when Apple access and device validation are available. [Firebase emulator setup](https://firebase.google.com/docs/functions/local-emulator) |

Set up a local emulator project and separate staging and production Firebase projects. Choose the Firestore location before production creation and align the Functions region. Enable Auth, Firestore, Functions, Scheduler, and FCM, with billing and budget alerts for cloud deployments. Configure Secret Manager and Gemini quotas. Keep service credentials and signing keys out of Git. Add CI for Flutter analysis and tests plus Functions build and emulator checks as those components land.

## 6. Decisions before kickoff

- Confirm Android-first delivery, iOS timing, and one private pantry per account for the MVP.
- Approve the visual direction, 16 screens, English launch, and reminder defaults.
- Agree on the publishing and Firebase owner, deployment region, application IDs, and cloud budget. Confirm the Apple Developer setup if iOS joins the first release.
- Confirm the Gemini project and quota, privacy policy, account cleanup expectations, and pilot success measures.

Once the draft is approved, begin with Milestone 1 and use the exit checks to review each milestone.
