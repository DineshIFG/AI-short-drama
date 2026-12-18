import fs from 'node:fs';
import path from 'node:path';
import { postJson } from '../llm/http.js';

const BASE = 'https://generativelanguage.googleapis.com/v1beta';

const MIME = { '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.webp': 'image/webp' };

const shouldFallback = (err) =>
  err.code === 'TIMEOUT' || /HTTP (503|429|500|404)/.test(err.message) || /UNAVAILABLE|RESOURCE_EXHAUSTED|NOT_FOUND/.test(err.message);

/**
 * Image generation with Gemini image models ("Nano Banana").
 * Reference images (character sheets) are sent with the prompt to keep faces consistent.
 */
export function createGeminiImageProvider({ apiKey, models, aspectRatio = '9:16', timeoutMs = 120_000, log = console.log }) {
  if (!apiKey) throw new Error('GEMINI_API_KEY is missing in .env');
  if (!models.length) throw new Error('IMAGE_MODEL is missing in .env');

  async function callModel(model, { prompt, referenceFiles }) {
    const parts = [];
    for (const file of referenceFiles) {
      const mimeType = MIME[path.extname(file).toLowerCase()];
      if (!mimeType) continue;
      parts.push({ inlineData: { mimeType, data: fs.readFileSync(file).toString('base64') } });
    }
    parts.push({ text: prompt });

    const data = await postJson(
      `${BASE}/models/${model}:generateContent`,
      { 'x-goog-api-key': apiKey },
      {
        contents: [{ role: 'user', parts }],
        generationConfig: {
          responseModalities: ['IMAGE'],
          imageConfig: { aspectRatio },
        },
      },
      { retries: 1, timeoutMs }
    );

    const candidate = data.candidates?.[0];
    const imagePart = (candidate?.content?.parts || []).find((p) => p.inlineData?.data);
    if (!imagePart) {
      const textPart = (candidate?.content?.parts || []).find((p) => p.text)?.text;
      const reason = data.promptFeedback?.blockReason || candidate?.finishReason || 'unknown';
      throw new Error(`No image returned by ${model} (reason: ${reason})${textPart ? `: ${textPart.slice(0, 300)}` : ''}`);
    }
    return {
      bytes: Buffer.from(imagePart.inlineData.data, 'base64'),
      mimeType: imagePart.inlineData.mimeType || 'image/png',
      model,
    };
  }

  return {
    async generate({ prompt, referenceFiles = [] }) {
      let lastError;
      for (const model of models) {
        try {
          return await callModel(model, { prompt, referenceFiles });
        } catch (err) {
          lastError = err;
          if (/limit: 0\b/.test(err.message)) {
            throw new Error(
              `${model}: your Gemini key has NO free quota for image models (limit: 0). ` +
                'Enable billing for this project in Google AI Studio (Get API key -> Set up billing), ' +
                'or generate images manually from prompts.md and save them into shots/.'
            );
          }
          if (!shouldFallback(err)) throw err;
          const next = models[models.indexOf(model) + 1];
          if (next) log(`  ${model} failed (${err.message.slice(0, 120)}), trying ${next}...`);
        }
      }
      throw lastError;
    },
  };
}
