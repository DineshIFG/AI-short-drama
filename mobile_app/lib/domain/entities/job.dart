import 'package:equatable/equatable.dart';

/// A background task on the studio server.
class Job extends Equatable {
  final String id;
  final String type; // series | generate | voices | assemble
  final String status; // running | done | error
  final List<String> logs;
  final String? error;
  final Map<String, dynamic>? result;

  const Job({
    required this.id,
    required this.type,
    required this.status,
    required this.logs,
    this.error,
    this.result,
  });

  bool get isRunning => status == 'running';
  bool get isDone => status == 'done';
  bool get isError => status == 'error';

  String get label => switch (type) {
        'series' => 'Creating your series',
        'generate' => 'Writing the episode',
        'voices' => 'Recording voices',
        'assemble' => 'Rendering the video',
        'compile' => 'Making the full story',
        'publish' => 'Writing the post kit',
        _ => type,
      };

  /// Last meaningful log line, for a one-line progress text.
  String get lastLog {
    for (final l in logs.reversed) {
      final t = l.trim();
      if (t.isNotEmpty) return t;
    }
    return 'Starting...';
  }

  @override
  List<Object?> get props => [id, status, logs.length, error];
}
