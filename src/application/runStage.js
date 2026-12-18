import { extractJson, formatZodError } from '../utils/json.js';
import { SYSTEM_PROMPT, repairPrompt } from './writerPrompts.js';

/**
 * Ask the LLM for one stage, then validate (schema + cross-references).
 * On failure, send the errors back and ask for a fix, up to maxRepairs times.
 */
export async function runStage({ llm, stage, prompt, schema, crossValidate, context, maxRepairs, cost, log }) {
  const messages = [{ role: 'user', content: prompt }];

  for (let attempt = 0; attempt <= maxRepairs; attempt++) {
    log(`  ${stage}: ${attempt === 0 ? 'writing' : `repair attempt ${attempt}`}...`);
    const started = Date.now();
    const ticker = setInterval(() => log(`    ...still waiting (${Math.round((Date.now() - started) / 1000)}s)`), 20_000);
    let res;
    try {
      res = await llm.complete({ system: SYSTEM_PROMPT, messages, stage, context });
    } finally {
      clearInterval(ticker);
    }
    log(`    answered in ${((Date.now() - started) / 1000).toFixed(1)}s`);
    cost.record(stage, attempt, res.usage);

    let errors = [];
    let warnings = [];
    let data = null;
    let stats;

    try {
      const raw = extractJson(res.text);
      const parsed = schema.safeParse(raw);
      if (!parsed.success) {
        errors = formatZodError(parsed.error);
      } else {
        data = parsed.data;
        const check = crossValidate ? crossValidate(data) : { errors: [], warnings: [] };
        errors = check.errors;
        warnings = check.warnings;
        stats = check.stats;
      }
    } catch (err) {
      errors = [err.message];
    }

    if (errors.length === 0) {
      for (const w of warnings) log(`    warning: ${w}`);
      if (stats) log(`    ok ${JSON.stringify(stats)}`);
      return { data, warnings, attempts: attempt + 1 };
    }

    log(`    ${errors.length} problem(s): ${errors.slice(0, 3).join(' | ')}${errors.length > 3 ? ' ...' : ''}`);
    messages.push({ role: 'assistant', content: res.text || '{}' });
    messages.push({ role: 'user', content: repairPrompt(errors) });

    if (attempt === maxRepairs) {
      const e = new Error(`${stage} failed validation after ${maxRepairs + 1} attempts:\n- ${errors.join('\n- ')}`);
      e.lastText = res.text;
      throw e;
    }
  }
}
