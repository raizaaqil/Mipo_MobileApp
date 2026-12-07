import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter/material.dart';
import '../main.dart';

import '../data/mipo_store.dart';

class AlarmRingtone {
  final String id; // harus sama dengan nama file tanpa ekstensi
  final String label;
  const AlarmRingtone(this.id, this.label);
}

class AlarmNotificationService {
  static final _previewPlayer = AudioPlayer();
  static final Map<String, Timer> _fallbackTimers = {};
  static final _plugin = FlutterLocalNotificationsPlugin();

  static const ringtones = [
    AlarmRingtone('alarm_ceria', 'Ceria'),
    AlarmRingtone('alarm_klasik', 'Klasik'),
    AlarmRingtone('alarm_lembut', 'Lembut'),
  ];

  static bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> init() async {
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));

    if (!_isMobile) return;

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);
    await _plugin.initialize(initSettings);

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.requestNotificationsPermission();
    await androidPlugin?.requestExactAlarmsPermission();
  }

  static NotificationDetails _detailsFor(String ringtoneId) {
    final androidDetails = AndroidNotificationDetails(
      'mipo_alarm_$ringtoneId', // Channel ID unik per nada dering
      'Alarm MiPo ($ringtoneId)',
      channelDescription: 'Notifikasi pengingat dan alarm MiPo',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      sound: RawResourceAndroidNotificationSound(ringtoneId),
      enableVibration: true,
    );
    return NotificationDetails(android: androidDetails);
  }

  /// Tampilkan notifikasi langsung (untuk tombol "Tes Notifikasi Alarm" di Setting)
  static void _showInAppAlarmDialog(String title, String ringtoneId) {
  final ctx = rootNavigatorKey.currentContext;
  if (ctx == null) return;
  showDialog<void>(
    context: ctx,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      title: const Text('Alarm MiPo'),
      content: Text('$title\n(Nada: $ringtoneId)'),
      actions: [
        TextButton(
          onPressed: () {
            _previewPlayer.stop();
            Navigator.of(ctx).pop();
          },
          child: const Text('Matikan'),
        ),
      ],
    ),
  );
}
  static Future<void> showTestNotification(String ringtoneId) async {
  if (!_isMobile) {
    _showInAppAlarmDialog('Tes Alarm MiPo', ringtoneId);
    try {
      await _previewPlayer.stop();
      await _previewPlayer.play(AssetSource('sounds/$ringtoneId.mp3'));
    } catch (e) {
      debugPrint('Audio gagal diputar: $e');
    }
    return;
  }

  await _plugin.show(
    9999,
    'Tes Alarm MiPo',
    'Nada dering aktif: $ringtoneId',
    _detailsFor(ringtoneId),
  );
}
  /// Jadwalkan notifikasi dari AlarmItem di Calendar
  static Future<void> scheduleAlarm(AlarmItem item, String ringtoneId) async {
    final now = DateTime.now();
    var target = DateTime(
      item.date.year,
      item.date.month,
      item.date.day,
      item.time.hour,
      item.time.minute,
    );
    if (target.isBefore(now)) {
      if (item.repeat == AlarmRepeat.once) return;
      target = target.add(const Duration(days: 1));
    }

    if (!_isMobile) {
      _fallbackTimers[item.id]?.cancel();
      final delay = target.difference(now);
      _fallbackTimers[item.id] = Timer(delay, () async {
        await _previewPlayer.stop();
        await _previewPlayer.play(AssetSource('sounds/$ringtoneId.mp3'));
        debugPrint('Alarm berbunyi: ${item.title} ($ringtoneId)');
      });
      debugPrint('Alarm (Desktop/Web) dijadwalkan untuk: $target');
      return;
    }

    final matchComponents = switch (item.repeat) {
      AlarmRepeat.daily => DateTimeComponents.time,
      AlarmRepeat.weekly => DateTimeComponents.dayOfWeekAndTime,
      AlarmRepeat.once => null,
    };

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final canExact =
        await androidPlugin?.canScheduleExactNotifications() ?? false;

    await _plugin.zonedSchedule(
      item.id.hashCode,
      'Alarm MiPo',
      item.title,
      tz.TZDateTime.from(target, tz.local),
      _detailsFor(ringtoneId),
      androidScheduleMode: canExact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: matchComponents,
    );
    debugPrint('Alarm Android dijadwalkan untuk: $target (exact: $canExact)');
  }

  static Future<void> cancelAlarm(String alarmId) async {
    _fallbackTimers.remove(alarmId)?.cancel();
    if (!_isMobile) return;
    await _plugin.cancel(alarmId.hashCode);
  }
}