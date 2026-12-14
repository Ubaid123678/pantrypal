import {createHash} from "node:crypto";
import {FieldPath, Timestamp} from "firebase-admin/firestore";
import {getMessaging} from "firebase-admin/messaging";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {logger} from "firebase-functions/v2";
import {db, localDay, now, region, userRef} from "./common";

const dayMs = 86400000;
const expiresAt = () => Timestamp.fromMillis(Date.now() + 21 * dayMs);
const hash = (value: string) => createHash("sha256").update(value).digest("hex");

function shiftDay(day: string, shift: number) {
  return new Date(Date.parse(day) + shift * dayMs).toISOString().slice(0, 10);
}

function localHour(timeZone: string, time: Date) {
  return new Intl.DateTimeFormat("en", {timeZone, hourCycle: "h23", hour: "2-digit"}).format(time);
}

export const sendExpiryReminders = onSchedule({
  schedule: "every 15 minutes", region, timeoutSeconds: 300, maxInstances: 1,
}, async () => {
  const time = new Date();
  const utcDay = time.toISOString().slice(0, 10);
  const source = db.collectionGroup("inventory")
    .where("state", "==", "active")
    .where("expiryDate", ">=", shiftDay(utcDay, -1))
    .where("expiryDate", "<=", shiftDay(utcDay, 8))
    .orderBy("expiryDate").orderBy(FieldPath.documentId());
  const byUser = new Map<string, FirebaseFirestore.QueryDocumentSnapshot[]>();
  let cursor: FirebaseFirestore.QueryDocumentSnapshot | undefined;
  while (true) {
    const page = await (cursor ? source.startAfter(cursor) : source).limit(250).get();
    if (page.empty) break;
    for (const doc of page.docs) {
      const uid = doc.ref.parent.parent?.id;
      if (!uid) continue;
      const items = byUser.get(uid) ?? [];
      items.push(doc);
      byUser.set(uid, items);
    }
    if (page.size < 250) break;
    cursor = page.docs[page.docs.length - 1];
  }
  for (const [uid, batches] of byUser) {
    try {
      await notifyUser(uid, batches, time);
    } catch (error) {
      logger.warn("Expiry reminder attempt failed", {code: (error as {code?: unknown}).code});
    }
  }
});

async function notifyUser(uid: string, batches: FirebaseFirestore.QueryDocumentSnapshot[], time: Date) {
  const ref = userRef(uid);
  const profile = await ref.get();
  const zone = profile.get("timeZone") as string | undefined;
  if (profile.get("accountState") !== "active" || profile.get("remindersEnabled") !== true ||
      !zone || localHour(zone, time) !== "09") return;
  const today = localDay(zone, time);
  const latest = shiftDay(today, profile.get("reminderLeadDays") as number);
  const candidates = batches.filter((batch) => batch.get("expiryDate") >= today && batch.get("expiryDate") <= latest)
    .slice(0, 150);
  if (candidates.length === 0) return;
  const devices = await ref.collection("devices").limit(100).get();
  if (devices.empty) return;
  const digestId = hash(`${uid}:${today}`);
  const digest = db.collection("reminderDigests").doc(digestId);
  const markers = candidates.map((batch) =>
    db.collection("reminderJobs").doc(hash(`${uid}:${batch.id}:${batch.get("expiryRevision")}`)));
  const claims = await db.runTransaction(async (tx) => {
    const [current, previous] = await tx.getAll(ref, digest);
    if (current.get("accountState") !== "active" || current.get("remindersEnabled") !== true ||
        current.get("timeZone") !== zone || current.get("reminderLeadDays") !== profile.get("reminderLeadDays") ||
        previous.get("state") === "sent" ||
        (previous.get("state") === "leased" && previous.get("leaseUntil").toMillis() > time.getTime())) return [];
    const [fresh, existing] = await Promise.all([
      tx.getAll(...candidates.map((batch) => batch.ref)), tx.getAll(...markers),
    ]);
    const due = markers.filter((marker, index) => {
      const batch = fresh[index];
      return batch.get("state") === "active" &&
        batch.get("expiryRevision") === candidates[index].get("expiryRevision") &&
        !existing[index].exists;
    });
    if (due.length === 0) return due;
    tx.set(digest, {
      uid, state: "leased", leaseUntil: Timestamp.fromMillis(time.getTime() + 4 * 60 * 1000),
      expiresAt: expiresAt(),
    });
    return due;
  });
  if (claims.length === 0) return;
  const tokens = devices.docs.map((device) => device.get("token") as string);
  const delivery = await getMessaging().sendEachForMulticast({
    tokens,
    notification: {title: "PantryPal", body: "Check what needs using soon."},
    data: {route: "use-soon", digestId},
    android: {collapseKey: "pantry-expiry", notification: {tag: digestId}},
    apns: {headers: {"apns-collapse-id": digestId}},
  });
  const invalidCodes = ["messaging/registration-token-not-registered", "messaging/invalid-registration-token"];
  await Promise.all(devices.docs.map((device, index) => {
    if (!invalidCodes.includes(delivery.responses[index].error?.code ?? "")) return;
    return db.runTransaction(async (tx) => {
      const current = await tx.get(device.ref);
      if (current.get("token") === tokens[index]) tx.delete(device.ref);
    });
  }));
  if (!delivery.successCount) return;
  await db.runTransaction(async (tx) => {
    const active = await tx.get(ref);
    if (active.get("accountState") !== "active") return;
    tx.update(digest, {state: "sent", completedAt: now()});
    for (const marker of claims) {
      tx.set(marker, {uid, sentAt: now(), expiresAt: expiresAt()});
    }
  });
}
