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
exports.getAiVideoGenerationStatus = exports.generateAiVideoMemory = exports.VIDEO_GENERATION_TOKEN_COST = void 0;
exports.lockSucceededVideoGeneration = lockSucceededVideoGeneration;
const admin = __importStar(require("firebase-admin"));
const https_1 = require("firebase-functions/v2/https");
const crypto_1 = require("crypto");
const aiImageMemory_1 = require("./aiImageMemory");
const aiPromptValidation_1 = require("./aiPromptValidation");
const falQueue_1 = require("./falQueue");
const db = admin.firestore();
/** Backend-controlled cost (never trust the client). Video is more expensive. */
exports.VIDEO_GENERATION_TOKEN_COST = 20;
/**
 * The locked still stays 16:9. Kling image-to-video would copy that shape,
 * so this uses reference-to-video, which can output 9:16 from that still.
 */
const FAL_MODEL_ID = falQueue_1.KLING_V4_REFERENCE_TO_VIDEO_MODEL_ID;
const FAL_VIDEO_MODEL_ID = FAL_MODEL_ID;
/** Practical prompt cap for the video model. */
const FAL_VIDEO_PROMPT_MAX_CHARS = 8000;
/** User-facing copy — never surface provider jargon. */
const MSG_VIDEO_FAILED_REFUNDED = "Video generation failed. Tokens were refunded.";
function requireAuth(request) {
    if (!request.auth?.uid) {
        throw new https_1.HttpsError("unauthenticated", "Authentication required.");
    }
    return request.auth.uid;
}
function isHttpUrl(value) {
    if (typeof value !== "string")
        return false;
    const v = value.trim();
    return v.startsWith("https://") || v.startsWith("http://");
}
function formatEncounterMeta(data) {
    const parts = [];
    const place = String(data.fumblePlace ?? "").trim();
    if (place)
        parts.push(`Location: ${place}`);
    const fumbledAt = data.fumbledAt;
    if (fumbledAt && typeof fumbledAt.toDate === "function") {
        const d = fumbledAt.toDate();
        parts.push(`Date: ${d.toLocaleDateString("en-US", {
            year: "numeric",
            month: "long",
            day: "numeric",
        })}`);
        parts.push(`Time: ${d.toLocaleTimeString("en-US", {
            hour: "2-digit",
            minute: "2-digit",
        })}`);
    }
    return parts.join(". ");
}
/**
 * Kling 4.0 reference-to-video prompt.
 *
 * @Image1 is the locked 16:9 still. The request aspect is 9:16.
 * Do not send profile photos. The stored image stays landscape.
 */
function buildVideoPrompt(input) {
    const personA = input.ownerName.trim() || "Person A";
    const personB = input.peerName.trim() || "Person B";
    const meta = input.meta.trim();
    const spoken = (input.spokenLine ?? "").trim();
    const hasDialogue = spoken.length > 0;
    const audioRule = hasDialogue
        ? `Audio: ${personA} speaks using @Voice1, saying exactly: "${spoken}". Keep ambient sound under the dialogue. ${personB} does not speak. Lip-sync ${personA} to the line.`
        : "Audio: ambient sound and soft music. Do not invent dialogue.";
    const prefix = [
        "Generate one 8 second photorealistic 9:16 vertical portrait video.",
        "@Image1 is the landscape memory still. Reframe it into a tall phone frame.",
        "Keep both people fully visible. Do not crop either person out and do not add black bars.",
        "Extend the same place above and below so the shot fills 9:16. Do not switch to landscape.",
        `${personA} and ${personB} stay as they already appear in @Image1 for the whole clip. Do not change their faces, clothing, or who is who.`,
        "Preserve the location, background, and lighting from @Image1. Do not change the location or suddenly reposition anyone.",
        "The memory is the source of truth for action. Animate only what fits the memory and @Image1.",
        "One continuous moment. Natural motion: blink, breathe, gestures, and correct hands. Subtle camera only.",
        audioRule,
        "Priority: a filled 9:16 portrait frame, then continuity with @Image1, then memory accuracy, then natural motion.",
    ].join(" ");
    const suffix = ` Final: a 9:16 portrait video that reframes @Image1 and tells the memory. ${personA} and ${personB} remain recognizable and fully in frame.`;
    const metaPart = meta ? ` Context: ${meta}.` : "";
    const fixedLen = prefix.length + metaPart.length + suffix.length;
    const memoryBudget = Math.max(80, FAL_VIDEO_PROMPT_MAX_CHARS - fixedLen - " Memory: ".length);
    let memory = input.memory.trim();
    if (memory.length > memoryBudget) {
        memory = `${memory.slice(0, Math.max(0, memoryBudget - 1))}…`;
    }
    const memoryPart = memory ? ` Memory: ${memory}` : "";
    const prompt = `${prefix}${memoryPart}${metaPart}${suffix}`;
    return prompt.length <= FAL_VIDEO_PROMPT_MAX_CHARS
        ? prompt
        : prompt.slice(0, FAL_VIDEO_PROMPT_MAX_CHARS);
}
async function assertConnectionAccess(uid, peerUid) {
    const peer = peerUid.trim();
    if (!peer || peer === uid) {
        throw new https_1.HttpsError("invalid-argument", "Invalid peerUid.");
    }
    const snap = await db
        .collection("users")
        .doc(uid)
        .collection("connections")
        .doc(peer)
        .get();
    if (!snap.exists) {
        throw new https_1.HttpsError("permission-denied", "You do not have access to this encounter.");
    }
    return snap.data();
}
async function refundTokens(params) {
    await db.runTransaction(async (tx) => {
        const genSnap = await tx.get(params.generationRef);
        if (!genSnap.exists)
            return;
        const gen = genSnap.data();
        if (gen.refunded === true)
            return;
        if (gen.status === "succeeded" || gen.status === "refunded")
            return;
        const userRef = db.collection("users").doc(params.uid);
        const userSnap = await tx.get(userRef);
        const coins = Number(userSnap.data()?.aiCoins ?? 0);
        tx.update(userRef, {
            aiCoins: coins + params.amount,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        tx.update(params.generationRef, {
            status: "refunded",
            refunded: true,
            refundReason: params.reason,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
    });
}
async function lockSucceededVideoGeneration(params) {
    const { uid, peerUid, generationId } = params;
    await assertConnectionAccess(uid, peerUid);
    const generationRef = db
        .collection("users")
        .doc(uid)
        .collection("connections")
        .doc(peerUid)
        .collection("aiVideoGenerations")
        .doc(generationId);
    const genSnap = await generationRef.get();
    if (!genSnap.exists) {
        throw new https_1.HttpsError("not-found", "Generation not found.");
    }
    const gen = genSnap.data();
    if (gen.ownerUid !== uid || gen.peerUid !== peerUid) {
        throw new https_1.HttpsError("permission-denied", "Not your generation.");
    }
    if (gen.status !== "succeeded") {
        throw new https_1.HttpsError("failed-precondition", "Only a completed generation can be locked.");
    }
    const videoUrl = String(gen.videoUrl ?? "").trim();
    const storagePath = String(gen.storagePath ?? "").trim();
    if (!videoUrl || !storagePath) {
        throw new https_1.HttpsError("failed-precondition", "Generation has no stored video.");
    }
    const now = admin.firestore.FieldValue.serverTimestamp();
    const lockedFields = {
        aiVideoUrl: videoUrl,
        aiVideoStoragePath: storagePath,
        aiVideoGenerationId: generationId,
        aiVideoLockedAt: now,
        updatedAt: now,
    };
    const batch = db.batch();
    batch.set(db.collection("users").doc(uid).collection("connections").doc(peerUid), lockedFields, { merge: true });
    batch.set(db.collection("users").doc(peerUid).collection("connections").doc(uid), lockedFields, { merge: true });
    batch.set(generationRef, {
        locked: true,
        lockedAt: now,
        updatedAt: now,
    }, { merge: true });
    await batch.commit();
    return {
        ok: true,
        generationId,
        videoUrl,
        storagePath,
        locked: true,
    };
}
/**
 * Generate an AI Video Memory for a Fumbled connection.
 * Requires a locked AI Image Memory on the same encounter — never substitutes.
 */
exports.generateAiVideoMemory = (0, https_1.onCall)({
    invoker: "public",
    enforceAppCheck: false,
    secrets: [aiImageMemory_1.falKey],
    // Kling queue jobs commonly take several minutes.
    timeoutSeconds: 120,
    memory: "1GiB",
}, async (request) => {
    const uid = requireAuth(request);
    const peerUid = String(request.data?.peerUid ?? "").trim();
    const mode = String(request.data?.mode ?? "").trim().toLowerCase();
    if (mode === "lock") {
        const generationId = String(request.data?.generationId ?? "").trim();
        if (!generationId) {
            throw new https_1.HttpsError("invalid-argument", "generationId is required.");
        }
        return lockSucceededVideoGeneration({ uid, peerUid, generationId });
    }
    const connection = await assertConnectionAccess(uid, peerUid);
    const memory = (0, aiPromptValidation_1.assertMeaningfulAiPrompt)(connection.note, {
        tooShortMessage: "Record a memory before generating an AI video.",
    });
    const lockedImageUrl = String(connection.aiImageUrl ?? "").trim();
    if (!isHttpUrl(lockedImageUrl)) {
        throw new https_1.HttpsError("failed-precondition", "Lock an AI Image Memory before generating video.");
    }
    const ownerSnap = await db.collection("users").doc(uid).get();
    if (!ownerSnap.exists) {
        throw new https_1.HttpsError("not-found", "User profile missing.");
    }
    const owner = ownerSnap.data();
    const ownerPhoto = owner.photoUrl;
    const peerPhoto = connection.photoUrl;
    if (!isHttpUrl(ownerPhoto) || !isHttpUrl(peerPhoto)) {
        throw new https_1.HttpsError("failed-precondition", "Both people need cloud profile photos before AI video generation.");
    }
    const generationId = (0, crypto_1.randomUUID)();
    const generationRef = db
        .collection("users")
        .doc(uid)
        .collection("connections")
        .doc(peerUid)
        .collection("aiVideoGenerations")
        .doc(generationId);
    await db.runTransaction(async (tx) => {
        const userRef = db.collection("users").doc(uid);
        const userSnap = await tx.get(userRef);
        if (!userSnap.exists) {
            throw new https_1.HttpsError("not-found", "User profile missing.");
        }
        const rawCoins = userSnap.data()?.aiCoins;
        const hasAiCoinsField = rawCoins !== undefined && rawCoins !== null;
        const DEFAULT_AI_COINS = 100;
        const coins = hasAiCoinsField ? Number(rawCoins) : DEFAULT_AI_COINS;
        console.info("generateAiVideoMemory token check", {
            uid,
            peerUid,
            rawAiCoins: rawCoins ?? null,
            parsedCoins: coins,
            cost: exports.VIDEO_GENERATION_TOKEN_COST,
            hasAiCoinsField,
            seededDefault: !hasAiCoinsField,
        });
        if (!Number.isFinite(coins) || coins < exports.VIDEO_GENERATION_TOKEN_COST) {
            throw new https_1.HttpsError("failed-precondition", `Not enough AI coins for video generation. balance=${Number.isFinite(coins) ? coins : 0} cost=${exports.VIDEO_GENERATION_TOKEN_COST}`);
        }
        tx.update(userRef, {
            aiCoins: coins - exports.VIDEO_GENERATION_TOKEN_COST,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        tx.set(generationRef, {
            generationId,
            ownerUid: uid,
            peerUid,
            encounterPath: `users/${uid}/connections/${peerUid}`,
            status: "pending",
            tokenCost: exports.VIDEO_GENERATION_TOKEN_COST,
            modelId: FAL_VIDEO_MODEL_ID,
            memorySnapshot: memory,
            encounterMeta: formatEncounterMeta(connection),
            lockedAiImageUrl: lockedImageUrl,
            ownerPhotoUrl: ownerPhoto,
            peerPhotoUrl: peerPhoto,
            refunded: false,
            locked: false,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
    });
    const apiKey = aiImageMemory_1.falKey.value();
    // The still stays landscape. Reference-to-video outputs 9:16 from it.
    // No profile photos and no voice binding.
    const prompt = buildVideoPrompt({
        memory,
        meta: formatEncounterMeta(connection),
        ownerName: String(owner.name ?? "Person A"),
        peerName: String(connection.name ?? "Person B"),
        spokenLine: null,
    });
    try {
        await generationRef.set({
            status: "running",
            ownerVoiceBound: false,
            spokenLine: null,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        const modelId = FAL_VIDEO_MODEL_ID;
        const storagePath = `users/${uid}/connections/${peerUid}/aiVideos/${generationId}.mp4`;
        // Queue returns immediately. The webhook stores the file.
        // The locked still is sent as @Image1 and is not replaced.
        await (0, falQueue_1.enqueueVideoJob)({
            apiKey,
            modelId,
            input: (0, falQueue_1.klingPortraitFromStillInput)(prompt, lockedImageUrl),
            kind: "meeting",
            ownerUid: uid,
            peerUid,
            generationId,
            generationPath: generationRef.path,
            tokenCost: exports.VIDEO_GENERATION_TOKEN_COST,
            storagePath,
            stillImageUrl: lockedImageUrl,
        });
        return {
            generationId,
            status: "running",
            videoUrl: null,
            storagePath,
            locked: false,
            tokenCost: exports.VIDEO_GENERATION_TOKEN_COST,
            modelId,
        };
    }
    catch (error) {
        console.error("generateAiVideoMemory failed", error);
        await refundTokens({
            uid,
            amount: exports.VIDEO_GENERATION_TOKEN_COST,
            generationRef,
            reason: "generation_failed",
        });
        if (error instanceof https_1.HttpsError)
            throw error;
        throw new https_1.HttpsError("internal", MSG_VIDEO_FAILED_REFUNDED);
    }
});
exports.getAiVideoGenerationStatus = (0, https_1.onCall)({
    invoker: "public",
    enforceAppCheck: false,
}, async (request) => {
    const uid = requireAuth(request);
    const peerUid = String(request.data?.peerUid ?? "").trim();
    const generationId = String(request.data?.generationId ?? "").trim();
    if (!generationId) {
        throw new https_1.HttpsError("invalid-argument", "generationId is required.");
    }
    await assertConnectionAccess(uid, peerUid);
    const snap = await db
        .collection("users")
        .doc(uid)
        .collection("connections")
        .doc(peerUid)
        .collection("aiVideoGenerations")
        .doc(generationId)
        .get();
    if (!snap.exists) {
        throw new https_1.HttpsError("not-found", "Generation not found.");
    }
    const data = snap.data();
    if (data.ownerUid !== uid) {
        throw new https_1.HttpsError("permission-denied", "Not your generation.");
    }
    return {
        generationId,
        status: data.status,
        videoUrl: data.videoUrl ?? null,
        locked: data.locked === true,
        tokenCost: data.tokenCost ?? exports.VIDEO_GENERATION_TOKEN_COST,
        modelId: data.modelId ?? FAL_MODEL_ID,
        errorMessage: data.errorMessage ?? null,
    };
});
//# sourceMappingURL=aiVideoMemory.js.map