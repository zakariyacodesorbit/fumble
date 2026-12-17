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
const admin = __importStar(require("firebase-admin"));
const https_1 = require("firebase-functions/v2/https");
const crypto_1 = require("crypto");
const aiImageMemory_1 = require("./aiImageMemory");
const aiPromptValidation_1 = require("./aiPromptValidation");
const db = admin.firestore();
const bucket = () => admin.storage().bucket();
/** Backend-controlled cost (never trust the client). Video is more expensive. */
exports.VIDEO_GENERATION_TOKEN_COST = 20;
/**
 * Animate the locked still.
 * Reference-to-video can attach the cloned voice, but must not resubmit the
 * raw profile photos — Kling flags that as a face swap (model_moderated).
 * If that request is still blocked, fall back to image-to-video of the still.
 */
const FAL_MODEL_ID = "kling/v4/reference-to-video";
const FAL_IMAGE_TO_VIDEO_MODEL_ID = "kling/v4/image-to-video";
/** Portrait clip — matches Base44 Full Fumble AI Video Memory (9:16). */
const VIDEO_DURATION_SECONDS = 8;
const VIDEO_ASPECT_RATIO = "9:16";
/** Kling 4.0 allows much longer prompts; keep a practical cap. */
const FAL_VIDEO_PROMPT_MAX_CHARS = 8000;
/** User-facing copy — never surface provider jargon. */
const MSG_VIDEO_UNAVAILABLE = "We couldn't create this video right now. Please try again in a moment.";
const MSG_VIDEO_CONTENT = "This video was blocked by a content checker. Try a different memory or photo.";
const MSG_VIDEO_PROVIDER_CREDIT = "AI video generation is temporarily unavailable. Please try again later.";
const MSG_VIDEO_FAILED_RETRY = "Video generation failed. Please try again.";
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
function sleep(ms) {
    return new Promise((resolve) => setTimeout(resolve, ms));
}
function mapFalVideoHttpError(status, body) {
    const lower = body.toLowerCase();
    if (status === 401 ||
        status === 403 ||
        lower.includes("exhausted balance") ||
        lower.includes("user is locked")) {
        return new https_1.HttpsError("failed-precondition", MSG_VIDEO_PROVIDER_CREDIT);
    }
    if (lower.includes("content_policy") ||
        lower.includes("content checker") ||
        lower.includes("model_moderated")) {
        return new https_1.HttpsError("failed-precondition", MSG_VIDEO_CONTENT);
    }
    // Other 422 / schema failures — keep copy general for users.
    if (status === 422 ||
        lower.includes("string_too_long") ||
        lower.includes("at most 2500") ||
        lower.includes("safety") ||
        lower.includes("moderation") ||
        lower.includes("rejected")) {
        return new https_1.HttpsError("failed-precondition", MSG_VIDEO_UNAVAILABLE);
    }
    return new https_1.HttpsError("internal", MSG_VIDEO_FAILED_RETRY);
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
 * Kling 4.0 Reference-to-Video prompt (practical char cap with memory).
 *
 * start_image_url is the locked AI image (first-frame continuity).
 * Do not ask the video model to rebuild faces from separate profile photos.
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
        "Generate one 8 second photorealistic 9:16 vertical video that continues the start image as the exact first frame.",
        "Keep the entire shot in a tall phone frame. Do not switch to landscape.",
        `${personA} and ${personB} stay as they already appear in the start image for the whole clip. Do not change their faces, clothing, or who is who.`,
        "Preserve the start image location, background, lighting, and composition. Do not change the location or suddenly reposition anyone.",
        "The memory is the source of truth for action. Animate only what fits the memory and the start frame.",
        "One continuous moment from the start frame. Natural motion: blink, breathe, gestures, and correct hands. Subtle camera only.",
        audioRule,
        "Priority: continuity with the start image, then memory accuracy, then natural motion.",
    ].join(" ");
    const suffix = ` Final: the video continues the start image in 9:16 portrait and tells the memory. ${personA} and ${personB} remain recognizable.`;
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
async function callFalVideoGenerate(params) {
    const voiceId = (params.ownerVoiceId ?? "").trim();
    const queueBase = `https://queue.fal.run/${params.modelId}`;
    const body = {
        prompt: params.prompt,
        start_image_url: params.startImageUrl,
        duration: VIDEO_DURATION_SECONDS,
        resolution: "1080p",
    };
    // image-to-video follows the still and has no voice or aspect fields.
    if (params.modelId === FAL_MODEL_ID) {
        body.aspect_ratio = VIDEO_ASPECT_RATIO;
        if (voiceId)
            body.voice_ids = [voiceId];
    }
    const submitRes = await fetch(queueBase, {
        method: "POST",
        headers: {
            Authorization: `Key ${params.apiKey}`,
            "Content-Type": "application/json",
        },
        body: JSON.stringify(body),
    });
    if (!submitRes.ok) {
        const errBody = await submitRes.text().catch(() => "");
        console.error("Fal.ai video submit error", submitRes.status, errBody.slice(0, 800));
        throw mapFalVideoHttpError(submitRes.status, errBody);
    }
    const submitted = (await submitRes.json());
    const requestId = String(submitted.request_id ?? "").trim();
    if (!requestId) {
        throw new https_1.HttpsError("internal", "Video provider returned no request id.");
    }
    console.info("Fal.ai video submitted", {
        modelId: params.modelId,
        requestId,
    });
    const statusUrl = String(submitted.status_url ?? "").trim() ||
        `${queueBase}/requests/${requestId}/status`;
    const resultUrl = String(submitted.response_url ?? "").trim() ||
        `${queueBase}/requests/${requestId}`;
    // Stay inside the 540s function limit so a slow job can still refund.
    const deadline = Date.now() + 7 * 60 * 1000;
    let delayMs = 2500;
    let completed = false;
    while (Date.now() < deadline) {
        await sleep(delayMs);
        delayMs = Math.min(delayMs + 500, 8000);
        const statusRes = await fetch(`${statusUrl}?logs=0`, {
            method: "GET",
            headers: { Authorization: `Key ${params.apiKey}` },
        });
        if (!statusRes.ok) {
            const body = await statusRes.text().catch(() => "");
            console.error("Fal.ai video status error", statusRes.status, body.slice(0, 500));
            continue;
        }
        const statusJson = (await statusRes.json());
        const status = String(statusJson.status ?? "").toUpperCase();
        if (status === "COMPLETED") {
            completed = true;
            break;
        }
        if (status === "FAILED" || status === "CANCELLED" || status === "ERROR") {
            console.error("Fal.ai video failed", statusJson);
            throw new https_1.HttpsError("internal", MSG_VIDEO_UNAVAILABLE);
        }
    }
    if (!completed) {
        console.error("Fal.ai video timed out", params.modelId, requestId);
        throw new https_1.HttpsError("deadline-exceeded", "Video generation is taking longer than expected. Please try again.");
    }
    const resultRes = await fetch(resultUrl, {
        method: "GET",
        headers: { Authorization: `Key ${params.apiKey}` },
    });
    if (!resultRes.ok) {
        const body = await resultRes.text().catch(() => "");
        console.error("Fal.ai video result error", resultRes.status, body.slice(0, 500));
        throw mapFalVideoHttpError(resultRes.status, body);
    }
    const resultJson = (await resultRes.json());
    const videoUrl = resultJson.video?.url?.trim() ||
        resultJson.data?.video?.url?.trim() ||
        "";
    if (!videoUrl) {
        console.error("Fal.ai video missing url", JSON.stringify(resultJson).slice(0, 500));
        throw new https_1.HttpsError("internal", "Video generation returned no video.");
    }
    return { videoUrl, requestId };
}
async function copyRemoteVideoToStorage(params) {
    const res = await fetch(params.sourceUrl);
    if (!res.ok) {
        throw new https_1.HttpsError("internal", "Could not download generated video.");
    }
    const contentType = res.headers.get("content-type") || "video/mp4";
    const buffer = Buffer.from(await res.arrayBuffer());
    const file = bucket().file(params.storagePath);
    await file.save(buffer, {
        metadata: {
            contentType,
            metadata: {
                purpose: "aiVideoMemory",
            },
        },
        resumable: false,
    });
    const token = (0, crypto_1.randomUUID)();
    await file.setMetadata({
        metadata: {
            firebaseStorageDownloadTokens: token,
            purpose: "aiVideoMemory",
        },
    });
    const encoded = encodeURIComponent(params.storagePath);
    const downloadUrl = `https://firebasestorage.googleapis.com/v0/b/${bucket().name}/o/` +
        `${encoded}?alt=media&token=${token}`;
    return { downloadUrl, contentType };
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
    timeoutSeconds: 540,
    memory: "2GiB",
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
            modelId: FAL_IMAGE_TO_VIDEO_MODEL_ID,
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
    // Image-to-video animates the locked still. Reference-to-video with the
    // cloned voice was accepted by the queue, then ran until the function
    // was killed, so the app only saw a failure.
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
        const modelId = FAL_IMAGE_TO_VIDEO_MODEL_ID;
        const fal = await callFalVideoGenerate({
            apiKey,
            prompt,
            startImageUrl: lockedImageUrl,
            modelId,
            ownerVoiceId: null,
        });
        const storagePath = `users/${uid}/connections/${peerUid}/aiVideos/${generationId}.mp4`;
        const stored = await copyRemoteVideoToStorage({
            sourceUrl: fal.videoUrl,
            storagePath,
        });
        await generationRef.set({
            status: "succeeded",
            modelId,
            videoUrl: stored.downloadUrl,
            storagePath,
            falRequestId: fal.requestId ?? null,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            completedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        // Auto-lock onto both connection docs (same UX as image Generate).
        const locked = await lockSucceededVideoGeneration({
            uid,
            peerUid,
            generationId,
        });
        return {
            generationId,
            status: "succeeded",
            videoUrl: locked.videoUrl,
            storagePath: locked.storagePath,
            locked: true,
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