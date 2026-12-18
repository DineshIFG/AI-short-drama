import { postJson } from './http.js';

const BASE = 'https://generativelanguage.googleapis.com/v1beta';

// Busy (503/429/500), retired / unknown model (404) or too slow (timeout) -> try the next model in the list
const shouldFallback = (err) =>
  err.code === 'TIMEOUT' ||
  /HTTP (503|429|500|404)/.test(err.message) ||
  /UNAVAILABLE|RESOURCE_EXHAUSTED|NOT_FOUND/.test(err.message);

const fallbackReason = (err) => {
  if (err.code === 'TIMEOUT') return 'is too slow';
  if (/404|NOT_FOUND/.test(err.message)) return 'is not available';
  return 'is busy';
};

// A 400 that complains about the thinking setting -> resend without it
const isThinkingConfigError = (err) => /HTTP 400/.test(err.message) && /thinking/i.test(err.message);

/**
 * Gemini provider with:
 *  - low "thinking" by default (much faster for structured JSON writing)
 *  - per-request timeout
 *  - model fallback when a model is busy, retired or too slow
 */
export function createGeminiProvider({
  apiKey,
  model,
  fallbackModels = [],
  thinkingLevel = 'low',
  timeoutMs = 90_000,
  log = console.log,
}) {
  if (!apiKey) throw new Error('GEMINI_API_KEY is missing in .env (create one at aistudio.google.com)');
  if (!model) throw new Error('LLM_MODEL is missing in .env. Run "node src/cli.js models --provider gemini" to see names.');

  const models = [model, ...fallbackModels.filter((m) => m && m !== model)];
  const pathOf = (m) => (m.startsWith('models/') ? m : `models/${m}`);
  const noThinkingConfig = new Set(); // models that rejected thinkingConfig

  async function callModel(m, { system, messages, maxTokens }) {
    const generationConfig = { responseMimeType: 'application/json', maxOutputTokens: maxTokens };
    const useThinking = thinkingLevel && thinkingLevel !== 'off' && !noThinkingConfig.has(m);
    if (useThinking) generationConfig.thinkingConfig = { thinkingLevel };

    const body = {
      systemInstruction: { parts: [{ text: system }] },
      contents: messages.map((msg) => ({
        role: msg.role === 'assistant' ? 'model' : 'user',
        parts: [{ text: msg.content }],
      })),
      generationConfig,
    };

    let data;
    try {
      data = await postJson(`${BASE}/${pathOf(m)}:generateContent`, { 'x-goog-api-key': apiKey }, body, {
        retries: 1,
        timeoutMs,
      });
    } catch (err) {
      if (useThinking && isThinkingConfigError(err)) {
        noThinkingConfig.add(m);
        log(`    ${m} does not accept thinkingLevel, retrying without it...`);
        return callModel(m, { system, messages, maxTokens });
      }
      throw err;
    }

    const candidate = data.candidates?.[0];
    if (!candidate) {
      const reason = data.promptFeedback?.blockReason;
      throw new Error(`Gemini returned no answer${reason ? ` (blocked: ${reason})` : ''}`);
    }
    const text = (candidate.content?.parts || [])
      .filter((p) => typeof p.text === 'string' && !p.thought)
      .map((p) => p.text)
      .join('');
    if (!text && candidate.finishReason) {
      throw new Error(`Gemini stopped without text (finishReason: ${candidate.finishReason})`);
    }

    const u = data.usageMetadata || {};
    return {
      text,
      usage: {
        inputTokens: u.promptTokenCount ?? 0,
        outputTokens: (u.candidatesTokenCount ?? 0) + (u.thoughtsTokenCount ?? 0),
      },
    };
  }

  return {
    name: `gemini:${models.join('>')}`,
    async complete({ system, messages, maxTokens = 16384 }) {
      let lastError;
      for (const m of models) {
        try {
          return await callModel(m, { system, messages, maxTokens });
        } catch (err) {
          lastError = err;
          if (!shouldFallback(err)) throw err;
          const next = models[models.indexOf(m) + 1];
          if (next) log(`    ${m} ${fallbackReason(err)}, switching to ${next}...`);
        }
      }
      throw new Error(
        `No Gemini model worked (${models.join(', ')}). If they are busy or slow, try again in a few minutes; ` +
          `if they are not available, run "node src/cli.js models --provider gemini" and update LLM_MODEL.\nLast error: ${lastError.message}`
      );
    },
  };
}

/** Lists models that support generateContent, for picking LLM_MODEL. */
export async function listGeminiModels(apiKey) {
  if (!apiKey) throw new Error('GEMINI_API_KEY is missing in .env');
  const res = await fetch(`${BASE}/models?pageSize=200`, {
    headers: { 'x-goog-api-key': apiKey },
    signal: AbortSignal.timeout(30_000),
  });
  const body = await res.text();
  if (!res.ok) throw new Error(`HTTP ${res.status}: ${body.slice(0, 400)}`);
  const data = JSON.parse(body);
  return (data.models || [])
    .filter((m) => (m.supportedGenerationMethods || []).includes('generateContent'))
    .map((m) => ({ id: m.name.replace(/^models\//, ''), displayName: m.displayName }));
}
