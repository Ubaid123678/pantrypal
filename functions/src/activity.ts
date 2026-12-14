import {HttpsError} from "firebase-functions/v2/https";
import {
  callable, choice, id, integer, mutate, now, object, quantity,
  units, userRef, verifyVersion,
} from "./common";

export const recordUsage = callable(async (uid, data) => {
  const operationId = id(data.operationId);
  const kind = choice(data.kind, ["used", "wasted"]);
  const reason = kind === "wasted" && data.reason != null
    ? choice(data.reason, ["Spoiled", "Past date", "Other"])
    : null;
  if (!Array.isArray(data.changes) || data.changes.length < 1 || data.changes.length > 12) {
    throw new HttpsError("invalid-argument", "Choose 1 to 12 pantry batches.");
  }
  const changes = data.changes.map((entry) => {
    const change = object(entry);
    return {batchId: id(change.batchId), version: integer(change.version, 1), amount: integer(change.amount, 1)};
  });
  if (new Set(changes.map((change) => change.batchId)).size !== changes.length) {
    throw new HttpsError("invalid-argument", "Choose each batch only once.");
  }
  const user = userRef(uid);
  const batchRefs = changes.map((change) => user.collection("inventory").doc(change.batchId));
  return mutate(uid, `usage-${operationId}`, data, async (tx) => {
    const batches = await tx.getAll(...batchRefs);
    for (const [index, batch] of batches.entries()) {
      const change = changes[index];
      verifyVersion(batch, change.version);
      const unit = choice(batch.get("unit"), units);
      const amount = quantity(change.amount, unit);
      const left = batch.get("remainingMilliUnits") - amount;
      if (left < 0) throw new HttpsError("failed-precondition", "That quantity exceeds the remaining stock.");
      tx.update(batch.ref, {
        remainingMilliUnits: left, state: left === 0 ? "depleted" : "active",
        usageCount: (batch.get("usageCount") ?? 0) + 1, version: change.version + 1, updatedAt: now(),
      });
      tx.create(user.collection("activity").doc(`${operationId}-${index}`), {
        batchId: batch.id, name: batch.get("name"), category: batch.get("category"),
        kind, amountMilliUnits: amount, unit, reason, occurredAt: now(), operationId,
      });
    }
    return {operationId};
  });
});
