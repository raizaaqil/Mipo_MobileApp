import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/app_palette.dart';
import '../core/app_strings.dart';
import 'tap_scale.dart';

/// Pegangan untuk menutup popup alarm dari luar (dipakai oleh service).
class AlarmPopupHandle {
  final OverlayEntry _entry;
  final GlobalKey<_AlarmPopupCardState> _key;
  bool _closed = false;

  AlarmPopupHandle._(this._entry, this._key);

  /// Tutup popup dengan animasi naik ke atas.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _key.currentState?.animateOut();
    if (_entry.mounted) _entry.remove();
  }
}

/// Popup alarm yang meluncur dari atas layar.
/// Dipasang lewat Overlay, jadi muncul di atas halaman apa pun.
class AlarmPopup {
  static AlarmPopupHandle show(
    OverlayState overlay, {
    required String title,
    required String timeLabel,
    required Duration duration,
    required VoidCallback onStop,
    required VoidCallback onSnooze,
  }) {
    final key = GlobalKey<_AlarmPopupCardState>();
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: _AlarmPopupCard(
                  key: key,
                  title: title,
                  timeLabel: timeLabel,
                  duration: duration,
                  onStop: onStop,
                  onSnooze: onSnooze,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    return AlarmPopupHandle._(entry, key);
  }
}

class _AlarmPopupCard extends StatefulWidget {
  final String title;
  final String timeLabel;
  final Duration duration;
  final VoidCallback onStop;
  final VoidCallback onSnooze;

  const _AlarmPopupCard({
    super.key,
    required this.title,
    required this.timeLabel,
    required this.duration,
    required this.onStop,
    required this.onSnooze,
  });

  @override
  State<_AlarmPopupCard> createState() => _AlarmPopupCardState();
}

class _AlarmPopupCardState extends State<_AlarmPopupCard>
    with TickerProviderStateMixin {
  late final AnimationController _enter; // meluncur masuk / keluar
  late final AnimationController _ring; // goyang + denyut (berulang)
  late final AnimationController _countdown; // bar sisa waktu 3 menit

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
      reverseDuration: const Duration(milliseconds: 260),
    )..forward();
    _ring = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
    _countdown = AnimationController(vsync: this, duration: widget.duration)
      ..forward();
  }

  Future<void> animateOut() async {
    if (!mounted) return;
    try {
      await _enter.reverse();
    } catch (_) {}
  }

  @override
  void dispose() {
    _enter.dispose();
    _ring.dispose();
    _countdown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final slide = Tween<Offset>(
      begin: const Offset(0, -1.5),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _enter,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    ));
    final fade = CurvedAnimation(parent: _enter, curve: const Interval(0, 0.5));

    return SlideTransition(
      position: slide,
      child: FadeTransition(
        opacity: fade,
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: p.accent.withValues(alpha: 0.35),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: p.accent.withValues(alpha: 0.28),
                  blurRadius: 26,
                  offset: const Offset(0, 8),
                ),
                BoxShadow(
                  color: p.shadow,
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    _avatar(p),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _wigglingBell(p),
                              const SizedBox(width: 6),
                              Text(
                                AppStrings.t('alarm_popup_label'),
                                style: TextStyle(
                                  color: p.textMuted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            widget.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.text,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      widget.timeLabel,
                      style: TextStyle(
                        color: p.accent,
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _PopupButton(
                        label: AppStrings.t('alarm_snooze'),
                        icon: Icons.snooze_rounded,
                        filled: false,
                        onTap: widget.onSnooze,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _PopupButton(
                        label: AppStrings.t('alarm_stop'),
                        icon: Icons.stop_rounded,
                        filled: true,
                        onTap: widget.onStop,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Bar kecil: sisa waktu alarm berbunyi (3 menit)
                AnimatedBuilder(
                  animation: _countdown,
                  builder: (_, __) => ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: 1 - _countdown.value,
                      minHeight: 4,
                      backgroundColor: p.panelSoft,
                      color: p.accent,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Maskot MiPo di dalam lingkaran, dengan gelombang denyut di belakangnya.
  Widget _avatar(MipoPalette p) {
    return SizedBox(
      width: 68,
      height: 68,
      child: AnimatedBuilder(
        animation: _ring,
        builder: (_, child) {
          final t = _ring.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 56 + 12 * t,
                height: 56 + 12 * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: p.accent.withValues(alpha: 0.28 * (1 - t)),
                ),
              ),
              child!,
            ],
          );
        },
        child: Container(
          width: 56,
          height: 56,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(shape: BoxShape.circle, color: p.panelSoft),
          child: Image.asset(
            'assets/images/mipo_oranye.gif',
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) =>
                Icon(Icons.alarm_rounded, color: p.accent, size: 30),
          ),
        ),
      ),
    );
  }

  /// Ikon alarm kecil yang bergoyang kiri-kanan.
  Widget _wigglingBell(MipoPalette p) {
    return AnimatedBuilder(
      animation: _ring,
      builder: (_, child) => Transform.rotate(
        angle: math.sin(_ring.value * math.pi * 6) * 0.3,
        child: child,
      ),
      child: Icon(Icons.alarm_rounded, size: 16, color: p.accent),
    );
  }
}

/// Tombol kecil bergaya MipoButton (bulat, biru), muat di setengah lebar popup.
class _PopupButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool filled;
  final VoidCallback onTap;

  const _PopupButton({
    required this.label,
    required this.icon,
    required this.filled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final fg = filled ? p.onAccent : p.accent;
    return TapScale(
      onTap: onTap,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: filled ? p.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(22),
          border: filled ? null : Border.all(color: p.accent, width: 1.6),
          boxShadow: filled
              ? [
                  BoxShadow(
                    color: p.accent.withValues(alpha: 0.3),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: fg, size: 18),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}