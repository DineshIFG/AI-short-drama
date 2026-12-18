import 'package:equatable/equatable.dart';

import 'job.dart';
import 'series.dart';

class EpisodeSummary extends Equatable {
  final String id;
  final int number;
  final String title;
  final String logline;
  final String status;
  final int shots;
  final int images;
  final int videos;
  final bool hasVoices;
  final String? finalUrl;

  const EpisodeSummary({
    required this.id,
    required this.number,
    required this.title,
    required this.logline,
    required this.status,
    required this.shots,
    required this.images,
    required this.videos,
    required this.hasVoices,
    required this.finalUrl,
  });

  bool get isRendered => finalUrl != null;

  @override
  List<Object?> get props => [id, status, images, videos, hasVoices, finalUrl];
}

class NamedRef extends Equatable {
  final String id;
  final String name;

  const NamedRef(this.id, this.name);

  @override
  List<Object?> get props => [id, name];
}

class ShotLine extends Equatable {
  final String lineId;
  final String speaker;
  final String text;
  final String emotion;

  const ShotLine({required this.lineId, required this.speaker, required this.text, required this.emotion});

  @override
  List<Object?> get props => [lineId, text];
}

class RefImage extends Equatable {
  final String characterId;
  final String url;

  const RefImage(this.characterId, this.url);

  @override
  List<Object?> get props => [characterId, url];
}

class FlowSpeaker extends Equatable {
  final String characterId;
  final String name;
  final String flowVoice;
  final String description;

  const FlowSpeaker({required this.characterId, required this.name, required this.flowVoice, required this.description});

  @override
  List<Object?> get props => [characterId, flowVoice];
}

/// Everything needed to make this shot's clip in Google Flow.
class FlowKit extends Equatable {
  final String model; // veo-3.1-lite | omni-flash-1.2
  final String modelLabel;
  final int credits;
  final int seconds;
  final bool talking;
  final String prompt;
  final String tip;
  final String? continuesFrom; // shot id this one can Extend
  final List<FlowSpeaker> speakers;

  const FlowKit({
    required this.model,
    required this.modelLabel,
    required this.credits,
    required this.seconds,
    required this.talking,
    required this.prompt,
    required this.tip,
    required this.continuesFrom,
    required this.speakers,
  });

  @override
  List<Object?> get props => [model, credits, seconds, prompt, speakers];
}

class Shot extends Equatable {
  final String id;
  final String sceneId;
  final String kind; // still | video
  final int animatePriority;
  final double startS;
  final double durationS;
  final String shotSize;
  final String cameraMove;
  final String subjectAction;
  final String settingOverride;
  final List<NamedRef> characters;
  final List<ShotLine> dialogue;
  final String sfx;
  final String imagePrompt;
  final String videoPrompt;
  final FlowKit flow;
  final List<RefImage> referenceImages;
  final String? imageUrl;
  final String? videoUrl;

  const Shot({
    required this.id,
    required this.sceneId,
    required this.kind,
    required this.animatePriority,
    required this.startS,
    required this.durationS,
    required this.shotSize,
    required this.cameraMove,
    required this.subjectAction,
    required this.settingOverride,
    required this.characters,
    required this.dialogue,
    required this.sfx,
    required this.imagePrompt,
    required this.videoPrompt,
    required this.flow,
    required this.referenceImages,
    required this.imageUrl,
    required this.videoUrl,
  });

  bool get hasImage => imageUrl != null;
  bool get hasVideo => videoUrl != null;

  @override
  List<Object?> get props =>
      [id, imageUrl, videoUrl, subjectAction, settingOverride, cameraMove, shotSize, durationS, imagePrompt, flow];
}

class ScriptLine extends Equatable {
  final String id;
  final String characterId;
  final String text;
  final String emotion;

  const ScriptLine({required this.id, required this.characterId, required this.text, required this.emotion});

  @override
  List<Object?> get props => [id, text];
}

class Scene extends Equatable {
  final String id;
  final String locationId;
  final String timeOfDay;
  final String description;
  final List<ScriptLine> lines;

  const Scene({required this.id, required this.locationId, required this.timeOfDay, required this.description, required this.lines});

  @override
  List<Object?> get props => [id, lines];
}

class Outline extends Equatable {
  final String title;
  final String logline;
  final String hook;
  final String cliffhanger;

  const Outline({required this.title, required this.logline, required this.hook, required this.cliffhanger});

  @override
  List<Object?> get props => [title, logline, hook, cliffhanger];
}

class VoiceLine extends Equatable {
  final String lineId;
  final String characterId;
  final String voice;
  final String text;
  final double durationS;

  const VoiceLine({required this.lineId, required this.characterId, required this.voice, required this.text, required this.durationS});

  @override
  List<Object?> get props => [lineId, voice, durationS];
}

class FlowCredits extends Equatable {
  final int total;
  final int remaining;
  final int withRetries; // plan with this: about 1 in 2 clips needs a second try

  const FlowCredits({required this.total, required this.remaining, required this.withRetries});

  @override
  List<Object?> get props => [total, remaining, withRetries];
}

class EpisodeDetail extends Equatable {
  final EpisodeSummary summary;
  final String seriesTitle;
  final Production production;
  final FlowCredits flowCredits;
  final Outline outline;
  final List<Scene> scenes;
  final List<Character> characters;
  final List<Shot> shots;
  final List<VoiceLine> voices;
  final String? musicUrl;
  final String? finalUrl;
  final String? captionsUrl;
  final Job? runningJob;
  final List<String> shotSizes;
  final List<String> cameraMoves;

  const EpisodeDetail({
    required this.summary,
    required this.seriesTitle,
    required this.production,
    required this.flowCredits,
    required this.outline,
    required this.scenes,
    required this.characters,
    required this.shots,
    required this.voices,
    required this.musicUrl,
    required this.finalUrl,
    required this.captionsUrl,
    required this.runningJob,
    required this.shotSizes,
    required this.cameraMoves,
  });

  bool get isAiVideo => production == Production.aiVideo;
  int get imagesDone => shots.where((s) => s.hasImage).length;
  int get videosDone => shots.where((s) => s.hasVideo).length;
  double get totalSeconds => shots.fold<double>(0, (sum, s) => sum + s.durationS);

  /// Shots whose dialogue still needs a TTS voice (no clip yet, or stills mode).
  int get linesNeedingVoices =>
      shots.where((s) => s.dialogue.isNotEmpty && !(isAiVideo && s.hasVideo)).fold<int>(0, (n, s) => n + s.dialogue.length);

  String speakerName(String characterId) {
    if (characterId == 'narrator') return 'Narrator';
    for (final c in characters) {
      if (c.id == characterId) return c.name;
    }
    return characterId;
  }

  @override
  List<Object?> get props => [summary, shots, characters, voices, musicUrl, finalUrl, runningJob, flowCredits];
}
