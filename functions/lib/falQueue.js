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
exports.KLING_V4_REFERENCE_TO_VIDEO_MODEL_ID = exports.KLING_V4_IMAGE_TO_VIDEO_MODEL_ID = exports.KLING_O3_STANDARD_MODEL_ID = exports.KLING_O3_PRO_MODEL_ID = void 0;
exports.klingStillToVideoInput = klingStillToVideoInput;
exports.klingPortraitFromStillInput = klingPortraitFromStillInput;
exports.mapFalSubmitError = mapFalSubmitError;
exports.enqueueVideoJob = enqueueVideoJob;
const admin = __importStar(require("firebase-admin"));
const https_1 = require("firebase-functions/v2/https");
/**
 * Production video stays on the model each flow already submits.
 * Kling O3 Standard is not a production endpoint. These ids exist so a
 * benchmark can compare Standard with Pro without changing live traffic.
 */
exports.KLING_O3_PRO_MODEL_ID = "fal-ai/kling-video/o3/pro/reference-to-video";
exports.KLING_O3_STANDARD_MODEL_ID = "fal-ai/kling-video/o3/standard/reference-to-video";
/**
 * Animates a still without resending profile photos.
 * Seedance 2.5 image-to-video accepted the queue, then its output checker
 * rejected every clip. This is the request that completed those same stills.
 */
exports.KLING_V4_IMAGE_TO_VIDEO_MODEL_ID = "kling/v4/image-to-video";
function klingStillToVideoInput(prompt, startImageUrl) {
    return {
        prompt,
        start_image_url: startImageUrl,
        duration: 8,
        resolution: "1080p",
    };
}
/**
 * Portrait clip from a landscape still.
 * Image-to-video has no aspect field and copies the still. Reference-to-video
 * can keep that still as @Image1 and output 9:16.
 */
exports.KLING_V4_REFERENCE_TO_VIDEO_MODEL_ID = "kling/v4/reference-to-video";
function klingPortraitFromStillInput(prompt, stillImageUrl) {
    return {
        prompt,
        image_urls: [stillImageUrl],
        aspect_ratio: "9:16",
        duration: 8,
        resolution: "1080p",
    };
}
const MSG_VIDEO_UNAVAILABLE = "We couldn't create this video right now. Please try again in a moment.";
const MSG_VIDEO_CONTENT = "This video was blocked by a content checker. Try a different photo or prompt.";
const MSG_VIDEO_PROVIDER_CREDIT = "AI video generation is temporarily unavailable. Please try again later.";
function webhookUrl() {
    const project = process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT || "fumble-2026";
    return `https://us-central1-${project}.cloudfunctions.net/falVideoWebhook`;
}
function mapFalSubmitError(status, body) {
    const lower = body.toLowerCase();
    if (status === 401 ||
        status === 403 ||
        lower.includes("exhausted balance") ||
        lower.includes("user is locked") ||
        lower.includes("no credit")) {
        return new https_1.HttpsError("failed-precondition", MSG_VIDEO_PROVIDER_CREDIT);
    }
    if (lower.includes("content_policy_violation") ||
        lower.includes("content policy") ||
        lower.includes("model_moderated")) {
        return new https_1.HttpsError("failed-precondition", MSG_VIDEO_CONTENT);
    }
    return new https_1.HttpsError("internal", MSG_VIDEO_UNAVAILABLE);
}
/**
 * Submit a Fal queue job and persist the request id. The callable returns
 * immediately. falVideoWebhook finishes the Firestore record.
 */
async function enqueueVideoJob(params) {
    const modelId = params.modelId.trim();
    const submitUrl = `https://queue.fal.run/${modelId}` +
        `?fal_webhook=${encodeURIComponent(webhookUrl())}`;
    const submitRes = await fetch(submitUrl, {
        method: "POST",
        headers: {
            Authorization: `Key ${params.apiKey}`,
            "Content-Type": "application/json",
        },
        body: JSON.stringify(params.input),
    });
    if (!submitRes.ok) {
        const errBody = await submitRes.text().catch(() => "");
        console.error("Fal queue submit error", params.kind, modelId, submitRes.status, errBody.slice(0, 800));
        throw mapFalSubmitError(submitRes.status, errBody);
    }
    const submitted = (await submitRes.json());
    const requestId = String(submitted.request_id ?? "").trim();
    if (!requestId) {
        throw new https_1.HttpsError("internal", MSG_VIDEO_UNAVAILABLE);
    }
    const db = admin.firestore();
    const generationRef = db.doc(params.generationPath);
    const jobRef = db.collection("videoJobs").doc(requestId);
    const batch = db.batch();
    batch.set(jobRef, {
        falRequestId: requestId,
        kind: params.kind,
        ownerUid: params.ownerUid,
        peerUid: params.peerUid ?? null,
        generationId: params.generationId,
        generationPath: params.generationPath,
        modelId,
        status: "running",
        tokenCost: params.tokenCost,
        storagePath: params.storagePath,
        stillImageUrl: params.stillImageUrl ?? null,
        statusUrl: String(submitted.status_url ?? "").trim() || null,
        responseUrl: String(submitted.response_url ?? "").trim() || null,
        refunded: false,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    batch.set(generationRef, {
        status: "running",
        falRequestId: requestId,
        modelId,
        storagePath: params.storagePath,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    await batch.commit();
    console.info("Fal video queued", {
        kind: params.kind,
        modelId,
        requestId,
        generationId: params.generationId,
    });
    return { requestId };
}
//# sourceMappingURL=falQueue.js.map