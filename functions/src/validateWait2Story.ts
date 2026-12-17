import { onCall, HttpsError } from "firebase-functions/v2/https";
import { falKey } from "./aiImageMemory";
import { assertMeaningfulAiPrompt } from "./aiPromptValidation";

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

function requireAuth(request: { auth?: { uid: string } }): string {
  if (!request.auth?.uid) {
    throw new HttpsError("unauthenticated", "Authentication required.");
  }
  return request.auth.uid;
}

function asBool(value: unknown): boolean {
  return value === true;
}

function parseModelJson(raw: string): { where: boolean; who: boolean; what: boolean } {
  const start = raw.indexOf("{");
  const end = raw.lastIndexOf("}");
  if (start < 0 || end <= start) {
    throw new HttpsError(
      "internal",
      "Could not check this story. Please try again."
    );
  }
  let parsed: Record<string, unknown>;
  try {
    parsed = JSON.parse(raw.slice(start, end + 1)) as Record<string, unknown>;
  } catch {
    throw new HttpsError(
      "internal",
      "Could not check this story. Please try again."
    );
  }
  return {
    where: asBool(parsed.where),
    who: asBool(parsed.who),
    what: asBool(parsed.what),
  };
}

async function callFalStoryCheck(params: {
  apiKey: string;
  story: string;
}): Promise<string> {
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
    throw new HttpsError(
      "internal",
      "Could not check this story. Please try again."
    );
  }

  const data = (await response.json()) as { output?: unknown };
  const output = data.output;
  if (typeof output === "string" && output.trim()) return output;
  if (output && typeof output === "object") return JSON.stringify(output);
  throw new HttpsError(
    "internal",
    "Could not check this story. Please try again."
  );
}

/**
 * Read a Wait 2 story and decide whether it covers place, people, and action.
 * Auth required. The client sends only the story text.
 */
export const validateWait2Story = onCall(
  {
    invoker: "public",
    enforceAppCheck: false,
    secrets: [falKey],
    timeoutSeconds: 60,
    memory: "256MiB",
  },
  async (request) => {
    requireAuth(request);
    const story = assertMeaningfulAiPrompt(
      String(request.data?.story ?? "").slice(0, MAX_STORY_CHARS),
      {
        tooShortMessage: "Write a short story before generating.",
        meaninglessMessage:
          "Enter a clear story with real words. Random letters or numbers will not work.",
      }
    );

    const raw = await callFalStoryCheck({
      apiKey: falKey.value(),
      story,
    });
    const checked = parseModelJson(raw);
    return {
      where: checked.where,
      who: checked.who,
      what: checked.what,
      story,
    };
  }
);
