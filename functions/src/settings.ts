import {getAuth} from "firebase-admin/auth";
import {Timestamp} from "firebase-admin/firestore";
import {onDocumentCreated} from "firebase-functions/v2/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {callable, choice, db, id, integer, now, region, requireActive, text, userRef, zone} from "./common";

export const updatePreferences = callable(async (uid, data) => {
  if (typeof data.remindersEnabled !== "boolean") {
    throw new HttpsError("invalid-argument", "Choose whether to enable reminders.");
  }
  const remindersEnabled = data.remindersEnabled;
  const timeZone = zone(data.timeZone);
  const reminderLeadDays = integer(data.reminderLeadDays, 1, 7);
  if (![1, 3, 7].includes(reminderLeadDays)) {
    throw new HttpsError("invalid-argument", "Select a supported reminder lead time.");
  }
  const user = userRef(uid);
  await db.runTransaction(async (tx) => {
    requireActive(await tx.get(user));
    tx.update(user, {timeZone, remindersEnabled, reminderLeadDays, updatedAt: now()});
  });
  return {ok: true};
});

function installation(uid: string, installationId: string) {
  return {
    binding: db.collection("deviceBindings").doc(installationId),
    device: userRef(uid).collection("devices").doc(installationId),
  };
}

export const registerDevice = callable(async (uid, data) => {
  const installationId = id(data.installationId);
  const token = text(data.token, 2048);
  const platform = choice(data.platform, ["android", "ios"]);
  const {binding, device} = installation(uid, installationId);
  const user = userRef(uid);
  await db.runTransaction(async (tx) => {
    const [profile, current] = await tx.getAll(user, binding);
    requireActive(profile);
    const previousUid = current.get("uid");
    if (previousUid && previousUid !== uid) {
      tx.delete(userRef(previousUid).collection("devices").doc(installationId));
    }
    tx.set(binding, {uid, updatedAt: now()});
    tx.set(device, {token, platform, updatedAt: now()});
  });
  return {ok: true};
});

export const unregisterDevice = callable(async (uid, data) => {
  const {binding, device} = installation(uid, id(data.installationId));
  await db.runTransaction(async (tx) => {
    const current = await tx.get(binding);
    tx.delete(device);
    if (current.get("uid") === uid) tx.delete(binding);
  });
  return {ok: true};
});

export const deleteAccount = callable(async (uid, _data, authTime) => {
  if (Date.now() / 1000 - authTime > 300) {
    throw new HttpsError("failed-precondition", "Sign in again to confirm deletion.");
  }
  const user = userRef(uid);
  const job = db.collection("deletionJobs").doc(uid);
  await db.runTransaction(async (tx) => {
    const [profile, queued] = await tx.getAll(user, job);
    if (queued.exists) return;
    requireActive(profile);
    tx.update(user, {accountState: "deleting", remindersEnabled: false, updatedAt: now()});
    tx.create(job, {uid, state: "pending", createdAt: now()});
  });
  return {pending: true};
});

export const cleanDeletedAccount = onDocumentCreated({
  document: "deletionJobs/{uid}", region, retry: true, timeoutSeconds: 300,
}, async (event) => {
  const job = event.data?.ref;
  if (!job) return;
  const uid = event.params.uid;
  const current = await job.get();
  if (current.get("state") === "finished") return;
  await getAuth().revokeRefreshTokens(uid).catch((error: {code?: string}) => {
    if (error.code !== "auth/user-not-found") throw error;
  });
  for (const collection of ["deviceBindings", "reminderJobs", "reminderDigests"]) {
    while (true) {
      const docs = await db.collection(collection).where("uid", "==", uid).limit(200).get();
      if (docs.empty) break;
      await Promise.all(docs.docs.map((doc) => db.runTransaction(async (tx) => {
        const existing = await tx.get(doc.ref);
        if (existing.get("uid") === uid) tx.delete(doc.ref);
      })));
    }
  }
  await db.recursiveDelete(userRef(uid));
  await getAuth().deleteUser(uid).catch((error: {code?: string}) => {
    if (error.code !== "auth/user-not-found") throw error;
  });
  await job.set({
    state: "finished", completedAt: now(),
    expiresAt: Timestamp.fromMillis(Date.now() + 7 * 86400000),
  });
});
