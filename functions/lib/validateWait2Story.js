"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.validateWait2Story = void 0;
const https_1 = require("firebase-functions/v2/https");
const aiImageMemory_1 = require("./aiImageMemory");
const aiPromptValidation_1 = require("./aiPromptValidation");
/** Text model on Fal. Same FAL_KEY as image generation. No coin charge. */
const FAL_LLM_MODEL = "google/gemini-2.5-flash";
const FAL_LLM_ENDPOINT = "https://fal.run/fal-ai/any-llm";
const MAX_STORY_CHARS = 2000;
const SYSTEM_PROMPT = `You analyze a short visual story someone wants turned into an image or video.

Your job is to identify which details are explicitly stated or reasonably and unambiguously supported by the story.

Do not require specific keywords. Understand natural language, implied meaning, and different ways people describe a scene.

Do not rewrite the story. Do not invent missing details.

Return ONLY a valid JSON object with this exact structure:

{
  "where": boolean,
  "who": boolean,
  "what": boolean
}

### 1. Where

Set \`where\` to true only when the story identifies a reasonably clear physical place or setting.

Examples:
- "I'm in Italy, walking the old streets." → true
- "We're on the beach at sunset." → true
- "In the hotel lobby." → true
- "Two friends laughing together." → false
- "Dancing and having fun." → false

Do not invent a place from the activity alone.

### 2. Who

Set \`who\` to true only when the story says who or what should appear: the speaker, another person, a group, or a clear subject.

Examples:
- "Just me on screen." → true
- "Me and my sister." → true
- "A couple at a cafe." → true
- "The old streets of Rome at night." → false
- "A beautiful sunset." → false

Do not assume a person is included just because this will become a video.

### 3. What

Set \`what\` to true only when the story says what is happening or what the people are doing.

Examples:
- "Sightseeing and exploring the old streets." → true
- "We're having dinner and talking." → true
- "Just me, dancing." → true
- "I'm in Italy, just me on screen." → false
- "At the beach with my friends." → false

A place or a list of people is not an activity. Do not treat the setting as the action.

### Critical rules

- All three values are independent.
- If a detail is missing or unclear, set that value to false.
- Never set a value to true because it seems likely.
- Return JSON only. No markdown, no explanation.`;
function requireAuth(request) {
    if (!request.auth?.uid) {
        throw new https_1.HttpsError("unauthenticated", "Authentication required.");
    }
    return request.auth.uid;
}
function asBool(value) {
    return value === true;
}
function parseModelJson(raw) {
    const start = raw.indexOf("{");
    const end = raw.lastIndexOf("}");
    if (start < 0 || end <= start) {
        throw new https_1.HttpsError("internal", "Could not check this story. Please try again.");
    }
    let parsed;
    try {
        parsed = JSON.parse(raw.slice(start, end + 1));
    }
    catch {
        throw new https_1.HttpsError("internal", "Could not check this story. Please try again.");
    }
    return {
        where: asBool(parsed.where),
        who: asBool(parsed.who),
        what: asBool(parsed.what),
    };
}
async function callFalStoryCheck(params) {
    const response = await fetch(FAL_LLM_ENDPOINT, {
        method: "POST",
        headers: {
            Authorization: `Key ${params.apiKey}`,
            "Content-Type": "application/json",
        },
        body: JSON.stringify({
            model: FAL_LLM_MODEL,
            system_prompt: SYSTEM_PROMPT,
            prompt: params.story,
            temperature: 0,
        }),
    });
    if (!response.ok) {
        const body = await response.text().catch(() => "");
        console.error("Fal Wait 2 story check error", response.status, body.slice(0, 400));
        throw new https_1.HttpsError("internal", "Could not check this story. Please try again.");
    }
    const data = (await response.json());
    const output = data.output;
    if (typeof output === "string" && output.trim())
        return output;
    if (output && typeof output === "object")
        return JSON.stringify(output);
    throw new https_1.HttpsError("internal", "Could not check this story. Please try again.");
}
/**
 * Read a Wait 2 story and decide whether it covers place, people, and action.
 * Auth required. The client sends only the story text.
 */
exports.validateWait2Story = (0, https_1.onCall)({
    invoker: "public",
    enforceAppCheck: false,
    secrets: [aiImageMemory_1.falKey],
    timeoutSeconds: 60,
    memory: "256MiB",
}, async (request) => {
    requireAuth(request);
    const story = (0, aiPromptValidation_1.assertMeaningfulAiPrompt)(String(request.data?.story ?? "").slice(0, MAX_STORY_CHARS), {
        tooShortMessage: "Write a short story before generating.",
        meaninglessMessage: "Enter a clear story with real words. Random letters or numbers will not work.",
    });
    const raw = await callFalStoryCheck({
        apiKey: aiImageMemory_1.falKey.value(),
        story,
    });
    const checked = parseModelJson(raw);
    return {
        where: checked.where,
        who: checked.who,
        what: checked.what,
        story,
    };
});
//# sourceMappingURL=validateWait2Story.js.map