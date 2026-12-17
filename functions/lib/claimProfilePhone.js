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
exports.claimProfilePhone = void 0;
const admin = __importStar(require("firebase-admin"));
const https_1 = require("firebase-functions/v2/https");
const db = admin.firestore();
function normalizePhone(raw) {
    const digits = String(raw || "").replace(/\D/g, "");
    return digits ? `+${digits}` : "";
}
function claimId(normalized) {
    return normalized.replace(/\D/g, "");
}
/**
 * Reserves a profile phone for one account. An empty phone releases it.
 * WhatsApp is not claimed here.
 */
exports.claimProfilePhone = (0, https_1.onCall)({
    invoker: "public",
    enforceAppCheck: false,
}, async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
        throw new https_1.HttpsError("unauthenticated", "Authentication required.");
    }
    const normalized = normalizePhone(String(request.data?.phone ?? ""));
    const digits = claimId(normalized);
    if (normalized && (digits.length < 7 || digits.length > 15)) {
        throw new https_1.HttpsError("invalid-argument", "Enter a valid phone number.");
    }
    const userRef = db.collection("users").doc(uid);
    await db.runTransaction(async (tx) => {
        const userSnap = await tx.get(userRef);
        if (!userSnap.exists) {
            throw new https_1.HttpsError("not-found", "Profile not found.");
        }
        const previous = normalizePhone(String(userSnap.data()?.phone ?? ""));
        if (previous === normalized)
            return;
        const nextClaim = normalized
            ? db.collection("phoneClaims").doc(digits)
            : null;
        const prevClaim = previous
            ? db.collection("phoneClaims").doc(claimId(previous))
            : null;
        const nextSnap = nextClaim ? await tx.get(nextClaim) : null;
        const prevSnap = prevClaim && prevClaim.path !== nextClaim?.path
            ? await tx.get(prevClaim)
            : null;
        const taken = normalized
            ? await tx.get(db.collection("users").where("phone", "==", normalized).limit(5))
            : null;
        if (nextSnap?.exists && String(nextSnap.data()?.uid || "") !== uid) {
            throw new https_1.HttpsError("already-exists", "This phone number is already used.");
        }
        if (taken?.docs.some((doc) => doc.id !== uid)) {
            throw new https_1.HttpsError("already-exists", "This phone number is already used.");
        }
        if (nextClaim && !nextSnap?.exists) {
            tx.set(nextClaim, {
                uid,
                phone: normalized,
                updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
        }
        if (prevClaim &&
            prevSnap?.exists &&
            String(prevSnap.data()?.uid || "") === uid) {
            tx.delete(prevClaim);
        }
        tx.update(userRef, {
            phone: normalized,
            lastActiveAt: admin.firestore.FieldValue.serverTimestamp(),
        });
    });
    return { phone: normalized };
});
//# sourceMappingURL=claimProfilePhone.js.map