/**
 * Pull a JSON object out of an LLM reply (handles ```json fences and stray text).
 */
export function extractJson(text) {
  if (!text || !text.trim()) throw new Error('empty response');
  const fenced = text.match(/```(?:json)?\s*([\s\S]*?)```/i);
  const candidate = fenced ? fenced[1] : text;
  const start = candidate.indexOf('{');
  const end = candidate.lastIndexOf('}');
  if (start === -1 || end === -1 || end < start) throw new Error('no JSON object found in response');
  const jsonText = candidate.slice(start, end + 1);
  try {
    return JSON.parse(jsonText);
  } catch (err) {
    throw new Error(`invalid JSON: ${err.message}`);
  }
}

export function slugify(text, max = 40) {
  return (
    String(text)
      .toLowerCase()
      .normalize('NFKD')
      .replace(/[^\w\s-]/g, '')
      .trim()
      .replace(/[\s_]+/g, '-')
      .replace(/-+/g, '-')
      .slice(0, max)
      .replace(/-$/, '') || 'episode'
  );
}

export function formatZodError(error) {
  return error.issues.map((i) => `${i.path.join('.') || '(root)'}: ${i.message}`);
}
