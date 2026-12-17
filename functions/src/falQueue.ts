import * as admin from "firebase-admin";
import { HttpsError } from "firebase-functions/v2/https";

/**
 * Production video stays on the model each flow already submits.
 * Kling O3 Standard is not a production endpoint. These ids exist so a
 * benchmark can compare Standard with Pro without changing live traffic.
 */
export const KLING_O3_PRO_MODEL_ID =
  "fal-ai/kling-video/o3/pro/reference-to-video";
export const KLING_O3_STANDARD_MODEL_ID =
  "fal-ai/kling-video/o3/standard/reference-to-video";

/**
 * Animates a still without resending profile photos.
 * Seedance 2.5 image-to-video accepted the queue, then its output checker
 * rejected every clip. This is the request that completed those same stills.
 */
export const KLING_V4_IMAGE_TO_VIDEO_MODEL_ID = "kling/v4/image-to-video";

export function klingStillToVideoInput(
  prompt: string,
  startImageUrl: string
): Record<string, unknown> {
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
export const KLING_V4_REFERENCE_TO_VIDEO_MODEL_ID =
  "kling/v4/reference-to-video";

export function klingPortraitFromStillInput(
  prompt: string,
  stillImageUrl: string
): Record<string, unknown> {
  return {
    prompt,
    image_urls: [stillImageUrl],
    aspect_ratio: "9:16",
    duration: 8,
    resolution: "1080p",
  };
}

export type VideoJobKind = "meeting" | "playground" | "wait2" | "wait2Preset";

const MSG_VIDEO_UNAVAILABLE =
  "We couldn't create this video right now. Please try again in a moment.";
const MSG_VIDEO_CONTENT =
  "This video was blocked by a content checker. Try a different photo or prompt.";
const MSG_VIDEO_PROVIDER_CREDIT =
  "AI video generation is temporarily unavailable. Please try again later.";

function webhookUrl(): string {
  const project =
    process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT || "fumble-2026";
  return `https://us-central1-${project}.cloudfunctions.net/falVideoWebhook`;
}

export function mapFalSubmitError(status: number, body: string): HttpsError {
  const lower = body.toLowerCase();
  if (
    status === 401 ||
    status === 403 ||
    lower.includes("exhausted balance") ||
    lower.includes("user is locked") ||
    lower.includes("no credit")
  ) {
    return new HttpsError("failed-precondition", MSG_VIDEO_PROVIDER_CREDIT);
  }
  if (
    lower.includes("content_policy_violation") ||
    lower.includes("content policy") ||
    lower.includes("model_moderated")
  ) {
    return new HttpsError("failed-precondition", MSG_VIDEO_CONTENT);
  }
  return new HttpsError("internal", MSG_VIDEO_UNAVAILABLE);
}

/**
 * Submit a Fal queue job and persist the request id. The callable returns
 * immediately. falVideoWebhook finishes the Firestore record.
 */
export async function enqueueVideoJob(params: {
  apiKey: string;
  modelId: string;
  input: Record<string, unknown>;
  kind: VideoJobKind;
  ownerUid: string;
  peerUid?: string | null;
  generationId: string;
  generationPath: string;
  tokenCost: number;
  storagePath: string;
  stillImageUrl?: string | null;
}): Promise<{ requestId: string }> {
  const modelId = params.modelId.trim();
  const submitUrl =
    `https://queue.fal.run/${modelId}` +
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
    console.error(
      "Fal queue submit error",
      params.kind,
      modelId,
      submitRes.status,
      errBody.slice(0, 800)
    );
    throw mapFalSubmitError(submitRes.status, errBody);
  }

  const submitted = (await submitRes.json()) as {
    request_id?: string;
    status_url?: string;
    response_url?: string;
  };
  const requestId = String(submitted.request_id ?? "").trim();
  if (!requestId) {
    throw new HttpsError("internal", MSG_VIDEO_UNAVAILABLE);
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
  batch.set(
    generationRef,
    {
      status: "running",
      falRequestId: requestId,
      modelId,
      storagePath: params.storagePath,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    },
    { merge: true }
  );
  await batch.commit();
  console.info("Fal video queued", {
    kind: params.kind,
    modelId,
    requestId,
    generationId: params.generationId,
  });
  return { requestId };
}
