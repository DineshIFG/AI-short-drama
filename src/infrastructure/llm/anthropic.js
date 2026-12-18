import { postJson } from './http.js';

export function createAnthropicProvider({ apiKey, model, workspaceId, version }) {
  if (!apiKey) throw new Error('ANTHROPIC_API_KEY is missing in .env');
  if (!apiKey.startsWith('sk-ant-')) throw new Error('ANTHROPIC_API_KEY looks wrong - it must start with "sk-ant-"');
  if (!model) throw new Error('LLM_MODEL is missing in .env');

  const headers = {
    authorization: `Bearer ${apiKey}`,
    'anthropic-version': version || '2023-06-01',
  };
  // Only needed when the key was created WITHOUT selecting a workspace
  if (workspaceId) headers['anthropic-workspace-id'] = workspaceId;

  return {
    name: `anthropic:${model}`,
    /**
     * @param {{system: string, messages: {role: 'user'|'assistant', content: string}[], maxTokens?: number}} req
     */
    async complete({ system, messages, maxTokens = 16000 }) {
      const data = await postJson('https://api.anthropic.com/v1/messages', headers, {
        model,
        max_tokens: maxTokens,
        system,
        messages,
      });
      const text = (data.content || [])
        .filter((b) => b.type === 'text')
        .map((b) => b.text)
        .join('');
      return {
        text,
        usage: {
          inputTokens: data.usage?.input_tokens ?? 0,
          outputTokens: data.usage?.output_tokens ?? 0,
        },
      };
    },
  };
}
