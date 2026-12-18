import 'dart:async';

import '../../domain/entities/job.dart';
import '../../domain/repositories/studio_repository.dart';

/// Polls a server job until it finishes. Calls [onUpdate] on every poll.
/// A few network hiccups are tolerated (phones drop Wi-Fi briefly), then it reports an error.
class JobPoller {
  final StudioRepository _repo;
  Timer? _timer;
  bool _busy = false;
  int _failures = 0;

  JobPoller(this._repo);

  void watch(Job job, void Function(Job job) onUpdate, {Duration every = const Duration(milliseconds: 1500)}) {
    stop();
    onUpdate(job);
    if (!job.isRunning) return;
    _timer = Timer.periodic(every, (_) async {
      if (_busy) return;
      _busy = true;
      try {
        final latest = await _repo.getJob(job.id);
        _failures = 0;
        onUpdate(latest);
        if (!latest.isRunning) stop();
      } catch (e) {
        _failures++;
        if (_failures >= 5) {
          onUpdate(Job(id: job.id, type: job.type, status: 'error', logs: job.logs, error: e.toString()));
          stop();
        }
      } finally {
        _busy = false;
      }
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
