import {HttpsError} from "firebase-functions/v2/https";
import {
  callable, choice, db, id, Input, integer, mutate, now, quantity, text,
  requireActive, units, userRef, verifyVersion, zone,
} from "./common";

export function itemFields(data: Input) {
  const name = text(data.name);
  const unit = choice(data.unit, units);
  let expiryDate: string | null = null;
  if (data.expiryDate != null) {
    expiryDate = text(data.expiryDate, 10);
    const parsed = new Date(expiryDate + "T00:00:00Z");
    if (!/^\d{4}-\d{2}-\d{2}$/.test(expiryDate) || Number.isNaN(parsed.getTime()) ||
        parsed.toISOString().slice(0, 10) !== expiryDate ||
        expiryDate < "2000-01-01" || expiryDate > "2100-12-31") {
      throw new HttpsError("invalid-argument", "Choose a valid expiry date.");
    }
  }
  return {
    name, normalizedName: name.toLowerCase(),
    category: choice(data.category, ["Produce", "Dairy & eggs", "Meat & fish", "Grains", "Other"]),
    location: choice(data.location, ["Pantry", "Fridge", "Freezer", "Other"]),
    unit, remainingMilliUnits: quantity(data.remainingMilliUnits, unit), expiryDate,
  };
}

export const ensureProfile = callable(async (uid, data) => {
  const ref = userRef(uid);
  await db.runTransaction(async (tx) => {
    const existing = await tx.get(ref);
    if (existing.exists) {
      requireActive(existing);
      return;
    }
    tx.create(ref, {
      timeZone: zone(data.timeZone ?? "UTC"), remindersEnabled: false, reminderLeadDays: 3,
      accountState: "active", schemaVersion: 1, createdAt: now(), updatedAt: now(),
    });
  });
  return {ok: true};
});

export const saveInventory = callable(async (uid, data) => {
  const batchId = id(data.batchId);
  const version = integer(data.version);
  const fields = itemFields(data);
  const ref = userRef(uid).collection("inventory").doc(batchId);
  return mutate(uid, `save-${batchId}-${version}`, data, async (tx) => {
    const current = await tx.get(ref);
    if (version > 0) verifyVersion(current, version);
    if (version === 0 && current.exists) {
      throw new HttpsError("already-exists", "This grocery batch already exists.");
    }
    if (current.get("usageCount") > 0 && current.get("unit") !== fields.unit) {
      throw new HttpsError("failed-precondition", "Remove the remainder and add a new batch to change its unit.");
    }
    const revision = (current.get("expiryRevision") ?? 0) +
      Number(!current.exists || current.get("expiryDate") !== fields.expiryDate);
    tx.set(ref, {
      ...fields, state: "active", version: version + 1, expiryRevision: revision,
      usageCount: current.get("usageCount") ?? 0,
      createdAt: current.get("createdAt") ?? now(), updatedAt: now(),
    });
    return {batchId};
  });
});

export const removeInventory = callable(async (uid, data) => {
  const batchId = id(data.batchId);
  const version = integer(data.version, 1);
  const ref = userRef(uid).collection("inventory").doc(batchId);
  return mutate(uid, `remove-${batchId}-${version}`, data, async (tx) => {
    const current = await tx.get(ref);
    verifyVersion(current, version);
    tx.update(ref, {state: "removed", version: version + 1, updatedAt: now()});
    return {batchId};
  });
});
