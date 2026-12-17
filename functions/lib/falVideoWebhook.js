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
exports.falVideoWebhook = void 0;
const crypto_1 = require("crypto");
const crypto_2 = require("crypto");
const admin = __importStar(require("firebase-admin"));
const https_1 = require("firebase-functions/v2/https");
const aiImageMemory_1 = require("./aiImageMemory");
const aiVideoMemory_1 = require("./aiVideoMemory");
const JWKS_URL = "https://rest.fal.ai/.well-known/jwks.json";
const MAX_SKEW_SECONDS = 300;
const JWKS_TTL_MS = 24 * 60 * 60 * 1000;
const MSG_VIDEO_CONTENT = "This video was blocked by a content checker. Try a different photo or prompt.";
const MSG_VIDEO_FAILED_REFUNDED = "Video generation failed. Tokens were refunded.";
let cachedJwks = null;
function header(headers, name) {
    const value = headers[name] ?? headers[name.toLowerCase()];
    if (Array.isArray(value))
        return String(value[0] ?? "").trim();
    return String(value ?? "").trim();
}
async function falPublicKeys() {
    const now = Date.now();
    if (cachedJwks && now - cachedJwks.fetchedAt < JWKS_TTL_MS) {
        return cachedJwks.keys;
    }
    const res = await fetch(JWKS_URL);
    if (!res.ok) {
        throw new Error(`Fal JWKS fetch failed (${res.status})`);
    }
    const body = (await res.json());
    const keys = [];
    for (const jwk of body.keys ?? []) {
        if (jwk.kty !== "OKP" || !jwk.x)
            continue;
        keys.push((0, crypto_1.createPublicKey)({
            key: { kty: "OKP", crv: jwk.crv ?? "Ed25519", x: jwk.x },
            format: "jwk",
        }));
    }
    if (keys.length === 0) {
        throw new Error("Fal JWKS contained no Ed25519 keys");
    }
    cachedJwks = { fetchedAt: now, keys };
    return keys;
}
async function verifyFalSignature(params) {
    const requestId = header(params.headers, "x-fal-webhook-request-id");
    const userId = header(params.headers, "x-fal-webhook-user-id");
    const timestamp = header(params.headers, "x-fal-webhook-timestamp");
    const signatureHex = header(params.headers, "x-fal-webhook-signature");
    if (!requestId || !userId || !timestamp || !signatureHex) {
        return { ok: false, retry: false };
    }
    const ts = Number(timestamp);
    if (!Number.isFinite(ts))
        return { ok: false, retry: false };
    if (Math.abs(Date.now() / 1000 - ts) > MAX_SKEW_SECONDS) {
        return { ok: false, retry: false };
    }
    let signature;
    try {
        signature = Buffer.from(signatureHex, "hex");
    }
    catch {
        return { ok: false, retry: false };
    }
    if (signature.length !== 64)
        return { ok: false, retry: false };
    const bodyHash = (0, crypto_1.createHash)("sha256").update(params.rawBody).digest("hex");
    const message = Buffer.from(`${requestId}\n${userId}\n${timestamp}\n${bodyHash}`, "utf8");
    let keys;
    try {
        keys = await falPublicKeys();
    }
    catch (error) {
        console.error("Fal webhook JWKS unavailable", error);
        return { ok: false, retry: true };
    }
    for (const key of keys) {
        if ((0, crypto_1.verify)(null, message, key, signature)) {
            return { ok: true, requestId };
        }
    }
    return { ok: false, retry: false };
}
function videoUrlFromPayload(body) {
    const payload = (body.payload ?? body);
    const direct = payload.video;
    const nested = payload.data
        ?.video;
    return String(direct?.url ?? nested?.url ?? "").trim();
}
function errorText(body) {
    const parts = [];
    const push = (value) => {
        if (typeof value === "string" && value.trim())
            parts.push(value.trim());
        else if (value && typeof value === "object" && !Array.isArray(value)) {
            const record = value;
            const line = `${record.type ?? ""} ${record.message ?? record.msg ?? ""}`.trim();
            if (line)
                parts.push(line);
        }
    };
    push(body.error);
    push(body.payload_error);
    const payload = body.payload;
    if (payload && typeof payload === "object") {
        const record = payload;
        push(record.error);
        collectDetail(record.detail, parts);
    }
    collectDetail(body.detail, parts);
    if (typeof payload === "string" && payload.trim())
        parts.push(payload.trim());
    return parts.join(" ").slice(0, 500);
}
function collectDetail(detail, parts) {
    if (!Array.isArray(detail))
        return;
    for (const item of detail) {
        if (!item || typeof item !== "object")
            continue;
        const record = item;
        const line = `${record.type ?? ""} ${record.msg ?? record.message ?? ""}`.trim();
        if (line)
            parts.push(line);
    }
}
function userFacingError(raw) {
    const lower = raw.toLowerCase();
    if (lower.includes("content_policy") ||
        lower.includes("content policy") ||
        lower.includes("model_moderated") ||
        lower.includes("sensitive content")) {
        return MSG_VIDEO_CONTENT;
    }
    return MSG_VIDEO_FAILED_REFUNDED;
}
async function copyVideo(params) {
    const res = await fetch(params.sourceUrl);
    if (!res.ok) {
        throw new Error(`Could not download video (${res.status})`);
    }
    const contentType = res.headers.get("content-type") || "video/mp4";
    const buffer = Buffer.from(await res.arrayBuffer());
    const file = admin.storage().bucket().file(params.storagePath);
    await file.save(buffer, {
        metadata: { contentType, metadata: { purpose: "aiVideo" } },
        resumable: false,
    });
    const token = (0, crypto_2.randomUUID)();
    await file.setMetadata({
        metadata: { firebaseStorageDownloadTokens: token, purpose: "aiVideo" },
    });
    const encoded = encodeURIComponent(params.storagePath);
    const bucketName = admin.storage().bucket().name;
    return (`https://firebasestorage.googleapis.com/v0/b/${bucketName}/o/` +
        `${encoded}?alt=media&token=${token}`);
}
async function fetchResult(params) {
    const res = await fetch(params.responseUrl, {
        headers: { Authorization: `Key ${params.apiKey}` },
    });
    const json = (await res.json().catch(() => ({})));
    if (!res.ok) {
        return { url: "", errorText: errorText(json) };
    }
    return { url: videoUrlFromPayload(json), errorText: errorText(json) };
}
/**
 * Fal queue completion. Signature is checked against Fal's Ed25519 JWKS.
 * A repeated delivery cannot create a second video or charge coins again.
 */
exports.falVideoWebhook = (0, https_1.onRequest)({
    invoker: "public",
    timeoutSeconds: 120,
    memory: "1GiB",
    secrets: [aiImageMemory_1.falKey],
}, async (req, res) => {
    if (req.method !== "POST") {
        res.status(405).send("Method not allowed");
        return;
    }
    const rawBody = req.rawBody;
    if (!rawBody || rawBody.length === 0) {
        res.status(400).send("Missing body");
        return;
    }
    const verified = await verifyFalSignature({
        headers: req.headers,
        rawBody,
    });
    if (!verified.ok) {
        res.status(verified.retry ? 503 : 401).send("Unauthorized");
        return;
    }
    let body = {};
    try {
        body = JSON.parse(rawBody.toString("utf8"));
    }
    catch {
        res.status(400).send("Invalid JSON");
        return;
    }
    const db = admin.firestore();
    const requestId = verified.requestId;
    const jobRef = db.collection("videoJobs").doc(requestId);
    const jobSnap = await jobRef.get();
    if (!jobSnap.exists) {
        console.warn("Fal webhook for unknown request", requestId);
        res.status(503).send("Job not ready");
        return;
    }
    const job = jobSnap.data();
    if (job.status === "succeeded" || job.status === "failed") {
        res.status(200).send("OK");
        return;
    }
    const generationPath = String(job.generationPath ?? "");
    const generationRef = db.doc(generationPath);
    const genSnap = await generationRef.get();
    const currentRequest = String(genSnap.data()?.falRequestId ?? "");
    if (currentRequest && currentRequest !== requestId) {
        console.info("Ignoring stale Fal webhook", { requestId, currentRequest });
        res.status(200).send("OK");
        return;
    }
    const status = String(body.status ?? "").toUpperCase();
    const failed = status === "ERROR" || status === "FAILED";
    let providerError = errorText(body);
    if (failed) {
        console.info("Fal video webhook rejected", {
            requestId,
            status,
            reason: providerError.slice(0, 180),
        });
        await refundJob({
            jobRef,
            generationRef,
            ownerUid: String(job.ownerUid ?? ""),
            amount: Number(job.tokenCost ?? 0),
            message: userFacingError(providerError),
        });
        res.status(200).send("OK");
        return;
    }
    let sourceUrl = videoUrlFromPayload(body);
    if (!sourceUrl) {
        const responseUrl = String(job.responseUrl ?? "").trim();
        if (responseUrl) {
            const result = await fetchResult({
                responseUrl,
                apiKey: aiImageMemory_1.falKey.value(),
            });
            sourceUrl = result.url;
            if (!providerError)
                providerError = result.errorText;
        }
    }
    if (!sourceUrl) {
        console.info("Fal video webhook had no video", {
            requestId,
            status,
            reason: providerError.slice(0, 180),
        });
        await refundJob({
            jobRef,
            generationRef,
            ownerUid: String(job.ownerUid ?? ""),
            amount: Number(job.tokenCost ?? 0),
            message: userFacingError(providerError),
        });
        res.status(200).send("OK");
        return;
    }
    const storagePath = String(job.storagePath ?? "").trim();
    if (!storagePath) {
        res.status(500).send("Job missing storage path");
        return;
    }
    let downloadUrl = "";
    try {
        downloadUrl = await copyVideo({ sourceUrl, storagePath });
    }
    catch (error) {
        console.error("Fal webhook video copy failed", requestId, error);
        res.status(500).send("Copy failed");
        return;
    }
    const kind = String(job.kind ?? "");
    const videoField = kind === "meeting" ? "videoUrl" : "outputVideoUrl";
    const applied = await db.runTransaction(async (tx) => {
        const freshJob = await tx.get(jobRef);
        const freshGen = await tx.get(generationRef);
        if (freshJob.data()?.status === "succeeded")
            return false;
        if (freshGen.data()?.status === "succeeded")
            return false;
        const bound = String(freshGen.data()?.falRequestId ?? "");
        if (bound && bound !== requestId)
            return false;
        const now = admin.firestore.FieldValue.serverTimestamp();
        tx.set(jobRef, {
            status: "succeeded",
            videoUrl: downloadUrl,
            updatedAt: now,
            completedAt: now,
        }, { merge: true });
        tx.set(generationRef, {
            status: "succeeded",
            stage: "completed",
            [videoField]: downloadUrl,
            storagePath,
            falRequestId: requestId,
            modelId: job.modelId ?? null,
            updatedAt: now,
            completedAt: now,
        }, { merge: true });
        return true;
    });
    if (applied && kind === "meeting") {
        try {
            await (0, aiVideoMemory_1.lockSucceededVideoGeneration)({
                uid: String(job.ownerUid),
                peerUid: String(job.peerUid ?? ""),
                generationId: String(job.generationId),
            });
        }
        catch (error) {
            console.error("Meeting video lock failed", requestId, error);
        }
    }
    res.status(200).send("OK");
});
async function refundJob(params) {
    const db = admin.firestore();
    await db.runTransaction(async (tx) => {
        const genSnap = await tx.get(params.generationRef);
        const jobSnap = await tx.get(params.jobRef);
        if (!genSnap.exists)
            return;
        const gen = genSnap.data();
        if (gen.refunded === true || gen.status === "succeeded")
            return;
        if (jobSnap.data()?.status === "succeeded")
            return;
        const bound = String(gen.falRequestId ?? "");
        const jobId = params.jobRef.id;
        if (bound && bound !== jobId)
            return;
        const userRef = db.collection("users").doc(params.ownerUid);
        const userSnap = await tx.get(userRef);
        const coins = Number(userSnap.data()?.aiCoins ?? 0);
        const amount = Number.isFinite(params.amount) ? params.amount : 0;
        const now = admin.firestore.FieldValue.serverTimestamp();
        if (amount > 0) {
            tx.update(userRef, { aiCoins: coins + amount, updatedAt: now });
        }
        tx.set(params.generationRef, {
            status: "failed",
            refunded: true,
            refundReason: "generation_failed",
            errorMessage: params.message,
            updatedAt: now,
        }, { merge: true });
        tx.set(params.jobRef, { status: "failed", refunded: true, errorMessage: params.message, updatedAt: now }, { merge: true });
    });
}
//# sourceMappingURL=falVideoWebhook.js.map