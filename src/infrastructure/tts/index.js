import { createRequire } from 'node:module';
import { writeSilentWav } from '../audio/wav.js';
import { estimateSpeechSeconds } from '../../domain/validators.js';

/**
 * Kokoro: free, open-source TTS that runs on your own PC (no API key, no limits).
 * The first run downloads the model (~90 MB) and caches it.
 */
export function createKokoroTts({ dtype = 'q8', log = console.log } = {}) {
  let ttsPromise;
  const load = () => {
    if (!ttsPromise) {
      log('  loading Kokoro voice model (first run downloads ~90 MB, then it is cached)...');
      // Load the CommonJS build on purpose: the ESM build finds its voice files with import.meta.dirname,
      // which is undefined before Node 20.11 ("paths[0] ... Received undefined"). The CJS build uses __dirname.
      ttsPromise = Promise.resolve()
        .then(() => createRequire(import.meta.url)('kokoro-js'))
        .then(({ KokoroTTS }) => KokoroTTS.from_pretrained('onnx-community/Kokoro-82M-v1.0-ONNX', { dtype, device: 'cpu' }))
        .catch((err) => {
          ttsPromise = undefined;
          throw new Error(`could not load Kokoro (${err.message}). Run "npm install" and check your internet for the first download.`);
        });
    }
    return ttsPromise;
  };

  return {
    name: 'kokoro',
    async voices() {
      const tts = await load();
      return Object.keys(tts.voices || {});
    },
    async synthesize({ text, voice, speed = 1, outFile }) {
      const tts = await load();
      const audio = await tts.generate(text, { voice, speed });
      await audio.save(outFile);
    },
  };
}

/** Silent placeholder audio of the estimated speech length. For tests and quick timing previews. */
export function createSilentTts() {
  return {
    name: 'silent',
    async voices() {
      return [];
    },
    async synthesize({ text, speed = 1, outFile }) {
      writeSilentWav(outFile, estimateSpeechSeconds(text) / speed);
    },
  };
}

export function createTts(provider, options) {
  if (provider === 'silent') return createSilentTts();
  if (provider === 'kokoro' || !provider) return createKokoroTts(options);
  throw new Error(`unknown TTS provider "${provider}" (use kokoro or silent)`);
}
