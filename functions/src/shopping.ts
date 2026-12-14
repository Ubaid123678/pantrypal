import {HttpsError} from "firebase-functions/v2/https";
import {callable, choice, id, integer, mutate, now, quantity, text, units, userRef} from "./common";
import {itemFields} from "./inventory";

export const updateShopping = callable(async (uid, data) => {
  const itemId = id(data.itemId);
  const version = integer(data.version);
  const remove = data.remove === true;
  const name = text(data.name);
  const unit = data.amountMilliUnits == null ? null : choice(data.unit, units);
  const amount = unit == null ? null : quantity(data.amountMilliUnits, unit);
  if (typeof data.checked !== "boolean") throw new HttpsError("invalid-argument", "Invalid shopping status.");
  const checked = data.checked;
  const ref = userRef(uid).collection("shopping").doc(itemId);
  return mutate(uid, `shopping-${itemId}-${version}`, data, async (tx) => {
    const current = await tx.get(ref);
    if ((current.get("version") ?? 0) !== version || (version === 0 && current.exists)) {
      throw new HttpsError("failed-precondition", "This shopping item changed. Try again.");
    }
    if (remove) {
      if (!current.exists) throw new HttpsError("not-found", "Shopping item not found.");
      tx.delete(ref);
    } else {
      if (current.get("linkedBatchId")) {
        throw new HttpsError("failed-precondition", "This purchase has already been added to the pantry.");
      }
      tx.set(ref, {
        name, normalizedName: name.toLowerCase(), checked, amountMilliUnits: amount,
        unit, linkedBatchId: null, version: version + 1,
        createdAt: current.get("createdAt") ?? now(), updatedAt: now(),
      });
    }
    return {itemId};
  });
});

export const transferShoppingItem = callable(async (uid, data) => {
  const itemId = id(data.itemId);
  const batchId = id(data.batchId);
  const version = integer(data.shoppingVersion, 1);
  const fields = itemFields(data);
  const user = userRef(uid);
  const item = user.collection("shopping").doc(itemId);
  const batch = user.collection("inventory").doc(batchId);
  return mutate(uid, `transfer-${itemId}-${version}`, data, async (tx) => {
    const [purchase, existingBatch] = await tx.getAll(item, batch);
    if (purchase.get("version") !== version || purchase.get("checked") !== true || purchase.get("linkedBatchId")) {
      throw new HttpsError("failed-precondition", "Refresh the shopping list. This purchase may already be in your pantry.");
    }
    if (existingBatch.exists) throw new HttpsError("already-exists", "This grocery batch already exists.");
    tx.create(batch, {
      ...fields, state: "active", version: 1, expiryRevision: 1, usageCount: 0,
      createdAt: now(), updatedAt: now(),
    });
    tx.update(item, {linkedBatchId: batchId, version: version + 1, updatedAt: now()});
    return {batchId};
  });
});
