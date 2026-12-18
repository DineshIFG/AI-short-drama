import '../../domain/entities/job.dart';

/// Background work in phone mode (script writing, rendering) runs in the app while it is open.
class LocalJobs {
  final Map<String, _LocalJob> _jobs = {};
  final Map<String, String> _runningByKey = {};
  int _next = 0;

  Job start({required String type, required String key, required Future<Map<String, dynamic>?> Function(void Function(String) log) run}) {
    final existing = _runningByKey[key];
    if (existing != null && _jobs[existing]?.status == 'running') return _jobs[existing]!.view;
    final job = _LocalJob('local-${++_next}-${DateTime.now().millisecondsSinceEpoch}', type);
    _jobs[job.id] = job;
    _runningByKey[key] = job.id;
    void log(String line) {
      job.logs.add(line);
      if (job.logs.length > 400) job.logs.removeRange(0, job.logs.length - 400);
    }

    Future(() => run(log)).then((result) {
      job.status = 'done';
      job.result = result;
    }).catchError((Object e) {
      job.status = 'error';
      job.error = e.toString();
      log('ERROR: $e');
    }).whenComplete(() {
      if (_runningByKey[key] == job.id) _runningByKey.remove(key);
    });
    return job.view;
  }

  Job? get(String id) => _jobs[id]?.view;

  Job? runningFor(String key) {
    final id = _runningByKey[key];
    return id == null ? null : _jobs[id]?.view;
  }
}

class _LocalJob {
  final String id;
  final String type;
  String status = 'running';
  final List<String> logs = [];
  String? error;
  Map<String, dynamic>? result;

  _LocalJob(this.id, this.type);

  Job get view => Job(id: id, type: type, status: status, logs: List.of(logs), error: error, result: result);
}
