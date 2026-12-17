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
exports.generateWait2PresetAiVideo = exports.generateWait2AiVideo = void 0;
const admin = __importStar(require("firebase-admin"));
const https_1 = require("firebase-functions/v2/https");
const crypto_1 = require("crypto");
const aiImageMemory_1 = require("./aiImageMemory");
const aiVideoMemory_1 = require("./aiVideoMemory");
const aiPromptValidation_1 = require("./aiPromptValidation");
const voiceDialogue_1 = require("./voiceDialogue");
const presetResolve_1 = require("./presetResolve");
const db = admin.firestore();
const bucket = () => admin.storage().bucket();
/**
 * Kling 4.0 reference-to-video — first image = start frame;
 * additional images = identity/style elements.
 * Supports voice_ids (@Voice1) with profile/gallery stills (no video element required).
 */
const FAL_MODEL_ID = "kling/v4/reference-to-video";
const FAL_QUEUE_BASE = `https://queue.fal.run/${FAL_MODEL_ID}`;
const VIDEO_DURATION_SECONDS = 8;
const VIDEO_ASPECT_RATIO = "9:16";
const FAL_VIDEO_PROMPT_MAX_CHARS = 8000;
const MIN_PROMPT_CHARS = 8;
const MAX_SOURCE_IMAGES = 6;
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
async function profilePhotoOrThrow(uid) {
    const snap = await db.collection("users").doc(uid).get();
    const photo = String(snap.data()?.photoUrl ?? "").trim();
    if (!isHttpUrl(photo)) {
        throw new https_1.HttpsError("failed-precondition", "Add a reference image, or add a profile photo first.");
    }
    return photo;
}
function sleep(ms) {
    return new Promise((resolve) => setTimeout(resolve, ms));
}
function assertOwnedWait2Urls(uid, urls) {
    const cleaned = [];
    const enc = encodeURIComponent(`users/${uid}/wait2/`);
    const plain = `users/${uid}/wait2/`;
    for (const raw of urls) {
        if (!isHttpUrl(raw)) {
            throw new https_1.HttpsError("invalid-argument", "Invalid media URL.");
        }
        const url = raw.trim();
        if (!url.includes(enc) && !url.includes(plain)) {
            throw new https_1.HttpsError("permission-denied", "Media must belong to your Wait 2 gallery uploads.");
        }
        cleaned.push(url);
    }
    return cleaned;
}
function buildWait2VideoPrompt(prompt, spokenLine) {
    const story = prompt.trim();
    const spoken = (spokenLine ?? "").trim();
    const hasDialogue = spoken.length > 0;
    const audioRule = hasDialogue
        ? `Audio: @Element1 speaks using @Voice1, saying exactly: "${spoken}". Keep ambient sound under the dialogue. Lip-sync the speaker. No robotic voices or SFX spam.`
        : "Natural motion and ambient audio. Do not invent unrelated events.";
    const prefix = [
        "Generate one 8s photorealistic 9:16 vertical portrait video that continues the start image as the first frame.",
        "Keep the entire shot in a tall phone frame (portrait), never landscape. Compose motion for upright vertical viewing.",
        "Use the user's story to drive motion, mood, and pacing. Keep subjects consistent with reference images.",
        audioRule,
        "No text overlays or watermarks.",
        "Priority: visual continuity with uploaded media → story accuracy → natural motion.",
    ].join(" ");
    const suffix = " Final: continue from the start image in 9:16 portrait and tell the story.";
    const fixed = prefix.length + suffix.length + " Story: ".length;
    const budget = Math.max(60, FAL_VIDEO_PROMPT_MAX_CHARS - fixed);
    const clipped = story.length > budget ? `${story.slice(0, budget - 1)}…` : story;
    const out = `${prefix} Story: ${clipped}${suffix}`;
    return out.length <= FAL_VIDEO_PROMPT_MAX_CHARS
        ? out
        : out.slice(0, FAL_VIDEO_PROMPT_MAX_CHARS);
}
async function callFalVideoGenerate(params) {
    const voiceId = (params.ownerVoiceId ?? "").trim();
    const elements = params.elementImageUrls.map((url, index) => {
        const el = {
            frontal_image_url: url,
            reference_image_urls: [url],
        };
        if (index === 0 && voiceId) {
            el.voice_id = voiceId;
        }
        return el;
    });
    const body = {
        prompt: params.prompt,
        start_image_url: params.startImageUrl,
        elements,
        duration: VIDEO_DURATION_SECONDS,
        aspect_ratio: VIDEO_ASPECT_RATIO,
        resolution: "1080p",
    };
    if (voiceId) {
        body.voice_ids = [voiceId];
    }
    const submitRes = await fetch(FAL_QUEUE_BASE, {
        method: "POST",
        headers: {
            Authorization: `Key ${params.apiKey}`,
            "Content-Type": "application/json",
        },
        body: JSON.stringify(body),
    });
    if (!submitRes.ok) {
        const body = await submitRes.text().catch(() => "");
        console.error("Fal Wait2 video submit error", submitRes.status, body.slice(0, 800));
        const lower = body.toLowerCase();
        if (submitRes.status === 401 ||
            submitRes.status === 403 ||
            lower.includes("exhausted balance") ||
            lower.includes("user is locked")) {
            throw new https_1.HttpsError("failed-precondition", "AI video generation is temporarily unavailable. Our video provider has no credit left — please try again later.");
        }
        throw new https_1.HttpsError("internal", "Video generation failed. Please try again.");
    }
    const submitted = (await submitRes.json());
    const requestId = String(submitted.request_id ?? "").trim();
    if (!requestId) {
        throw new https_1.HttpsError("internal", "Video provider returned no request id.");
    }
    const statusUrl = String(submitted.status_url ?? "").trim() ||
        `${FAL_QUEUE_BASE}/requests/${requestId}/status`;
    const resultUrl = String(submitted.response_url ?? "").trim() ||
        `${FAL_QUEUE_BASE}/requests/${requestId}`;
    const deadline = Date.now() + 8 * 60 * 1000;
    let delayMs = 2500;
    while (Date.now() < deadline) {
        await sleep(delayMs);
        delayMs = Math.min(delayMs + 500, 8000);
        const statusRes = await fetch(`${statusUrl}?logs=0`, {
            method: "GET",
            headers: { Authorization: `Key ${params.apiKey}` },
        });
        if (!statusRes.ok)
            continue;
        const statusJson = (await statusRes.json());
        const status = String(statusJson.status ?? "").toUpperCase();
        if (status === "COMPLETED")
            break;
        if (status === "FAILED" || status === "CANCELLED" || status === "ERROR") {
            throw new https_1.HttpsError("internal", "Video generation failed. Please try again.");
        }
    }
    const resultRes = await fetch(resultUrl, {
        method: "GET",
        headers: { Authorization: `Key ${params.apiKey}` },
    });
    if (!resultRes.ok) {
        const body = await resultRes.text().catch(() => "");
        console.error("Fal Wait2 video result error", resultRes.status, body.slice(0, 500));
        throw new https_1.HttpsError("internal", "Video generation failed. Please try again.");
    }
    const resultJson = (await resultRes.json());
    const videoUrl = resultJson.video?.url?.trim() ||
        resultJson.data?.video?.url?.trim() ||
        "";
    if (!videoUrl) {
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
            metadata: { purpose: "wait2AiVideo" },
        },
        resumable: false,
    });
    const token = (0, crypto_1.randomUUID)();
    await file.setMetadata({
        metadata: {
            firebaseStorageDownloadTokens: token,
            purpose: "wait2AiVideo",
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
 * Wait 2 — From gallery → video memory.
 * Uses gallery photos, or the profile photo when none are picked.
 */
exports.generateWait2AiVideo = (0, https_1.onCall)({
    invoker: "public",
    enforceAppCheck: false,
    secrets: [aiImageMemory_1.falKey],
    timeoutSeconds: 540,
    memory: "2GiB",
}, async (request) => {
    const uid = requireAuth(request);
    const prompt = (0, aiPromptValidation_1.assertMeaningfulAiPrompt)(request.data?.prompt, {
        minChars: MIN_PROMPT_CHARS,
        tooShortMessage: "Write a short story before generating a video.",
    });
    const rawSources = Array.isArray(request.data?.sourceMediaUrls)
        ? request.data.sourceMediaUrls
        : [];
    const cleanedSources = rawSources
        .map((u) => String(u ?? "").trim())
        .filter(Boolean);
    if (cleanedSources.length > MAX_SOURCE_IMAGES) {
        throw new https_1.HttpsError("invalid-argument", `You can use up to ${MAX_SOURCE_IMAGES} photos for a Wait 2 video.`);
    }
    const sourceMediaUrls = cleanedSources.length > 0
        ? assertOwnedWait2Urls(uid, cleanedSources)
        : [await profilePhotoOrThrow(uid)];
    const creationId = (0, crypto_1.randomUUID)();
    const creationRef = db
        .collection("users")
        .doc(uid)
        .collection("wait2Creations")
        .doc(creationId);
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
            creationType: "gallery_video",
            sourceMode: "from_gallery",
            prompt,
            referenceImageUrls: [],
            sourceMediaUrls,
            outputImageUrl: null,
            outputVideoUrl: null,
            status: "pending",
            tokenCost: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            modelId: FAL_MODEL_ID,
            refunded: false,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
    });
    const startImageUrl = sourceMediaUrls[0];
    const elementImageUrls = sourceMediaUrls.slice(1);
    // Kling needs at least one element in some configs — duplicate start if alone.
    const elements = elementImageUrls.length > 0 ? elementImageUrls : [startImageUrl];
    const apiKey = aiImageMemory_1.falKey.value();
    const ownerVoiceId = await (0, voiceDialogue_1.ensureOwnerKlingVoiceId)({ uid, apiKey });
    const spokenLine = ownerVoiceId
        ? (0, voiceDialogue_1.buildSpokenDialogueLine)(prompt)
        : null;
    try {
        await creationRef.set({
            status: "running",
            ownerVoiceBound: Boolean(ownerVoiceId),
            spokenLine: spokenLine || null,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        const fal = await callFalVideoGenerate({
            apiKey,
            prompt: buildWait2VideoPrompt(prompt, spokenLine),
            startImageUrl,
            elementImageUrls: elements,
            ownerVoiceId,
        });
        const storagePath = `users/${uid}/wait2/${creationId}/output.mp4`;
        const stored = await copyRemoteVideoToStorage({
            sourceUrl: fal.videoUrl,
            storagePath,
        });
        await creationRef.set({
            status: "succeeded",
            outputVideoUrl: stored.downloadUrl,
            storagePath,
            falRequestId: fal.requestId ?? null,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            completedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        return {
            creationId,
            status: "succeeded",
            outputVideoUrl: stored.downloadUrl,
            storagePath,
            tokenCost: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            modelId: FAL_MODEL_ID,
        };
    }
    catch (error) {
        console.error("generateWait2AiVideo failed", error);
        await refundTokens({
            uid,
            amount: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            creationRef,
            reason: "generation_failed",
        });
        if (error instanceof https_1.HttpsError)
            throw error;
        throw new https_1.HttpsError("internal", "Video generation failed. Tokens were refunded.");
    }
});
/** Stage 1 — dual-ref identity transfer onto the preset still. */
const FAL_PRESET_IMAGE_MODEL_ID = "google/nano-banana-2.1/edit";
const FAL_PRESET_IMAGE_ENDPOINT = `https://fal.run/${FAL_PRESET_IMAGE_MODEL_ID}`;
/**
 * Stage 1 prompt: Image 2 is identity. The preset story is the scene to create.
 */
function buildWait2PresetImagePrompt(input) {
    const name = input.fumblerName.trim() || "the person";
    const title = input.title.trim() || "this adventure";
    const story = input.note.trim();
    const place = input.place.trim();
    return [
        "Create one photorealistic vertical 9:16 still for a Wait 2 preset.",
        "Image 2 is the only identity reference. The face in the result must clearly be the person in Image 2.",
        `Preserve that recognizable face exactly: face shape, eyes, eyebrows, nose, lips, skin tone and texture, age appearance, hairline, hairstyle, hair color, facial hair if present, and glasses if present.`,
        "Do not beautify, redesign, age, de-age, or blend the face with anyone else.",
        "Image 1 is a loose style reference only. The written story below decides the place, action, clothing, and camera. Do not keep a conflicting story from Image 1.",
        `Preset: ${title}.`,
        place ? `Place: ${place}.` : "",
        story ? `Story to depict: ${story}` : "",
        "Show the face clearly. No text, logos, or watermarks.",
        `Do not refer to ${name} with gendered pronouns.`,
    ]
        .filter(Boolean)
        .join(" ");
}
/**
 * Seedance 2.5 prompt. The preset story is the motion. 5 seconds, face stays visible.
 */
function buildWait2PresetSeedancePrompt(input) {
    const title = input.title.trim() || "this adventure";
    const story = input.note.trim();
    return [
        "Animate the start image into a 5-second photorealistic video.",
        "The person in the start image is the reference person. Keep that face visible and recognizable for the whole clip.",
        "Do not use gendered pronouns.",
        `Preset: ${title}.`,
        story ? `Story to perform: ${story}` : "",
        "Photorealistic. Cinematic. No on-screen text, logos, or watermarks.",
    ]
        .filter(Boolean)
        .join(" ");
}
/**
 * Wait 2 preset videos — Seedance 2.5 image-to-video, 5 seconds, 720p.
 * The personalized still is the start frame. Audio comes from the story.
 */
const FAL_SEEDANCE_MODEL_ID = "bytedance/seedance-2.5/image-to-video";
const FAL_SEEDANCE_QUEUE_BASE = `https://queue.fal.run/${FAL_SEEDANCE_MODEL_ID}`;
async function callFalSeedancePresetVideo(params) {
    const submitRes = await fetch(FAL_SEEDANCE_QUEUE_BASE, {
        method: "POST",
        headers: {
            Authorization: `Key ${params.apiKey}`,
            "Content-Type": "application/json",
        },
        body: JSON.stringify({
            prompt: params.prompt,
            image_url: params.imageUrl,
            duration: "5",
            resolution: "720p",
            generate_audio: true,
        }),
    });
    if (!submitRes.ok) {
        const errBody = await submitRes.text().catch(() => "");
        console.error("Fal Wait2 Seedance submit error", submitRes.status, errBody.slice(0, 800));
        const lower = errBody.toLowerCase();
        if (submitRes.status === 401 ||
            submitRes.status === 403 ||
            lower.includes("exhausted balance") ||
            lower.includes("user is locked")) {
            throw new https_1.HttpsError("failed-precondition", "AI video generation is temporarily unavailable. Our video provider has no credit left — please try again later.");
        }
        throw new https_1.HttpsError("internal", "Video generation failed. Please try again.");
    }
    const submitted = (await submitRes.json());
    const requestId = String(submitted.request_id ?? "").trim();
    if (!requestId) {
        throw new https_1.HttpsError("internal", "Video provider returned no request id.");
    }
    const statusUrl = String(submitted.status_url ?? "").trim() ||
        `${FAL_SEEDANCE_QUEUE_BASE}/requests/${requestId}/status`;
    const resultUrl = String(submitted.response_url ?? "").trim() ||
        `${FAL_SEEDANCE_QUEUE_BASE}/requests/${requestId}`;
    const deadline = Date.now() + 8 * 60 * 1000;
    let delayMs = 2500;
    let completed = false;
    while (Date.now() < deadline) {
        await sleep(delayMs);
        delayMs = Math.min(delayMs + 500, 8000);
        const statusRes = await fetch(`${statusUrl}?logs=0`, {
            method: "GET",
            headers: { Authorization: `Key ${params.apiKey}` },
        });
        if (!statusRes.ok)
            continue;
        const statusJson = (await statusRes.json());
        const status = String(statusJson.status ?? "").toUpperCase();
        if (status === "COMPLETED") {
            completed = true;
            break;
        }
        if (status === "FAILED" || status === "CANCELLED" || status === "ERROR") {
            throw new https_1.HttpsError("internal", "Video generation failed. Please try again.");
        }
    }
    if (!completed) {
        throw new https_1.HttpsError("deadline-exceeded", "Video generation took too long. Please try again.");
    }
    const resultRes = await fetch(resultUrl, {
        method: "GET",
        headers: { Authorization: `Key ${params.apiKey}` },
    });
    if (!resultRes.ok) {
        const errBody = await resultRes.text().catch(() => "");
        console.error("Fal Wait2 Seedance result error", resultRes.status, errBody.slice(0, 500));
        throw new https_1.HttpsError("internal", "Video generation failed. Please try again.");
    }
    const resultJson = (await resultRes.json());
    const videoUrl = resultJson.video?.url?.trim() ||
        resultJson.data?.video?.url?.trim() ||
        "";
    if (!videoUrl) {
        throw new https_1.HttpsError("internal", "Video generation returned no video.");
    }
    return { videoUrl, requestId };
}
async function callFalPresetPersonalizedImage(params) {
    const response = await fetch(FAL_PRESET_IMAGE_ENDPOINT, {
        method: "POST",
        headers: {
            Authorization: `Key ${params.apiKey}`,
            "Content-Type": "application/json",
        },
        body: JSON.stringify({
            prompt: params.prompt,
            // Image 1 = scene blueprint, Image 2 = identity.
            image_urls: [params.presetImageUrl, params.profilePhotoUrl],
            aspect_ratio: "9:16",
            num_images: 1,
            output_format: "jpeg",
            safety_tolerance: "2",
        }),
    });
    if (!response.ok) {
        const body = await response.text().catch(() => "");
        console.error("Fal Wait2 preset image error", response.status, body.slice(0, 500));
        const lower = body.toLowerCase();
        if (response.status === 401 ||
            response.status === 403 ||
            lower.includes("exhausted balance") ||
            lower.includes("user is locked")) {
            throw new https_1.HttpsError("failed-precondition", "AI image generation is temporarily unavailable. Please try again later.");
        }
        throw new https_1.HttpsError("internal", "We couldn't personalize this preset image right now. Please try again in a moment.");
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
            metadata: { purpose: "wait2PresetPersonalizedImage" },
        },
        resumable: false,
    });
    const token = (0, crypto_1.randomUUID)();
    await file.setMetadata({
        metadata: {
            firebaseStorageDownloadTokens: token,
            purpose: "wait2PresetPersonalizedImage",
        },
    });
    const encoded = encodeURIComponent(params.storagePath);
    return {
        downloadUrl: `https://firebasestorage.googleapis.com/v0/b/${bucket().name}/o/` +
            `${encoded}?alt=media&token=${token}`,
    };
}
/**
 * Video presets — identity replacement on the original clip.
 *
 * Fal documents `kling/v4/video-to-video/edit` as "Edit a video with Kling 4.0
 * Omni Video (the input is the base video)": `video_url` is @Video1, reference
 * photos are @Image1…, and `keep_audio` preserves the source soundtrack. That is
 * a real source-video edit endpoint, unlike reference-to-video (which only uses
 * references as inspiration), so it is the only model used for video presets.
 */
const FAL_PRESET_EDIT_MODEL_ID = "kling/v4/video-to-video/edit";
const FAL_PRESET_EDIT_QUEUE_BASE = `https://queue.fal.run/${FAL_PRESET_EDIT_MODEL_ID}`;
function pickWait2Source(preset) {
    if (preset.mediaType === "video") {
        if (!preset.videoUrl) {
            throw new https_1.HttpsError("failed-precondition", "This preset has no source video to edit.");
        }
        return { kind: "video", url: preset.videoUrl };
    }
    if (!preset.imageUrl) {
        throw new https_1.HttpsError("failed-precondition", "This preset has no source image to personalize.");
    }
    return { kind: "image", url: preset.imageUrl };
}
/**
 * Identity-swap prompt for Kling video-to-video/edit.
 * @Video1 = original preset clip, @Image1 = profile photograph.
 */
function buildWait2PresetVideoEditPrompt(input) {
    const name = input.fumblerName.trim() || "the Fumbler";
    const title = input.title.trim() || "this adventure";
    const place = input.place.trim() || "the original location";
    const note = input.note.trim() || "the original action";
    const subtitle = input.subtitle.trim() || "the original mood";
    const prompt = [
        "Create an 8-second photorealistic vertical 9:16 video using the supplied original preset video @Video1 as the primary visual and motion reference.",
        "",
        "IDENTITY REPLACEMENT:",
        `The supplied profile photograph @Image1 belongs to ${name}. Replace the original human subject in the preset video @Video1 with ${name}, using the photograph @Image1 as the identity reference.`,
        "",
        `Preserve ${name}'s recognizable facial identity, facial structure, skin tone, hairstyle, and other defining features throughout the entire video. The resulting person must consistently look like the person in the supplied photograph @Image1.`,
        "",
        "ORIGINAL VIDEO PRESERVATION:",
        "Treat the original preset video @Video1 as the source blueprint. Preserve its original scene, environment, background, subject positioning, body movement, gestures, action, camera movement, framing, shot composition, timing, and visual atmosphere as closely as the model allows.",
        "",
        `The replacement person (${name}) must perform the same action as the original person. Match the original subject's body orientation, movement, interaction with the environment, and timing.`,
        "",
        "Do not invent a different story, location, activity, or sequence of events. Do not turn the preset into a loosely inspired recreation.",
        "",
        "NATURAL HUMAN MOVEMENT:",
        "Maintain realistic anatomy, natural facial expressions, believable body movement, accurate hand and finger positioning, and consistent proportions.",
        "",
        "Ensure the replacement person's face remains stable during movement, including head turns, changes in expression, and camera movement.",
        "",
        "Avoid unnatural facial animation, identity drift, distorted hands, duplicated body parts, flickering, sudden appearance changes, and artificial-looking motion.",
        "",
        "SCENE CONTEXT:",
        `Preset: ${title}`,
        `Location: ${place}`,
        `Action context: ${note}`,
        `Mood: ${subtitle}`,
        "",
        "Use this information to reinforce the original preset's intended scene. It must not override the original video's visual composition or action.",
        "",
        "CAMERA AND VISUAL QUALITY:",
        "Preserve the source video's camera perspective, movement, lighting direction, depth of field, and cinematic style. Maintain temporal consistency between frames.",
        "",
        "OUTPUT:",
        "- Duration: 8 seconds.",
        "- Aspect ratio: 9:16 vertical portrait.",
        "- Photorealistic cinematic quality.",
        "- One consistent replacement identity throughout.",
        "- No unnecessary scene transitions.",
        "- No added people or unrelated activities.",
        "- No text overlays, logos, captions, or watermarks.",
        "",
        "PRIORITY ORDER:",
        "1. Accurate replacement of the original human identity.",
        "2. Preservation of the original video's action and movement.",
        "3. Preservation of the original environment and camera composition.",
        "4. Natural human anatomy and realistic motion.",
        "5. Consistent cinematic quality.",
    ].join("\n");
    return prompt.length <= FAL_VIDEO_PROMPT_MAX_CHARS
        ? prompt
        : prompt.slice(0, FAL_VIDEO_PROMPT_MAX_CHARS);
}
async function callFalPresetVideoEdit(params) {
    const body = {
        prompt: params.prompt,
        // @Video1 — the base clip that is edited.
        video_url: params.presetVideoUrl,
        // @Image1 — identity reference.
        image_urls: [params.profilePhotoUrl],
        duration: VIDEO_DURATION_SECONDS,
        aspect_ratio: VIDEO_ASPECT_RATIO,
        resolution: "1080p",
        // Keep the original soundtrack (cannot be combined with cloned voices).
        keep_audio: true,
    };
    const submitRes = await fetch(FAL_PRESET_EDIT_QUEUE_BASE, {
        method: "POST",
        headers: {
            Authorization: `Key ${params.apiKey}`,
            "Content-Type": "application/json",
        },
        body: JSON.stringify(body),
    });
    if (!submitRes.ok) {
        const errBody = await submitRes.text().catch(() => "");
        console.error("Fal Wait2 preset video-edit submit error", submitRes.status, errBody.slice(0, 800));
        const lower = errBody.toLowerCase();
        if (submitRes.status === 401 ||
            submitRes.status === 403 ||
            lower.includes("exhausted balance") ||
            lower.includes("user is locked")) {
            throw new https_1.HttpsError("failed-precondition", "AI video generation is temporarily unavailable. Our video provider has no credit left — please try again later.");
        }
        throw new https_1.HttpsError("internal", "Video generation failed. Please try again.");
    }
    const submitted = (await submitRes.json());
    const requestId = String(submitted.request_id ?? "").trim();
    if (!requestId) {
        throw new https_1.HttpsError("internal", "Video provider returned no request id.");
    }
    const statusUrl = String(submitted.status_url ?? "").trim() ||
        `${FAL_PRESET_EDIT_QUEUE_BASE}/requests/${requestId}/status`;
    const resultUrl = String(submitted.response_url ?? "").trim() ||
        `${FAL_PRESET_EDIT_QUEUE_BASE}/requests/${requestId}`;
    const deadline = Date.now() + 8 * 60 * 1000;
    let delayMs = 2500;
    let completed = false;
    while (Date.now() < deadline) {
        await sleep(delayMs);
        delayMs = Math.min(delayMs + 500, 8000);
        const statusRes = await fetch(`${statusUrl}?logs=0`, {
            method: "GET",
            headers: { Authorization: `Key ${params.apiKey}` },
        });
        if (!statusRes.ok)
            continue;
        const statusJson = (await statusRes.json());
        const status = String(statusJson.status ?? "").toUpperCase();
        if (status === "COMPLETED") {
            completed = true;
            break;
        }
        if (status === "FAILED" || status === "CANCELLED" || status === "ERROR") {
            throw new https_1.HttpsError("internal", "Video generation failed. Please try again.");
        }
    }
    if (!completed) {
        throw new https_1.HttpsError("deadline-exceeded", "Video generation took too long. Please try again.");
    }
    const resultRes = await fetch(resultUrl, {
        method: "GET",
        headers: { Authorization: `Key ${params.apiKey}` },
    });
    if (!resultRes.ok) {
        const errBody = await resultRes.text().catch(() => "");
        console.error("Fal Wait2 preset video-edit result error", resultRes.status, errBody.slice(0, 500));
        throw new https_1.HttpsError("internal", "Video generation failed. Please try again.");
    }
    const resultJson = (await resultRes.json());
    const videoUrl = resultJson.video?.url?.trim() ||
        resultJson.data?.video?.url?.trim() ||
        "";
    if (!videoUrl) {
        throw new https_1.HttpsError("internal", "Video generation returned no video.");
    }
    return { videoUrl, requestId };
}
/**
 * Wait 2 — Preset video (no camera / no upload).
 *
 * Image presets
 *   Stage 1: personalize preset still (Kontext multi) with profile identity.
 *   Stage 2: animate personalized still (Kling reference-to-video) + optional voice.
 * Video presets
 *   Single stage: identity edit of the original clip (Kling video-to-video/edit).
 * Single coin charge for the whole workflow, refunded on any failure.
 */
exports.generateWait2PresetAiVideo = (0, https_1.onCall)({
    invoker: "public",
    enforceAppCheck: false,
    secrets: [aiImageMemory_1.falKey],
    timeoutSeconds: 540,
    memory: "2GiB",
}, async (request) => {
    const uid = requireAuth(request);
    // Only the document id is accepted; the server resolves everything else.
    const presetIdInput = String(request.data?.presetId ?? "").trim();
    // Server resolves preset from Firestore — never trust client media URLs.
    const preset = await (0, presetResolve_1.resolveWait2Preset)(presetIdInput);
    const presetId = preset.id;
    // Image presets: personalize still → animate. Video presets: identity edit
    // of the original clip (Kling video-to-video/edit).
    const source = pickWait2Source(preset);
    const title = preset.title;
    const subtitle = preset.subtitle;
    const place = preset.place;
    const note = preset.note;
    const ownerSnap = await db.collection("users").doc(uid).get();
    if (!ownerSnap.exists) {
        throw new https_1.HttpsError("not-found", "User profile missing.");
    }
    const owner = ownerSnap.data();
    const ownerPhoto = String(owner.photoUrl ?? "").trim();
    if (!isHttpUrl(ownerPhoto)) {
        throw new https_1.HttpsError("failed-precondition", "Add a profile photo before generating a Wait 2 preset video.");
    }
    const creationId = (0, crypto_1.randomUUID)();
    const creationRef = db
        .collection("users")
        .doc(uid)
        .collection("wait2Creations")
        .doc(creationId);
    const fumblerName = String(owner.name ?? "Fumbler");
    const scenePrompt = [title, place, note, subtitle].filter(Boolean).join(". ");
    const isVideoPreset = source.kind === "video";
    const imagePrompt = isVideoPreset
        ? ""
        : buildWait2PresetImagePrompt({
            title,
            subtitle,
            place,
            note,
            fumblerName,
        });
    const editPrompt = isVideoPreset
        ? buildWait2PresetVideoEditPrompt({
            title,
            subtitle,
            place,
            note,
            fumblerName,
        })
        : "";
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
            creationType: "preset_video",
            sourceMode: "preset",
            presetId,
            presetMediaType: source.kind,
            prompt: scenePrompt,
            imagePrompt: imagePrompt || null,
            title,
            subtitle,
            place,
            note,
            referenceImageUrls: source.kind === "image" ? [source.url] : [],
            referenceVideoUrls: source.kind === "video" ? [source.url] : [],
            sourceMediaUrls: [ownerPhoto],
            outputImageUrl: null,
            outputVideoUrl: null,
            status: "pending",
            stage: source.kind === "video" ? "edit_video" : "personalize_image",
            tokenCost: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            imageModelId: source.kind === "image" ? FAL_PRESET_IMAGE_MODEL_ID : null,
            modelId: FAL_SEEDANCE_MODEL_ID,
            refunded: false,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
    });
    const apiKey = aiImageMemory_1.falKey.value();
    // ── Video presets: single-stage identity edit of the original clip ──
    if (source.kind === "video") {
        try {
            await creationRef.set({
                status: "running",
                stage: "edit_video",
                // keep_audio preserves the source soundtrack, so no cloned voice.
                ownerVoiceBound: false,
                spokenLine: null,
                videoPrompt: editPrompt,
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
            const edited = await callFalPresetVideoEdit({
                apiKey,
                prompt: editPrompt,
                presetVideoUrl: source.url,
                profilePhotoUrl: ownerPhoto,
            });
            const storagePath = `users/${uid}/wait2/${creationId}/output.mp4`;
            const storedVideo = await copyRemoteVideoToStorage({
                sourceUrl: edited.videoUrl,
                storagePath,
            });
            await creationRef.set({
                status: "succeeded",
                stage: "completed",
                outputVideoUrl: storedVideo.downloadUrl,
                storagePath,
                falRequestId: edited.requestId ?? null,
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                completedAt: admin.firestore.FieldValue.serverTimestamp(),
            }, { merge: true });
            return {
                creationId,
                status: "succeeded",
                outputImageUrl: null,
                outputVideoUrl: storedVideo.downloadUrl,
                storagePath,
                presetId,
                tokenCost: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
                imageModelId: null,
                modelId: FAL_PRESET_EDIT_MODEL_ID,
            };
        }
        catch (error) {
            console.error("generateWait2PresetAiVideo (video edit) failed", error);
            await refundTokens({
                uid,
                amount: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
                creationRef,
                reason: "generation_failed",
            });
            if (error instanceof https_1.HttpsError)
                throw error;
            throw new https_1.HttpsError("internal", "Video generation failed. Tokens were refunded.");
        }
    }
    // ── Image presets: personalize still → Seedance 2.5, 5s, 720p ─────
    try {
        const videoPrompt = buildWait2PresetSeedancePrompt({
            title,
            note,
        });
        await creationRef.set({
            status: "running",
            stage: "personalize_image",
            ownerVoiceBound: false,
            spokenLine: null,
            videoPrompt,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        // ── Stage 1: personalized preset still ──────────────────────────
        const personalized = await callFalPresetPersonalizedImage({
            apiKey,
            prompt: imagePrompt,
            presetImageUrl: source.url,
            profilePhotoUrl: ownerPhoto,
        });
        const imageStoragePath = `users/${uid}/wait2/${creationId}/personalized.jpg`;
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
        // ── Stage 2: Seedance 2.5, 5 seconds, 720p ───────────────────────
        const fal = await callFalSeedancePresetVideo({
            apiKey,
            prompt: videoPrompt,
            imageUrl: storedImage.downloadUrl,
        });
        const storagePath = `users/${uid}/wait2/${creationId}/output.mp4`;
        const storedVideo = await copyRemoteVideoToStorage({
            sourceUrl: fal.videoUrl,
            storagePath,
        });
        await creationRef.set({
            status: "succeeded",
            stage: "completed",
            outputVideoUrl: storedVideo.downloadUrl,
            storagePath,
            falRequestId: fal.requestId ?? null,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            completedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        return {
            creationId,
            status: "succeeded",
            outputImageUrl: storedImage.downloadUrl,
            outputVideoUrl: storedVideo.downloadUrl,
            storagePath,
            presetId,
            tokenCost: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            imageModelId: FAL_PRESET_IMAGE_MODEL_ID,
            modelId: FAL_SEEDANCE_MODEL_ID,
        };
    }
    catch (error) {
        console.error("generateWait2PresetAiVideo failed", error);
        await refundTokens({
            uid,
            amount: aiVideoMemory_1.VIDEO_GENERATION_TOKEN_COST,
            creationRef,
            reason: "generation_failed",
        });
        if (error instanceof https_1.HttpsError)
            throw error;
        throw new https_1.HttpsError("internal", "Video generation failed. Tokens were refunded.");
    }
});
//# sourceMappingURL=aiWait2Video.js.map