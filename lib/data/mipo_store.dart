import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../services/mipo_api_service.dart';
import '../services/alarm_notification_service.dart';

enum AlarmRepeat { once, daily, weekly }

enum ProgressStatus { todo, inProgress, done }

DateTime _dOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

int _idSeq = 0;

String _fmtDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _fmtTime(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:00';

TimeOfDay _parseTime(String? s) {
  if (s == null || !s.contains(':')) return const TimeOfDay(hour: 8, minute: 0);
  final parts = s.split(':');
  return TimeOfDay(
    hour: int.tryParse(parts[0]) ?? 8,
    minute: int.tryParse(parts[1]) ?? 0,
  );
}

DateTime _parseDate(String? s) {
  if (s == null || s.isEmpty) return DateTime.now();
  return DateTime.tryParse(s) ?? DateTime.now();
}

class ScheduleItem {
  final String id;
  final String title;
  final String description;
  final DateTime date;
  final TimeOfDay time;

  ScheduleItem({
    String? id,
    required this.title,
    required this.description,
    required this.date,
    required this.time,
  }) : id = id ?? 's${_idSeq++}';
}

class AlarmItem {
  final String id;
  final String title;
  final DateTime date;
  final TimeOfDay time;
  final AlarmRepeat repeat;
  final String ringtone;

  AlarmItem({
    String? id,
    required this.title,
    required this.date,
    required this.time,
    this.repeat = AlarmRepeat.once,
    this.ringtone = 'alarm_lembut',
  }) : id = id ?? 'a${_idSeq++}';

  bool occursOn(DateTime day) {
    final start = _dOnly(date);
    final d = _dOnly(day);
    switch (repeat) {
      case AlarmRepeat.once:
        return d == start;
      case AlarmRepeat.daily:
        return !d.isBefore(start);
      case AlarmRepeat.weekly:
        return !d.isBefore(start) && d.weekday == start.weekday;
    }
  }
}

class NoteItem {
  final String id;
  final String title;
  final String content;

  NoteItem({String? id, required this.title, required this.content})
      : id = id ?? 'n${_idSeq++}';
}

class TaskRecord {
  final String id;
  final String title;
  final String description;
  final DateTime deadline;
  ProgressStatus status;

  TaskRecord({
    required this.id,
    required this.title,
    required this.description,
    required this.deadline,
    this.status = ProgressStatus.todo,
  });
}

class FileRecord {
  final String id;
  final String name;
  final String tag;
  final bool isPhoto;
  final DateTime date;
  final String? url;
  final Uint8List? bytes;

  FileRecord({
    required this.id,
    required this.name,
    required this.tag,
    required this.isPhoto,
    required this.date,
    this.url,
    this.bytes,
  });
}

class MipoStore extends ChangeNotifier {
  MipoStore._();
  static final MipoStore instance = MipoStore._();

  int? currentUserId;
  final List<ScheduleItem> schedules = [];
  final List<AlarmItem> alarms = [];
  final List<NoteItem> notes = [];
  final List<TaskRecord> tasks = [];
  final List<FileRecord> files = [];

  void clear() {
    currentUserId = null;
    schedules.clear();
    alarms.clear();
    notes.clear();
    tasks.clear();
    files.clear();
    notifyListeners();
  }

  Future<void> loadFromBackend(int userId) async {
    currentUserId = userId;
    try {
      final res = await MipoApiService.getSchedulesAndPet(userId);
      final rawScheds = (res['schedules'] as List<dynamic>?) ?? [];
      schedules.clear();
      tasks.clear();
      alarms.clear();
      notes.clear();

      for (final r in rawScheds) {
        final m = Map<String, dynamic>.from(r as Map);
        final idStr = '${m['id']}';
        final kat = (m['kategori'] ?? 'schedule').toString();
        final judul = (m['judul'] ?? '').toString();
        final desk = (m['deskripsi'] ?? '').toString();
        final tgl = _parseDate(m['tanggal']?.toString());
        final jam = _parseTime(m['jam_mulai']?.toString());

        if (kat.toLowerCase() == 'task' || kat.toLowerCase() == 'tugas') {
          final st = (m['status'] ?? 'todo').toString();
          final pStatus = st == 'done'
              ? ProgressStatus.done
              : st == 'inProgress'
                  ? ProgressStatus.inProgress
                  : ProgressStatus.todo;
          tasks.add(TaskRecord(
            id: idStr,
            title: judul,
            description: desk,
            deadline: tgl,
            status: pStatus,
          ));
        } else if (kat == 'alarm') {
          final rep = (m['repeat_mode'] ?? 'once').toString();
          final aRep = rep == 'daily'
              ? AlarmRepeat.daily
              : rep == 'weekly'
                  ? AlarmRepeat.weekly
                  : AlarmRepeat.once;
          alarms.add(AlarmItem(
            id: idStr,
            title: judul,
            date: tgl,
            time: jam,
            repeat: aRep,
          ));
        } else if (kat == 'note') {
          notes.add(NoteItem(id: idStr, title: judul, content: desk));
        } else {
          schedules.add(ScheduleItem(
            id: idStr,
            title: judul,
            description: desk,
            date: tgl,
            time: jam,
          ));
        }
      }

      final rawFiles = await MipoApiService.getUserFiles(userId);
      files.clear();
      for (final f in rawFiles) {
        final m = Map<String, dynamic>.from(f as Map);
        final path = (m['file_path'] ?? '').toString();
        final fileName = path.split('/').last;
        files.add(FileRecord(
          id: '${m['id']}',
          name: (m['nama_file'] ?? '').toString(),
          tag: (m['kategori_folder'] ?? 'Tugas').toString(),
          isPhoto: m['is_photo'] == 1 || m['is_photo'] == true,
          date: _parseDate(m['uploaded_at']?.toString()),
          url: fileName.isNotEmpty
              ? '${MipoApiService.baseUrl}/api_files.php?action=view&file=${Uri.encodeComponent(fileName)}'
              : null,
        ));
      }
      AlarmNotificationService.armInAppTimers(alarms);
      notifyListeners();
    } catch (_) {
      notifyListeners();
    }
  }


  Future<void> uploadAndAddFile({
    required Uint8List bytes,
    required String fileName,
    required String tag,
    required bool isPhoto,
    String description = '',
  }) async {
    final uid = currentUserId;
    if (uid == null) {
      files.insert(
        0,
        FileRecord(
          id: 'f${_idSeq++}',
          name: fileName,
          tag: tag,
          isPhoto: isPhoto,
          date: DateTime.now(),
          bytes: bytes,
        ),
      );
      notifyListeners();
      return;
    }
    try {
      await MipoApiService.uploadFile(
        userId: uid,
        bytes: bytes,
        fileName: fileName,
        kategoriFolder: tag,
        deskripsiKonten: description,
        isPhoto: isPhoto,
      );
      await loadFromBackend(uid);
    } catch (_) {}
  }


  Future<void> removeFile(String id) async {
    files.removeWhere((f) => f.id == id);
    notifyListeners();
    final uid = currentUserId;
    final numId = int.tryParse(id);
    if (uid != null && numId != null) {
      try {
        await MipoApiService.deleteFile(userId: uid, fileId: numId);
      } catch (_) {}
    }
  }

  void addSchedule(ScheduleItem item) {
    schedules.add(item);
    notifyListeners();
    _syncCreate(
      judul: item.title,
      deskripsi: item.description,
      tanggal: item.date,
      jam: item.time,
      kategori: 'schedule',
    );
  }

  void addSchedules(Iterable<ScheduleItem> items) {
    for (final item in items) {
      addSchedule(item);
    }
  }

  void addAlarm(AlarmItem item) {
    alarms.add(item);
    notifyListeners();
    _syncCreate(
      judul: item.title,
      deskripsi: '',
      tanggal: item.date,
      jam: item.time,
      kategori: 'alarm',
      repeatMode: item.repeat.name,
    );
  }

  void addNote(NoteItem item) {
    notes.add(item);
    notifyListeners();
    _syncCreate(
      judul: item.title,
      deskripsi: item.content,
      tanggal: DateTime.now(),
      jam: const TimeOfDay(hour: 8, minute: 0),
      kategori: 'note',
    );
  }

  void addTask(TaskRecord t) {
    tasks.add(t);
    notifyListeners();
    _syncCreate(
      judul: t.title,
      deskripsi: t.description,
      tanggal: t.deadline,
      jam: const TimeOfDay(hour: 23, minute: 59),
      kategori: 'task',
      status: t.status.name,
    );
  }

  void removeTask(String id) {
    tasks.removeWhere((t) => t.id == id);
    notifyListeners();
    _syncDelete(id);
  }

  void setTaskStatus(TaskRecord t, ProgressStatus s) {
    t.status = s;
    notifyListeners();
    final uid = currentUserId;
    final numId = int.tryParse(t.id);
    if (uid != null && numId != null) {
      MipoApiService.manageSchedule({
        'action': 'update_status',
        'user_id': uid,
        'id': numId,
        'status': s.name,
      }).catchError((_) => <String, dynamic>{});
    }
  }

  void completeTask(String id) {
    for (final t in tasks) {
      if (t.id == id) {
        setTaskStatus(t, ProgressStatus.done);
      }
    }
  }

  void removeSchedule(String id) {
    schedules.removeWhere((s) => s.id == id);
    notifyListeners();
    _syncDelete(id);
  }

  void removeAlarm(String id) {
    alarms.removeWhere((a) => a.id == id);
    notifyListeners();
    _syncDelete(id);
  }

  void removeNote(String id) {
    notes.removeWhere((n) => n.id == id);
    notifyListeners();
    _syncDelete(id);
  }

  Future<void> _syncCreate({
    required String judul,
    required String deskripsi,
    required DateTime tanggal,
    required TimeOfDay jam,
    required String kategori,
    String status = 'todo',
    String repeatMode = 'once',
  }) async {
    final uid = currentUserId;
    if (uid == null) return;
    try {
      await MipoApiService.manageSchedule({
        'action': 'create',
        'user_id': uid,
        'judul': judul,
        'deskripsi': deskripsi,
        'tanggal': _fmtDate(tanggal),
        'jam_mulai': _fmtTime(jam),
        'kategori': kategori,
        'status': status,
        'repeat_mode': repeatMode,
      });
      await loadFromBackend(uid);
    } catch (_) {}
  }

  Future<void> _syncDelete(String id) async {
    final uid = currentUserId;
    final numId = int.tryParse(id);
    if (uid == null || numId == null) return;
    try {
      await MipoApiService.manageSchedule({
        'action': 'delete',
        'user_id': uid,
        'id': numId,
      });
    } catch (_) {}
  }

  List<TaskRecord> get pendingTasks =>
      tasks.where((t) => t.status != ProgressStatus.done).toList();

  List<ScheduleItem> get upcomingSchedules => List.unmodifiable(schedules);

  DateTime? get nearestDeadline {
    final dates = <DateTime>[
      ...pendingTasks.map((t) => t.deadline),
      ...upcomingSchedules.map((s) => s.date),
    ];
    if (dates.isEmpty) return null;
    return dates.reduce((a, b) => a.isBefore(b) ? a : b);
  }
}
