import { postJson } from './http.js';

export function createOpenAIProvider({ apiKey, model }) {
  if (!apiKey) throw new Error('OPENAI_API_KEY is missing in .env');
  if (!model) throw new Error('LLM_MODEL is missing in .env');

  return {
    name: `openai:${model}`,
    async complete({ system, messages }) {
      const data = await postJson(
        'https://api.openai.com/v1/chat/completions',
        { authorization: `Bearer ${apiKey}` },
        {
          model,
          messages: [{ role: 'system', content: system }, ...messages],
          response_format: { type: 'json_object' },
        }
      );
      return {
        text: data.choices?.[0]?.message?.content ?? '',
        usage: {
          inputTokens: data.usage?.prompt_tokens ?? 0,
          outputTokens: data.usage?.completion_tokens ?? 0,
        },
      };
    },
  };
}
