import * as admin from "firebase-admin";
import { buildDayFinderPrompt } from "./availability";
import { onDocumentCreated, onDocumentUpdated } from "firebase-functions/v2/firestore";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { defineSecret } from "firebase-functions/params";

admin.initializeApp();
const db = admin.firestore();
const geminiApiKey = defineSecret("GEMINI_API_KEY");
const DAILY_AI_LIMIT = 50;

// 1. Event-driven notifications on booking creation & payment status changes
export const onBookingCreated = onDocumentCreated(
  "bookings/{bookingRef}",
  async (event) => {
    const data = event.data?.data();
    if (!data) return;
    await admin.messaging().send({
      topic: "admin-bookings",
      notification: {
        title: "New booking request",
        body: `${data.customerName} requested ${data.packageName} (${data.dateLabel}).`,
      },
    });
  }
);

export const onBookingUpdated = onDocumentUpdated(
  "bookings/{bookingRef}",
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!before || !after || !after.customerUid) return;

    const depChanged = before.deposit?.status !== after.deposit?.status;
    const balChanged = before.balance?.status !== after.balance?.status;
    if (!depChanged && !balChanged) return;

    const userDoc = await db.collection("users").doc(after.customerUid).get();
    const fcmToken = userDoc.data()?.fcmToken as string | undefined;
    if (!fcmToken) return;

    const status = depChanged ? after.deposit?.status : after.balance?.status;
    const note = depChanged
      ? after.deposit?.rejectionNote
      : after.balance?.rejectionNote;
    const body =
      status === "paid"
        ? `Your payment for ${after.ref} is approved!`
        : status === "rejected"
        ? `Payment rejected: ${note ?? "Please upload a new receipt."}`
        : `Booking ${after.ref} status updated to ${status}.`;

    await admin.messaging().send({
      token: fcmToken,
      notification: { title: "Blackbox Studio", body },
    });
  }
);

// 2. Auto-cancel unpaid cash bookings after 24 hours
export const autoCancelUnpaidCashBookings = onSchedule(
  { schedule: "every 60 minutes", timeZone: "Asia/Kuala_Lumpur" },
  async () => {
    const cutoff = admin.firestore.Timestamp.fromMillis(
      Date.now() - 24 * 60 * 60 * 1000
    );
    const snap = await db
      .collection("bookings")
      .where("deposit.method", "==", "cash")
      .where("deposit.status", "==", "unpaid")
      .where("createdAt", "<=", cutoff)
      .get();

    const batch = db.batch();
    for (const doc of snap.docs) {
      batch.update(doc.ref, { "deposit.status": "cancelled" });
      batch.set(doc.ref.collection("paymentHistory").doc(), {
        timestamp: admin.firestore.FieldValue.serverTimestamp(),
        actor: "System",
        action: "Auto-cancelled unpaid cash booking after 24h",
        toStatus: "cancelled",
      });
    }
    await batch.commit();
  }
);

// 3. Authenticated Gemini AI availability proxy with per-user rate limiting
export const suggestAvailableDays = onCall(
  { secrets: [geminiApiKey] },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Sign in required.");
    }
    const uid = request.auth.uid;
    const rateRef = db.collection("rateLimits").doc(uid);
    // Same daily counter the app uses (SRS NFR-AI-03: at most 50 Gemini
    // requests per user per Malaysia day), so both paths share one limit.
    const usageRef = db.collection("aiUsage").doc(uid);
    const now = Date.now();
    const today = Math.floor((now + 8 * 60 * 60 * 1000) / 86_400_000);
    await db.runTransaction(async (tx) => {
      const [snap, usage] = await Promise.all([tx.get(rateRef), tx.get(usageRef)]);
      const count = snap.data()?.count ?? 0;
      const windowStart = snap.data()?.windowStart ?? 0;
      if (now - windowStart < 60_000 && count >= 10) {
        throw new HttpsError("resource-exhausted", "Too many AI requests.");
      }
      const usedToday = usage.data()?.day === today ? usage.data()?.count ?? 0 : 0;
      if (usedToday >= DAILY_AI_LIMIT) {
        throw new HttpsError(
          "resource-exhausted",
          "Daily AI limit reached. Try again tomorrow."
        );
      }
      tx.set(rateRef, {
        windowStart: now - windowStart < 60_000 ? windowStart : now,
        count: now - windowStart < 60_000 ? count + 1 : 1,
      });
      tx.set(usageRef, {
        day: today,
        count: usedToday + 1,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    });

    const candidates = Array.isArray(request.data?.candidates)
      ? request.data.candidates
      : [];
    const sessionType = String(request.data?.sessionType ?? "Portrait");
    const timeOfDay = String(request.data?.timeOfDay ?? "Morning");

    if (candidates.length === 0) {
      return { suggestions: [] };
    }

    const [bookingsSnap, packagesSnap, configSnap] = await Promise.all([
      db.collection("bookings").get(),
      db.collection("packages").where("visible", "==", true).get(),
      db.collection("studioConfig").get(),
    ]);

    const { candidates: filteredCandidates, prompt: promptText } = buildDayFinderPrompt({
      candidates,
      sessionType,
      timeOfDay,
      durationHours: Number(request.data?.durationHours),
      bookings: bookingsSnap.docs.map((doc) => doc.data()),
      packages: packagesSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() })),
      configs: configSnap.docs.map((doc) => doc.data()),
    });
    if (filteredCandidates.length === 0) {
      return { suggestions: [] };
    }

    const key = geminiApiKey.value();
    const res = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key=${key}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          contents: [
            {
              parts: [
                {
                  text: promptText,
                },
              ],
            },
          ],
        }),
      }
    );
    if (!res.ok) {
      throw new HttpsError("unavailable", "AI service unavailable.");
    }
    const json = await res.json();
    return { raw: json };
  }
);
