import 'package:equatable/equatable.dart';

import 'episode.dart';

/// stills = AI images + camera motion + local voices; aiVideo = real AI clips with lip sync (Google Flow).
enum Production { stills, aiVideo }

Production productionFrom(String v) => v == 'ai_video' ? Production.aiVideo : Production.stills;
String productionToJson(Production p) => p == Production.aiVideo ? 'ai_video' : 'stills';

extension ProductionLabel on Production {
  String get label => this == Production.aiVideo ? 'Real video + lip sync' : 'Images + voice-over';
  String get short => this == Production.aiVideo ? 'AI VIDEO' : 'STILLS';
}

class CastMember extends Equatable {
  final String id;
  final String name;
  final String? refUrl;

  const CastMember({required this.id, required this.name, this.refUrl});

  @override
  List<Object?> get props => [id, name, refUrl];
}

class SeriesSummary extends Equatable {
  final String? id;
  final String title;
  final String genre;
  final String tone;
  final int targetSeconds;
  final Production production;
  final List<CastMember> cast;
  final int episodes;
  final String file;
  final String? error;

  const SeriesSummary({
    required this.id,
    required this.title,
    required this.genre,
    required this.tone,
    required this.targetSeconds,
    required this.production,
    required this.cast,
    required this.episodes,
    required this.file,
    this.error,
  });

  bool get isValid => id != null && error == null;

  @override
  List<Object?> get props => [id, title, episodes, production, cast, file, error];
}

class CharacterRef extends Equatable {
  final String view; // front | three_quarter | profile
  final String? url;
  final String prompt;

  const CharacterRef({required this.view, required this.url, required this.prompt});

  String get label => switch (view) {
        'front' => 'Front',
        'three_quarter' => '3/4 view',
        'profile' => 'Profile',
        _ => view,
      };

  @override
  List<Object?> get props => [view, url, prompt];
}

class Character extends Equatable {
  final String id;
  final String name;
  final String role;
  final String visual;
  final String wardrobe;
  final String voiceDescription;
  final String flowVoice;
  final List<CharacterRef> refs;

  const Character({
    required this.id,
    required this.name,
    required this.role,
    required this.visual,
    required this.wardrobe,
    required this.voiceDescription,
    required this.flowVoice,
    required this.refs,
  });

  int get refCount => refs.where((r) => r.url != null).length;
  String? get avatarUrl {
    for (final r in refs) {
      if (r.url != null) return r.url;
    }
    return null;
  }

  Character copyWith({List<CharacterRef>? refs, String? flowVoice}) => Character(
        id: id,
        name: name,
        role: role,
        visual: visual,
        wardrobe: wardrobe,
        voiceDescription: voiceDescription,
        flowVoice: flowVoice ?? this.flowVoice,
        refs: refs ?? this.refs,
      );

  @override
  List<Object?> get props => [id, name, role, flowVoice, refs];
}

class Location extends Equatable {
  final String id;
  final String name;
  final String visual;

  const Location({required this.id, required this.name, required this.visual});

  @override
  List<Object?> get props => [id, name];
}

class SeriesDetail extends Equatable {
  final String id;
  final String title;
  final String genre;
  final String tone;
  final String audience;
  final int targetSeconds;
  final Production production;
  final bool omniForTalking; // flow_model "auto"
  final String language;
  final String ending;
  final String visualStyle;
  final List<Character> characters;
  final List<Location> locations;
  final List<EpisodeSummary> episodes;

  const SeriesDetail({
    required this.id,
    required this.title,
    required this.genre,
    required this.tone,
    required this.audience,
    required this.targetSeconds,
    required this.production,
    required this.omniForTalking,
    required this.language,
    required this.ending,
    required this.visualStyle,
    required this.characters,
    required this.locations,
    required this.episodes,
  });

  @override
  List<Object?> get props => [id, title, production, omniForTalking, targetSeconds, language, characters, episodes];
}

/// Options for "New series".
class NewSeriesRequest {
  final String idea;
  final Production production;
  final int targetSeconds;
  final String language;
  final String ending; // cliffhanger | lesson
  final String audience;

  const NewSeriesRequest({
    required this.idea,
    required this.production,
    required this.targetSeconds,
    required this.language,
    required this.ending,
    required this.audience,
  });
}

/// A "full story": several rendered episodes joined into one long video.
class Compilation extends Equatable {
  final String name;
  final String url;
  final int bytes;
  final DateTime createdAt;
  final bool landscape;

  const Compilation({required this.name, required this.url, required this.bytes, required this.createdAt, required this.landscape});

  String get sizeLabel => '${(bytes / 1048576).toStringAsFixed(bytes > 104857600 ? 0 : 1)} MB';

  @override
  List<Object?> get props => [name, url];
}
