import '../domain/entities/episode.dart';
import '../domain/entities/job.dart';
import '../domain/entities/series.dart';
import '../domain/repositories/studio_repository.dart';

/// JSON -> domain entities. Kept in one place so API changes touch one file.
typedef Json = Map<String, dynamic>;

String _s(dynamic v) => v?.toString() ?? '';
int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
double _d(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
String? _opt(dynamic v) => v == null ? null : v.toString();
Json _obj(dynamic v) => v is Map ? Json.from(v) : <String, dynamic>{};
List<Json> _list(dynamic v) => v is List ? v.whereType<Map>().map((e) => Json.from(e)).toList() : const [];
List<String> _strings(dynamic v) => v is List ? v.map((e) => e.toString()).toList() : const [];

class ServerMapper {
  static ServerInfo info(Json j) => ServerInfo(
        name: _s(j['name']),
        host: _s(j['host']),
        provider: _s(j['provider']),
        model: _s(j['model']),
      );
}

class SeriesMapper {
  static SeriesSummary summary(Json j) => SeriesSummary(
        id: _opt(j['id']),
        title: _s(j['title']).isEmpty ? _s(j['file']) : _s(j['title']),
        genre: _s(j['genre']),
        tone: _s(j['tone']),
        targetSeconds: _i(j['targetSeconds']),
        production: productionFrom(_s(j['production'])),
        cast: _list(j['characters']).map((c) => CastMember(id: _s(c['id']), name: _s(c['name']), refUrl: _opt(c['refUrl']))).toList(),
        episodes: _i(j['episodes']),
        file: _s(j['file']),
        error: _opt(j['error']),
      );

  static CharacterRef ref(Json j) => CharacterRef(view: _s(j['view']), url: _opt(j['url']), prompt: _s(j['prompt']));

  static Character character(Json j) => Character(
        id: _s(j['id']),
        name: _s(j['name']),
        role: _s(j['role']),
        visual: _s(j['visual']),
        wardrobe: _s(j['wardrobe']),
        voiceDescription: _s(j['voiceDescription']),
        flowVoice: _s(j['flowVoice']),
        refs: _list(j['refs']).map(ref).toList(),
      );

  static SeriesDetail detail(Json j) => SeriesDetail(
        id: _s(j['id']),
        title: _s(j['title']),
        genre: _s(j['genre']),
        tone: _s(j['tone']),
        audience: _s(j['audience']),
        targetSeconds: _i(j['targetSeconds']),
        production: productionFrom(_s(j['production'])),
        omniForTalking: _s(j['flowModel']) == 'auto',
        language: _s(j['language']).isEmpty ? 'en' : _s(j['language']),
        ending: _s(j['ending']),
        visualStyle: _s(j['visualStyle']),
        characters: _list(j['characters']).map(character).toList(),
        locations: _list(j['locations']).map((l) => Location(id: _s(l['id']), name: _s(l['name']), visual: _s(l['visual']))).toList(),
        episodes: _list(j['episodes']).map(EpisodeMapper.summary).toList(),
      );
}

class EpisodeMapper {
  static EpisodeSummary summary(Json j) => EpisodeSummary(
        id: _s(j['id']),
        number: _i(j['number']),
        title: _s(j['title']),
        logline: _s(j['logline']),
        status: _s(j['status']),
        shots: _i(j['shots']),
        images: _i(j['images']),
        videos: _i(j['videos']),
        hasVoices: j['hasVoices'] == true,
        finalUrl: _opt(j['finalUrl']),
      );

  static FlowKit flow(Json j) => FlowKit(
        model: _s(j['model']),
        modelLabel: _s(j['modelLabel']),
        credits: _i(j['credits']),
        seconds: _i(j['seconds']),
        talking: j['talking'] == true,
        prompt: _s(j['prompt']),
        tip: _s(j['tip']),
        continuesFrom: _opt(j['continuesFrom']),
        speakers: _list(j['speakers'])
            .map((s) => FlowSpeaker(
                  characterId: _s(s['characterId']),
                  name: _s(s['name']),
                  flowVoice: _s(s['flowVoice']),
                  description: _s(s['description']),
                ))
            .toList(),
      );

  static Shot shot(Json j) => Shot(
        id: _s(j['id']),
        sceneId: _s(j['sceneId']),
        kind: _s(j['kind']),
        animatePriority: _i(j['animatePriority']),
        startS: _d(j['startS']),
        durationS: _d(j['durationS']),
        shotSize: _s(j['shotSize']),
        cameraMove: _s(j['cameraMove']),
        subjectAction: _s(j['subjectAction']),
        settingOverride: _s(j['settingOverride']),
        characters: _list(j['characters']).map((c) => NamedRef(_s(c['id']), _s(c['name']))).toList(),
        dialogue: _list(j['dialogue'])
            .map((d) => ShotLine(lineId: _s(d['lineId']), speaker: _s(d['speaker']), text: _s(d['text']), emotion: _s(d['emotion'])))
            .toList(),
        sfx: _s(j['sfx']),
        imagePrompt: _s(j['imagePrompt']),
        videoPrompt: _s(j['videoPrompt']),
        flow: flow(_obj(j['flow'])),
        referenceImages: _list(j['referenceImages']).map((r) => RefImage(_s(r['characterId']), _s(r['url']))).toList(),
        imageUrl: _opt(j['imageUrl']),
        videoUrl: _opt(j['videoUrl']),
      );

  static Scene scene(Json j) => Scene(
        id: _s(j['id']),
        locationId: _s(j['location_id']),
        timeOfDay: _s(j['time_of_day']),
        description: _s(j['description']),
        lines: _list(j['lines'])
            .map((l) => ScriptLine(id: _s(l['id']), characterId: _s(l['character_id']), text: _s(l['text']), emotion: _s(l['emotion'])))
            .toList(),
      );

  static EpisodeDetail detail(Json j) {
    final outline = _obj(j['outline']);
    final screenplay = _obj(j['screenplay']);
    final options = _obj(j['options']);
    final series = _obj(j['series']);
    final credits = _obj(j['flowCredits']);
    return EpisodeDetail(
      summary: summary(_obj(j['summary'])),
      seriesTitle: _s(series['title']),
      production: productionFrom(_s(series['production'])),
      flowCredits: FlowCredits(total: _i(credits['total']), remaining: _i(credits['remaining']), withRetries: _i(credits['withRetries'])),
      outline: Outline(
        title: _s(outline['title']),
        logline: _s(outline['logline']),
        hook: _s(outline['hook']),
        cliffhanger: _s(outline['cliffhanger']),
      ),
      scenes: _list(screenplay['scenes']).map(scene).toList(),
      characters: _list(j['characters']).map(SeriesMapper.character).toList(),
      shots: _list(j['shots']).map(shot).toList(),
      voices: _list(j['voices'])
          .map((v) => VoiceLine(
                lineId: _s(v['line_id']),
                characterId: _s(v['character_id']),
                voice: _s(v['voice']),
                text: _s(v['text']),
                durationS: _d(v['duration_s']),
              ))
          .toList(),
      musicUrl: _opt(j['musicUrl']),
      finalUrl: _opt(j['finalUrl']),
      captionsUrl: _opt(j['captionsUrl']),
      runningJob: j['runningJob'] is Map ? JobMapper.job(_obj(j['runningJob'])) : null,
      shotSizes: _strings(options['shotSizes']),
      cameraMoves: _strings(options['cameraMoves']),
    );
  }
}

class CompilationMapper {
  static Compilation compilation(Json j) => Compilation(
        name: _s(j['name']),
        url: _s(j['url']),
        bytes: _i(j['bytes']),
        createdAt: DateTime.tryParse(_s(j['createdAt'])) ?? DateTime.now(),
        landscape: _s(j['orientation']) == 'landscape',
      );
}

class JobMapper {
  static Job job(Json j) => Job(
        id: _s(j['id']),
        type: _s(j['type']),
        status: _s(j['status']),
        logs: _strings(j['logs']),
        error: _opt(j['error']),
        result: j['result'] is Map ? Json.from(j['result'] as Map) : null,
      );
}
