export function createCostTracker({ inputPricePerMTok, outputPricePerMTok, providerName }) {
  const calls = [];

  return {
    record(stage, attempt, usage) {
      calls.push({ stage, attempt, inputTokens: usage.inputTokens, outputTokens: usage.outputTokens });
    },
    summary() {
      const inputTokens = calls.reduce((s, c) => s + c.inputTokens, 0);
      const outputTokens = calls.reduce((s, c) => s + c.outputTokens, 0);
      const priced = inputPricePerMTok !== null && outputPricePerMTok !== null;
      const usd = priced
        ? Number(((inputTokens * inputPricePerMTok + outputTokens * outputPricePerMTok) / 1_000_000).toFixed(4))
        : null;
      return {
        provider: providerName,
        calls,
        inputTokens,
        outputTokens,
        costUsd: usd,
        note: priced ? undefined : 'Set LLM_INPUT_PRICE_PER_MTOK and LLM_OUTPUT_PRICE_PER_MTOK in .env to get USD cost.',
      };
    },
  };
}
