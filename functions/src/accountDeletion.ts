import * as admin from "firebase-admin";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { onSchedule } from "firebase-functions/v2/scheduler";

type RecordData = admin.firestore.DocumentData;

export function blocker(b: RecordData): string | null {
  const statuses = [b.deposit?.status, b.balance?.status];
  if (statuses.includes("pendingVerification")) return "receipt awaiting review";
  if (statuses.includes("cancelled")) {
    const collected = [b.deposit, b.balance].some(
      p => p?.receivedAmount > 0 || (p?.status === "paid" && p.amount > 0)
    ) || b.history?.some((h: RecordData) => h.toStatus === "paid");
    return collected && b.settlementResolved !== true ? "cancelled payment needs studio review" : null;
  }
  if (statuses[0] !== "paid" || (!b.requiresFullPayment && statuses[1] !== "paid")) {
    return "outstanding payment";
  }
  return b.isCompleted === true ? null : "upcoming or unfinished session";
}

// Keep financial amounts, stages, timestamps and booking references intact.
export function archivedFields(b: RecordData, ref: string): RecordData {
  const label = "Deleted customer · " + ref;
  const changes: RecordData = {
    customerUid: null, customerName: label, customerPhone: null,
    "session.location": "", "session.locationLatitude": null,
    "session.locationLongitude": null, "session.note": null,
    history: (b.history ?? []).map((h: RecordData) => ({
      ...h, actor: ["System", "Admin"].includes(h.actor) ? h.actor : label, note: null,
    })),
  };
  for (const stage of ["deposit", "balance"]) {
    changes[stage + ".customerName"] = label;
    changes[stage + ".email"] = "";
    changes[stage + ".rejectionNote"] = null;
  }
  return changes;
}

export function requireCustomer(role: unknown, claim: unknown, authTime: number, now: number, confirm = true) {
  if (role !== "customer" || claim === "admin") {
    throw new HttpsError("permission-denied", "Customer account required.");
  }
  if (!confirm) return;
  if (!Number.isFinite(authTime) || now - authTime > 300 || authTime > now + 30) {
    throw new HttpsError("unauthenticated", "Verify your password again.");
  }
}

// Only server code can create the durable closure marker. Firestore rules
// deny further account writes as soon as this transaction commits.
export const deleteCustomerAccount = onCall(async request => {
  const auth = request.auth;
  if (!auth) throw new HttpsError("unauthenticated", "Sign in again.");
  const uid = auth.uid;
  const db = admin.firestore();
  const profile = db.collection("users").doc(uid);
  const job = db.collection("accountClosures").doc(uid);
  const outcome = await db.runTransaction(async tx => {
    const existing = await tx.get(job);
    if (existing.exists) return existing.get("state") as string;
    const user = await tx.get(profile);
    requireCustomer(user.get("role"), auth.token.role, auth.token.auth_time, Date.now() / 1000, request.data?.confirm === true);
    const bookings = await tx.get(db.collection("bookings").where("customerUid", "==", uid));
    for (const booking of bookings.docs) {
      const reason = blocker(booking.data());
      if (reason) return { ref: booking.id, reason };
    }
    if (request.data?.confirm !== true) return "eligible";
    tx.create(job, { state: "pending", requestedAt: admin.firestore.FieldValue.serverTimestamp() });
    tx.delete(profile); // includes the notification token
    return "accepted";
  });
  if (outcome !== "accepted") return { outcome };
  try {
    await finishClosure(job);
    return { outcome: "deleted" };
  } catch (error) {
    console.error("Account cleanup pending", error);
    return { outcome: "pending" };
  }
});

async function finishClosure(job: admin.firestore.DocumentReference) {
  const db = admin.firestore();
  const uid = job.id;
  // Delete credentials first. Retries after partial success are safe.
  try {
    await admin.auth().deleteUser(uid);
  } catch (error) {
    if ((error as {code?: string}).code !== "auth/user-not-found") throw error;
  }
  await db.recursiveDelete(db.collection("users").doc(uid));
  await Promise.all(["rateLimits", "aiUsage"].map(name => db.collection(name).doc(uid).delete()));
  for (;;) {
    const page = await db.collection("bookings").where("customerUid", "==", uid).limit(50).get();
    if (page.empty) break;
    for (const booking of page.docs) {
      await db.runTransaction(async tx => {
        const current = await tx.get(booking.ref);
        if (current.get("customerUid") !== uid) return;
        const patch = archivedFields(current.data()!, booking.id);
        const history = await tx.get(booking.ref.collection("paymentHistory"));
        for (const entry of history.docs) {
          const actor = entry.get("actor");
          tx.update(entry.ref, {
            actor: ["Admin", "System"].includes(actor) ? actor : patch.customerName,
            note: null,
          });
        }
        tx.update(booking.ref, patch);
      });
    }
  }
  await job.update({ state: "deleted", completedAt: admin.firestore.FieldValue.serverTimestamp() });
}

// A lost response or interrupted process must not strand a partial deletion.
export const retryCustomerClosures = onSchedule("every 15 minutes", async () => {
  const jobs = await admin.firestore().collection("accountClosures").where("state", "==", "pending").get();
  for (const job of jobs.docs) {
    try { await finishClosure(job.ref); }
    catch (error) { console.error("Account cleanup retry failed", error); }
  }
});
