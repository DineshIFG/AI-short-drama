import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';

/**
 * Minimal .env loader (no dependency). Existing process.env values win.
 */
function loadEnvFile(file = path.resolve(process.cwd(), '.env')) {
  if (!fs.existsSync(file)) return;
  const lines = fs.readFileSync(file, 'utf8').split(/\r?\n/);
  for (const raw of lines) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const eq = line.indexOf('=');
    if (eq === -1) continue;
    const key = line.slice(0, eq).trim();
    let value = line.slice(eq + 1).trim();
    if ((value.startsWith('"') && value.endsWith('"')) || (value.startsWith("'") && value.endsWith("'"))) {
      value = value.slice(1, -1);
    }
    if (process.env[key] === undefined) process.env[key] = value;
  }
}

loadEnvFile();

const num = (v, fallback) => {
  if (v === undefined || v === '') return fallback;
  const n = Number(v);
  return Number.isFinite(n) ? n : fallback;
};

export const config = {
  provider: process.env.LLM_PROVIDER || 'anthropic',
  model: process.env.LLM_MODEL || '',
  fallbackModels: (process.env.LLM_FALLBACK_MODELS || '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean),
  anthropicApiKey: process.env.ANTHROPIC_API_KEY || '',
  anthropicWorkspaceId: process.env.ANTHROPIC_WORKSPACE_ID || '',
  anthropicVersion: process.env.ANTHROPIC_VERSION || '2023-06-01',
  openaiApiKey: process.env.OPENAI_API_KEY || '',
  geminiApiKey: process.env.GEMINI_API_KEY || '',
  imageModels: [process.env.IMAGE_MODEL || 'gemini-3.1-flash-lite-image', ...(process.env.IMAGE_FALLBACK_MODELS ?? 'gemini-nano-banana-2.1')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean)],
  geminiThinkingLevel: process.env.GEMINI_THINKING_LEVEL ?? 'low',
  timeoutSeconds: num(process.env.LLM_TIMEOUT_S, 90),
  inputPricePerMTok: num(process.env.LLM_INPUT_PRICE_PER_MTOK, null),
  outputPricePerMTok: num(process.env.LLM_OUTPUT_PRICE_PER_MTOK, null),
  outputDir: path.resolve(process.cwd(), process.env.OUTPUT_DIR || 'output'),
  ttsProvider: process.env.TTS_PROVIDER || 'kokoro',
  downloadsDir: process.env.DOWNLOADS_DIR || path.join(os.homedir(), 'Downloads'),
  maxRepairs: num(process.env.MAX_REPAIRS, 2),
};
