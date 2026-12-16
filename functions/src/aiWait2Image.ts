import * as admin from "firebase-admin";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { randomUUID } from "crypto";
import { falKey, IMAGE_GENERATION_TOKEN_COST } from "./aiImageMemory";
import { assertMeaningfulAiPrompt } from "./aiPromptValidation";

const db = admin.firestore();
const bucket = () => admin.storage().bucket();

/** Text-to-image (no refs). */
const FAL_T2I_MODEL = "google/nano-banana-2.1";
/** Image + reference guidance (1+ refs). */
const FAL_REF_MODEL = "google/nano-banana-2.1/edit";
const MAX_REFS = 4;
const MIN_PROMPT_CHARS = 8;
/** Matches Wait 2 UI preview — vertical phone frame. */
const IMAGE_ASPECT_RATIO = "9:16";

type GenerationStatus =
  | "pending"
  | "running"
  | "succeeded"
  | "failed"
  | "refunded";

function requireAuth(request: { auth?: { uid: string } }): string {
  if (!request.auth?.uid) {
    throw new HttpsError("unauthenticated", "Authentication required.");
  }
  return request.auth.uid;
}

function isHttpUrl(value: unknown): value is string {
  if (typeof value !== "string") return false;
  const v = value.trim();
  return v.startsWith("https://") || v.startsWith("http://");
}

/** Only accept Storage URLs under this user's wait2 folder. */
function assertOwnedWait2Urls(uid: string, urls: string[]): string[] {
  const cleaned: string[] = [];
  const enc = encodeURIComponent(`users/${uid}/wait2/`);
  const plain = `users/${uid}/wait2/`;
  for (const raw of urls) {
    if (!isHttpUrl(raw)) {
      throw new HttpsError("invalid-argument", "Invalid media URL.");
    }
    const url = raw.trim();
    if (!url.includes(enc) && !url.includes(plain)) {
      throw new HttpsError(
        "permission-denied",
        "Media must belong to your Wait 2 gallery uploads."
      );
    }
    cleaned.push(url);
  }
  return cleaned;
}

function buildWait2ImagePrompt(prompt: string, hasRefs: boolean): string {
  const story = prompt.trim();
  return [
    "Create one photorealistic 9:16 vertical portrait image for a personal visual story — tall phone frame, not landscape.",
    "Compose for portrait orientation: subject and scene fill a vertical frame as if shot on a phone held upright.",
    "Follow the user's written story as the source of truth for scene, place, subjects, activity, and mood.",
    "Do not invent unrelated events, people, or objects not supported by the story.",
    "Realistic anatomy and proportions. Natural lighting. No text, watermarks, logos, or captions in the image.",
    hasRefs
      ? "Optional reference images provide visual guidance for appearance, clothing, environment, objects, or style — use them according to the story. Do not invent extra people just because a reference exists."
      : "",
    `Story to depict: ${story}`,
  ]
    .filter(Boolean)
    .join(" ");
}

async function callFalTextToImage(params: {
  apiKey: string;
  prompt: string;
}): Promise<{ imageUrl: string; seed?: number }> {
  const response = await fetch(`https://fal.run/${FAL_T2I_MODEL}`, {
    method: "POST",
    headers: {
      Authorization: `Key ${params.apiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      prompt: params.prompt,
      aspect_ratio: IMAGE_ASPECT_RATIO,
      num_images: 1,
      output_format: "jpeg",
      safety_tolerance: "2",
    }),
  });
  if (!response.ok) {
    const body = await response.text().catch(() => "");
    console.error("Fal Wait2 T2I error", response.status, body.slice(0, 500));
    throw falHttpsError(response.status, body);
  }
  const json = (await response.json()) as {
    images?: Array<{ url?: string }>;
    seed?: number;
  };
  const imageUrl = json.images?.[0]?.url?.trim() ?? "";
  if (!imageUrl) {
    throw new HttpsError("internal", "Image generation returned no image.");
  }
  return { imageUrl, seed: json.seed };
}

async function callFalWithRefs(params: {
  apiKey: string;
  prompt: string;
  imageUrls: string[];
}): Promise<{ imageUrl: string; seed?: number }> {
  const response = await fetch(`https://fal.run/${FAL_REF_MODEL}`, {
    method: "POST",
    headers: {
      Authorization: `Key ${params.apiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      prompt: params.prompt,
      image_urls: params.imageUrls,
      aspect_ratio: IMAGE_ASPECT_RATIO,
      num_images: 1,
      output_format: "jpeg",
      safety_tolerance: "2",
    }),
  });
  if (!response.ok) {
    const body = await response.text().catch(() => "");
    console.error("Fal Wait2 ref image error", response.status, body.slice(0, 500));
    throw falHttpsError(response.status, body);
  }
  const json = (await response.json()) as {
    images?: Array<{ url?: string }>;
    seed?: number;
  };
  const imageUrl = json.images?.[0]?.url?.trim() ?? "";
  if (!imageUrl) {
    throw new HttpsError("internal", "Image generation returned no image.");
  }
  return { imageUrl, seed: json.seed };
}

function falHttpsError(status: number, body: string): HttpsError {
  const lower = body.toLowerCase();
  if (
    status === 401 ||
    status === 403 ||
    lower.includes("exhausted balance") ||
    lower.includes("user is locked")
  ) {
    return new HttpsError(
      "failed-precondition",
      "AI image generation is temporarily unavailable. Please try again later."
    );
  }
  return new HttpsError(
    "internal",
    "We couldn't create this image right now. Please try again in a moment."
  );
}

async function copyRemoteImageToStorage(params: {
  sourceUrl: string;
  storagePath: string;
}): Promise<{ downloadUrl: string }> {
  const res = await fetch(params.sourceUrl);
  if (!res.ok) {
    throw new HttpsError("internal", "Could not download generated image.");
  }
  const contentType = res.headers.get("content-type") || "image/jpeg";
  const buffer = Buffer.from(await res.arrayBuffer());
  const file = bucket().file(params.storagePath);
  await file.save(buffer, {
    metadata: {
      contentType,
      metadata: { purpose: "wait2AiImage" },
    },
    resumable: false,
  });
  const token = randomUUID();
  await file.setMetadata({
    metadata: {
      firebaseStorageDownloadTokens: token,
      purpose: "wait2AiImage",
    },
  });
  const encoded = encodeURIComponent(params.storagePath);
  return {
    downloadUrl:
      `https://firebasestorage.googleapis.com/v0/b/${bucket().name}/o/` +
      `${encoded}?alt=media&token=${token}`,
  };
}

async function refundTokens(params: {
  uid: string;
  amount: number;
  creationRef: FirebaseFirestore.DocumentReference;
  reason: string;
}): Promise<void> {
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(params.creationRef);
    if (!snap.exists) return;
    const data = snap.data()!;
    if (data.refunded === true) return;
    if (data.status === "succeeded" || data.status === "refunded") return;
    const userRef = db.collection("users").doc(params.uid);
    const userSnap = await tx.get(userRef);
    const coins = Number(userSnap.data()?.aiCoins ?? 0);
    tx.update(userRef, {
      aiCoins: coins + params.amount,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.update(params.creationRef, {
      status: "refunded" satisfies GenerationStatus,
      refunded: true,
      refundReason: params.reason,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  });
}

/**
 * Wait 2 — Generate with AI (personal image story).
 * Prompt required; optional reference images from the user's wait2 uploads.
 */
export const generateWait2AiImage = onCall(
  {
    invoker: "public",
    enforceAppCheck: false,
    secrets: [falKey],
    timeoutSeconds: 300,
    memory: "1GiB",
  },
  async (request) => {
    const uid = requireAuth(request);
    const prompt = assertMeaningfulAiPrompt(request.data?.prompt, {
      minChars: MIN_PROMPT_CHARS,
      tooShortMessage: "Write a short story before generating an image.",
    });

    const rawRefs = Array.isArray(request.data?.referenceImageUrls)
      ? (request.data.referenceImageUrls as unknown[])
      : [];
    if (rawRefs.length > MAX_REFS) {
      throw new HttpsError(
        "invalid-argument",
        `You can add up to ${MAX_REFS} reference images.`
      );
    }
    const referenceImageUrls = assertOwnedWait2Urls(
      uid,
      rawRefs.map((u) => String(u ?? "").trim()).filter(Boolean)
    );

    const creationId = randomUUID();
    const creationRef = db
      .collection("users")
      .doc(uid)
      .collection("wait2Creations")
      .doc(creationId);

    const modelId =
      referenceImageUrls.length > 0 ? FAL_REF_MODEL : FAL_T2I_MODEL;

    await db.runTransaction(async (tx) => {
      const userRef = db.collection("users").doc(uid);
      const userSnap = await tx.get(userRef);
      if (!userSnap.exists) {
        throw new HttpsError("not-found", "User profile missing.");
      }
      const rawCoins = userSnap.data()?.aiCoins;
      const hasAiCoinsField = rawCoins !== undefined && rawCoins !== null;
      const coins = hasAiCoinsField ? Number(rawCoins) : 100;
      if (!Number.isFinite(coins) || coins < IMAGE_GENERATION_TOKEN_COST) {
        throw new HttpsError(
          "failed-precondition",
          `Not enough AI coins for image generation. balance=${Number.isFinite(coins) ? coins : 0} cost=${IMAGE_GENERATION_TOKEN_COST}`
        );
      }
      tx.update(userRef, {
        aiCoins: coins - IMAGE_GENERATION_TOKEN_COST,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      tx.set(creationRef, {
        creationId,
        ownerUid: uid,
        creationType: "ai_image",
        sourceMode: "generate_with_ai",
        prompt,
        referenceImageUrls,
        sourceMediaUrls: [],
        outputImageUrl: null,
        outputVideoUrl: null,
        status: "pending" satisfies GenerationStatus,
        tokenCost: IMAGE_GENERATION_TOKEN_COST,
        modelId,
        refunded: false,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    });

    const falPrompt = buildWait2ImagePrompt(
      prompt,
      referenceImageUrls.length > 0
    );

    try {
      await creationRef.set(
        {
          status: "running" satisfies GenerationStatus,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );

      const fal =
        referenceImageUrls.length > 0
          ? await callFalWithRefs({
              apiKey: falKey.value(),
              prompt: falPrompt,
              imageUrls: referenceImageUrls,
            })
          : await callFalTextToImage({
              apiKey: falKey.value(),
              prompt: falPrompt,
            });

      const storagePath = `users/${uid}/wait2/${creationId}/output.jpg`;
      const stored = await copyRemoteImageToStorage({
        sourceUrl: fal.imageUrl,
        storagePath,
      });

      await creationRef.set(
        {
          status: "succeeded" satisfies GenerationStatus,
          outputImageUrl: stored.downloadUrl,
          storagePath,
          falSeed: fal.seed ?? null,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          completedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );

      return {
        creationId,
        status: "succeeded",
        outputImageUrl: stored.downloadUrl,
        storagePath,
        tokenCost: IMAGE_GENERATION_TOKEN_COST,
        modelId,
      };
    } catch (error) {
      console.error("generateWait2AiImage failed", error);
      await refundTokens({
        uid,
        amount: IMAGE_GENERATION_TOKEN_COST,
        creationRef,
        reason: "generation_failed",
      });
      if (error instanceof HttpsError) throw error;
      throw new HttpsError(
        "internal",
        "We couldn't create this image right now. Please try again in a moment."
      );
    }
  }
);
