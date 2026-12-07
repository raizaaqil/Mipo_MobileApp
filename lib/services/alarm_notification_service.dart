import 'dart:async';
import 'dart:convert';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter/material.dart';
import '../main.dart';

import '../data/mipo_store.dart';
import '../widgets/alarm_popup.dart';

class AlarmRingtone {
  final String id; // harus sama dengan nama file tanpa ekstensi
  final String label;
  const AlarmRingtone(this.id, this.label);
}

/// Data satu alarm yang sedang berbunyi.
class _Ring {
  final String alarmId;
  final String title;
  final String timeLabel;
  final String ringtoneId;
  const _Ring(this.alarmId, this.title, this.timeLabel, this.ringtoneId);
}

class AlarmNotificationService {
  /// Alarm berbunyi berulang (loop) selama ini, lalu berhenti sendiri.
  static const ringDuration = Duration(minutes: 3);

  /// Lama jeda saat tombol "Jeda" ditekan.
  static const snoozeDuration = Duration(minutes: 5);

  static final _ringPlayer = AudioPlayer(); // pemutar khusus alarm (loop)
  static final Map<String, Timer> _timers = {};
  static final _plugin = FlutterLocalNotificationsPlugin();

  static Timer? _ringStopTimer;
  static AlarmPopupHandle? _popup;
  static _Ring? _current;

  static const ringtones = [
    AlarmRingtone('alarm_ceria', 'Ceria'),
    AlarmRingtone('alarm_klasik', 'Klasik'),
    AlarmRingtone('alarm_lembut', 'Lembut'),
  ];

  static bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static bool get _isForeground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  static int _notifId(String key) => key.hashCode;

  static String _fmt(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  // --------------------------------------------------------------------------
  // INIT
  // --------------------------------------------------------------------------
  static Future<void> init() async {
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));

    if (!_isMobile) return;

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);
    await _plugin.initialize(
      initSettings,
      // Dipanggil saat notifikasi alarm di status bar DIKETUK
      onDidReceiveNotificationResponse: (r) => _ringFromPayload(r.payload),
    );

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.requestNotificationsPermission();
    await androidPlugin?.requestExactAlarmsPermission();

    // Aplikasi sedang mati lalu dibuka lewat ketukan notifikasi alarm
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      final payload = launch!.notificationResponse?.payload;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _ringFromPayload(payload));
    }
  }

  static NotificationDetails _detailsFor(String ringtoneId) {
    final androidDetails = AndroidNotificationDetails(
      // Channel ID unik per nada dering (v2: sudah memakai suara tipe alarm)
      'mipo_alarm_v2_$ringtoneId',
      'Alarm MiPo ($ringtoneId)',
      channelDescription: 'Notifikasi pengingat dan alarm MiPo',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      sound: RawResourceAndroidNotificationSound(ringtoneId),
      enableVibration: true,
      category: AndroidNotificationCategory.alarm,
      audioAttributesUsage: AudioAttributesUsage.alarm,
      // 4 = FLAG_INSISTENT: suara diulang terus sampai notifikasi dibuka/hilang
      additionalFlags: Int32List.fromList(<int>[4]),
      // Notifikasi hilang sendiri setelah 3 menit (suara ikut berhenti)
      timeoutAfter: ringDuration.inMilliseconds,
    );
    return NotificationDetails(android: androidDetails);
  }

  // --------------------------------------------------------------------------
  // POPUP + SUARA LOOP
  // --------------------------------------------------------------------------

  /// Tampilkan popup alarm di atas layar + bunyikan nada berulang 3 menit.
  static Future<void> startRinging({
    required String alarmId,
    required String title,
    required String timeLabel,
    required String ringtoneId,
  }) async {
    await stopRinging(); // kalau ada alarm lain yang sedang bunyi
    final ring = _Ring(alarmId, title, timeLabel, ringtoneId);
    _current = ring;

    _showPopup(ring);

    try {
      await _ringPlayer.setReleaseMode(ReleaseMode.loop);
      await _ringPlayer.play(AssetSource('sounds/$ringtoneId.mp3'));
    } catch (e) {
      debugPrint('Audio alarm gagal diputar: $e');
    }

    _ringStopTimer = Timer(ringDuration, stopRinging);
  }

  static void _showPopup(_Ring ring, [int tries = 0]) {
    final overlay = rootNavigatorKey.currentState?.overlay;
    if (overlay == null) {
      // Aplikasi baru dibuka, layar belum siap -> coba lagi sebentar
      if (tries < 10) {
        Future.delayed(const Duration(milliseconds: 300), () {
          if (identical(_current, ring)) _showPopup(ring, tries + 1);
        });
      }
      return;
    }
    _popup = AlarmPopup.show(
      overlay,
      title: ring.title,
      timeLabel: ring.timeLabel,
      duration: ringDuration,
      onStop: stopRinging,
      onSnooze: snoozeRinging,
    );
  }

  /// Tombol "Hentikan" (atau otomatis setelah 3 menit).
  static Future<void> stopRinging() async {
    _ringStopTimer?.cancel();
    _ringStopTimer = null;
    _current = null;
    try {
      await _ringPlayer.stop();
    } catch (_) {}
    final popup = _popup;
    _popup = null;
    popup?.close();
  }

  /// Tombol "Jeda": diam sekarang, bunyi lagi 5 menit kemudian.
  static Future<void> snoozeRinging() async {
    final ring = _current;
    await stopRinging();
    if (ring == null) return;

    final baseId = ring.alarmId.replaceFirst('snooze_', '');
    final key = 'snooze_$baseId';
    final target = DateTime.now().add(snoozeDuration);

    _timers[key]?.cancel();
    _timers[key] = Timer(snoozeDuration, () {
      _timers.remove(key);
      if (_isMobile && !_isForeground) return; // notifikasi sistem yang bunyi
      _cancelSystem(key);
      startRinging(
        alarmId: key,
        title: ring.title,
        timeLabel: ring.timeLabel,
        ringtoneId: ring.ringtoneId,
      );
    });

    if (_isMobile) {
      await _scheduleSystem(
        key: key,
        title: ring.title,
        timeLabel: ring.timeLabel,
        ringtoneId: ring.ringtoneId,
        target: target,
      );
    }
  }

  static void _ringFromPayload(String? payload) {
    if (payload == null) return;
    try {
      final m = jsonDecode(payload) as Map<String, dynamic>;
      startRinging(
        alarmId: '${m['id']}',
        title: '${m['t']}',
        timeLabel: '${m['h']}',
        ringtoneId: '${m['r']}',
      );
    } catch (e) {
      debugPrint('Payload alarm tidak valid: $e');
    }
  }

  /// Tombol "Tes Notifikasi Alarm" di Setting: menampilkan popup yang sama.
  static Future<void> showTestNotification(String ringtoneId) async {
    final now = TimeOfDay.now();
    await startRinging(
      alarmId: 'test',
      title: 'Tes Alarm MiPo',
      timeLabel: _fmt(now),
      ringtoneId: ringtoneId,
    );
  }

  // --------------------------------------------------------------------------
  // JADWAL
  // --------------------------------------------------------------------------

  /// Waktu bunyi berikutnya. null = alarm sekali yang waktunya sudah lewat.
  static DateTime? _firstTarget(AlarmItem item) {
    final now = DateTime.now();
    var target = DateTime(
      item.date.year,
      item.date.month,
      item.date.day,
      item.time.hour,
      item.time.minute,
    );
    if (target.isAfter(now)) return target;
    if (item.repeat == AlarmRepeat.once) return null;
    final step = _stepOf(item.repeat);
    while (!target.isAfter(now)) {
      target = target.add(step);
    }
    return target;
  }

  static Duration _stepOf(AlarmRepeat r) =>
      r == AlarmRepeat.weekly ? const Duration(days: 7) : const Duration(days: 1);

  /// Jadwalkan notifikasi dari AlarmItem di Calendar
  static Future<void> scheduleAlarm(AlarmItem item, String ringtoneId) async {
    final target = _firstTarget(item);
    if (target == null) return;

    _armTimer(item, ringtoneId, target); // untuk popup saat aplikasi terbuka

    if (!_isMobile) {
      debugPrint('Alarm (Desktop/Web) dijadwalkan untuk: $target');
      return;
    }
    await _scheduleSystem(
      key: item.id,
      title: item.title,
      timeLabel: _fmt(item.time),
      ringtoneId: ringtoneId,
      target: target,
      repeat: item.repeat,
    );
  }

  /// Pasang timer di dalam aplikasi. Saat aplikasi terbuka, timer inilah
  /// yang memunculkan popup. Saat aplikasi tertutup, notifikasi sistem yang bunyi.
  static void _armTimer(AlarmItem item, String ringtoneId, DateTime target) {
    _timers[item.id]?.cancel();
    _timers[item.id] = Timer(
      target.difference(DateTime.now()),
      () => _onTimerFired(item, ringtoneId, target),
    );
  }

  static Future<void> _onTimerFired(
      AlarmItem item, String ringtoneId, DateTime target) async {
    _timers.remove(item.id);
    final next =
        item.repeat == AlarmRepeat.once ? null : target.add(_stepOf(item.repeat));

    final inApp = !_isMobile || _isForeground;
    if (inApp && _isMobile) {
      // Aplikasi terbuka: popup yang mengambil alih, jadi notifikasi sistem
      // dibatalkan supaya tidak bunyi dobel. Alarm berulang dijadwalkan ulang.
      await _cancelSystem(item.id);
      if (next != null) {
        await _scheduleSystem(
          key: item.id,
          title: item.title,
          timeLabel: _fmt(item.time),
          ringtoneId: ringtoneId,
          target: next,
          repeat: item.repeat,
        );
      }
    }
    if (next != null) _armTimer(item, ringtoneId, next);

    if (inApp) {
      await startRinging(
        alarmId: item.id,
        title: item.title,
        timeLabel: _fmt(item.time),
        ringtoneId: ringtoneId,
      );
    }
  }

  static Future<void> _scheduleSystem({
    required String key,
    required String title,
    required String timeLabel,
    required String ringtoneId,
    required DateTime target,
    AlarmRepeat repeat = AlarmRepeat.once,
  }) async {
    final matchComponents = switch (repeat) {
      AlarmRepeat.daily => DateTimeComponents.time,
      AlarmRepeat.weekly => DateTimeComponents.dayOfWeekAndTime,
      AlarmRepeat.once => null,
    };

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final canExact =
        await androidPlugin?.canScheduleExactNotifications() ?? false;

    await _plugin.zonedSchedule(
      _notifId(key),
      'Alarm MiPo',
      title,
      tz.TZDateTime.from(target, tz.local),
      _detailsFor(ringtoneId),
      androidScheduleMode: canExact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: matchComponents,
      // Dibaca lagi saat notifikasi diketuk -> untuk menampilkan popup
      payload: jsonEncode({
        'id': key,
        't': title,
        'h': timeLabel,
        'r': ringtoneId,
      }),
    );
    debugPrint('Alarm Android dijadwalkan untuk: $target (exact: $canExact)');
  }

  static Future<void> _cancelSystem(String key) async {
    if (!_isMobile) return;
    await _plugin.cancel(_notifId(key));
  }

  /// Pasang ulang timer popup untuk alarm yang dimuat dari server
  /// (dipanggil setelah data alarm selesai diambil). Tidak menyentuh
  /// notifikasi sistem, karena itu sudah tersimpan di perangkat.
  static Future<void> armInAppTimers(Iterable<AlarmItem> alarms) async {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool('settings.notifications') ?? true)) return;
    final ringtone = prefs.getString('settings.alarm_ringtone') ?? 'alarm_lembut';
    for (final a in alarms) {
      final target = _firstTarget(a);
      if (target != null) _armTimer(a, ringtone, target);
    }
  }

  static Future<void> cancelAlarm(String alarmId) async {
    _timers.remove(alarmId)?.cancel();
    _timers.remove('snooze_$alarmId')?.cancel();
    if (!_isMobile) return;
    await _plugin.cancel(_notifId(alarmId));
    await _plugin.cancel(_notifId('snooze_$alarmId'));
  }
}