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
exports.generatePlaygroundAiVideo = void 0;
const admin = __importStar(require("firebase-admin"));
const https_1 = require("firebase-functions/v2/https");
const crypto_1 = require("crypto");
const aiImageMemory_1 = require("./aiImageMemory");
const aiVideoMemory_1 = require("./aiVideoMemory");
const presetResolve_1 = require("./presetResolve");
const falQueue_1 = require("./falQueue");
const db = admin.firestore();
const bucket = () => admin.storage().bucket();
/**
 * Playground Preset Video — dual identity (User A = owner, User B = connection).
 *
 * Stage 1: google/nano-banana-2.1/edit
 *   image_urls = [presetScene, ownerPhoto, peerPhoto]
 * Stage 2: animate the personalized still.
 *   Do not resubmit the profile photos as face elements.
 *
 * Single VIDEO_GENERATION_TOKEN_COST charge for the whole workflow.
 * Separate from Wait 2 Fumble preset generation.
 */
const FAL_IMAGE_MODEL_ID = "google/nano-banana-2.1/edit";
const FAL_IMAGE_ENDPOINT = `https://fal.run/${FAL_IMAGE_MODEL_ID}`;
const FAL_VIDEO_MODEL_ID = falQueue_1.KLING_V4_IMAGE_TO_VIDEO_MODEL_ID;
const FAL_IMAGE_TO_VIDEO_MODEL_ID = FAL_VIDEO_MODEL_ID;
const FAL_VIDEO_PROMPT_MAX_CHARS = 8000;
const MSG_VIDEO_PROVIDER_CREDIT = "AI video generation is temporarily unavailable. Please try again later.";
const MSG_VIDEO_FAILED_REFUNDED = "Video generation failed. Tokens were refunded.";
const MSG_IMAGE_FAILED = "We couldn't personalize this adventure image right now. Please try again in a moment.";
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
        throw new https_1.HttpsError("permission-denied", "You can only generate with someone you have Fumbled.");
    }
    return snap.data();
}
/**
 * Stage 1 prompt — Image 1 = preset scene, Image 2 = User A, Image 3 = User B.
 */
function buildPlaygroundImagePrompt(input) {
    const personA = input.ownerName.trim() || "Person A";
    const personB = input.peerName.trim() || "Person B";
    const title = input.title.trim() || "this adventure";
    const place = input.place.trim();
    const note = input.note.trim();
    return [
        "Create one photorealistic vertical 9:16 still of the two reference people together in the written story.",
        "Image 1 is a loose style reference only. The written story below is the scene to create. Do not keep a conflicting story from Image 1.",
        `Image 2 is the ONLY identity reference for ${personA} (User A). Never borrow facial features from Image 3 for ${personA}.`,
        `Image 3 is the ONLY identity reference for ${personB} (User B). Never borrow facial features from Image 2 for ${personB}.`,
        `Place ${personA} and ${personB} in the story. Both faces must be clearly visible and equally recognizable.`,
        "Do not swap identities. Do not duplicate either person. Do not blend or merge faces.",
        "Other figures the story requires may appear, but those faces must not copy either reference person.",
        "CRITICAL identity lock for BOTH people — preserve from each reference: face shape, facial proportions, eyes, eyebrows, nose, lips, ears, skin tone, age appearance, hairline, hairstyle, hair color, and facial hair EXACTLY.",
        "Integrate faces naturally into the preset scene — match lighting, shadows, perspective, and skin texture. Do not paste flat face overlays.",
        "Preserve the recognizable faces of both people. Integrate both naturally into the written story.",
        `Adventure: ${title}.`,
        place ? `Place: ${place}.` : "",
        note ? `Story to depict: ${note}` : "",
        "Both faces stay clearly visible. Output a vertical 9:16 still. No text, logos, or watermarks.",
    ]
        .filter(Boolean)
        .join(" ");
}
/**
 * Stage 2 prompt — animate personalized still with both identities locked.
 */
function buildPlaygroundVideoPrompt(input) {
    const personA = input.ownerName.trim() || "Person A";
    const personB = input.peerName.trim() || "Person B";
    const title = input.title.trim() || "this adventure";
    const place = input.place.trim() || "the original location";
    const note = input.note.trim() || "the original action";
    const spoken = (input.spokenLine ?? "").trim();
    const audioRule = spoken
        ? `Audio: ${personA} speaks using @Voice1, saying exactly: "${spoken}". Keep ambient sound under the dialogue. ${personB} does not speak. Lip-sync ${personA} to the line.`
        : "Natural motion and ambient audio. Do not invent unrelated dialogue or events.";
    const prompt = [
        "Generate one 8-second photorealistic vertical 9:16 video that continues the start image as the first frame.",
        `The start image already shows ${personA} and ${personB}. Keep both people recognizable for the whole clip. Do not change their faces or who is who.`,
        `Adventure: ${title}.`,
        `Perform this story: ${note}.`,
        place ? `Place: ${place}.` : "",
        "Use believable body movement, facial expressions, and environmental motion appropriate to the preset. Do not invent a different story, location, or sequence.",
        "Maintain realistic anatomy, stable facial features during motion, and consistent proportions. Avoid identity drift, distorted hands, flickering, or artificial motion.",
        audioRule,
        "No text overlays, logos, captions, or watermarks. No added people or unrelated activities.",
        "PRIORITY: dual identity continuity → perform the written story → natural motion → cinematic quality.",
    ].join(" ");
    return prompt.length <= FAL_VIDEO_PROMPT_MAX_CHARS
        ? prompt
        : prompt.slice(0, FAL_VIDEO_PROMPT_MAX_CHARS);
}
async function callFalPersonalizedImage(params) {
    const response = await fetch(FAL_IMAGE_ENDPOINT, {
        method: "POST",
        headers: {
            Authorization: `Key ${params.apiKey}`,
            "Content-Type": "application/json",
        },
        body: JSON.stringify({
            prompt: params.prompt,
            // Image 1 = scene, Image 2 = User A, Image 3 = User B.
            image_urls: [
                params.presetImageUrl,
                params.ownerPhotoUrl,
                params.peerPhotoUrl,
            ],
            aspect_ratio: "9:16",
            num_images: 1,
            output_format: "jpeg",
            safety_tolerance: "2",
        }),
    });
    if (!response.ok) {
        const body = await response.text().catch(() => "");
        console.error("Fal Playground image error", response.status, body.slice(0, 500));
        const lower = body.toLowerCase();
        if (response.status === 401 ||
            response.status === 403 ||
            lower.includes("exhausted balance") ||
            lower.includes("user is locked")) {
            throw new https_1.HttpsError("failed-precondition", MSG_VIDEO_PROVIDER_CREDIT);
        }
        if (lower.includes("content_policy") ||
            lower.includes("content checker") ||
            lower.includes("model_moderated") ||
            lower.includes("sensitive content")) {
            throw new https_1.HttpsError("failed-precondition", "This image was blocked by a content checker. Try a different photo.");
        }
        throw new https_1.HttpsError("internal", MSG_IMAGE_FAILED);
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
            metadata: { purpose: "playgroundPersonalizedImage" },
        },
        resumable: false,
    });
    const token = (0, crypto_1.randomUUID)();
    await file.setMetadata({
        metadata: {
            firebaseStorageDownloadTokens: token,
            purpose: "playgroundPersonalizedImage",
        },
    });
    const encoded = encodeURIComponent(params.storagePath);
    return {
        downloadUrl: `https://firebasestorage.googleapis.com/v0/b/${bucket().name}/o/` +
            `${encoded}?alt=media&token=${token}`,
    };
}
async function refundTokens(params) {
    await db.runTransaction(async (tx) => {
        const snap = await tx.get(params.creationRef);
        if (!snap.exists)
            return;
        const data = snap.data();
        if (data.refunded === true)
            return;
        if (data.status === "succeeded" || data.status === "refunded")
            return;
        const userRef = db.collection("users").doc(params.uid);
        const userSnap = await tx.get(userRef);
        const coins = Number(userSnap.data()?.aiCoins ?? 0);
        tx.update(userRef, {
            aiCoins: coins + params.amount,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        tx.update(params.creationRef, {
            status: "refunded",
            refunded: true,
            refundReason: params.reason,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
    });
}
/**
 * Playground — dual-identity preset adventure video.
 * Input: adventureId + peerUid (must be an existing connection).
 */
exports.generatePlaygroundAiVideo = (0, https_1.onCall)({
    invoker: "public",
    enforceAppCheck: false,
    secrets: [aiImageMemory_1.falKey],
    timeoutSeconds: 240,
    memory: "1GiB",
}, async (request) => {
    const uid = requireAuth(request);
    // Only the document id is accepted; the server resolves the rest.
    const adventureId = String(request.data?.adventureId ?? "").trim();
    const peerUid = String(request.data?.peerUid ?? "").trim();
    // Server resolves adventure from Firestore — never trust client media URLs.
    const adventure = await (0, presetResolve_1.resolvePlaygroundPreset)(adventureId);
    const connection = await assertConnectionAccess(uid, peerUid);
    const peerPhoto = String(connection.photoUrl ?? "").trim();
    const peerName = String(connection.name ?? "Fumble").trim() || "Fumble";
    if (!isHttpUrl(peerPhoto)) {
        throw new https_1.HttpsError("failed-precondition", "Your Fumble needs a profile photo before generating this adventure.");
    }
    const ownerSnap = await db.collection("users").doc(uid).get();
    if (!ownerSnap.exists) {
        throw new https_1.HttpsError("not-found", "User profile missing.");
    }
    const owner = ownerSnap.data();
    const ownerPhoto = String(owner.photoUrl ?? "").trim();
    if (!isHttpUrl(ownerPhoto)) {
        throw new https_1.HttpsError("failed-precondition", "Add a profile photo before generating a Playground adventure.");
    }
    const retryCreationId = String(request.data?.retryCreationId ?? "").trim();
    if (retryCreationId) {
        return retryPlaygroundVideo({
            uid,
            peerUid,
            creationId: retryCreationId,
        });
    }
    const creationId = (0, crypto_1.randomUUID)();
    const creationRef = db
        .collection("users")
        .doc(uid)
        .collection("playgroundCreations")
        .doc(creationId);
    const ownerName = String(owner.name ?? "Fumbler");
    const imagePrompt = buildPlaygroundImagePrompt({
        title: adventure.title,
        place: adventure.place,
        note: adventure.note,
        ownerName,
        peerName,
    });
    await db.runTransaction(async (tx) => {
        const userRef = db.collection("users").doc(uid);
        const userSnap = await tx.get(userRef);
        if (!userSnap.exists) {
            throw new https_1.HttpsError("not-found", "User profile missing.");
        }
        const rawCoins = userSnap.data()?.aiCoins;
        const hasAiCoinsField = rawCoins !== undefined && rawCoins !== null;
        const coins = hasAiCoinsField ? Number(rawCoins) : 100;
        if (!Number.isFinite(coins) || coins < aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST) {
            throw new https_1.HttpsError("failed-precondition", `Not enough AI coins for video generation. balance=${Number.isFinite(coins) ? coins : 0} cost=${aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST}`);
        }
        tx.update(userRef, {
            aiCoins: coins - aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        tx.set(creationRef, {
            creationId,
            ownerUid: uid,
            peerUid,
            peerName,
            creationType: "playground_video",
            sourceMode: "playground_preset",
            adventureId: adventure.id,
            title: adventure.title,
            description: adventure.description,
            place: adventure.place,
            note: adventure.note,
            imagePrompt,
            referenceImageUrls: [adventure.imageUrl],
            sourceMediaUrls: [ownerPhoto, peerPhoto],
            outputImageUrl: null,
            outputVideoUrl: null,
            status: "pending",
            stage: "personalize_image",
            tokenCost: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            imageModelId: FAL_IMAGE_MODEL_ID,
            modelId: FAL_VIDEO_MODEL_ID,
            refunded: false,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
    });
    const apiKey = aiImageMemory_1.falKey.value();
    const videoPrompt = buildPlaygroundVideoPrompt({
        title: adventure.title,
        place: adventure.place,
        note: adventure.note,
        ownerName,
        peerName,
        spokenLine: null,
    });
    try {
        await creationRef.set({
            status: "running",
            stage: "personalize_image",
            ownerVoiceBound: false,
            spokenLine: null,
            videoPrompt,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        // ── Stage 1: dual-identity personalized still ───────────────────
        const personalized = await callFalPersonalizedImage({
            apiKey,
            prompt: imagePrompt,
            presetImageUrl: adventure.imageUrl,
            ownerPhotoUrl: ownerPhoto,
            peerPhotoUrl: peerPhoto,
        });
        const imageStoragePath = `users/${uid}/playground/${creationId}/personalized.jpg`;
        const storedImage = await copyRemoteImageToStorage({
            sourceUrl: personalized.imageUrl,
            storagePath: imageStoragePath,
        });
        await creationRef.set({
            stage: "animate_video",
            outputImageUrl: storedImage.downloadUrl,
            imageStoragePath,
            falImageSeed: personalized.seed ?? null,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        // ── Stage 2: queue the personalized still. Do not wait for the clip.
        const modelId = FAL_IMAGE_TO_VIDEO_MODEL_ID;
        const storagePath = `users/${uid}/playground/${creationId}/output.mp4`;
        await (0, falQueue_1.enqueueVideoJob)({
            apiKey,
            modelId,
            input: (0, falQueue_1.klingStillToVideoInput)(videoPrompt, storedImage.downloadUrl),
            kind: "playground",
            ownerUid: uid,
            peerUid,
            generationId: creationId,
            generationPath: creationRef.path,
            tokenCost: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            storagePath,
            stillImageUrl: storedImage.downloadUrl,
        });
        return {
            creationId,
            status: "running",
            outputImageUrl: storedImage.downloadUrl,
            outputVideoUrl: null,
            storagePath,
            adventureId: adventure.id,
            peerUid,
            tokenCost: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            imageModelId: FAL_IMAGE_MODEL_ID,
            modelId,
        };
    }
    catch (error) {
        console.error("generatePlaygroundAiVideo failed", error);
        await refundTokens({
            uid,
            amount: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            creationRef,
            reason: "generation_failed",
        });
        if (error instanceof https_1.HttpsError)
            throw error;
        throw new https_1.HttpsError("internal", MSG_VIDEO_FAILED_REFUNDED);
    }
});
/** Resubmit the saved playground still. Does not run image personalization again. */
async function retryPlaygroundVideo(params) {
    const creationRef = db
        .collection("users")
        .doc(params.uid)
        .collection("playgroundCreations")
        .doc(params.creationId);
    const snap = await creationRef.get();
    if (!snap.exists) {
        throw new https_1.HttpsError("not-found", "That video was not found.");
    }
    const data = snap.data();
    if (data.ownerUid !== params.uid) {
        throw new https_1.HttpsError("permission-denied", "Not your video.");
    }
    if (String(data.peerUid ?? "") !== params.peerUid) {
        throw new https_1.HttpsError("failed-precondition", "Retry needs the same Fumble.");
    }
    const still = String(data.outputImageUrl ?? "").trim();
    const prompt = String(data.videoPrompt ?? "").trim();
    if (!isHttpUrl(still) || !prompt) {
        throw new https_1.HttpsError("failed-precondition", "The saved still is missing. Generate again.");
    }
    if (data.status === "succeeded" && isHttpUrl(data.outputVideoUrl)) {
        return {
            creationId: params.creationId,
            status: "succeeded",
            outputImageUrl: still,
            outputVideoUrl: data.outputVideoUrl,
            storagePath: data.storagePath ?? null,
            tokenCost: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            modelId: data.modelId ?? FAL_IMAGE_TO_VIDEO_MODEL_ID,
        };
    }
    if (data.status === "running" || data.status === "pending") {
        throw new https_1.HttpsError("failed-precondition", "This video is already being created.");
    }
    await chargeAgainIfRefunded({
        uid: params.uid,
        creationRef,
        refunded: data.refunded === true || data.status === "refunded",
    });
    const storagePath = `users/${params.uid}/playground/${params.creationId}/output.mp4`;
    try {
        await (0, falQueue_1.enqueueVideoJob)({
            apiKey: aiImageMemory_1.falKey.value(),
            modelId: FAL_IMAGE_TO_VIDEO_MODEL_ID,
            input: (0, falQueue_1.klingStillToVideoInput)(prompt, still),
            kind: "playground",
            ownerUid: params.uid,
            peerUid: params.peerUid,
            generationId: params.creationId,
            generationPath: creationRef.path,
            tokenCost: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            storagePath,
            stillImageUrl: still,
        });
    }
    catch (error) {
        await refundTokens({
            uid: params.uid,
            amount: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            creationRef,
            reason: "generation_failed",
        });
        throw error;
    }
    return {
        creationId: params.creationId,
        status: "running",
        outputImageUrl: still,
        outputVideoUrl: null,
        storagePath,
        tokenCost: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
        modelId: FAL_IMAGE_TO_VIDEO_MODEL_ID,
    };
}
async function chargeAgainIfRefunded(params) {
    if (!params.refunded) {
        await params.creationRef.set({
            status: "running",
            errorMessage: null,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        return;
    }
    await db.runTransaction(async (tx) => {
        const userRef = db.collection("users").doc(params.uid);
        const userSnap = await tx.get(userRef);
        const genSnap = await tx.get(params.creationRef);
        const gen = genSnap.data() ?? {};
        const alreadyCharged = gen.refunded !== true && gen.status !== "refunded";
        if (alreadyCharged) {
            tx.set(params.creationRef, {
                status: "running",
                errorMessage: null,
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
            return;
        }
        const coins = Number(userSnap.data()?.aiCoins ?? 0);
        if (!Number.isFinite(coins) || coins < aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST) {
            throw new https_1.HttpsError("failed-precondition", `Not enough AI coins for video generation. balance=${Number.isFinite(coins) ? coins : 0} cost=${aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST}`);
        }
        tx.update(userRef, {
            aiCoins: coins - aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        tx.set(params.creationRef, {
            status: "running",
            refunded: false,
            errorMessage: null,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
    });
}
//# sourceMappingURL=aiPlaygroundVideo.js.map