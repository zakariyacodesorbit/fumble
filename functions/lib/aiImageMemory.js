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
exports.getAiImageGenerationStatus = exports.lockAiImageMemory = exports.generateAiImageMemory = exports.IMAGE_GENERATION_TOKEN_COST = exports.falKey = void 0;
const admin = __importStar(require("firebase-admin"));
const https_1 = require("firebase-functions/v2/https");
const params_1 = require("firebase-functions/params");
const crypto_1 = require("crypto");
const aiPromptValidation_1 = require("./aiPromptValidation");
const db = admin.firestore();
const bucket = () => admin.storage().bucket();
/** Fal.ai API key — configured via: firebase functions:secrets:set FAL_KEY */
exports.falKey = (0, params_1.defineSecret)("FAL_KEY");
/** Backend-controlled cost (never trust the client). */
exports.IMAGE_GENERATION_TOKEN_COST = 10;
/** Google Nano Banana 2.1 edit — reference photos plus a written instruction. */
const FAL_MODEL_ID = "google/nano-banana-2.1/edit";
const FAL_ENDPOINT = `https://fal.run/${FAL_MODEL_ID}`;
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
 * Dual-identity shared-memory photograph.
 * Image 1 / Image 2 are passed separately as image_urls (order unchanged).
 *
 * Priority: identity → memory reconstruction → interaction → environment →
 * photorealism → optional creative hint (never overrides identity or memory).
 */
function buildImagePrompt(input) {
    const memory = input.memory.trim();
    const meta = input.meta.trim();
    const hint = (input.extraHint ?? "").trim();
    const personA = input.ownerName.trim() || "Person A";
    const personB = input.peerName.trim() || "Person B";
    return [
        // Goal
        "Create one single photorealistic photograph that reconstructs a real shared memory of two people together — not a generic AI portrait of two strangers meeting.",
        "The result must feel like a genuine photograph of their actual moment: both people look like they were photographed together in the same place at the same time.",
        // Priority
        "Priority order (never reverse): (1) preserve both identities exactly, (2) reconstruct the actual event from the encounter memory, (3) show the correct physical interaction and body language from that memory, (4) recreate the appropriate environment, (5) produce a natural photorealistic photograph, (6) apply optional creative direction only when compatible with all of the above.",
        "Identity accuracy and memory accuracy matter more than cinematic creativity.",
        // Identity — Image 1 / Image 2
        `Image 1 is the identity reference ONLY for ${personA}. Never borrow facial features from Image 2 for ${personA}.`,
        `Image 2 is the identity reference ONLY for ${personB}. Never borrow facial features from Image 1 for ${personB}.`,
        `Both ${personA} and ${personB} must appear clearly in frame, with faces fully visible and equally recognizable.`,
        "CRITICAL identity lock for BOTH people — preserve from each reference photo: face shape, facial proportions, eyes, eyebrows, nose, lips, ears, skin tone, age, hairline, hairstyle, hair color, and facial hair EXACTLY.",
        "If a reference person is clean-shaven, they MUST stay clean-shaven — do not add a beard, stubble, goatee, or mustache.",
        "If a reference person has facial hair, keep that exact facial hair; do not remove, trim, or restyle it.",
        "Do not blend, swap, or merge identities. Do not create hybrid faces. Do not replace either person with a similar-looking stranger or celebrity lookalike.",
        "Do not beautify, smooth, or modify facial features. Give Image 1 and Image 2 equal identity importance — never favor one person.",
        "Clothing may change to suit the reconstructed occasion and environment, but facial identity must not change.",
        // Memory as source of truth
        "The written encounter memory is the source of truth for the scene — not optional creative inspiration. Interpret it and reconstruct it visually.",
        "Before composing the image, identify from the memory: (1) main event, (2) physical location, (3) main activity, (4) interaction between both people, (5) emotional atmosphere, (6) secondary environmental details, (7) a natural camera composition that fits that moment.",
        "Translate those details into one coherent realistic photograph. Action, poses, gestures, and expressions MUST come from the actual memory.",
        "Do NOT default to a generic composition such as always standing side by side, always shaking hands, always looking at the camera, or always posing for a professional portrait — unless the memory explicitly describes that action.",
        "Abstract topics mentioned in conversation (e.g. work, products, plans) must appear only as natural conversational body language and eye contact — never as floating charts, dashboards, text, graphics, or props that visualize the topic.",
        "Storytelling asides or things they did not do are contextual color only — do not make those the main action of the photograph.",
        "If the memory is short or incomplete, use a plausible setting and natural togetherness that fit what was written. Do not invent a specific city, exact venue name, particular conversation, unmentioned activity, specific clothing, or an exact time/date that the user did not provide. Explicit user-provided details always override assumptions.",
        memory
            ? `Encounter memory to reconstruct (source of truth): ${memory}`
            : "",
        meta ? `Encounter context (supporting details only): ${meta}.` : "",
        // Scene composition
        "Both people must share the same physical environment with consistent lighting, shadows, perspective, and camera angle — never look like two separately generated portraits pasted together.",
        "Use realistic body proportions and anatomy (including hands). Positions and gestures must match the described interaction; facial expressions must match the mood of the memory.",
        "Background details should support the story without distracting from the people. Both subjects should look naturally photographed together.",
        // Optional hint
        hint
            ? `Additional creative direction from the user (must not override identity, must not contradict or replace the encounter memory, must not introduce an unrelated event or change the main activity): ${hint}`
            : "",
        // Photographic quality
        "Photorealistic rendering with natural skin texture, realistic facial detail, authentic expressions, correct anatomy and hands, natural lighting, realistic environmental depth, professional photographic composition, cinematic but believable color grading, and a candid documentary photography style.",
        "Avoid cartoon or illustration styles, plastic-looking skin, excessive beauty filters, distorted faces, incorrect hands or fingers, unrealistic proportions, collages, split-screen layouts, text overlays, watermarks, and unnecessary visual effects.",
        // Final check
        `Final check: Image 1 must still look exactly like ${personA}; Image 2 must still look exactly like ${personB}, including facial hair presence or absence. The photograph must visually tell the story of the encounter memory.`,
    ]
        .filter(Boolean)
        .join(" ");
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
async function callFalGenerate(params) {
    const response = await fetch(FAL_ENDPOINT, {
        method: "POST",
        headers: {
            Authorization: `Key ${params.apiKey}`,
            "Content-Type": "application/json",
        },
        body: JSON.stringify({
            prompt: params.prompt,
            image_urls: params.imageUrls,
            // Landscape cinematic frame — matches Fumble AI Memory listing/detail UI.
            aspect_ratio: "16:9",
            num_images: 1,
            output_format: "jpeg",
            safety_tolerance: "2",
        }),
    });
    if (!response.ok) {
        const body = await response.text().catch(() => "");
        console.error("Fal.ai error", response.status, body.slice(0, 500));
        const lower = body.toLowerCase();
        if (response.status === 401 ||
            response.status === 403 ||
            lower.includes("exhausted balance") ||
            lower.includes("user is locked")) {
            throw new https_1.HttpsError("failed-precondition", "AI image generation is temporarily unavailable. Please try again later.");
        }
        throw new https_1.HttpsError("internal", "We couldn't create this image right now. Please try again in a moment.");
    }
    const json = (await response.json());
    const imageUrl = json.images?.[0]?.url?.trim() ?? "";
    if (!imageUrl) {
        throw new https_1.HttpsError("internal", "Image generation returned no image.");
    }
    return { imageUrl, seed: json.seed };
}
async function copyRemoteImageToStorage(params) {
    const res = await fetch(params.sourceUrl);
    if (!res.ok) {
        throw new https_1.HttpsError("internal", "Could not download generated image.");
    }
    const contentType = res.headers.get("content-type") || "image/jpeg";
    const buffer = Buffer.from(await res.arrayBuffer());
    const file = bucket().file(params.storagePath);
    await file.save(buffer, {
        metadata: {
            contentType,
            metadata: {
                purpose: "aiImageMemory",
            },
        },
        resumable: false,
    });
    // Signed long-lived download via Firebase download token.
    const token = (0, crypto_1.randomUUID)();
    await file.setMetadata({
        metadata: {
            firebaseStorageDownloadTokens: token,
            purpose: "aiImageMemory",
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
async function lockSucceededGeneration(params) {
    const { uid, peerUid, generationId } = params;
    await assertConnectionAccess(uid, peerUid);
    const generationRef = db
        .collection("users")
        .doc(uid)
        .collection("connections")
        .doc(peerUid)
        .collection("aiImageGenerations")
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
    const imageUrl = String(gen.imageUrl ?? "").trim();
    const storagePath = String(gen.storagePath ?? "").trim();
    if (!imageUrl || !storagePath) {
        throw new https_1.HttpsError("failed-precondition", "Generation has no stored image.");
    }
    const now = admin.firestore.FieldValue.serverTimestamp();
    const lockedFields = {
        aiImageUrl: imageUrl,
        aiImageStoragePath: storagePath,
        aiImageGenerationId: generationId,
        aiImageLockedAt: now,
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
        imageUrl,
        storagePath,
        locked: true,
    };
}
/**
 * Generate an AI Image Memory for a Fumbled connection.
 * Auth + encounter ownership + token reservation are enforced server-side.
 *
 * Also accepts `mode: "lock"` so Lock can reuse this Cloud Run service when
 * `lockAiImageMemory` is blocked by Cloud Run IAM (Firebase ID token rejected).
 */
exports.generateAiImageMemory = (0, https_1.onCall)({
    // Cloud Run IAM must be public for callable + Firebase Auth; Auth is still
    // enforced in requireAuth(). TODO(security): re-enable App Check before prod.
    invoker: "public",
    enforceAppCheck: false,
    secrets: [exports.falKey],
    timeoutSeconds: 300,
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
        return lockSucceededGeneration({ uid, peerUid, generationId });
    }
    const extraHint = String(request.data?.extraHint ?? "").trim().slice(0, 500);
    const connection = await assertConnectionAccess(uid, peerUid);
    const memory = (0, aiPromptValidation_1.assertMeaningfulAiPrompt)(connection.note, {
        tooShortMessage: "Record a memory before generating an AI image.",
    });
    const ownerSnap = await db.collection("users").doc(uid).get();
    if (!ownerSnap.exists) {
        throw new https_1.HttpsError("not-found", "User profile missing.");
    }
    const owner = ownerSnap.data();
    const ownerPhoto = owner.photoUrl;
    const peerPhoto = connection.photoUrl;
    if (!isHttpUrl(ownerPhoto) || !isHttpUrl(peerPhoto)) {
        throw new https_1.HttpsError("failed-precondition", "Both people need cloud profile photos before AI image generation.");
    }
    const generationId = (0, crypto_1.randomUUID)();
    const generationRef = db
        .collection("users")
        .doc(uid)
        .collection("connections")
        .doc(peerUid)
        .collection("aiImageGenerations")
        .doc(generationId);
    // Atomically reserve tokens + create job (prevents double-spend).
    await db.runTransaction(async (tx) => {
        const userRef = db.collection("users").doc(uid);
        const userSnap = await tx.get(userRef);
        if (!userSnap.exists) {
            throw new https_1.HttpsError("not-found", "User profile missing.");
        }
        const rawCoins = userSnap.data()?.aiCoins;
        const hasAiCoinsField = rawCoins !== undefined && rawCoins !== null;
        // Existing users created before aiCoins may have no field. Flutter showed
        // a client-side default of 100; seed once so server balance matches.
        const DEFAULT_AI_COINS = 100;
        const coins = hasAiCoinsField
            ? Number(rawCoins)
            : DEFAULT_AI_COINS;
        console.info("generateAiImageMemory token check", {
            uid,
            peerUid,
            rawAiCoins: rawCoins ?? null,
            parsedCoins: coins,
            cost: exports.IMAGE_GENERATION_TOKEN_COST,
            hasAiCoinsField,
            seededDefault: !hasAiCoinsField,
        });
        if (!Number.isFinite(coins) || coins < exports.IMAGE_GENERATION_TOKEN_COST) {
            console.warn("generateAiImageMemory insufficient coins", {
                uid,
                peerUid,
                rawAiCoins: rawCoins ?? null,
                parsedCoins: coins,
                cost: exports.IMAGE_GENERATION_TOKEN_COST,
            });
            throw new https_1.HttpsError("failed-precondition", `Not enough AI coins for image generation. balance=${Number.isFinite(coins) ? coins : 0} cost=${exports.IMAGE_GENERATION_TOKEN_COST}`);
        }
        tx.update(userRef, {
            aiCoins: coins - exports.IMAGE_GENERATION_TOKEN_COST,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        tx.set(generationRef, {
            generationId,
            ownerUid: uid,
            peerUid,
            encounterPath: `users/${uid}/connections/${peerUid}`,
            status: "pending",
            tokenCost: exports.IMAGE_GENERATION_TOKEN_COST,
            modelId: FAL_MODEL_ID,
            memorySnapshot: memory,
            extraHint: extraHint || null,
            encounterMeta: formatEncounterMeta(connection),
            ownerPhotoUrl: ownerPhoto,
            peerPhotoUrl: peerPhoto,
            refunded: false,
            locked: false,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
    });
    const prompt = buildImagePrompt({
        memory,
        meta: formatEncounterMeta(connection),
        ownerName: String(owner.name ?? "Person A"),
        peerName: String(connection.name ?? "Person B"),
        extraHint,
    });
    try {
        await generationRef.set({
            status: "running",
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        const fal = await callFalGenerate({
            apiKey: exports.falKey.value(),
            prompt,
            imageUrls: [ownerPhoto, peerPhoto],
        });
        const storagePath = `users/${uid}/connections/${peerUid}/aiImages/${generationId}.jpg`;
        const stored = await copyRemoteImageToStorage({
            sourceUrl: fal.imageUrl,
            storagePath,
        });
        await generationRef.set({
            status: "succeeded",
            imageUrl: stored.downloadUrl,
            storagePath,
            falSeed: fal.seed ?? null,
            // Never store Fal temporary URL long-term as the sole reference.
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            completedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        // Auto-lock onto both connection docs so navigating away mid-request
        // still saves the image (and spends the credit for a finished result).
        const locked = await lockSucceededGeneration({
            uid,
            peerUid,
            generationId,
        });
        return {
            generationId,
            status: "succeeded",
            imageUrl: locked.imageUrl,
            storagePath: locked.storagePath,
            locked: true,
            tokenCost: exports.IMAGE_GENERATION_TOKEN_COST,
            modelId: FAL_MODEL_ID,
        };
    }
    catch (error) {
        console.error("generateAiImageMemory failed", error);
        await refundTokens({
            uid,
            amount: exports.IMAGE_GENERATION_TOKEN_COST,
            generationRef,
            reason: "generation_failed",
        });
        if (error instanceof https_1.HttpsError)
            throw error;
        throw new https_1.HttpsError("internal", "We couldn't create this image right now. Please try again in a moment.");
    }
});
/**
 * Lock a successfully generated AI image as the encounter's selected memory.
 * Writes the locked reference onto both users' connection docs (Admin SDK).
 */
exports.lockAiImageMemory = (0, https_1.onCall)({
    // Required so Firebase ID tokens are not rejected at Cloud Run IAM.
    invoker: "public",
    // TODO(security): re-enable App Check before production.
    enforceAppCheck: false,
}, async (request) => {
    const uid = requireAuth(request);
    const peerUid = String(request.data?.peerUid ?? "").trim();
    const generationId = String(request.data?.generationId ?? "").trim();
    if (!generationId) {
        throw new https_1.HttpsError("invalid-argument", "generationId is required.");
    }
    return lockSucceededGeneration({ uid, peerUid, generationId });
});
/**
 * Read generation status for the caller's own job.
 */
exports.getAiImageGenerationStatus = (0, https_1.onCall)({
    invoker: "public",
    // TODO(security): re-enable App Check before production.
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
        .collection("aiImageGenerations")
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
        imageUrl: data.imageUrl ?? null,
        locked: data.locked === true,
        tokenCost: data.tokenCost ?? exports.IMAGE_GENERATION_TOKEN_COST,
        modelId: data.modelId ?? FAL_MODEL_ID,
        errorMessage: data.errorMessage ?? null,
    };
});
//# sourceMappingURL=aiImageMemory.js.map