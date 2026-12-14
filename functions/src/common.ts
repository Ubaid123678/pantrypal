import {createHash} from "node:crypto";
import {initializeApp} from "firebase-admin/app";
import {FieldValue, getFirestore, Timestamp, Transaction} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";

initializeApp();
export const db = getFirestore();
export const now = FieldValue.serverTimestamp;
export const region = process.env.PANTRYPAL_REGION || "us-central1";

export type Input = Record<string, unknown>;

export function object(value: unknown): Input {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpsError("invalid-argument", "Expected a request object.");
  }
  return value as Input;
}

export function text(value: unknown, max = 80): string {
  const trimmed = typeof value === "string" ? value.trim() : "";
  if (!trimmed || trimmed.length > max) {
    throw new HttpsError("invalid-argument", "Enter a valid name or value.");
  }
  return trimmed;
}

export function id(value: unknown): string {
  const result = text(value, 110);
  if (!/^[\w-]+$/.test(result) || /^__.*__$/.test(result)) {
    throw new HttpsError("invalid-argument", "Invalid identifier.");
  }
  return result;
}

export function integer(value: unknown, min = 0, max = 999999999): number {
  if (typeof value !== "number" || !Number.isSafeInteger(value) || value < min || value > max) {
    throw new HttpsError("invalid-argument", "Enter a valid quantity or value.");
  }
  return value;
}

export function choice<T extends string>(value: unknown, choices: readonly T[]): T {
  if (!choices.includes(value as T)) {
    throw new HttpsError("invalid-argument", "Select a supported option.");
  }
  return value as T;
}

export const units = ["pieces", "grams", "kilograms", "milliliters", "liters"] as const;

export function quantity(value: unknown, unit: typeof units[number]): number {
  const amount = integer(value, 1);
  if (unit === "pieces" && amount % 1000 !== 0) {
    throw new HttpsError("invalid-argument", "Pieces must be whole numbers.");
  }
  return amount;
}

export function zone(value: unknown): string {
  const tz = text(value, 80);
  try {
    new Intl.DateTimeFormat("en", {timeZone: tz});
    return tz;
  } catch {
    throw new HttpsError("invalid-argument", "Enter a valid pantry time zone.");
  }
}

export function localDay(timeZone: string, date = new Date()): string {
  const parts = new Intl.DateTimeFormat("en", {
    timeZone, year: "numeric", month: "2-digit", day: "2-digit",
  }).formatToParts(date);
  const part = (type: string) => parts.find((item) => item.type === type)?.value;
  return [part("year"), part("month"), part("day")].join("-");
}

export function userRef(uid: string) {
  return db.collection("users").doc(uid);
}

export function callable(
  handler: (uid: string, data: Input, authTime: number) => Promise<unknown>,
  secrets: string[] = [],
) {
  return onCall({
    region, secrets,
    enforceAppCheck: process.env.ENFORCE_APP_CHECK === "true",
  }, async (request) => {
    if (!request.auth || request.auth.token.email_verified !== true) {
      throw new HttpsError("unauthenticated", "Sign in with a verified email.");
    }
    return handler(request.auth.uid, object(request.data), request.auth.token.auth_time);
  });
}

export function requireActive(profile: FirebaseFirestore.DocumentSnapshot) {
  if (profile.get("accountState") !== "active") {
    throw new HttpsError("failed-precondition", "This pantry account is unavailable.");
  }
}

export async function mutate(
  uid: string,
  key: string,
  input: Input,
  action: (transaction: Transaction) => Promise<Input>,
) {
  const user = userRef(uid);
  const operation = user.collection("operations").doc(key);
  const fingerprint = createHash("sha256").update(JSON.stringify(input)).digest("hex");
  return db.runTransaction(async (tx) => {
    const [profile, existing] = await tx.getAll(user, operation);
    requireActive(profile);
    if (existing.exists) {
      if (existing.get("fingerprint") !== fingerprint) {
        throw new HttpsError("already-exists", "This request was already used for another change.");
      }
      return existing.get("result");
    }
    const result = await action(tx);
    tx.create(operation, {
      fingerprint, result, createdAt: now(),
      expiresAt: Timestamp.fromMillis(Date.now() + 30 * 86400000),
    });
    return result;
  });
}

export function verifyVersion(snapshot: FirebaseFirestore.DocumentSnapshot, version: number) {
  if (snapshot.get("state") !== "active" || snapshot.get("version") !== version) {
    throw new HttpsError("failed-precondition", "This item changed. Reopen it and try again.");
  }
}
