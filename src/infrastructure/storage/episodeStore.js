import fs from 'node:fs';
import path from 'node:path';

export function createEpisodeStore(outputDir) {
  const seriesDir = (seriesId) => path.join(outputDir, seriesId);

  const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
  const writeJson = (file, data) => fs.writeFileSync(file, JSON.stringify(data, null, 2) + '\n', 'utf8');
  const writeText = (file, text) => fs.writeFileSync(file, text, 'utf8');

  return {
    readJson,
    writeJson,
    writeText,

    /** Summaries of earlier episodes (for story continuity), oldest first. */
    listEpisodes(seriesId) {
      const dir = seriesDir(seriesId);
      if (!fs.existsSync(dir)) return [];
      return fs
        .readdirSync(dir, { withFileTypes: true })
        .filter((d) => d.isDirectory() && /^ep-\d+/.test(d.name))
        .map((d) => path.join(dir, d.name, 'episode.json'))
        .filter((f) => fs.existsSync(f))
        .map(readJson)
        .sort((a, b) => a.number - b.number);
    },

    nextEpisodeNumber(seriesId) {
      const eps = this.listEpisodes(seriesId);
      return eps.length ? Math.max(...eps.map((e) => e.number)) + 1 : 1;
    },

    createEpisodeDir(seriesId, number, slug) {
      const dir = path.join(seriesDir(seriesId), `ep-${String(number).padStart(2, '0')}-${slug}`);
      if (fs.existsSync(dir)) throw new Error(`Episode folder already exists: ${dir}`);
      fs.mkdirSync(dir, { recursive: true });
      for (const sub of ['shots', 'audio', 'refs']) fs.mkdirSync(path.join(dir, sub), { recursive: true });
      return dir;
    },
  };
}
