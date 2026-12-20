# PantryPal · Live recipes, kitchen chat, grocery map and profile photos

**Android implementation guide.** The budget is $0. Keep `pantrypal-849b6` on Spark and leave billing unlinked. See the [setup guide](../README.md) for build switches.

The implementation lives in [kitchen AI](../lib/kitchen_ai.dart), [chat](../lib/kitchen_chat.dart), [grocery map](../lib/grocery_map.dart) and [profile photos](../lib/profile_photo.dart). Live AI needs provider activation and attestation. The map uses external search until a restricted Geoapify client key is configured. Use and waste commands currently require explicit names and matching stock units. They open the same editable review used by Pantry. Conversation history stays on this device per account. Store search uses explicit refresh and a foreground position marker. The photo editor uses a centered crop. The acceptance table below describes target tests, not a record of completed live tests.

## 1. Current behavior

[SyncedStore](../lib/synced_store.dart) refreshes the signed-in account’s pantry from Firestore before a live recipe request. Generation uses available non-expired stock. A failed refresh or exhausted quota shows an error. No bundled recipe substitutes are shown. Guest users can use local commands. The Spark app does not call the optional Functions backend.

The [inbox](../lib/notification_inbox.dart) opens from Home’s bell and shows expiry reminders, outstanding shopping and recent usage and waste. It updates in the app without scheduled cloud jobs. Shopping has a floating Map button. The Home avatar opens Profile.

## 2. Navigation

| Entry | First screen | Primary action |
| --- | --- | --- |
| Recipes → Plan with PantryPal AI | Ingredient chips, amounts, use-soon labels, servings and optional time limit | Generate up to three new ideas |
| PantryPal AI | Current ingredient context, quick prompts, conversation and composer | Ask, refine, or review a suggested change |
| Shopping → Map | Live position or chosen area, store pins and a scrollable list | Select store, preview route, navigate |
| Home → avatar → Profile | Photo, name, verified email, sync status and settings | Choose, replace or remove photo |

## 3. Live AI on Spark

### Setup and budget

1. Check [Gemini API terms](https://ai.google.dev/gemini-api/terms) and [supported regions](https://ai.google.dev/gemini-api/docs/available-regions) before enabling the pilot. Pakistan is listed. Restrict testing to eligible adults in a permitted developer context. The terms restrict apps likely to be accessed by minors and require paid services for users in the EEA, Switzerland and UK. If the intended audience or use is ineligible, keep local recipes and manual actions available.
2. In Firebase AI Logic, select **Gemini Developer API** on the existing Spark project. Use the [Flutter setup wizard](https://firebase.google.com/docs/ai-logic/get-started) and `firebase_ai`. Use the Firebase-managed connection. Never paste a Gemini secret into Dart, an APK, a build define, Firestore, chat or Git. No raw AI Studio key is needed from the user. Do not enable the optional Functions build.
3. Configure [App Check](https://firebase.google.com/docs/ai-logic/app-check) before the first request. Register private debug tokens separately for the emulator and the sideloaded development phone. Test Play Integrity with the intended release signing and distribution channel. Never distribute a debug token. Keep AI unavailable if attestation fails while leaving pantry sync usable.
4. Select a stable text model that currently supports structured responses **and** shows free access in this project. Verify with one synthetic request. Check [AI Studio limits](https://ai.google.dev/gemini-api/docs/rate-limits) at implementation time. Quotas are shared by project, vary by model and can change. Daily request limits reset at midnight Pacific time. They are not a guaranteed daily cash credit. [Firebase AI Logic pricing](https://firebase.google.com/docs/ai-logic/pricing) explains how linking billing changes the cost model.
5. Use one request per explicit send, one in flight per conversation, a bounded response and a 40-second initial timeout. Do not regenerate on Firestore events or app resume. Configure available provider-side limits and a disable switch. A client counter is only a UX safeguard. On quota exhaustion stop automatic retries, show the reason and keep local commands available. No automatic paid upgrade.

### What goes to the model

Read a fresh account-scoped snapshot at send time. For a recipe, allow 1–12 active, positive, unexpired batches. Flag unknown dates and favor items due soon using the saved pantry time zone. For larger pantries let the user adjust a visible shortlist. Assign temporary references such as `b1`, mapped to batch IDs and versions only on device.

**Illustrative request** for two servings

```json
{
  "task": "recipe",
  "servings": 2,
  "minutes": 20,
  "ingredients": [
    {"ref":"b1","food":"eggs","amount":4,"unit":"pcs","useSoon":true},
    {"ref":"b2","food":"tomatoes","amount":3,"unit":"pcs","useSoon":false}
  ]
}
```

- Explain before first use that eligible food labels, quantities and the cooking question go to Google. Unpaid inputs and outputs may be used to improve services or reviewed by humans. Follow the [unpaid-service terms](https://ai.google.dev/gemini-api/terms). Use generic food names and synthetic examples for the demo. Exclude personal, sensitive and confidential content. Block or ask the user to rephrase unsafe inputs before transmission. Offer **Use local recipes** at any time.
- Never include UID, email, avatar, coordinates, store searches, free-form notes, full activity logs, credentials or raw Firestore documents. Treat food names and model text as untrusted data. Store up to 15 conversations of 40 messages per account locally. Send at most six recent context entries for follow-ups. Allow new chats, restoration and deletion. Do not log prompts or responses.
- Use a [structured response schema](https://firebase.google.com/docs/ai-logic/generate-structured-output). Allow only answer, clarification, recipe and proposed-action variants. Limit recipe results to three. Require title, servings, minutes, ordered steps and measured ingredients with optional local references. Reject unknown references, invalid units, overdrawn quantities, empty steps and invalid numeric values. Recompute missing ingredients and availability locally. Do not promise food safety or allergen suitability.
- Show live AI ideas in chat history. Restoring an answer does not execute stock changes. Fresh requests read current ingredients again.

## 4. Kitchen chat and confirmed updates

**Example conversation**

> **User** What can I cook with eggs and tomatoes in 20 minutes?
>
> **PantryPal** You have four eggs and three tomatoes. Try a tomato egg skillet. Do you want a version without onions?
>
> **User** Yes, for two people.
>
> **PantryPal** [Recipe card with steps and quantities]
>
> **User** I used two eggs and one tomato.
>
> **PantryPal** [Review use] Eggs 4 → 2 pcs · Tomatoes 3 → 2 pcs · **Confirm use** · **Edit** · **Cancel**

1. Answer exact questions such as “How much milk is left?” from the current pantry locally. For cooking advice, pass the selected context to the AI adapter. Refresh quantities before each follow-up. If offline, label cached values.
2. Let the model propose only `record_use`, `record_waste` or `add_missing_to_shopping`. It has no database access. Never interpret “What if I used two eggs?” or a recipe suggestion as permission to write. Missing amounts, duplicate names, incompatible units or ambiguous batches trigger clarification. Show expiry and location for batch selection. Never infer that all stock was used.
3. Resolve references against the signed-in account. Parse quantities through [models.dart](../lib/models.dart), store thousandths of the unit, require whole pieces, and permit only exact compatible conversions. Combine duplicate references and validate totals. Show before and after, date, affected batches and action type. Require an explicit confirmation tap. Cancel, timeout or sign-out leaves stock unchanged.
4. Recheck account, versions, units and balance within the existing [transaction boundary](../lib/firestore_pantry.dart). Reuse `recordActivity` and `StockChange` for an atomic stock and history update. Reuse one operation ID across retries of the same confirmation. On a stale version, refresh and ask again. Never apply a partial change. For shopping use `addRecipeShopping` after a separate review, deduplicate open names and add a durable retry receipt before supporting delayed retries.
5. Show success only after commit. Both devices receive the new stock and Insights totals through Firestore. If offline, keep a draft for review and retry when online. Never queue a silent future deduction. Keep manual forms usable when Gemini is unavailable.

## 5. Nearby grocery map and directions

**Proposed provider.** Use Flutter with `flutter_map`, foreground location via `geolocator`, an HTTP adapter for Geoapify and `url_launcher` for directions. Check compatible releases before adding packages. [Geoapify Free](https://www.geoapify.com/pricing/) currently lists 3,000 credits per day, up to five requests per second and no card requirement. Tiles, search and routing share the allowance and can have different costs. Keep the provider account separate from Firebase billing. The [native Google Maps SDK for Android](https://developers.google.com/maps/documentation/android-sdk/usage-and-billing) requires billing, so use [Google Maps URLs](https://developers.google.com/maps/documentation/urls/get-started) for keyless external navigation.

### Map flow

1. Open the map without prompting on app startup. Explain **Use my location** and offer **Choose area** by moving the map or dropping a pin. Request [foreground location](https://developer.android.com/develop/sensors-and-location/location/permissions) only on demand. Support approximate location, disabled GPS and denied permission. Stop updates when the map is hidden or the app pauses. No background tracking.
2. Show the position marker, accuracy circle and recenter button. Do not force recenter while the user pans. Update the marker locally as the device moves. Query stores on first search, explicit **Search this area**, or meaningful movement while following location. Start with a 2 km radius and up to 20 results. Offer 5 km if sparse. Debounce and reuse recent area results within provider terms. Never issue an API call per GPS fix or map frame.
3. Use [Geoapify map tiles](https://www.geoapify.com/map-tiles/) and [Places](https://apidocs.geoapify.com/docs/places/). Start with `commercial.supermarket`, verify additional grocery and convenience categories against the provider catalog, and use a circular filter in longitude, latitude order. Dedupe by place ID. Show name, address, straight-line distance, last refresh and hours when available. Synchronize the selected pin and list card. Keep provider and map-data [attribution](https://www.geoapify.com/terms-and-conditions/) visible above the sheet.
4. On store selection, let the user request **Walk** or **Drive**. Call [Routing](https://apidocs.geoapify.com/docs/routing/) with start and destination in the API's required order. Draw returned route geometry, fit both endpoints and show route distance and estimated duration. Test coordinate order separately for Places, routing waypoints and GeoJSON. Clear an old route on store or travel-mode changes. Only update the selected route on explicit refresh or significant deviation.
5. **Navigate** opens `https://www.google.com/maps/dir/?api=1&destination=LAT,LON&travelmode=walking` or `driving` using numeric coordinates. Omit origin so the navigation app can use its own location permission. Offer browser, copy address and return to Shopping. External navigation handles voice guidance and rerouting.
6. If the provider is unavailable or capped, offer a manual destination, recent results labeled with their timestamp when permitted, and a **Search grocery stores in Maps** link. Do not expose a secret key. A client tile key is recoverable. Use only a dedicated provider-approved client key with the strongest supported restrictions, monitor usage and redact URLs from logs. If restrictions are insufficient, keep the external search fallback until an approved proxy is available.

**Meaning of live.** The position changes with GPS. Pin data and routes refresh from the provider. Coverage varies by area. A store marker does not prove that the store is open, carries a specific item or has current stock or prices. Inventory availability would require retailer data. Explain what map area or route endpoints the provider receives. Keep location in memory, separate from Firebase and AI. Never send the shopping list to a map provider.

## 6. Avatar and profile

- Use a circular Home avatar and larger Profile photo. Fall back to first and last initials or a generic icon while loading, on an invalid image, or after removal. Show the verified email and display name. Add **Choose photo**, **Replace** and **Remove**. Preview a square crop with a circular mask and require Save. Cancel preserves the prior photo.
- Use the [Android Photo Picker](https://developer.android.com/training/data-storage/shared/photopicker) to access one selected image. Decode with dimension limits, correct rotation, crop, resize to 256 × 256, strip metadata including GPS, and re-encode as JPEG. Target at most 64 KiB. Reject oversized or unreadable output before upload. Do not retain the original in the app.
- For the Spark pilot use a separate private `avatars/{uid}` document containing only `image` (Firestore bytes), `updatedAt` (server timestamp) and `version` (integer). This avoids sending the photo on every stock edit. [Firebase Storage provisioning requires Blaze](https://firebase.google.com/docs/storage/faqs-storage-changes-announced-sept-2024). The thumbnail is well below the [Firestore document limit](https://firebase.google.com/docs/firestore/quotas). Exempt the image from indexing.
- Add and test rules before enabling uploads. Permit only verified owners to get, create, update or delete their own avatar. Deny listing. Require exact fields, bytes within the size cap, valid timestamp and increasing version. Reject corrupt content on display. Use a single account-scoped listener for Home and Profile. Clear cached UI on account changes, propagate replacement and removal, and include the photo in account cleanup. No public download URL or model access.

## 7. Implementation order and acceptance

| Phase | Work | Acceptance check |
| --- | --- | --- |
| 1 · Foundation | Define AI, place search, routing and avatar interfaces, feature flags, fake providers and fixtures. Confirm eligibility, quotas, data notice and key restrictions. | Disabled features make zero provider calls. Existing sign-in, local mode and Firestore sync still work. |
| 2 · AI recipes | Start with read-only generation, validation, source labels and local fallback. | Use eggs, tomatoes, onions and potatoes. Change stock on the emulator, then request a new idea on the phone. Expired or depleted batches stay excluded. Invalid references, 429, timeout and blocked responses leave stock intact. |
| 3 · Chat | Add follow-ups, local quantity answers and reviewed use, waste and shopping actions. | Test two devices, double tap, conflicting edit, cancel, switch account and disconnect. One confirmed use of two eggs reduces four to two exactly once and creates one usage event on both devices. |
| 4 · Map | Add permission flow, live marker, places list, route overview and external navigation. | Simulate movement on Android and check a known store on a physical phone. Test approximate location, denial, no GPS, no results, quota failure and route failure. No more position callbacks after exit. |
| 5 · Avatar | Add private rules, picker, crop, sync, fallback and removal. | Check cross-account denial, invalid or oversized bytes, orientation, replacement and removal on two devices. Confirm guest mode cannot see the last signed-in photo. |
| 6 · Demo | Run Flutter tests and analysis, emulator rule tests, then limited live smoke tests with synthetic data. | Check provider dashboards for free usage, verify no secrets in APK/logs, confirm both Android architectures work, and record actual results before marking features live. |

**Later launch.** Reassess provider terms and capacity before public distribution. Keep provider choices behind interfaces. A paid backend can enforce account quotas, keep privileged keys server-side and support higher map volume. Plan an explicit migration from `pantries/{uid}` before using the separate Functions schema. Any billing change requires a separate decision.
