import fs from 'node:fs';
import path from 'node:path';
import { SeriesSchema, OutlineSchema, ScreenplaySchema, ShotListSchema } from '../domain/schemas.js';
import { validateSeries } from '../domain/validators.js';
import { formatZodError } from '../utils/json.js';

export class NotFoundError extends Error {}
export class ValidationError extends Error {}

const readJson = (file) => {
  if (!fs.existsSync(file)) throw new NotFoundError(`not found: ${path.basename(file)}`);
  try {
    return JSON.parse(fs.readFileSync(file, 'utf8'));
  } catch (e) {
    throw new ValidationError(`${path.basename(file)} is not valid JSON: ${e.message}`);
  }
};

export function parseSeries(raw, label = 'series bible') {
  const parsed = SeriesSchema.safeParse(raw);
  if (!parsed.success) throw new ValidationError(`${label} is invalid:\n- ${formatZodError(parsed.error).join('\n- ')}`);
  const check = validateSeries(parsed.data);
  if (check.errors.length) throw new ValidationError(`${label} is invalid:\n- ${check.errors.join('\n- ')}`);
  return parsed.data;
}

export function loadSeriesFile(file) {
  return parseSeries(readJson(file), path.basename(file));
}

/** All series bibles in a folder, keyed by their id. Invalid files are reported, not thrown. */
export function listSeriesFiles(seriesDir) {
  if (!fs.existsSync(seriesDir)) return [];
  return fs
    .readdirSync(seriesDir)
    .filter((f) => f.endsWith('.json'))
    .map((f) => {
      const file = path.join(seriesDir, f);
      try {
        return { file, series: loadSeriesFile(file) };
      } catch (e) {
        return { file, error: e.message };
      }
    });
}

export function loadEpisodeDir(dir, seriesOverride) {
  const read = (name, schema) => {
    const parsed = schema.safeParse(readJson(path.join(dir, name)));
    if (!parsed.success) throw new ValidationError(`${name} is invalid:\n- ${formatZodError(parsed.error).join('\n- ')}`);
    return parsed.data;
  };
  return {
    dir,
    series: seriesOverride || loadSeriesFile(path.join(dir, 'series.snapshot.json')),
    outline: read('outline.json', OutlineSchema),
    screenplay: read('screenplay.json', ScreenplaySchema),
    shotList: read('shotlist.json', ShotListSchema),
  };
}
