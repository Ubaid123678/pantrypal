import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";

const project = "demo-pantrypal";
const authBase = "http://127.0.0.1:9099";
const authApi = `${authBase}/identitytoolkit.googleapis.com/v1/accounts`;
const firestore = `http://127.0.0.1:8080/v1/projects/${project}/databases/(default)/documents`;
const functions = `http://127.0.0.1:5001/${project}/us-central1`;
const password = "PantryDemoPass123!";

async function request(url, {method = "POST", body, token, status = 200} = {}) {
  const response = await fetch(url, {
    method,
    headers: {
      ...(body ? {"content-type": "application/json"} : {}),
      ...(token ? {authorization: `Bearer ${token}`} : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(90000),
  });
  const payload = await response.json();
  assert.equal(response.status, status, `${method} ${url}: ${JSON.stringify(payload)}`);
  return payload;
}

function signIn(email) {
  return request(`${authApi}:signInWithPassword?key=demo`, {
    body: {email, password, returnSecureToken: true},
  });
}

async function register() {
  const email = `smoke-${randomUUID()}@example.test`;
  const {idToken} = await request(`${authApi}:signUp?key=demo`, {
    body: {email, password, returnSecureToken: true},
  });
  await request(`${authApi}:sendOobCode?key=demo`, {
    body: {idToken, requestType: "VERIFY_EMAIL"},
  });
  const {oobCodes} = await request(`${authBase}/emulator/v1/projects/${project}/oobCodes`, {method: "GET"});
  const code = oobCodes.find((entry) => entry.email === email)?.oobCode;
  assert.ok(code, "The auth emulator must expose a verification link");
  await request(`${authApi}:update?key=demo`, {body: {oobCode: code}});
  return signIn(email);
}

const user = await register();
const other = await register();
const call = (name, data, status = 200, token = user.idToken) =>
  request(`${functions}/${name}`, {body: {data}, status, token});
const read = (path, token = user.idToken, status = 200) =>
  request(`${firestore}/${path}`, {method: "GET", token, status});
await call("ensureProfile", {timeZone: "Asia/Karachi"});
await call("ensureProfile", {timeZone: "UTC"}, 200, other.idToken);
await call("updatePreferences", {timeZone: "Asia/Karachi", remindersEnabled: true, reminderLeadDays: 3});
await call("updatePreferences", {timeZone: "invalid/zone", remindersEnabled: true, reminderLeadDays: 3}, 400);

const root = `users/${user.localId}`;
const item = {
  batchId: randomUUID(), version: 0, name: "Eggs", location: "Fridge",
  category: "Dairy & eggs", unit: "pieces", remainingMilliUnits: 4000, expiryDate: null,
};
await call("saveInventory", item);
await call("saveInventory", item);
await call("saveInventory", {...item, name: "Different payload"}, 409);
const batchPath = `${root}/inventory/${item.batchId}`;
const stored = await read(batchPath);
assert.equal(stored.fields.remainingMilliUnits.integerValue, "4000");
await read(batchPath, other.idToken, 403);
await request(`${firestore}/${batchPath}`, {
  method: "PATCH", token: user.idToken, status: 403, body: {
    fields: {remainingMilliUnits: {integerValue: "500000"}},
  },
});

const use = {
  operationId: randomUUID(), kind: "used",
  changes: [{batchId: item.batchId, version: 1, amount: 2000}],
};
await call("recordUsage", use);
await call("recordUsage", use);
await call("recordUsage", {...use, operationId: randomUUID()}, 400);
const waste = {
  operationId: randomUUID(), kind: "wasted", reason: "Spoiled",
  changes: [{batchId: item.batchId, version: 2, amount: 2000}],
};
await call("recordUsage", waste);
assert.equal((await read(batchPath)).fields.state.stringValue, "depleted");
const history = (await read(`${root}/activity`)).documents;
assert.deepEqual(history.map((event) => event.fields.kind.stringValue).sort(), ["used", "wasted"]);

const purchase = {
  itemId: randomUUID(), version: 0, name: "Tomatoes", checked: false,
  amountMilliUnits: 2000, unit: "pieces",
};
await call("updateShopping", purchase);
await call("updateShopping", {...purchase, version: 1, checked: true});
const transfer = {
  ...item, itemId: purchase.itemId, batchId: randomUUID(), shoppingVersion: 2, name: "Tomatoes",
};
await Promise.all([call("transferShoppingItem", transfer), call("transferShoppingItem", transfer)]);
assert.equal((await read(`${root}/shopping/${purchase.itemId}`)).fields.linkedBatchId.stringValue, transfer.batchId);
assert.equal((await read(`${root}/inventory`)).documents.length, 2);
const stale = {operationId: randomUUID(), kind: "used", changes: [
  {batchId: transfer.batchId, version: 1, amount: 1000},
  {batchId: item.batchId, version: 2, amount: 1000},
]};
await call("recordUsage", stale, 400);
assert.equal((await read(`${root}/inventory/${transfer.batchId}`)).fields.remainingMilliUnits.integerValue, "4000");
await call("addRecipeShopping", {operationId: randomUUID(), names: ["Onions", "onions", "Oil"]});
await call("addRecipeShopping", {operationId: randomUUID(), names: ["Onions"]});
const shopping = (await read(`${root}/shopping`)).documents;
assert.equal(shopping.length, 3);

await call("registerDevice", {installationId: "smoke-device", token: "mock-fcm-token", platform: "android"});
await call("unregisterDevice", {installationId: "smoke-device"});
const {idToken: deletionToken} = await signIn(user.email);
await call("deleteAccount", {}, 200, deletionToken);
await read(root, deletionToken, 403);
for (let attempt = 0; attempt < 60; attempt++) {
  const response = await fetch(`${authApi}:lookup?key=demo`, {
    method: "POST", headers: {"content-type": "application/json"},
    body: JSON.stringify({idToken: deletionToken}),
    signal: AbortSignal.timeout(90000),
  });
  const payload = await response.json();
  if (!response.ok || payload.users?.length === 0) {
    console.log("Firebase smoke test passed: verified auth, account isolation, stock and activity transactions, shopping transfer, preferences, and account deletion.");
    process.exit(0);
  }
  await new Promise((resolve) => setTimeout(resolve, 500));
}
throw new Error("The deleted account remained available in the Auth emulator.");
