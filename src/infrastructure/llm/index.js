import { createAnthropicProvider } from './anthropic.js';
import { createOpenAIProvider } from './openai.js';
import { createGeminiProvider } from './gemini.js';
import { createMockProvider } from './mock.js';

export function createLlm(config, providerOverride) {
  const provider = providerOverride || config.provider;
  switch (provider) {
    case 'anthropic':
      return createAnthropicProvider({
        apiKey: config.anthropicApiKey,
        model: config.model,
        workspaceId: config.anthropicWorkspaceId,
        version: config.anthropicVersion,
      });
    case 'openai':
      return createOpenAIProvider({ apiKey: config.openaiApiKey, model: config.model });
    case 'gemini':
      return createGeminiProvider({
        apiKey: config.geminiApiKey,
        model: config.model,
        fallbackModels: config.fallbackModels,
        thinkingLevel: config.geminiThinkingLevel,
        timeoutMs: config.timeoutSeconds * 1000,
      });
    case 'mock':
      return createMockProvider();
    default:
      throw new Error(`Unknown LLM_PROVIDER "${provider}". Use gemini, anthropic, openai or mock.`);
  }
}
