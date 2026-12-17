"use strict";
var __createBinding = (this && this.__createBinding) || (Object.create ? (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    var desc = Object.getOwnPropertyDescriptor(m, k);
    if (!desc || ("get" in desc ? !m.__esModule : desc.writable || desc.configurable)) {
      desc = { enumerable: true, get: function() { return m[k]; } };
    }
    Object.defineProperty(o, k2, desc);
}) : (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    o[k2] = m[k];
}));
var __setModuleDefault = (this && this.__setModuleDefault) || (Object.create ? (function(o, v) {
    Object.defineProperty(o, "default", { enumerable: true, value: v });
}) : function(o, v) {
    o["default"] = v;
});
var __importStar = (this && this.__importStar) || (function () {
    var ownKeys = function(o) {
        ownKeys = Object.getOwnPropertyNames || function (o) {
            var ar = [];
            for (var k in o) if (Object.prototype.hasOwnProperty.call(o, k)) ar[ar.length] = k;
            return ar;
        };
        return ownKeys(o);
    };
    return function (mod) {
        if (mod && mod.__esModule) return mod;
        var result = {};
        if (mod != null) for (var k = ownKeys(mod), i = 0; i < k.length; i++) if (k[i] !== "default") __createBinding(result, mod, k[i]);
        __setModuleDefault(result, mod);
        return result;
    };
})();
Object.defineProperty(exports, "__esModule", { value: true });
exports.reportUser = exports.acceptHalfFumble = exports.rotateFumbleCode = exports.completeFumble = exports.resolveFumble = exports.claimProfilePhone = exports.validateWait2Story = exports.falVideoWebhook = exports.validateFumbleMemory = exports.cloneVoiceTemplate = exports.seedCatalogPresets = exports.generatePlaygroundAiVideo = exports.generateWait2PresetAiVideo = exports.generateWait2AiVideo = exports.generateWait2AiImage = exports.generateMakeMyPictureAi = exports.generateHalfFumbleAiImageMemory = exports.getAiVideoGenerationStatus = exports.generateAiVideoMemory = exports.getAiImageGenerationStatus = exports.lockAiImageMemory = exports.generateAiImageMemory = void 0;
const admin = __importStar(require("firebase-admin"));
const https_1 = require("firebase-functions/v2/https");
const v2_1 = require("firebase-functions/v2");
const crypto_1 = require("crypto");
admin.initializeApp();
(0, v2_1.setGlobalOptions)({ region: "us-central1" });
var aiImageMemory_1 = require("./aiImageMemory");
Object.defineProperty(exports, "generateAiImageMemory", { enumerable: true, get: function () { return aiImageMemory_1.generateAiImageMemory; } });
Object.defineProperty(exports, "lockAiImageMemory", { enumerable: true, get: function () { return aiImageMemory_1.lockAiImageMemory; } });
Object.defineProperty(exports, "getAiImageGenerationStatus", { enumerable: true, get: function () { return aiImageMemory_1.getAiImageGenerationStatus; } });
var aiVideoMemory_1 = require("./aiVideoMemory");
Object.defineProperty(exports, "generateAiVideoMemory", { enumerable: true, get: function () { return aiVideoMemory_1.generateAiVideoMemory; } });
Object.defineProperty(exports, "getAiVideoGenerationStatus", { enumerable: true, get: function () { return aiVideoMemory_1.getAiVideoGenerationStatus; } });
var aiHalfFumbleImageMemory_1 = require("./aiHalfFumbleImageMemory");
Object.defineProperty(exports, "generateHalfFumbleAiImageMemory", { enumerable: true, get: function () { return aiHalfFumbleImageMemory_1.generateHalfFumbleAiImageMemory; } });
var aiMakeMyPicture_1 = require("./aiMakeMyPicture");
Object.defineProperty(exports, "generateMakeMyPictureAi", { enumerable: true, get: function () { return aiMakeMyPicture_1.generateMakeMyPictureAi; } });
var aiWait2Image_1 = require("./aiWait2Image");
Object.defineProperty(exports, "generateWait2AiImage", { enumerable: true, get: function () { return aiWait2Image_1.generateWait2AiImage; } });
var aiWait2Video_1 = require("./aiWait2Video");
Object.defineProperty(exports, "generateWait2AiVideo", { enumerable: true, get: function () { return aiWait2Video_1.generateWait2AiVideo; } });
Object.defineProperty(exports, "generateWait2PresetAiVideo", { enumerable: true, get: function () { return aiWait2Video_1.generateWait2PresetAiVideo; } });
var aiPlaygroundVideo_1 = require("./aiPlaygroundVideo");
Object.defineProperty(exports, "generatePlaygroundAiVideo", { enumerable: true, get: function () { return aiPlaygroundVideo_1.generatePlaygroundAiVideo; } });
var seedCatalogPresets_1 = require("./seedCatalogPresets");
Object.defineProperty(exports, "seedCatalogPresets", { enumerable: true, get: function () { return seedCatalogPresets_1.seedCatalogPresets; } });
var aiVoiceClone_1 = require("./aiVoiceClone");
Object.defineProperty(exports, "cloneVoiceTemplate", { enumerable: true, get: function () { return aiVoiceClone_1.cloneVoiceTemplate; } });
var validateFumbleMemory_1 = require("./validateFumbleMemory");
Object.defineProperty(exports, "validateFumbleMemory", { enumerable: true, get: function () { return validateFumbleMemory_1.validateFumbleMemory; } });
var falVideoWebhook_1 = require("./falVideoWebhook");
Object.defineProperty(exports, "falVideoWebhook", { enumerable: true, get: function () { return falVideoWebhook_1.falVideoWebhook; } });
var validateWait2Story_1 = require("./validateWait2Story");
Object.defineProperty(exports, "validateWait2Story", { enumerable: true, get: function () { return validateWait2Story_1.validateWait2Story; } });
var claimProfilePhone_1 = require("./claimProfilePhone");
Object.defineProperty(exports, "claimProfilePhone", { enumerable: true, get: function () { return claimProfilePhone_1.claimProfilePhone; } });
const db = admin.firestore();
function requireAuth(request) {
    if (!request.auth?.uid) {
        throw new https_1.HttpsError("unauthenticated", "Authentication required.");
    }
    return request.auth.uid;
}
function normalizeMatchPhone(raw) {
    const digits = raw.replace(/\D/g, "");
    return digits ? `+${digits}` : "";
}
function newfumbleCode() {
    return (0, crypto_1.randomBytes)(6).toString("hex").toUpperCase();
}
async function isBlockedEitherWay(uidA, uidB) {
    if (!uidA || !uidB || uidA === uidB)
        return false;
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
exports.resolveFumble = (0, https_1.onCall)({
    invoker: "public",
    // TODO(security): re-enable App Check before production.
    enforceAppCheck: false,
}, async (request) => {
    const scannerUid = requireAuth(request);
    const fumbleCode = String(request.data?.fumbleCode ?? "")
        .trim()
        .toUpperCase();
    if (!/^[A-Z0-9]{8,32}$/.test(fumbleCode)) {
        throw new https_1.HttpsError("invalid-argument", "Invalid fumble code.");
    }
    const usersSnap = await db
        .collection("users")
        .where("fumbleCode", "==", fumbleCode)
        .limit(1)
        .get();
    if (usersSnap.empty) {
        throw new https_1.HttpsError("not-found", "fumble code not found.");
    }
    const ownerDoc = usersSnap.docs[0];
    const ownerUid = ownerDoc.id;
    const owner = ownerDoc.data();
    if (ownerUid === scannerUid) {
        throw new https_1.HttpsError("failed-precondition", "You can't fumble yourself.");
    }
    if (await isBlockedEitherWay(scannerUid, ownerUid)) {
        throw new https_1.HttpsError("permission-denied", "Unable to connect. Please try again later.");
    }
    // Idempotent duplicate check (either direction).
    const existing = await db
        .collection("users")
        .doc(scannerUid)
        .collection("connections")
        .doc(ownerUid)
        .get();
    if (existing.exists) {
        throw new https_1.HttpsError("already-exists", "You're already connected.");
    }
    const sessionRef = db.collection("sessions").doc();
    const now = admin.firestore.Timestamp.now();
    const expiresAt = admin.firestore.Timestamp.fromMillis(now.toMillis() + 10 * 60 * 1000);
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
});
/**
 * Atomically create both connection cards for a validated session.
 */
exports.completeFumble = (0, https_1.onCall)({
    invoker: "public",
    // TODO(security): re-enable App Check before production.
    enforceAppCheck: false,
}, async (request) => {
    const scannerUid = requireAuth(request);
    const sessionId = String(request.data?.sessionId ?? "").trim();
    if (!sessionId) {
        throw new https_1.HttpsError("invalid-argument", "sessionId is required.");
    }
    const sessionRef = db.collection("sessions").doc(sessionId);
    await db.runTransaction(async (tx) => {
        const sessionSnap = await tx.get(sessionRef);
        if (!sessionSnap.exists) {
            throw new https_1.HttpsError("not-found", "Session not found.");
        }
        const session = sessionSnap.data();
        if (session.scannerUid !== scannerUid) {
            throw new https_1.HttpsError("permission-denied", "Not your session.");
        }
        if (session.status === "completed") {
            return; // idempotent
        }
        if (session.status !== "pending") {
            throw new https_1.HttpsError("failed-precondition", "Session is not pending.");
        }
        const expiresAt = session.expiresAt;
        if (expiresAt.toMillis() < Date.now()) {
            tx.update(sessionRef, { status: "expired" });
            throw new https_1.HttpsError("failed-precondition", "Session expired.");
        }
        const ownerUid = String(session.ownerUid);
        const scannerUserRef = db.collection("users").doc(scannerUid);
        const ownerUserRef = db.collection("users").doc(ownerUid);
        const scannerBlockRef = scannerUserRef.collection("blocks").doc(ownerUid);
        const ownerBlockRef = ownerUserRef.collection("blocks").doc(scannerUid);
        const [scannerSnap, ownerSnap, scannerBlock, ownerBlock] = await Promise.all([
            tx.get(scannerUserRef),
            tx.get(ownerUserRef),
            tx.get(scannerBlockRef),
            tx.get(ownerBlockRef),
        ]);
        if (scannerBlock.exists || ownerBlock.exists) {
            throw new https_1.HttpsError("permission-denied", "Unable to connect. Please try again later.");
        }
        if (!scannerSnap.exists || !ownerSnap.exists) {
            throw new https_1.HttpsError("not-found", "User profile missing.");
        }
        const scanner = scannerSnap.data();
        const owner = ownerSnap.data();
        const fumbledAt = admin.firestore.FieldValue.serverTimestamp();
        const scannerConnectionRef = scannerUserRef
            .collection("connections")
            .doc(ownerUid);
        const ownerConnectionRef = ownerUserRef
            .collection("connections")
            .doc(scannerUid);
        tx.set(scannerConnectionRef, {
            peerUid: ownerUid,
            name: String(owner.name ?? ""),
            email: String(owner.email ?? ""),
            photoUrl: owner.photoUrl ?? null,
            fumbledAt,
        }, { merge: true });
        tx.set(ownerConnectionRef, {
            peerUid: scannerUid,
            name: String(scanner.name ?? ""),
            email: String(scanner.email ?? ""),
            photoUrl: scanner.photoUrl ?? null,
            fumbledAt,
        }, { merge: true });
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
        const token = ownerDoc.data()?.fcmToken;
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
    }
    catch (e) {
        console.warn("FCM notify failed", e);
    }
    return { ok: true };
});
/**
 * Rotate the caller's fumble identity code.
 */
exports.rotateFumbleCode = (0, https_1.onCall)({
    invoker: "public",
    // TODO(security): re-enable App Check before production.
    enforceAppCheck: false,
}, async (request) => {
    const uid = requireAuth(request);
    const code = newfumbleCode();
    await db.collection("users").doc(uid).update({
        fumbleCode: code,
        lastActiveAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    return { fumbleCode: code };
});
/**
 * Server-authoritative Half Fumble acceptance (preferred when Blaze + Functions are enabled).
 * Client currently performs an equivalent batch with Firestore rules; keep this for production hardening.
 */
exports.acceptHalfFumble = (0, https_1.onCall)({
    invoker: "public",
    // TODO(security): re-enable App Check before production.
    enforceAppCheck: false,
}, async (request) => {
    const uid = requireAuth(request);
    const invitationId = String(request.data?.invitationId ?? "").trim();
    const rawToken = String(request.data?.token ?? "").trim();
    if (!invitationId || !rawToken) {
        throw new https_1.HttpsError("invalid-argument", "Missing invitation credentials.");
    }
    const user = await admin.auth().getUser(uid);
    if (!user.emailVerified || !user.email) {
        throw new https_1.HttpsError("failed-precondition", "Verify your email before accepting.");
    }
    const inviteRef = db.collection("invitations").doc(invitationId);
    const inviteSnap = await inviteRef.get();
    if (!inviteSnap.exists) {
        throw new https_1.HttpsError("not-found", "Invitation not found.");
    }
    const invite = inviteSnap.data();
    const tokenHash = require("crypto")
        .createHash("sha256")
        .update(rawToken, "utf8")
        .digest("hex");
    if (tokenHash !== invite.tokenHash) {
        throw new https_1.HttpsError("permission-denied", "Invalid invitation token.");
    }
    const normalized = String(user.email).trim().toLowerCase();
    const profileSnap = await db.collection("users").doc(uid).get();
    const profilePhone = normalizeMatchPhone(String(profileSnap.data()?.phone ?? ""));
    const invitedEmail = String(invite.normalizedEmail || "")
        .trim()
        .toLowerCase();
    const invitedPhone = normalizeMatchPhone(String(invite.normalizedPhone || ""));
    const emailHit = invitedEmail.length > 0 && normalized === invitedEmail;
    const phoneHit = invitedPhone.length > 0 &&
        profilePhone.length > 0 &&
        profilePhone === invitedPhone;
    if (!emailHit && !phoneHit) {
        throw new https_1.HttpsError("failed-precondition", "Sign in with the invited email, or add the invited phone number.");
    }
    const status = String(invite.status || "");
    if (status === "fumbled") {
        return { ok: true, alreadyConnected: true };
    }
    if (status === "revoked" || status === "declined" || status === "expired") {
        throw new https_1.HttpsError("failed-precondition", "Invitation unavailable.");
    }
    const inviterUid = String(invite.inviterUserId);
    if (inviterUid === uid) {
        throw new https_1.HttpsError("failed-precondition", "You can't accept your own invite.");
    }
    if (await isBlockedEitherWay(uid, inviterUid)) {
        throw new https_1.HttpsError("permission-denied", "Unable to connect with this user.");
    }
    // Defer full dual-write to the Flutter client rules path for now;
    // this callable validates token + email and marks pendingAcceptance.
    await inviteRef.set({ status: "pendingAcceptance" }, { merge: true });
    return { ok: true, validated: true };
});
/**
 * Trusted report intake for App Store Guideline 1.2.
 * Writes user_reports + optional moderation_actions breadcrumb.
 */
exports.reportUser = (0, https_1.onCall)({
    invoker: "public",
    enforceAppCheck: false,
}, async (request) => {
    const reporterUid = requireAuth(request);
    const reportedUid = String(request.data?.reportedUid ?? "").trim();
    const reason = String(request.data?.reason ?? "").trim();
    const description = String(request.data?.description ?? "").trim();
    const contentRef = request.data?.contentRef;
    if (!reportedUid || reportedUid === reporterUid) {
        throw new https_1.HttpsError("invalid-argument", "Invalid reported user.");
    }
    if (!REPORT_REASONS.has(reason)) {
        throw new https_1.HttpsError("invalid-argument", "Invalid report reason.");
    }
    if (description.length > 500) {
        throw new https_1.HttpsError("invalid-argument", "Description too long.");
    }
    const since = admin.firestore.Timestamp.fromMillis(Date.now() - 24 * 60 * 60 * 1000);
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
        throw new https_1.HttpsError("already-exists", "You already submitted a similar report.");
    }
    const reportRef = db.collection("user_reports").doc();
    const now = admin.firestore.FieldValue.serverTimestamp();
    const reportData = {
        reporterUid,
        reportedUid,
        reason,
        status: "pending",
        createdAt: now,
        updatedAt: now,
    };
    if (description)
        reportData.description = description;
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
});
//# sourceMappingURL=index.js.map