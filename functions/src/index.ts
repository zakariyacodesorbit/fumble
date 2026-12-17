import * as admin from "firebase-admin";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { setGlobalOptions } from "firebase-functions/v2";
import { randomBytes } from "crypto";

admin.initializeApp();
setGlobalOptions({ region: "us-central1" });

export {
  generateAiImageMemory,
  lockAiImageMemory,
  getAiImageGenerationStatus,
} from "./aiImageMemory";

export {
  generateAiVideoMemory,
  getAiVideoGenerationStatus,
} from "./aiVideoMemory";

export { generateHalfFumbleAiImageMemory } from "./aiHalfFumbleImageMemory";
export { generateMakeMyPictureAi } from "./aiMakeMyPicture";

export { generateWait2AiImage } from "./aiWait2Image";
export {
  generateWait2AiVideo,
  generateWait2PresetAiVideo,
} from "./aiWait2Video";
export { generatePlaygroundAiVideo } from "./aiPlaygroundVideo";
export { seedCatalogPresets } from "./seedCatalogPresets";
export { cloneVoiceTemplate } from "./aiVoiceClone";
export { validateFumbleMemory } from "./validateFumbleMemory";
export { falVideoWebhook } from "./falVideoWebhook";
export { validateWait2Story } from "./validateWait2Story";
export { claimProfilePhone } from "./claimProfilePhone";

const db = admin.firestore();

function requireAuth(request: { auth?: { uid: string } }): string {
  if (!request.auth?.uid) {
    throw new HttpsError("unauthenticated", "Authentication required.");
  }
  return request.auth.uid;
}

function normalizeMatchPhone(raw: string): string {
  const digits = raw.replace(/\D/g, "");
  return digits ? `+${digits}` : "";
}

function newfumbleCode(): string {
  return randomBytes(6).toString("hex").toUpperCase();
}

async function isBlockedEitherWay(uidA: string, uidB: string): Promise<boolean> {
  if (!uidA || !uidB || uidA === uidB) return false;
  const [a, b] = await Promise.all([
    db.collection("users").doc(uidA).collection("blocks").doc(uidB).get(),
    db.collection("users").doc(uidB).collection("blocks").doc(uidA).get(),
  ]);
  return a.exists || b.exists;
}

const REPORT_REASONS = new Set([
  "inappropriate_profile",
  "harassment",
  "fake_identity",
  "spam",
  "inappropriate_content",
  "other",
]);

/**
 * Validate a fumble code and open a short-lived exchange session.
 * Returns only minimal preview fields.
 */
export const resolveFumble = onCall(
  {
    invoker: "public",
    // TODO(security): re-enable App Check before production.
    enforceAppCheck: false,
  },
  async (request) => {
    const scannerUid = requireAuth(request);
    const fumbleCode = String(request.data?.fumbleCode ?? "")
      .trim()
      .toUpperCase();

    if (!/^[A-Z0-9]{8,32}$/.test(fumbleCode)) {
      throw new HttpsError("invalid-argument", "Invalid fumble code.");
    }

    const usersSnap = await db
      .collection("users")
      .where("fumbleCode", "==", fumbleCode)
      .limit(1)
      .get();

    if (usersSnap.empty) {
      throw new HttpsError("not-found", "fumble code not found.");
    }

    const ownerDoc = usersSnap.docs[0];
    const ownerUid = ownerDoc.id;
    const owner = ownerDoc.data();

    if (ownerUid === scannerUid) {
      throw new HttpsError("failed-precondition", "You can't fumble yourself.");
    }

    if (await isBlockedEitherWay(scannerUid, ownerUid)) {
      throw new HttpsError(
        "permission-denied",
        "Unable to connect. Please try again later."
      );
    }

    // Idempotent duplicate check (either direction).
    const existing = await db
      .collection("users")
      .doc(scannerUid)
      .collection("connections")
      .doc(ownerUid)
      .get();
    if (existing.exists) {
      throw new HttpsError("already-exists", "You're already connected.");
    }

    const sessionRef = db.collection("sessions").doc();
    const now = admin.firestore.Timestamp.now();
    const expiresAt = admin.firestore.Timestamp.fromMillis(
      now.toMillis() + 10 * 60 * 1000
    );

    await sessionRef.set({
      scannerUid,
      ownerUid,
      status: "pending",
      createdAt: now,
      expiresAt,
    });

    return {
      sessionId: sessionRef.id,
      peerUid: ownerUid,
      name: String(owner.name ?? ""),
      email: String(owner.email ?? ""),
      photoUrl: owner.photoUrl ?? null,
    };
  }
);

/**
 * Atomically create both connection cards for a validated session.
 */
export const completeFumble = onCall(
  {
    invoker: "public",
    // TODO(security): re-enable App Check before production.
    enforceAppCheck: false,
  },
  async (request) => {
    const scannerUid = requireAuth(request);
    const sessionId = String(request.data?.sessionId ?? "").trim();
    if (!sessionId) {
      throw new HttpsError("invalid-argument", "sessionId is required.");
    }

    const sessionRef = db.collection("sessions").doc(sessionId);

    await db.runTransaction(async (tx) => {
      const sessionSnap = await tx.get(sessionRef);
      if (!sessionSnap.exists) {
        throw new HttpsError("not-found", "Session not found.");
      }
      const session = sessionSnap.data()!;
      if (session.scannerUid !== scannerUid) {
        throw new HttpsError("permission-denied", "Not your session.");
      }
      if (session.status === "completed") {
        return; // idempotent
      }
      if (session.status !== "pending") {
        throw new HttpsError("failed-precondition", "Session is not pending.");
      }
      const expiresAt = session.expiresAt as admin.firestore.Timestamp;
      if (expiresAt.toMillis() < Date.now()) {
        tx.update(sessionRef, { status: "expired" });
        throw new HttpsError("failed-precondition", "Session expired.");
      }

      const ownerUid = String(session.ownerUid);
      const scannerUserRef = db.collection("users").doc(scannerUid);
      const ownerUserRef = db.collection("users").doc(ownerUid);
      const scannerBlockRef = scannerUserRef.collection("blocks").doc(ownerUid);
      const ownerBlockRef = ownerUserRef.collection("blocks").doc(scannerUid);

      const [scannerSnap, ownerSnap, scannerBlock, ownerBlock] =
        await Promise.all([
          tx.get(scannerUserRef),
          tx.get(ownerUserRef),
          tx.get(scannerBlockRef),
          tx.get(ownerBlockRef),
        ]);

      if (scannerBlock.exists || ownerBlock.exists) {
        throw new HttpsError(
          "permission-denied",
          "Unable to connect. Please try again later."
        );
      }

      if (!scannerSnap.exists || !ownerSnap.exists) {
        throw new HttpsError("not-found", "User profile missing.");
      }

      const scanner = scannerSnap.data()!;
      const owner = ownerSnap.data()!;
      const fumbledAt = admin.firestore.FieldValue.serverTimestamp();

      const scannerConnectionRef = scannerUserRef
        .collection("connections")
        .doc(ownerUid);
      const ownerConnectionRef = ownerUserRef
        .collection("connections")
        .doc(scannerUid);

      tx.set(
        scannerConnectionRef,
        {
          peerUid: ownerUid,
          name: String(owner.name ?? ""),
          email: String(owner.email ?? ""),
          photoUrl: owner.photoUrl ?? null,
          fumbledAt,
        },
        { merge: true }
      );

      tx.set(
        ownerConnectionRef,
        {
          peerUid: scannerUid,
          name: String(scanner.name ?? ""),
          email: String(scanner.email ?? ""),
          photoUrl: scanner.photoUrl ?? null,
          fumbledAt,
        },
        { merge: true }
      );

      tx.update(sessionRef, {
        status: "completed",
        completedAt: fumbledAt,
      });
    });

    // Best-effort push to the owner.
    try {
      const sessionSnap = await sessionRef.get();
      const ownerUid = String(sessionSnap.data()?.ownerUid ?? "");
      const ownerDoc = await db.collection("users").doc(ownerUid).get();
      const token = ownerDoc.data()?.fcmToken as string | undefined;
      const scannerDoc = await db.collection("users").doc(scannerUid).get();
      const scannerName = String(scannerDoc.data()?.name ?? "Someone");
      if (token) {
        await admin.messaging().send({
          token,
          notification: {
            title: "New fumble",
            body: `${scannerName} fumbled you.`,
          },
          data: {
            type: "fumble_completed",
            peerUid: scannerUid,
          },
        });
      }
    } catch (e) {
      console.warn("FCM notify failed", e);
    }

    return { ok: true };
  }
);

/**
 * Rotate the caller's fumble identity code.
 */
export const rotateFumbleCode = onCall(
  {
    invoker: "public",
    // TODO(security): re-enable App Check before production.
    enforceAppCheck: false,
  },
  async (request) => {
    const uid = requireAuth(request);
    const code = newfumbleCode();
    await db.collection("users").doc(uid).update({
      fumbleCode: code,
      lastActiveAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    return { fumbleCode: code };
  }
);

/**
 * Server-authoritative Half Fumble acceptance (preferred when Blaze + Functions are enabled).
 * Client currently performs an equivalent batch with Firestore rules; keep this for production hardening.
 */
export const acceptHalfFumble = onCall(
  {
    invoker: "public",
    // TODO(security): re-enable App Check before production.
    enforceAppCheck: false,
  },
  async (request) => {
    const uid = requireAuth(request);
    const invitationId = String(request.data?.invitationId ?? "").trim();
    const rawToken = String(request.data?.token ?? "").trim();
    if (!invitationId || !rawToken) {
      throw new HttpsError("invalid-argument", "Missing invitation credentials.");
    }

    const user = await admin.auth().getUser(uid);
    if (!user.emailVerified || !user.email) {
      throw new HttpsError(
        "failed-precondition",
        "Verify your email before accepting."
      );
    }

    const inviteRef = db.collection("invitations").doc(invitationId);
    const inviteSnap = await inviteRef.get();
    if (!inviteSnap.exists) {
      throw new HttpsError("not-found", "Invitation not found.");
    }
    const invite = inviteSnap.data()!;
    const tokenHash = require("crypto")
      .createHash("sha256")
      .update(rawToken, "utf8")
      .digest("hex");
    if (tokenHash !== invite.tokenHash) {
      throw new HttpsError("permission-denied", "Invalid invitation token.");
    }

    const normalized = String(user.email).trim().toLowerCase();
    const profileSnap = await db.collection("users").doc(uid).get();
    const profilePhone = normalizeMatchPhone(
      String(profileSnap.data()?.phone ?? "")
    );
    const invitedEmail = String(invite.normalizedEmail || "")
      .trim()
      .toLowerCase();
    const invitedPhone = normalizeMatchPhone(
      String(invite.normalizedPhone || "")
    );
    const emailHit = invitedEmail.length > 0 && normalized === invitedEmail;
    const phoneHit =
      invitedPhone.length > 0 &&
      profilePhone.length > 0 &&
      profilePhone === invitedPhone;
    if (!emailHit && !phoneHit) {
      throw new HttpsError(
        "failed-precondition",
        "Sign in with the invited email, or add the invited phone number."
      );
    }

    const status = String(invite.status || "");
    if (status === "fumbled") {
      return { ok: true, alreadyConnected: true };
    }
    if (status === "revoked" || status === "declined" || status === "expired") {
      throw new HttpsError("failed-precondition", "Invitation unavailable.");
    }

    const inviterUid = String(invite.inviterUserId);
    if (inviterUid === uid) {
      throw new HttpsError("failed-precondition", "You can't accept your own invite.");
    }

    if (await isBlockedEitherWay(uid, inviterUid)) {
      throw new HttpsError(
        "permission-denied",
        "Unable to connect with this user."
      );
    }

    // Defer full dual-write to the Flutter client rules path for now;
    // this callable validates token + email and marks pendingAcceptance.
    await inviteRef.set(
      { status: "pendingAcceptance" },
      { merge: true }
    );
    return { ok: true, validated: true };
  }
);

/**
 * Trusted report intake for App Store Guideline 1.2.
 * Writes user_reports + optional moderation_actions breadcrumb.
 */
export const reportUser = onCall(
  {
    invoker: "public",
    enforceAppCheck: false,
  },
  async (request) => {
    const reporterUid = requireAuth(request);
    const reportedUid = String(request.data?.reportedUid ?? "").trim();
    const reason = String(request.data?.reason ?? "").trim();
    const description = String(request.data?.description ?? "").trim();
    const contentRef = request.data?.contentRef;

    if (!reportedUid || reportedUid === reporterUid) {
      throw new HttpsError("invalid-argument", "Invalid reported user.");
    }
    if (!REPORT_REASONS.has(reason)) {
      throw new HttpsError("invalid-argument", "Invalid report reason.");
    }
    if (description.length > 500) {
      throw new HttpsError("invalid-argument", "Description too long.");
    }

    const since = admin.firestore.Timestamp.fromMillis(
      Date.now() - 24 * 60 * 60 * 1000
    );
    const dup = await db
      .collection("user_reports")
      .where("reporterUid", "==", reporterUid)
      .where("reportedUid", "==", reportedUid)
      .where("reason", "==", reason)
      .where("status", "==", "pending")
      .where("createdAt", ">", since)
      .limit(1)
      .get();
    if (!dup.empty) {
      throw new HttpsError(
        "already-exists",
        "You already submitted a similar report."
      );
    }

    const reportRef = db.collection("user_reports").doc();
    const now = admin.firestore.FieldValue.serverTimestamp();
    const reportData: Record<string, unknown> = {
      reporterUid,
      reportedUid,
      reason,
      status: "pending",
      createdAt: now,
      updatedAt: now,
    };
    if (description) reportData.description = description;
    if (contentRef && typeof contentRef === "object") {
      reportData.contentRef = contentRef;
    }

    const batch = db.batch();
    batch.set(reportRef, reportData);
    batch.set(db.collection("moderation_actions").doc(), {
      type: "report_received",
      reportId: reportRef.id,
      actorUid: reporterUid,
      targetUid: reportedUid,
      reason,
      createdAt: now,
    });
    await batch.commit();

    return { ok: true, reportId: reportRef.id };
  }
);
