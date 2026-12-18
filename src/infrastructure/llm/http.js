const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/**
 * POST JSON with retries on 429 / 5xx / network errors.
 * Timeouts are NOT retried on the same URL (a slow model stays slow) - the caller decides what to do.
 */
export async function postJson(url, headers, body, { retries = 3, timeoutMs = 90_000 } = {}) {
  let lastError;
  for (let attempt = 0; attempt <= retries; attempt++) {
    try {
      const res = await fetch(url, {
        method: 'POST',
        headers: { 'content-type': 'application/json', ...headers },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(timeoutMs),
      });
      const text = await res.text();
      if (res.ok) return JSON.parse(text);

      const retryable = res.status === 429 || res.status >= 500;
      lastError = new Error(`HTTP ${res.status} from ${url}: ${text.slice(0, 500)}`);
      if (!retryable) throw lastError;
    } catch (err) {
      if (err.name === 'TimeoutError' || err.name === 'AbortError') {
        const e = new Error(`TIMEOUT: no answer within ${Math.round(timeoutMs / 1000)}s from ${url}`);
        e.code = 'TIMEOUT';
        throw e;
      }
      if (err.message === 'fetch failed' && err.cause) {
        err.message = `network error calling ${url}: ${err.cause.code || err.cause.message} (check internet / firewall / proxy)`;
      }
      lastError = err;
      if (err.message?.startsWith('HTTP 4') && !err.message.startsWith('HTTP 429')) throw err;
    }
    if (attempt < retries) await sleep(2000 * 2 ** attempt);
  }
  throw lastError;
}
