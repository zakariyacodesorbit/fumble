/**
 * Times Kling O3 Standard against Kling O3 Pro.
 * Same image, prompt, and 5 second duration. Does not change production.
 *
 *   FAL_KEY=... node scripts/benchmark_kling_o3.mjs
 *
 * Optional: IMAGE_URL=https://...
 */
const PRO = "fal-ai/kling-video/o3/pro/reference-to-video";
const STANDARD = "fal-ai/kling-video/o3/standard/reference-to-video";
const IMAGE =
  process.env.IMAGE_URL ||
  "https://upload.wikimedia.org/wikipedia/commons/thumb/3/3a/Cat03.jpg/320px-Cat03.jpg";
const PROMPT =
  "The subject in the reference image stays recognizable, turns slightly, and looks toward the camera. One continuous 5 second photorealistic vertical shot, natural motion, same face, same clothes, same place. No text.";

import { readFileSync } from "fs";

const key = (
  process.env.FAL_KEY ||
  (process.env.FAL_KEY_FILE
    ? readFileSync(process.env.FAL_KEY_FILE, "utf8")
    : "")
).trim();
if (!key || key.includes(" ") || key.length < 20) {
  console.error("FAL_KEY is required. Production was not changed.");
  process.exit(1);
}

async function run(modelId) {
  const started = Date.now();
  const submit = await fetch(`https://queue.fal.run/${modelId}`, {
    method: "POST",
    headers: {
      Authorization: `Key ${key}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      prompt: PROMPT,
      image_urls: [IMAGE],
      start_image_url: IMAGE,
      duration: "5",
      aspect_ratio: "9:16",
      generate_audio: false,
    }),
  });
  const submitText = await submit.text();
  if (!submit.ok) {
    return {
      modelId,
      ok: false,
      status: submit.status,
      seconds: (Date.now() - started) / 1000,
      detail: submitText.slice(0, 240),
    };
  }
  const submitted = JSON.parse(submitText);
  const requestId = submitted.request_id;
  const statusUrl =
    submitted.status_url ||
    `https://queue.fal.run/${modelId}/requests/${requestId}/status`;
  const deadline = Date.now() + 12 * 60 * 1000;
  while (Date.now() < deadline) {
    await new Promise((r) => setTimeout(r, 4000));
    const statusRes = await fetch(`${statusUrl}?logs=0`, {
      headers: { Authorization: `Key ${key}` },
    });
    if (!statusRes.ok) continue;
    const statusJson = await statusRes.json();
    const status = String(statusJson.status || "").toUpperCase();
    if (status === "COMPLETED") {
      return {
        modelId,
        ok: true,
        requestId,
        seconds: Math.round((Date.now() - started) / 1000),
      };
    }
    if (status === "FAILED" || status === "ERROR" || status === "CANCELLED") {
      return {
        modelId,
        ok: false,
        requestId,
        seconds: Math.round((Date.now() - started) / 1000),
        detail: JSON.stringify(statusJson).slice(0, 240),
      };
    }
  }
  return {
    modelId,
    ok: false,
    requestId,
    seconds: Math.round((Date.now() - started) / 1000),
    detail: "timed out after 12 minutes",
  };
}

console.log("starting both models");
const results = await Promise.all([STANDARD, PRO].map((modelId) => run(modelId)));
for (const result of results) console.log(JSON.stringify(result));
console.log("benchmark_done");
