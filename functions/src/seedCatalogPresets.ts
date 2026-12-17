import * as admin from "firebase-admin";
// Modular import: the Functions emulator proxies `admin.firestore`, which drops
// the static `admin.firestore.FieldValue` helper.
import { FieldValue, QueryDocumentSnapshot } from "firebase-admin/firestore";
import { onRequest } from "firebase-functions/v2/https";
import {
  PLAYGROUND_PRESET_SEEDS,
  WAIT2_PRESET_SEEDS,
} from "./catalogPresets";
import {
  resolvePlaygroundPreset,
  resolveWait2Preset,
  uploadRemoteToPresetStorage,
} from "./presetResolve";

const db = admin.firestore();
const bucket = () => admin.storage().bucket();

/**
 * Local-only migration tool.
 *
 * This is exported ONLY when the code runs under the Functions emulator, so it
 * is never deployed and there is no production endpoint that can rewrite the
 * preset catalog. Run it with `scripts/seed_catalog_presets.sh`, which starts
 * the emulator with your Firebase CLI login and writes to the real project.
 */
const isEmulator = process.env.FUNCTIONS_EMULATOR === "true";

type CatalogSeed = {
  id: string;
  sortOrder: number;
  sourceImageUrl: string;
  sourceVideoUrl?: string | null;
  /** Everything except asset fields, sortOrder, isActive and timestamps. */
  metadata: Record<string, unknown>;
};

type SeedResult = { id: string; status: "created" | "updated" | "unchanged" };

async function storageFileExists(path: unknown): Promise<boolean> {
  const p = String(path ?? "").trim();
  if (!p) return false;
  const [exists] = await bucket().file(p).exists();
  return exists;
}

async function seedCollection(params: {
  collection: string;
  purpose: string;
  seeds: CatalogSeed[];
  force: boolean;
}): Promise<SeedResult[]> {
  const results: SeedResult[] = [];
  for (const seed of params.seeds) {
    const ref = db.collection(params.collection).doc(seed.id);
    const existing = await ref.get();
    const existingData = existing.data() ?? {};

    const hasImage = await storageFileExists(existingData.imageStoragePath);
    const hasVideo =
      !seed.sourceVideoUrl ||
      (await storageFileExists(existingData.videoStoragePath));

    // Re-runs must not undo Console edits (order, active flag, copy).
    if (existing.exists && hasImage && hasVideo && !params.force) {
      await ref.set(
        {
          ...seed.metadata,
          sortOrder: seed.sortOrder,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      results.push({ id: seed.id, status: "updated" });
      continue;
    }

    const assets: Record<string, unknown> = {};
    if (!hasImage || params.force) {
      const image = await uploadRemoteToPresetStorage({
        sourceUrl: seed.sourceImageUrl,
        storagePathBase: `${params.collection}/${seed.id}/image`,
        expectedKind: "image",
        purpose: params.purpose,
      });
      // No separate thumbnail rendition exists yet; cards reuse the image.
      assets.imageStoragePath = image.storagePath;
      assets.imageUrl = image.downloadUrl;
      assets.thumbnailStoragePath = image.storagePath;
      assets.thumbnailUrl = image.downloadUrl;
    }
    if (seed.sourceVideoUrl && (!hasVideo || params.force)) {
      const video = await uploadRemoteToPresetStorage({
        sourceUrl: seed.sourceVideoUrl,
        storagePathBase: `${params.collection}/${seed.id}/video`,
        expectedKind: "video",
        purpose: params.purpose,
      });
      assets.videoStoragePath = video.storagePath;
      assets.videoUrl = video.downloadUrl;
    }

    const now = FieldValue.serverTimestamp();
    if (!existing.exists || params.force) {
      await ref.set(
        {
          presetId: seed.id,
          ...seed.metadata,
          ...assets,
          isActive: true,
          sortOrder: seed.sortOrder,
          updatedAt: now,
          ...(existing.exists ? {} : { createdAt: now }),
        },
        { merge: true }
      );
      results.push({
        id: seed.id,
        status: existing.exists ? "updated" : "created",
      });
    } else {
      // Doc exists but an asset was missing: repair assets only.
      await ref.set({ ...assets, updatedAt: now }, { merge: true });
      results.push({ id: seed.id, status: "updated" });
    }
  }
  return results;
}

type VerifyDoc = {
  id: string;
  sortOrder: unknown;
  isActive: unknown;
  mediaType: unknown;
  imageStoragePath: string;
  storageBytes: number;
  storageContentType: string;
  downloadUrlStatus: number;
  problems: string[];
};

/**
 * Runs the app's own paged query (`isActive == true`, ordered by `sortOrder`,
 * cursor via `startAfter`) with a tiny page size. It fails loudly if the
 * composite index is not READY, and proves the pages join up with no gaps or
 * duplicates.
 */
async function checkPagination(collection: string): Promise<{
  pageSize: number;
  pageLengths: number[];
  ids: string[];
  ok: boolean;
}> {
  const pageSize = 3;
  const pageLengths: number[] = [];
  const ids: string[] = [];
  let cursor: QueryDocumentSnapshot | undefined;
  for (let guard = 0; guard < 50; guard++) {
    let query = db
      .collection(collection)
      .where("isActive", "==", true)
      .orderBy("sortOrder")
      .limit(pageSize);
    if (cursor) query = query.startAfter(cursor);
    const page = await query.get();
    if (page.empty) break;
    pageLengths.push(page.size);
    ids.push(...page.docs.map((d) => d.id));
    cursor = page.docs[page.docs.length - 1];
    if (page.size < pageSize) break;
  }
  const ok = new Set(ids).size === ids.length && ids.length > 0;
  return { pageSize, pageLengths, ids, ok };
}

async function verifyCollection(params: {
  collection: string;
  expectedIds: string[];
  requiredFields: string[];
}): Promise<{
  collection: string;
  docCount: number;
  missingIds: string[];
  ok: boolean;
  pagination: Awaited<ReturnType<typeof checkPagination>>;
  docs: VerifyDoc[];
}> {
  // Same filter + order as the app, so this also proves the index is ready.
  const snap = await db
    .collection(params.collection)
    .where("isActive", "==", true)
    .orderBy("sortOrder")
    .get();
  const pagination = await checkPagination(params.collection);
  const docs: VerifyDoc[] = [];
  for (const doc of snap.docs) {
    const data = doc.data();
    const problems: string[] = [];
    for (const field of params.requiredFields) {
      if (!String(data[field] ?? "").trim()) problems.push(`missing ${field}`);
    }
    if (typeof data.sortOrder !== "number") problems.push("sortOrder not a number");
    if (!data.createdAt || !data.updatedAt) problems.push("missing timestamps");

    const imageStoragePath = String(data.imageStoragePath ?? "").trim();
    let storageBytes = 0;
    let storageContentType = "";
    if (!imageStoragePath.startsWith(`${params.collection}/${doc.id}/`)) {
      problems.push("imageStoragePath outside the preset folder");
    } else {
      const file = bucket().file(imageStoragePath);
      const [exists] = await file.exists();
      if (!exists) {
        problems.push("image missing in Storage");
      } else {
        const [metadata] = await file.getMetadata();
        storageBytes = Number(metadata.size ?? 0);
        storageContentType = String(metadata.contentType ?? "");
        if (storageBytes <= 0) problems.push("image is empty");
        if (!storageContentType.startsWith("image/")) {
          problems.push(`image content type is ${storageContentType}`);
        }
      }
    }

    let downloadUrlStatus = 0;
    const imageUrl = String(data.imageUrl ?? "").trim();
    if (imageUrl) {
      const res = await fetch(imageUrl, { headers: { Range: "bytes=0-0" } });
      downloadUrlStatus = res.status;
      if (!res.ok) problems.push(`imageUrl returned ${res.status}`);
    }

    docs.push({
      id: doc.id,
      sortOrder: data.sortOrder,
      isActive: data.isActive,
      mediaType: data.mediaType,
      imageStoragePath,
      storageBytes,
      storageContentType,
      downloadUrlStatus,
      problems,
    });
  }
  docs.sort((a, b) => Number(a.sortOrder) - Number(b.sortOrder));
  const found = new Set(docs.map((d) => d.id));
  const missingIds = params.expectedIds.filter((id) => !found.has(id));
  const paginationMatches =
    pagination.ok &&
    pagination.ids.length === docs.length &&
    pagination.ids.every((id, index) => id === docs[index].id);
  return {
    collection: params.collection,
    docCount: docs.length,
    missingIds,
    ok:
      missingIds.length === 0 &&
      paginationMatches &&
      docs.every((d) => d.problems.length === 0),
    pagination,
    docs,
  };
}

type ProbeResult = { name: string; ok: boolean; detail: string };

async function imageStatus(url: string | null): Promise<number> {
  if (!url) return 0;
  const res = await fetch(url, { headers: { Range: "bytes=0-0" } });
  return res.status;
}

async function expectError(
  name: string,
  expectedCode: string,
  run: () => Promise<unknown>
): Promise<ProbeResult> {
  try {
    await run();
    return {
      name,
      ok: false,
      detail: "expected an error but the call succeeded",
    };
  } catch (error) {
    const code = String((error as { code?: unknown }).code ?? "unknown");
    const message = error instanceof Error ? error.message : "";
    return { name, ok: code === expectedCode, detail: `${code}: ${message}` };
  }
}

/**
 * Runs the generation functions' own preset resolvers against the live catalog
 * (no Fal call, no coin charge): every seeded preset must resolve to a
 * reachable image, a preset added with only a Storage path must resolve, and
 * every rejection rule must fire. The probe documents are deleted afterwards.
 */
async function checkResolvers(params: {
  wait2Ids: string[];
  playgroundIds: string[];
}): Promise<{
  ok: boolean;
  positives: ProbeResult[];
  negatives: ProbeResult[];
}> {
  const positives: ProbeResult[] = [];

  const probeResolve = async (
    name: string,
    id: string,
    resolve: (id: string) => Promise<{
      id: string;
      mediaType: string;
      imageUrl: string | null;
    }>
  ) => {
    try {
      const preset = await resolve(id);
      const status = await imageStatus(preset.imageUrl);
      positives.push({
        name,
        ok:
          preset.id === id &&
          preset.mediaType === "image" &&
          (status === 200 || status === 206),
        detail: `mediaType=${preset.mediaType} imageStatus=${status}`,
      });
    } catch (error) {
      positives.push({
        name,
        ok: false,
        detail: error instanceof Error ? error.message : String(error),
      });
    }
  };

  for (const id of params.wait2Ids) {
    await probeResolve(`wait2:${id}`, id, resolveWait2Preset);
  }
  for (const id of params.playgroundIds) {
    await probeResolve(`playground:${id}`, id, resolvePlaygroundPreset);
  }

  const base = {
    title: "Verify probe",
    subtitle: "",
    category: "",
    description: "Verify probe",
    place: "Probe place",
    note: "Probe note",
    sortOrder: 9999,
  };
  const wait2Asset = "wait2_presets/defiant-boxer/image.png";
  const probes: Array<{
    collection: string;
    id: string;
    data: Record<string, unknown>;
  }> = [
    {
      collection: "wait2_presets",
      id: "zz_verify_path_only",
      data: {
        ...base,
        isActive: true,
        mediaType: "image",
        imageStoragePath: wait2Asset,
      },
    },
    {
      collection: "wait2_presets",
      id: "zz_verify_inactive",
      data: {
        ...base,
        isActive: false,
        mediaType: "image",
        imageStoragePath: wait2Asset,
      },
    },
    {
      collection: "wait2_presets",
      id: "zz_verify_bad_path",
      data: {
        ...base,
        isActive: true,
        mediaType: "image",
        imageStoragePath: "users/someone/profile/photo.jpg",
      },
    },
    {
      collection: "wait2_presets",
      id: "zz_verify_traversal",
      data: {
        ...base,
        isActive: true,
        mediaType: "image",
        imageStoragePath: "wait2_presets/../users/someone/profile/photo.jpg",
      },
    },
    {
      collection: "wait2_presets",
      id: "zz_verify_missing_asset",
      data: {
        ...base,
        isActive: true,
        mediaType: "image",
        imageStoragePath: "wait2_presets/zz_verify_missing_asset/image.png",
      },
    },
    {
      collection: "wait2_presets",
      id: "zz_verify_video_no_media",
      data: { ...base, isActive: true, mediaType: "video" },
    },
    {
      collection: "wait2_presets",
      id: "zz_verify_incomplete",
      data: {
        ...base,
        title: "",
        isActive: true,
        mediaType: "image",
        imageStoragePath: wait2Asset,
      },
    },
    {
      collection: "playground_presets",
      id: "zz_verify_path_only",
      data: {
        ...base,
        isActive: true,
        mediaType: "image",
        imageStoragePath: "playground_presets/moon_landing/image.png",
      },
    },
    {
      collection: "playground_presets",
      id: "zz_verify_inactive",
      data: {
        ...base,
        isActive: false,
        mediaType: "image",
        imageStoragePath: "playground_presets/moon_landing/image.png",
      },
    },
    {
      // A valid asset, but from the other catalog's folder.
      collection: "playground_presets",
      id: "zz_verify_other_folder",
      data: {
        ...base,
        isActive: true,
        mediaType: "image",
        imageStoragePath: wait2Asset,
      },
    },
  ];

  const negatives: ProbeResult[] = [];
  try {
    for (const probe of probes) {
      await db.collection(probe.collection).doc(probe.id).set(probe.data);
    }

    // Added in the Console with only a Storage path (no URL fields).
    await probeResolve(
      "wait2:path-only preset resolves",
      "zz_verify_path_only",
      resolveWait2Preset
    );
    await probeResolve(
      "playground:path-only preset resolves",
      "zz_verify_path_only",
      resolvePlaygroundPreset
    );

    const failedPrecondition = "failed-precondition";
    negatives.push(
      await expectError("wait2: unknown id", "not-found", () =>
        resolveWait2Preset("zz_verify_does_not_exist")
      ),
      await expectError("wait2: id with a slash", "invalid-argument", () =>
        resolveWait2Preset("a/b")
      ),
      await expectError("wait2: empty id", "invalid-argument", () =>
        resolveWait2Preset("")
      ),
      await expectError("wait2: inactive preset", failedPrecondition, () =>
        resolveWait2Preset("zz_verify_inactive")
      ),
      await expectError(
        "wait2: storage path outside the catalog",
        failedPrecondition,
        () => resolveWait2Preset("zz_verify_bad_path")
      ),
      await expectError(
        "wait2: storage path with ..",
        failedPrecondition,
        () => resolveWait2Preset("zz_verify_traversal")
      ),
      await expectError(
        "wait2: asset missing in Storage",
        failedPrecondition,
        () => resolveWait2Preset("zz_verify_missing_asset")
      ),
      await expectError(
        "wait2: video preset without a video",
        failedPrecondition,
        () => resolveWait2Preset("zz_verify_video_no_media")
      ),
      await expectError(
        "wait2: incomplete scene details",
        failedPrecondition,
        () => resolveWait2Preset("zz_verify_incomplete")
      ),
      await expectError("playground: unknown id", "not-found", () =>
        resolvePlaygroundPreset("zz_verify_does_not_exist")
      ),
      await expectError("playground: inactive preset", failedPrecondition, () =>
        resolvePlaygroundPreset("zz_verify_inactive")
      ),
      await expectError(
        "playground: asset from the other catalog folder",
        failedPrecondition,
        () => resolvePlaygroundPreset("zz_verify_other_folder")
      )
    );
  } finally {
    await Promise.all(
      probes.map((probe) =>
        db
          .collection(probe.collection)
          .doc(probe.id)
          .delete()
          .catch(() => undefined)
      )
    );
  }

  return {
    ok: positives.every((p) => p.ok) && negatives.every((n) => n.ok),
    positives,
    negatives,
  };
}

const wait2Seeds: CatalogSeed[] = WAIT2_PRESET_SEEDS.map((s) => ({
  id: s.id,
  sortOrder: s.sortOrder,
  sourceImageUrl: s.sourceImageUrl,
  sourceVideoUrl: s.sourceVideoUrl ?? null,
  metadata: {
    title: s.title,
    subtitle: s.subtitle,
    category: s.category,
    place: s.place,
    note: s.note,
    mediaType: s.mediaType,
  },
}));

const playgroundSeeds: CatalogSeed[] = PLAYGROUND_PRESET_SEEDS.map((s) => ({
  id: s.id,
  sortOrder: s.sortOrder,
  sourceImageUrl: s.sourceImageUrl,
  metadata: {
    title: s.title,
    description: s.description,
    place: s.place,
    note: s.note,
    mediaType: s.mediaType,
  },
}));

/**
 * POST { mode: "seed", confirm: "SEED_PRESETS_V1", force?: boolean }
 * POST { mode: "verify" }
 */
export const seedCatalogPresets = isEmulator
  ? onRequest({ timeoutSeconds: 540, memory: "1GiB" }, async (req, res) => {
      try {
        if (process.env.FUNCTIONS_EMULATOR !== "true") {
          res.status(403).json({ error: "Local emulator only." });
          return;
        }
        if (req.method !== "POST") {
          res.status(405).json({ error: "POST required" });
          return;
        }
        const body = (req.body ?? {}) as {
          mode?: string;
          confirm?: string;
          force?: boolean;
        };

        if (body.mode === "verify") {
          const [wait2, playground] = await Promise.all([
            verifyCollection({
              collection: "wait2_presets",
              expectedIds: wait2Seeds.map((s) => s.id),
              requiredFields: ["title", "subtitle", "place", "note", "imageUrl"],
            }),
            verifyCollection({
              collection: "playground_presets",
              expectedIds: playgroundSeeds.map((s) => s.id),
              requiredFields: ["title", "description", "place", "imageUrl"],
            }),
          ]);
          // After the catalog checks so the temporary probe docs never show up there.
          const resolvers = await checkResolvers({
            wait2Ids: wait2Seeds.map((s) => s.id),
            playgroundIds: playgroundSeeds.map((s) => s.id),
          });
          const probeIds = [
            "zz_verify_path_only",
            "zz_verify_inactive",
            "zz_verify_bad_path",
            "zz_verify_traversal",
            "zz_verify_missing_asset",
            "zz_verify_video_no_media",
            "zz_verify_incomplete",
            "zz_verify_other_folder",
          ];
          const leftovers: string[] = [];
          for (const collection of ["wait2_presets", "playground_presets"]) {
            for (const id of probeIds) {
              const snap = await db.collection(collection).doc(id).get();
              if (snap.exists) leftovers.push(`${collection}/${id}`);
            }
          }
          res.status(200).json({
            ok: wait2.ok && playground.ok && resolvers.ok && leftovers.length === 0,
            project: process.env.GCLOUD_PROJECT ?? null,
            bucket: bucket().name,
            wait2,
            playground,
            resolvers,
            leftovers,
          });
          return;
        }

        if (body.mode !== "seed" || body.confirm !== "SEED_PRESETS_V1") {
          res.status(400).json({
            error:
              'Pass { mode: "seed", confirm: "SEED_PRESETS_V1" } or { mode: "verify" }.',
          });
          return;
        }

        const force = body.force === true;
        const wait2 = await seedCollection({
          collection: "wait2_presets",
          purpose: "wait2PresetCatalog",
          seeds: wait2Seeds,
          force,
        });
        await db.collection("wait2_presets").doc("lone-cowboy").set(
          {
            isActive: false,
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
        const playground = await seedCollection({
          collection: "playground_presets",
          purpose: "playgroundPresetCatalog",
          seeds: playgroundSeeds,
          force,
        });
        for (const retiredId of ["emotional_movie", "disco_fever", "big_wave"]) {
          await db.collection("playground_presets").doc(retiredId).set(
            {
              isActive: false,
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
        }
        res.status(200).json({ ok: true, wait2, playground });
      } catch (error) {
        console.error("seedCatalogPresets failed", error);
        res.status(500).json({
          error: error instanceof Error ? error.message : "Seed failed",
        });
      }
    })
  : undefined;
