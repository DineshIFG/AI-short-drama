import crypto from 'node:crypto';

/**
 * In-memory background jobs (generate script, voices, assemble). The web app polls GET /api/jobs/:id.
 * One running job per key (e.g. per episode) so a double click cannot start two renders.
 */
export function createJobManager({ maxLogLines = 400 } = {}) {
  const jobs = new Map();
  const runningByKey = new Map();

  function start({ type, key, run }) {
    if (key && runningByKey.has(key)) {
      const existing = jobs.get(runningByKey.get(key));
      if (existing?.status === 'running') return existing;
    }
    const job = {
      id: crypto.randomUUID(),
      type,
      key: key || null,
      status: 'running',
      logs: [],
      result: null,
      error: null,
      startedAt: new Date().toISOString(),
      finishedAt: null,
    };
    jobs.set(job.id, job);
    if (key) runningByKey.set(key, job.id);

    const log = (line) => {
      job.logs.push(String(line));
      if (job.logs.length > maxLogLines) job.logs.splice(0, job.logs.length - maxLogLines);
    };

    Promise.resolve()
      .then(() => run(log))
      .then((result) => {
        job.status = 'done';
        job.result = result ?? null;
      })
      .catch((err) => {
        job.status = 'error';
        job.error = err.message;
        log(`ERROR: ${err.message}`);
      })
      .finally(() => {
        job.finishedAt = new Date().toISOString();
        if (key && runningByKey.get(key) === job.id) runningByKey.delete(key);
      });

    return job;
  }

  return {
    start,
    get: (id) => jobs.get(id),
    runningFor: (key) => {
      const id = runningByKey.get(key);
      return id ? jobs.get(id) : null;
    },
  };
}
