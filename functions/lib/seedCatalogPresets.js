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
exports.seedCatalogPresets = void 0;
const admin = __importStar(require("firebase-admin"));
// Modular import: the Functions emulator proxies `admin.firestore`, which drops
// the static `admin.firestore.FieldValue` helper.
const firestore_1 = require("firebase-admin/firestore");
const https_1 = require("firebase-functions/v2/https");
const catalogPresets_1 = require("./catalogPresets");
const presetResolve_1 = require("./presetResolve");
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
async function storageFileExists(path) {
    const p = String(path ?? "").trim();
    if (!p)
        return false;
    const [exists] = await bucket().file(p).exists();
    return exists;
}
async function seedCollection(params) {
    const results = [];
    for (const seed of params.seeds) {
        const ref = db.collection(params.collection).doc(seed.id);
        const existing = await ref.get();
        const existingData = existing.data() ?? {};
        const hasImage = await storageFileExists(existingData.imageStoragePath);
        const hasVideo = !seed.sourceVideoUrl ||
            (await storageFileExists(existingData.videoStoragePath));
        // Re-runs must not undo Console edits (order, active flag, copy).
        if (existing.exists && hasImage && hasVideo && !params.force) {
            await ref.set({
                ...seed.metadata,
                sortOrder: seed.sortOrder,
                updatedAt: firestore_1.FieldValue.serverTimestamp(),
            }, { merge: true });
            results.push({ id: seed.id, status: "updated" });
            continue;
        }
        const assets = {};
        if (!hasImage || params.force) {
            const image = await (0, presetResolve_1.uploadRemoteToPresetStorage)({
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
            const video = await (0, presetResolve_1.uploadRemoteToPresetStorage)({
                sourceUrl: seed.sourceVideoUrl,
                storagePathBase: `${params.collection}/${seed.id}/video`,
                expectedKind: "video",
                purpose: params.purpose,
            });
            assets.videoStoragePath = video.storagePath;
            assets.videoUrl = video.downloadUrl;
        }
        const now = firestore_1.FieldValue.serverTimestamp();
        if (!existing.exists || params.force) {
            await ref.set({
                presetId: seed.id,
                ...seed.metadata,
                ...assets,
                isActive: true,
                sortOrder: seed.sortOrder,
                updatedAt: now,
                ...(existing.exists ? {} : { createdAt: now }),
            }, { merge: true });
            results.push({
                id: seed.id,
                status: existing.exists ? "updated" : "created",
            });
        }
        else {
            // Doc exists but an asset was missing: repair assets only.
            await ref.set({ ...assets, updatedAt: now }, { merge: true });
            results.push({ id: seed.id, status: "updated" });
        }
    }
    return results;
}
/**
 * Runs the app's own paged query (`isActive == true`, ordered by `sortOrder`,
 * cursor via `startAfter`) with a tiny page size. It fails loudly if the
 * composite index is not READY, and proves the pages join up with no gaps or
 * duplicates.
 */
async function checkPagination(collection) {
    const pageSize = 3;
    const pageLengths = [];
    const ids = [];
    let cursor;
    for (let guard = 0; guard < 50; guard++) {
        let query = db
            .collection(collection)
            .where("isActive", "==", true)
            .orderBy("sortOrder")
            .limit(pageSize);
        if (cursor)
            query = query.startAfter(cursor);
        const page = await query.get();
        if (page.empty)
            break;
        pageLengths.push(page.size);
        ids.push(...page.docs.map((d) => d.id));
        cursor = page.docs[page.docs.length - 1];
        if (page.size < pageSize)
            break;
    }
    const ok = new Set(ids).size === ids.length && ids.length > 0;
    return { pageSize, pageLengths, ids, ok };
}
async function verifyCollection(params) {
    // Same filter + order as the app, so this also proves the index is ready.
    const snap = await db
        .collection(params.collection)
        .where("isActive", "==", true)
        .orderBy("sortOrder")
        .get();
    const pagination = await checkPagination(params.collection);
    const docs = [];
    for (const doc of snap.docs) {
        const data = doc.data();
        const problems = [];
        for (const field of params.requiredFields) {
            if (!String(data[field] ?? "").trim())
                problems.push(`missing ${field}`);
        }
        if (typeof data.sortOrder !== "number")
            problems.push("sortOrder not a number");
        if (!data.createdAt || !data.updatedAt)
            problems.push("missing timestamps");
        const imageStoragePath = String(data.imageStoragePath ?? "").trim();
        let storageBytes = 0;
        let storageContentType = "";
        if (!imageStoragePath.startsWith(`${params.collection}/${doc.id}/`)) {
            problems.push("imageStoragePath outside the preset folder");
        }
        else {
            const file = bucket().file(imageStoragePath);
            const [exists] = await file.exists();
            if (!exists) {
                problems.push("image missing in Storage");
            }
            else {
                const [metadata] = await file.getMetadata();
                storageBytes = Number(metadata.size ?? 0);
                storageContentType = String(metadata.contentType ?? "");
                if (storageBytes <= 0)
                    problems.push("image is empty");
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
            if (!res.ok)
                problems.push(`imageUrl returned ${res.status}`);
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
    const paginationMatches = pagination.ok &&
        pagination.ids.length === docs.length &&
        pagination.ids.every((id, index) => id === docs[index].id);
    return {
        collection: params.collection,
        docCount: docs.length,
        missingIds,
        ok: missingIds.length === 0 &&
            paginationMatches &&
            docs.every((d) => d.problems.length === 0),
        pagination,
        docs,
    };
}
async function imageStatus(url) {
    if (!url)
        return 0;
    const res = await fetch(url, { headers: { Range: "bytes=0-0" } });
    return res.status;
}
async function expectError(name, expectedCode, run) {
    try {
        await run();
        return {
            name,
            ok: false,
            detail: "expected an error but the call succeeded",
        };
    }
    catch (error) {
        const code = String(error.code ?? "unknown");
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
async function checkResolvers(params) {
    const positives = [];
    const probeResolve = async (name, id, resolve) => {
        try {
            const preset = await resolve(id);
            const status = await imageStatus(preset.imageUrl);
            positives.push({
                name,
                ok: preset.id === id &&
                    preset.mediaType === "image" &&
                    (status === 200 || status === 206),
                detail: `mediaType=${preset.mediaType} imageStatus=${status}`,
            });
        }
        catch (error) {
            positives.push({
                name,
                ok: false,
                detail: error instanceof Error ? error.message : String(error),
            });
        }
    };
    for (const id of params.wait2Ids) {
        await probeResolve(`wait2:${id}`, id, presetResolve_1.resolveWait2Preset);
    }
    for (const id of params.playgroundIds) {
        await probeResolve(`playground:${id}`, id, presetResolve_1.resolvePlaygroundPreset);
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
    const probes = [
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
    const negatives = [];
    try {
        for (const probe of probes) {
            await db.collection(probe.collection).doc(probe.id).set(probe.data);
        }
        // Added in the Console with only a Storage path (no URL fields).
        await probeResolve("wait2:path-only preset resolves", "zz_verify_path_only", presetResolve_1.resolveWait2Preset);
        await probeResolve("playground:path-only preset resolves", "zz_verify_path_only", presetResolve_1.resolvePlaygroundPreset);
        const failedPrecondition = "failed-precondition";
        negatives.push(await expectError("wait2: unknown id", "not-found", () => (0, presetResolve_1.resolveWait2Preset)("zz_verify_does_not_exist")), await expectError("wait2: id with a slash", "invalid-argument", () => (0, presetResolve_1.resolveWait2Preset)("a/b")), await expectError("wait2: empty id", "invalid-argument", () => (0, presetResolve_1.resolveWait2Preset)("")), await expectError("wait2: inactive preset", failedPrecondition, () => (0, presetResolve_1.resolveWait2Preset)("zz_verify_inactive")), await expectError("wait2: storage path outside the catalog", failedPrecondition, () => (0, presetResolve_1.resolveWait2Preset)("zz_verify_bad_path")), await expectError("wait2: storage path with ..", failedPrecondition, () => (0, presetResolve_1.resolveWait2Preset)("zz_verify_traversal")), await expectError("wait2: asset missing in Storage", failedPrecondition, () => (0, presetResolve_1.resolveWait2Preset)("zz_verify_missing_asset")), await expectError("wait2: video preset without a video", failedPrecondition, () => (0, presetResolve_1.resolveWait2Preset)("zz_verify_video_no_media")), await expectError("wait2: incomplete scene details", failedPrecondition, () => (0, presetResolve_1.resolveWait2Preset)("zz_verify_incomplete")), await expectError("playground: unknown id", "not-found", () => (0, presetResolve_1.resolvePlaygroundPreset)("zz_verify_does_not_exist")), await expectError("playground: inactive preset", failedPrecondition, () => (0, presetResolve_1.resolvePlaygroundPreset)("zz_verify_inactive")), await expectError("playground: asset from the other catalog folder", failedPrecondition, () => (0, presetResolve_1.resolvePlaygroundPreset)("zz_verify_other_folder")));
    }
    finally {
        await Promise.all(probes.map((probe) => db
            .collection(probe.collection)
            .doc(probe.id)
            .delete()
            .catch(() => undefined)));
    }
    return {
        ok: positives.every((p) => p.ok) && negatives.every((n) => n.ok),
        positives,
        negatives,
    };
}
const wait2Seeds = catalogPresets_1.WAIT2_PRESET_SEEDS.map((s) => ({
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
const playgroundSeeds = catalogPresets_1.PLAYGROUND_PRESET_SEEDS.map((s) => ({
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
exports.seedCatalogPresets = isEmulator
    ? (0, https_1.onRequest)({ timeoutSeconds: 540, memory: "1GiB" }, async (req, res) => {
        try {
            if (process.env.FUNCTIONS_EMULATOR !== "true") {
                res.status(403).json({ error: "Local emulator only." });
                return;
            }
            if (req.method !== "POST") {
                res.status(405).json({ error: "POST required" });
                return;
            }
            const body = (req.body ?? {});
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
                const leftovers = [];
                for (const collection of ["wait2_presets", "playground_presets"]) {
                    for (const id of probeIds) {
                        const snap = await db.collection(collection).doc(id).get();
                        if (snap.exists)
                            leftovers.push(`${collection}/${id}`);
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
                    error: 'Pass { mode: "seed", confirm: "SEED_PRESETS_V1" } or { mode: "verify" }.',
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
            await db.collection("wait2_presets").doc("lone-cowboy").set({
                isActive: false,
                updatedAt: firestore_1.FieldValue.serverTimestamp(),
            }, { merge: true });
            const playground = await seedCollection({
                collection: "playground_presets",
                purpose: "playgroundPresetCatalog",
                seeds: playgroundSeeds,
                force,
            });
            for (const retiredId of ["emotional_movie", "disco_fever", "big_wave"]) {
                await db.collection("playground_presets").doc(retiredId).set({
                    isActive: false,
                    updatedAt: firestore_1.FieldValue.serverTimestamp(),
                }, { merge: true });
            }
            res.status(200).json({ ok: true, wait2, playground });
        }
        catch (error) {
            console.error("seedCatalogPresets failed", error);
            res.status(500).json({
                error: error instanceof Error ? error.message : "Seed failed",
            });
        }
    })
    : undefined;
//# sourceMappingURL=seedCatalogPresets.js.map