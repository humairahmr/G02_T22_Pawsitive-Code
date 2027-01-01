import * as admin from "firebase-admin";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { randomUUID } from "node:crypto";

type Data = admin.firestore.DocumentData;
const week = 7 * 86400000;
function check(valid: unknown, message: string): asserts valid {
  if (!valid) throw new HttpsError("failed-precondition", message);
}

function details(b: Data) {
  return {location: b.session?.location ?? "", phone: b.customerPhone ?? "", note: b.session?.note ?? ""};
}

function text(value: unknown, max: number) {
  check(typeof value === "string" && value.length <= max, "Check the length of your changes.");
  return value.trim();
}

// Legacy Dart ISO strings without an offset represent studio wall time.
export function amendmentPatch(b: Data, input: Data, uid: string, staff: boolean, now: number): Data {
  const {action, id} = input;
  const customer = action === "submit" || action === "withdraw";
  if (customer ? b.customerUid !== uid || staff : !staff) {
    throw new HttpsError("permission-denied", "Access denied.");
  }
  const previous = b.amendment;
  const original = details(b);
  const date = b.session?.when ?? b.sessionAt;
  const start = typeof date === "string" ?
    Date.parse(/(Z|[+-]\d\d:\d\d)$/.test(date) ? date : date + "+08:00") : NaN;
  const timestamp = new Date(now).toISOString();
  const patch: Data = {};
  if (action !== "withdraw" && action !== "reject") {
    check(!b.isCompleted && start > now &&
      ![b.deposit?.status, b.balance?.status].includes("cancelled"), "This booking is no longer eligible.");
  }
  if (action === "submit") {
    check(start - now >= week, "The deadline has passed. Please contact the studio.");
    check(previous?.status !== "pending", "A request is already pending.");
    check((previous?.id ?? null) === id, "Booking changed. Refresh and try again.");
    const reason = text(input.reason, 500);
    const changes: Data = {};
    const limits = {location: 300, phone: 25, note: 1000};
    check(input.changes && typeof input.changes === "object", "Enter your changes.");
    for (const key of Object.keys(input.changes)) {
      check(Object.hasOwn(limits, key), "Unsupported field.");
      const field = key as keyof typeof limits;
      const value = text(input.changes[key], limits[field]);
      if (field === "phone") check(/^\+?[\d ()-]+$/.test(value) &&
        /^\d{7,15}$/.test(value.replace(/\D/g, "")), "Enter a valid contact number.");
      if (field === "location") check(value, "Enter the venue and town.");
      if (value !== original[field]) changes[field] = value;
    }
    check(reason && Object.keys(changes).length, "Provide a change and a reason.");
    patch.amendment = {id: randomUUID(), status: "pending", reason, original, changes, submittedAt: timestamp};
  } else {
    check(previous?.status === "pending" && previous.id === id, "Request changed. Refresh and try again.");
    const status = action === "approve" ? "approved" : action === "reject" ? "rejected" : "withdrawn";
    check(["withdraw", "approve", "reject"].includes(action), "Invalid action.");
    const decision = action === "reject" ? text(input.reason, 500) : "";
    check(action !== "reject" || decision, "Enter a rejection reason.");
    if (action === "approve") {
      const {changes} = previous;
      for (const key of Object.keys(original) as Array<keyof typeof original>) {
        check(original[key] === previous.original[key], "Details changed. Reject and request a new submission.");
      }
      if ("phone" in changes) patch.customerPhone = changes.phone;
      if ("location" in changes) {
        patch["session.location"] = changes.location;
        patch["session.locationLatitude"] = null;
        patch["session.locationLongitude"] = null;
      }
      if ("note" in changes) patch["session.note"] = changes.note;
    }
    patch.amendment = {...previous, status, decision, decidedAt: timestamp};
  }
  patch.history = [...(b.history ?? []), {
    timestamp, actor: customer ? "Customer" : "Admin",
    action: "Booking change " + (action === "submit" ? "requested" : patch.amendment.status),
    note: patch.amendment.decision || patch.amendment.reason,
  }];
  return patch;
}

export const amendBooking = onCall(async request => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in again.");
  const {uid, token} = request.auth;
  const ref = request.data?.ref;
  check(typeof ref === "string" && ref && !ref.includes("/"), "Invalid booking.");
  const db = admin.firestore();
  const doc = db.collection("bookings").doc(ref);
  await db.runTransaction(async tx => {
    const [profile, booking] = await tx.getAll(db.collection("users").doc(uid), doc);
    const staff = token.role === "admin" || profile.get("role") === "admin";
    if (!booking.exists || (!staff && profile.get("role") !== "customer")) {
      throw new HttpsError("permission-denied", "Access denied.");
    }
    tx.update(doc, amendmentPatch(booking.data()!, request.data, uid, staff, Date.now()));
  });
  return {ok: true};
});
