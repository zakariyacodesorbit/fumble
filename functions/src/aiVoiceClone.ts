import * as admin from "firebase-admin";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { randomUUID } from "crypto";
import { falKey } from "./aiImageMemory";
import { createKlingVoiceFromSample } from "./voiceDialogue";

const db = admin.firestore();
const bucket = () => admin.storage().bucket();

/** MiniMax voice clone (+ optional TTS preview). Sample must be ≥10s. */
const FAL_MODEL_ID = "fal-ai/minimax/voice-clone";
const FAL_ENDPOINT = `https://fal.run/${FAL_MODEL_ID}`;
/** Voice clone is priced on its own. Image generation is 10 coins. */
const VOICE_CLONE_TOKEN_COST = 1;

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

function assertOwnedVoiceUrl(uid: string, url: string): string {
  if (!isHttpUrl(url)) {
    throw new HttpsError(
      "invalid-argument",
      "We couldn't use that recording. Please record again and save."
    );
  }
  const cleaned = url.trim();
  let decoded = cleaned;
  try {
    decoded = decodeURIComponent(cleaned);
  } catch {
    // keep original
  }
  const plain = `users/${uid}/voice/`;
  const enc = encodeURIComponent(plain);
  if (
    !cleaned.includes(enc) &&
    !cleaned.includes(plain) &&
    !decoded.includes(plain)
  ) {
    throw new HttpsError(
      "permission-denied",
      "We couldn't use that recording. Please record again and save."
    );
  }
  return cleaned;
}

function buildPreviewText(firstName: string): string {
  const name = firstName.trim() || "there";
  return (
    `Hey, this is ${name}. I'm recording this so Fumble knows my voice. ` +
    `Tonight I'll be the one laughing too loud, so text me when you're close and I'll come find you.`
  );
}

async function callFalVoiceClone(params: {
  apiKey: string;
  audioUrl: string;
  previewText: string;
}): Promise<{ voiceId: string; previewAudioUrl?: string }> {
  const response = await fetch(FAL_ENDPOINT, {
    method: "POST",
    headers: {
      Authorization: `Key ${params.apiKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      audio_url: params.audioUrl,
      text: params.previewText,
      model: "speech-02-hd",
      noise_reduction: true,
      need_volume_normalization: true,
      enable_safety_checker: true,
    }),
  });

  if (!response.ok) {
    const body = await response.text().catch(() => "");
    console.error("Fal voice clone error", response.status, body.slice(0, 800));
    const lower = body.toLowerCase();
    if (
      response.status === 401 ||
      response.status === 403 ||
      lower.includes("exhausted balance") ||
      lower.includes("user is locked")
    ) {
      throw new HttpsError(
        "failed-precondition",
        "We couldn't save your voice right now. Please try again later."
      );
    }
    if (
      lower.includes("unsupported audio format") ||
      lower.includes("supported formats")
    ) {
      throw new HttpsError(
        "failed-precondition",
        "That recording format was not accepted. Please record again."
      );
    }
    if (
      lower.includes("10 second") ||
      lower.includes("too short") ||
      lower.includes("duration")
    ) {
      throw new HttpsError(
        "failed-precondition",
        "Please keep reading for at least 10 seconds, then try again."
      );
    }
    throw new HttpsError(
      "internal",
      "We couldn't save your voice right now. Please try again in a moment."
    );
  }

  const json = (await response.json()) as {
    custom_voice_id?: string;
    audio?: { url?: string };
  };
  const voiceId = String(json.custom_voice_id ?? "").trim();
  if (!voiceId) {
    throw new HttpsError(
      "internal",
      "We couldn't save your voice right now. Please try again in a moment."
    );
  }
  const previewAudioUrl = json.audio?.url?.trim() || undefined;
  return { voiceId, previewAudioUrl };
}

async function copyRemoteAudioToStorage(params: {
  sourceUrl: string;
  storagePath: string;
}): Promise<{ downloadUrl: string }> {
  const res = await fetch(params.sourceUrl);
  if (!res.ok) {
    throw new HttpsError("internal", "Could not download voice preview.");
  }
  const contentType = res.headers.get("content-type") || "audio/mpeg";
  const buffer = Buffer.from(await res.arrayBuffer());
  const file = bucket().file(params.storagePath);
  await file.save(buffer, {
    metadata: {
      contentType,
      metadata: { purpose: "voiceClonePreview" },
    },
    resumable: false,
  });
  const token = randomUUID();
  await file.setMetadata({
    metadata: {
      firebaseStorageDownloadTokens: token,
      purpose: "voiceClonePreview",
    },
  });
  const encoded = encodeURIComponent(params.storagePath);
  return {
    downloadUrl:
      `https://firebasestorage.googleapis.com/v0/b/${bucket().name}/o/` +
      `${encoded}?alt=media&token=${token}`,
  };
}

/**
 * Clone the caller's uploaded voice sample via Fal MiniMax (preview TTS) and
 * Fal Kling create-voice (video element voice_id). Persist both ids on profile.
 */
export const cloneVoiceTemplate = onCall(
  {
    invoker: "public",
    enforceAppCheck: false,
    secrets: [falKey],
    timeoutSeconds: 240,
    memory: "512MiB",
  },
  async (request) => {
    const uid = requireAuth(request);
    const userRef = db.collection("users").doc(uid);
    const userSnap = await userRef.get();
    if (!userSnap.exists) {
      throw new HttpsError("not-found", "User profile missing.");
    }
    const user = userSnap.data()!;
    const sampleUrl = assertOwnedVoiceUrl(
      uid,
      String(request.data?.voiceSampleUrl ?? user.voiceSampleUrl ?? "")
    );

    const firstName = String(user.name ?? "")
      .trim()
      .split(/\s+/)[0];
    const previewText = buildPreviewText(firstName);
    const apiKey = falKey.value();

    // Charge coins up front; refund on failure.
    let charged = false;
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(userRef);
      if (!snap.exists) {
        throw new HttpsError("not-found", "User profile missing.");
      }
      const rawCoins = snap.data()?.aiCoins;
      const hasAiCoinsField = rawCoins !== undefined && rawCoins !== null;
      const coins = hasAiCoinsField ? Number(rawCoins) : 100;
      if (!Number.isFinite(coins) || coins < VOICE_CLONE_TOKEN_COST) {
        throw new HttpsError(
          "resource-exhausted",
          "Not enough AI coins to save your voice. Earn or buy more, then try again."
        );
      }
      tx.update(userRef, {
        aiCoins: coins - VOICE_CLONE_TOKEN_COST,
        voiceCloneStatus: "running",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      charged = true;
    });

    try {
      const fal = await callFalVoiceClone({
        apiKey,
        audioUrl: sampleUrl,
        previewText,
      });

      // Kling voice_id powers Full / Wait 2 video speech. Best-effort so a
      // Kling outage does not block saving the MiniMax template (video can
      // create the Kling id later from the stored sample).
      let klingVoiceId: string | null = null;
      try {
        klingVoiceId = await createKlingVoiceFromSample({
          apiKey,
          voiceUrl: sampleUrl,
        });
      } catch (klingError) {
        console.warn(
          "cloneVoiceTemplate: Kling create-voice failed; saving MiniMax clone",
          klingError
        );
      }

      let voicePreviewUrl: string | null = null;
      if (fal.previewAudioUrl) {
        try {
          const stored = await copyRemoteAudioToStorage({
            sourceUrl: fal.previewAudioUrl,
            storagePath: `users/${uid}/voice/preview.mp3`,
          });
          voicePreviewUrl = stored.downloadUrl;
        } catch (previewError) {
          console.warn(
            "cloneVoiceTemplate: preview copy failed; continuing",
            previewError
          );
        }
      }

      await userRef.set(
        {
          voiceSampleUrl: sampleUrl,
          voiceCloneId: fal.voiceId,
          ...(klingVoiceId
            ? {
                klingVoiceId,
                klingVoiceModelId: "fal-ai/kling-video/create-voice",
                klingVoiceUpdatedAt:
                  admin.firestore.FieldValue.serverTimestamp(),
              }
            : {}),
          voicePreviewUrl,
          voiceCloneReady: true,
          voiceCloneStatus: "succeeded",
          voiceCloneModelId: FAL_MODEL_ID,
          voiceCloneUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );

      return {
        status: "succeeded",
        voiceCloneId: fal.voiceId,
        klingVoiceId,
        voicePreviewUrl,
        voiceSampleUrl: sampleUrl,
        tokenCost: VOICE_CLONE_TOKEN_COST,
        modelId: FAL_MODEL_ID,
      };
    } catch (error) {
      console.error("cloneVoiceTemplate failed", error);
      if (charged) {
        await db.runTransaction(async (tx) => {
          const snap = await tx.get(userRef);
          if (!snap.exists) return;
          const coins = Number(snap.data()?.aiCoins ?? 0);
          tx.update(userRef, {
            aiCoins: coins + VOICE_CLONE_TOKEN_COST,
            voiceCloneStatus: "failed",
            voiceCloneReady: false,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        });
      }
      if (error instanceof HttpsError) throw error;
      throw new HttpsError(
        "internal",
        "We couldn't save your voice right now. Please try again in a moment."
      );
    }
  }
);
