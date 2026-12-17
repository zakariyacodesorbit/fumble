"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.validateFumbleMemory = void 0;
const https_1 = require("firebase-functions/v2/https");
const aiImageMemory_1 = require("./aiImageMemory");
const aiPromptValidation_1 = require("./aiPromptValidation");
/** Text model on Fal. Same FAL_KEY as image generation. No coin charge. */
const FAL_LLM_MODEL = "google/gemini-2.5-flash";
const FAL_LLM_ENDPOINT = "https://fal.run/fal-ai/any-llm";
const MAX_MEMORY_CHARS = 2000;
const MAX_CONTEXT_WORDS = 45;
const SYSTEM_PROMPT = `You analyze a short personal memory describing two people meeting or spending time together.

Your job is to identify which details are explicitly stated or reasonably and unambiguously supported by the memory.

Do not require specific keywords. Understand natural language, implied meaning, and different ways people describe real-life interactions.

Return ONLY a valid JSON object with this exact structure:

{
  "place": boolean,
  "insideOutside": boolean,
  "firstTime": boolean,
  "occasion": boolean,
  "context": string
}

### 1. Place

Set \`place\` to true only when the memory identifies a reasonably clear physical location.

Examples:
- "We met in the hotel lobby." → true
- "We talked near the university library." → true
- "We ran into each other at a coffee shop." → true
- "We had a great conversation." → false

Do not invent a location based on the activity.

### 2. Inside or Outside

Set \`insideOutside\` to true only when the physical setting clearly establishes whether the meeting happened indoors or outdoors.

Examples:
- Hotel lobby, office, restaurant dining room, classroom → inside
- Beach, park, open street, outdoor garden → outside
- Enclosed rooftop restaurant → inside
- Open rooftop terrace → outside
- Rooftop with no indication of its structure → false

A location alone does not always establish whether the setting was indoors or outdoors.

### 3. First Time

Set \`firstTime\` to true only when the memory clearly establishes that the two people were meeting for the first time.

Examples:
- "It was the first time we met." → true
- "We introduced ourselves and met for the first time." → true
- "We had never met before." → true
- "We caught up again after months." → false
- "We exchanged numbers at the event." → false unless a first meeting is clearly established.
- No indication of previous acquaintance → false

Never assume that an introduction, handshake, or exchange of contact information automatically means a first meeting.

### 4. Occasion

Set \`occasion\` to true when the memory identifies a clear event, gathering, or reason for the meeting.

Examples:
- Wedding, birthday party, holiday celebration → true
- Office meeting, business conference, university event → true
- Dinner invitation or planned social gathering → true
- "We talked while drinking coffee." → false unless a specific gathering or reason is established.

Do not confuse an activity with the occasion.

### 5. Context

Write one natural, concise sentence describing what you understood from the memory.

Rules:
- Maximum 45 words.
- Use plain, friendly language.
- Mention only details supported by the memory.
- Never invent a location, indoor/outdoor setting, relationship history, or occasion.
- If information is missing, briefly explain what remains unclear.
- Do not mention checklist names, boolean values, or validation rules.
- Do not describe uncertain details as facts.
- Keep the sentence informative without unnecessarily repeating the original memory.

Examples:

Memory: "We first met at a wedding reception in a hotel ballroom."

Context: "You met for the first time inside a hotel ballroom during a wedding reception."

Memory: "We met at a rooftop gathering."

Context: "You met at a rooftop gathering, but it is unclear whether the setting was indoors or outdoors."

Memory: "We had a great conversation."

Context: "You shared a conversation, but the location, meeting history, and occasion are unclear."

### 6. Critical Rules

- Be conservative and evidence-based.
- When a detail is ambiguous or unsupported, return false for that field.
- Do not infer facts from stereotypes, common situations, or typical social behavior.
- Evaluate each boolean independently.
- A missing detail must never prevent other clearly supported details from being true.
- Always return all five fields.
- Return valid JSON only, without Markdown, explanations, or additional text.
- Never include additional JSON properties.`;
function requireAuth(request) {
    if (!request.auth?.uid) {
        throw new https_1.HttpsError("unauthenticated", "Authentication required.");
    }
    return request.auth.uid;
}
function asBool(value) {
    return value === true || value === "true";
}
function limitWords(text, max) {
    const words = text.trim().split(/\s+/).filter(Boolean);
    if (words.length <= max)
        return words.join(" ");
    return words.slice(0, max).join(" ");
}
function parseModelJson(raw) {
    const start = raw.indexOf("{");
    const end = raw.lastIndexOf("}");
    if (start < 0 || end <= start) {
        throw new https_1.HttpsError("internal", "Could not check this memory. Please try again.");
    }
    let parsed;
    try {
        parsed = JSON.parse(raw.slice(start, end + 1));
    }
    catch {
        throw new https_1.HttpsError("internal", "Could not check this memory. Please try again.");
    }
    return {
        place: asBool(parsed.place),
        insideOutside: asBool(parsed.insideOutside),
        firstTime: asBool(parsed.firstTime),
        occasion: asBool(parsed.occasion),
        context: limitWords(String(parsed.context ?? ""), MAX_CONTEXT_WORDS),
    };
}
async function callFalMemoryCheck(params) {
    const response = await fetch(FAL_LLM_ENDPOINT, {
        method: "POST",
        headers: {
            Authorization: `Key ${params.apiKey}`,
            "Content-Type": "application/json",
        },
        body: JSON.stringify({
            model: FAL_LLM_MODEL,
            system_prompt: SYSTEM_PROMPT,
            prompt: params.memory,
            temperature: 0,
        }),
    });
    if (!response.ok) {
        const body = await response.text().catch(() => "");
        console.error("Fal memory check error", response.status, body.slice(0, 400));
        throw new https_1.HttpsError("internal", "Could not check this memory. Please try again.");
    }
    const data = (await response.json());
    const output = data.output;
    if (typeof output === "string" && output.trim())
        return output;
    if (output && typeof output === "object")
        return JSON.stringify(output);
    throw new https_1.HttpsError("internal", "Could not check this memory. Please try again.");
}
/**
 * Read a Record Memory note and decide which of the four details it covers.
 * Auth required. The client sends only the note text.
 */
exports.validateFumbleMemory = (0, https_1.onCall)({
    invoker: "public",
    enforceAppCheck: false,
    secrets: [aiImageMemory_1.falKey],
    timeoutSeconds: 60,
    memory: "256MiB",
}, async (request) => {
    requireAuth(request);
    const memory = (0, aiPromptValidation_1.assertMeaningfulAiPrompt)(String(request.data?.memory ?? "").slice(0, MAX_MEMORY_CHARS), {
        tooShortMessage: "Record a memory before saving.",
        meaninglessMessage: "Enter a clear memory with real words. Random letters or numbers will not work.",
    });
    const raw = await callFalMemoryCheck({
        apiKey: aiImageMemory_1.falKey.value(),
        memory,
    });
    const checked = parseModelJson(raw);
    return {
        place: checked.place,
        insideOutside: checked.insideOutside,
        firstTime: checked.firstTime,
        occasion: checked.occasion,
        memory,
        context: checked.context,
    };
});
//# sourceMappingURL=validateFumbleMemory.js.map