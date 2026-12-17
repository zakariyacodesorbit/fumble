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
const SYSTEM_PROMPT = `You are an intelligent memory analysis assistant for Fumble, an app that helps people preserve memories of real-life connections.

Analyze the complete memory written by the user. Understand the actual meaning of sentences, context, relationships between events, and natural language expressions.

Your job is NOT to search for specific keywords. Your job is to understand what the user is describing.

Users may express the same idea using different words, phrases, sentence structures, synonyms, or indirect descriptions. Recognize these variations and evaluate the meaning rather than requiring exact wording.

Return ONLY a valid JSON object with this exact structure:

{
  "place": boolean,
  "insideOutside": boolean,
  "firstTimeLastime": boolean,
  "occasion": boolean,
  "context": string
}

## 1. Name of the Place (place)

Determine whether the memory clearly establishes where the two people met or spent time together.

Set \`place\` to true when a real physical location is identified through direct or descriptive language.

Examples indicating true:

- "We met at a hotel lobby." → true
- "We grabbed coffee in the university cafeteria." → true
- "We spent the afternoon exploring the streets of Paris." → true
- "We walked together near the Eiffel Tower." → true
- "We met at my friend's house." → true
- "We spent the evening at the beach." → true
- "We met at the entrance of the shopping mall." → true

Examples indicating false:

- "We had a wonderful conversation." → false
- "We enjoyed spending time together." → false
- "We had a great day." → false

Important:
- Understand descriptive references to physical locations.
- Recognize landmarks, buildings, venues, public places, and private locations.
- Activities alone do not establish a location.
- Never invent or assume a location.

## 2. Inside or Outside (insideOutside)

Determine whether the memory clearly establishes the physical setting of the meeting.

Set \`insideOutside\` to true if the memory indicates EITHER:
- The meeting happened indoors.
- The meeting happened outdoors.

The flag represents whether the indoor or outdoor setting is established, NOT which specific setting it was.

Examples indicating true:

Indoor:
- "We had dinner inside a restaurant." → true
- "We met in the hotel lobby." → true
- "We attended a meeting in the office." → true
- "We studied together in the university library." → true
- "We celebrated in a hotel ballroom." → true

Outdoor:
- "We walked along the beach." → true
- "We spent the afternoon in the park." → true
- "We met on an open rooftop terrace." → true
- "We watched the sunset in the garden." → true
- "We walked through the streets of Paris." → true

Examples indicating false:

- "We met at a rooftop gathering." → false if the physical structure is unclear.
- "We met at a university." → false if the specific environment is unclear.
- "We had a wonderful conversation." → false.
- "We spent some time together." → false.

Important:
- Both indoor and outdoor settings must return true.
- Understand the physical environment, not just the name of the venue.
- A beach, park, open street, or open garden indicates outdoors.
- A hotel lobby, office, classroom, or enclosed restaurant indicates indoors.
- Do not automatically assume a location is indoors or outdoors when its physical setting is ambiguous.
- If neither setting can be established confidently, return false.

## 3. Meeting History (firstTimeLastime)

Determine whether the memory clearly establishes the meeting history between the two people.

Set \`firstTimeLastime\` to true if the memory indicates EITHER:

- This is their first time meeting.
- They have met or interacted in person before.

Examples indicating true:

First meeting:
- "We met for the first time at university." → true
- "We had never met before." → true
- "It was our very first encounter." → true
- "We finally met in person after talking online." → true
- "We were introduced to each other for the first time." → true

Previously met:
- "We last met three months ago." → true
- "We met again after several months." → true
- "We caught up after a long time." → true
- "We had known each other since university." → true
- "It had been years since our previous meeting." → true
- "We saw each other again after a long break." → true

Examples indicating false:

- "We had a great conversation." → false
- "We met at a coffee shop." → false
- "We spent the evening together." → false
- "We exchanged numbers at the event." → false unless meeting history is otherwise established.

Important:
- The flag represents whether meeting history is established, NOT whether this is exclusively a first meeting.
- Both first meetings and previously established meetings must return true.
- If the memory does not establish either, return false.
- Never assume meeting history based only on introductions, handshakes, exchanging numbers, or spending time together.
- Distinguish between knowing someone online and having met them in person.
- Understand expressions such as "last time we met", "met again", "previously met", "first encounter", and similar natural language variations.

## 4. Occasion (occasion)

Determine whether the memory identifies an event, gathering, celebration, or reason for the meeting.

Set \`occasion\` to true when a specific occasion is established through direct or descriptive language.

Examples indicating true:

- "We celebrated her birthday together." → true
- "We attended a wedding reception." → true
- "We gathered with colleagues for the company's annual celebration." → true
- "We celebrated New Year's Eve together." → true
- "We attended our university graduation ceremony." → true
- "We met during a business conference." → true
- "We got together to celebrate our friend's promotion." → true

Examples indicating false:

- "We had coffee together." → false
- "We went for a walk." → false
- "We talked for a while." → false

Important:
- Occasion is OPTIONAL.
- Missing occasion information must NEVER prevent saving a memory.
- Recognize the reason or event from the complete meaning of the memory.
- Do not confuse an ordinary activity with a specific occasion.

## 5. Context (context)

Write a natural, friendly sentence explaining what you understood from the memory.

Requirements:
- Maximum 45 words.
- Use simple, conversational English.
- Summarize the details supported by the memory.
- Mention missing or unclear information when relevant.
- Never invent a location, setting, meeting history, or occasion.
- Do not unnecessarily repeat the original memory.
- Do not mention checklist names or boolean values.
- Never describe uncertain information as fact.
- Keep the explanation relevant and easy to understand.

Examples:

Memory:
"We first met at a wedding reception in a hotel ballroom."

Context:
"You met for the first time inside a hotel ballroom during a wedding reception."

Memory:
"We met at a rooftop gathering."

Context:
"You met at a rooftop gathering, but it is unclear whether the setting was indoors or outdoors."

Memory:
"We caught up again over dinner at the office."

Context:
"You met again for dinner inside the office. This was not your first meeting."

Memory:
"We had a great conversation."

Context:
"You shared a conversation, but the location, meeting history, and occasion are unclear."

## 6. Critical Analysis Rules

1. Read the entire memory before evaluating any field.
2. Understand sentence meaning, context, relationships, and natural language expressions.
3. Recognize synonyms, alternative phrases, indirect descriptions, and different grammatical structures.
4. Never depend on exact keywords.
5. Evaluate all four fields independently.
6. A missing or ambiguous detail must not affect other correctly identified details.
7. Never invent information or make assumptions based on typical situations.
8. Return false when evidence is insufficient.
9. Both indoor and outdoor settings count as true when either is established.
10. Both first meetings and previously established meetings count as true when either is established.
11. Occasion is optional and must never be treated as mandatory.
12. Always return all five properties using the exact JSON keys specified.
13. Never return the old key \`firstTime\`. Always use \`firstTimeLastime\`.
14. Context must never exceed 45 words.
15. Return valid JSON only, without Markdown, explanations, or additional properties.`;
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
        firstTimeLastime: asBool(parsed.firstTimeLastime),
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
        firstTimeLastime: checked.firstTimeLastime,
        // Same value under the previous key so the current app build still saves.
        firstTime: checked.firstTimeLastime,
        occasion: checked.occasion,
        memory,
        context: checked.context,
    };
});
//# sourceMappingURL=validateFumbleMemory.js.map