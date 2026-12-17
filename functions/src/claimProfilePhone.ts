import * as admin from "firebase-admin";
import { onCall, HttpsError } from "firebase-functions/v2/https";

const db = admin.firestore();

function normalizePhone(raw: string): string {
  const digits = String(raw || "").replace(/\D/g, "");
  return digits ? `+${digits}` : "";
}

function claimId(normalized: string): string {
  return normalized.replace(/\D/g, "");
}

/**
 * Reserves a profile phone for one account. An empty phone releases it.
 * WhatsApp is not claimed here.
 */
export const claimProfilePhone = onCall(
  {
    invoker: "public",
    enforceAppCheck: false,
  },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Authentication required.");
    }

    const normalized = normalizePhone(String(request.data?.phone ?? ""));
    const digits = claimId(normalized);
    if (normalized && (digits.length < 7 || digits.length > 15)) {
      throw new HttpsError("invalid-argument", "Enter a valid phone number.");
    }

    const userRef = db.collection("users").doc(uid);

    await db.runTransaction(async (tx) => {
      const userSnap = await tx.get(userRef);
      if (!userSnap.exists) {
        throw new HttpsError("not-found", "Profile not found.");
      }

      const previous = normalizePhone(String(userSnap.data()?.phone ?? ""));
      if (previous === normalized) return;

      const nextClaim = normalized
        ? db.collection("phoneClaims").doc(digits)
        : null;
      const prevClaim = previous
        ? db.collection("phoneClaims").doc(claimId(previous))
        : null;

      const nextSnap = nextClaim ? await tx.get(nextClaim) : null;
      const prevSnap =
        prevClaim && prevClaim.path !== nextClaim?.path
          ? await tx.get(prevClaim)
          : null;
      const taken = normalized
        ? await tx.get(
            db.collection("users").where("phone", "==", normalized).limit(5)
          )
        : null;

      if (nextSnap?.exists && String(nextSnap.data()?.uid || "") !== uid) {
        throw new HttpsError(
          "already-exists",
          "This phone number is already used."
        );
      }
      if (taken?.docs.some((doc) => doc.id !== uid)) {
        throw new HttpsError(
          "already-exists",
          "This phone number is already used."
        );
      }

      if (nextClaim && !nextSnap?.exists) {
        tx.set(nextClaim, {
          uid,
          phone: normalized,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
      if (
        prevClaim &&
        prevSnap?.exists &&
        String(prevSnap.data()?.uid || "") === uid
      ) {
        tx.delete(prevClaim);
      }

      tx.update(userRef, {
        phone: normalized,
        lastActiveAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    });

    return { phone: normalized };
  }
);
