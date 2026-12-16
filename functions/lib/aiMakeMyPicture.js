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
exports.generateMakeMyPictureAi = void 0;
const admin = __importStar(require("firebase-admin"));
const https_1 = require("firebase-functions/v2/https");
const crypto_1 = require("crypto");
const aiImageMemory_1 = require("./aiImageMemory");
const aiPromptValidation_1 = require("./aiPromptValidation");
const db = admin.firestore();
const bucket = () => admin.storage().bucket();
/** Google Nano Banana 2.1 edit — profile photo plus the style request. */
const FAL_MODEL_ID = "google/nano-banana-2.1/edit";
const FAL_ENDPOINT = `https://fal.run/${FAL_MODEL_ID}`;
const HIDDEN_QUALITY = "Photorealistic, natural, believable, high-quality, visually coherent, professionally composed. Use realistic lighting, natural skin texture, believable body proportions, anatomically correct hands, and natural posture. Avoid AI-looking faces, plastic skin, excessive beauty filters, distorted hands or fingers, unnatural proportions, text, logos, captions, watermarks, or collage borders. The result must look like a real photograph suitable as a profile picture.";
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
function buildMakeMyPicturePrompt(input) {
    const style = input.stylePrompt.trim();
    const name = input.fumblerName.trim() || "the person";
    return [
        `The uploaded reference photograph is the ONLY identity reference for ${name}.`,
        `Preserve ${name}'s recognizable identity exactly: face shape, facial structure, eyes, eyebrows, nose, lips, mouth, natural skin tone and texture, age appearance, hairline, hairstyle, hair color, facial hair (including clean-shaven if applicable), glasses, and other distinctive facial features.`,
        "Do not beautify, redesign, age, de-age, or reinterpret the face into a different person. Do not blend with another identity.",
        `The generated person must clearly look like ${name} in the reference photograph.`,
        "Show exactly ONE human being — the subject from the reference. No other people, faces, silhouettes, or reflections of other people.",
        "Create a portrait / profile-picture style composition (head and shoulders or similar).",
        "Apply the user's style request as wardrobe, setting, lighting, era, mood, and photographic style — without changing who the person is.",
        `User style request: ${style}`,
        HIDDEN_QUALITY,
        `Final check: the image is a clear profile portrait of ${name} who still looks exactly like the reference, styled per the user request, with no other human present.`,
    ].join(" ");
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
            image_urls: [params.imageUrl],
            aspect_ratio: "1:1",
            num_images: 1,
            output_format: "jpeg",
            safety_tolerance: "2",
        }),
    });
    if (!response.ok) {
        const body = await response.text().catch(() => "");
        console.error("Fal.ai make-my-picture error", response.status, body.slice(0, 500));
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
            metadata: { purpose: "makeMyPictureAi" },
        },
        resumable: false,
    });
    const token = (0, crypto_1.randomUUID)();
    await file.setMetadata({
        metadata: {
            firebaseStorageDownloadTokens: token,
            purpose: "makeMyPictureAi",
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
async function applyProfilePhoto(params) {
    const now = admin.firestore.FieldValue.serverTimestamp();
    const userRef = db.collection("users").doc(params.uid);
    await userRef.update({
        photoUrl: params.photoUrl,
        updatedAt: now,
        lastActiveAt: now,
    });
    const code = String(params.fumbleCode ?? "").trim().toUpperCase();
    if (code) {
        await db
            .collection("fumbleCodes")
            .doc(code)
            .set({ photoUrl: params.photoUrl, updatedAt: now }, { merge: true });
    }
    // Best-effort: sync card photo onto peers' connection docs.
    try {
        const connections = await userRef.collection("connections").get();
        if (connections.empty)
            return;
        const batch = db.batch();
        for (const doc of connections.docs) {
            const peerUid = doc.id;
            batch.set(db.collection("users").doc(peerUid).collection("connections").doc(params.uid), {
                peerUid: params.uid,
                photoUrl: params.photoUrl,
            }, { merge: true });
        }
        await batch.commit();
    }
    catch (error) {
        console.error("makeMyPicture peer photo sync failed", error);
    }
}
/**
 * Stylize the signed-in user's profile photo from a free-text prompt,
 * then set it as their new profile picture (Storage + Firestore).
 */
exports.generateMakeMyPictureAi = (0, https_1.onCall)({
    invoker: "public",
    enforceAppCheck: false,
    secrets: [aiImageMemory_1.falKey],
    timeoutSeconds: 300,
    memory: "1GiB",
}, async (request) => {
    const uid = requireAuth(request);
    const stylePrompt = (0, aiPromptValidation_1.assertMeaningfulAiPrompt)(request.data?.prompt, {
        tooShortMessage: "Describe what should change before generating your AI picture.",
    });
    const ownerSnap = await db.collection("users").doc(uid).get();
    if (!ownerSnap.exists) {
        throw new https_1.HttpsError("not-found", "User profile missing.");
    }
    const owner = ownerSnap.data();
    const ownerPhoto = owner.photoUrl;
    if (!isHttpUrl(ownerPhoto)) {
        throw new https_1.HttpsError("failed-precondition", "Add a profile photo before making it AI.");
    }
    const generationId = (0, crypto_1.randomUUID)();
    const generationRef = db
        .collection("users")
        .doc(uid)
        .collection("aiProfilePictureGenerations")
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
        if (!Number.isFinite(coins) || coins < aiImageMemory_1.IMAGE_GENERATION_TOKEN_COST) {
            throw new https_1.HttpsError("failed-precondition", `Not enough AI coins for image generation. balance=${Number.isFinite(coins) ? coins : 0} cost=${aiImageMemory_1.IMAGE_GENERATION_TOKEN_COST}`);
        }
        tx.update(userRef, {
            aiCoins: coins - aiImageMemory_1.IMAGE_GENERATION_TOKEN_COST,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        tx.set(generationRef, {
            generationId,
            ownerUid: uid,
            status: "pending",
            tokenCost: aiImageMemory_1.IMAGE_GENERATION_TOKEN_COST,
            modelId: FAL_MODEL_ID,
            promptSnapshot: stylePrompt,
            sourcePhotoUrl: ownerPhoto,
            refunded: false,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
    });
    const prompt = buildMakeMyPicturePrompt({
        stylePrompt,
        fumblerName: String(owner.name ?? "Fumbler"),
    });
    try {
        await generationRef.set({
            status: "running",
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        const fal = await callFalGenerate({
            apiKey: aiImageMemory_1.falKey.value(),
            prompt,
            imageUrl: ownerPhoto,
        });
        // Canonical profile path so camera uploads and AI share one object.
        const storagePath = `users/${uid}/profile/photo.jpg`;
        const stored = await copyRemoteImageToStorage({
            sourceUrl: fal.imageUrl,
            storagePath,
        });
        await applyProfilePhoto({
            uid,
            photoUrl: stored.downloadUrl,
            fumbleCode: owner.fumbleCode,
        });
        await generationRef.set({
            status: "succeeded",
            imageUrl: stored.downloadUrl,
            storagePath,
            falSeed: fal.seed ?? null,
            appliedAsProfilePhoto: true,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            completedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        return {
            generationId,
            status: "succeeded",
            imageUrl: stored.downloadUrl,
            storagePath,
            appliedAsProfilePhoto: true,
            tokenCost: aiImageMemory_1.IMAGE_GENERATION_TOKEN_COST,
            modelId: FAL_MODEL_ID,
        };
    }
    catch (error) {
        console.error("generateMakeMyPictureAi failed", error);
        await refundTokens({
            uid,
            amount: aiImageMemory_1.IMAGE_GENERATION_TOKEN_COST,
            generationRef,
            reason: "generation_failed",
        });
        if (error instanceof https_1.HttpsError)
            throw error;
        throw new https_1.HttpsError("internal", "We couldn't create this image right now. Please try again in a moment.");
    }
});
//# sourceMappingURL=aiMakeMyPicture.js.map