import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';

import '../core/app_strings.dart';

import '../core/app_colors.dart';
import '../data/mipo_store.dart';
import '../widgets/app_sidebar.dart';
import '../widgets/tap_scale.dart';
import 'calendar_view.dart';
import 'file_view.dart';
import 'progress_view.dart';
import 'smart_ai_view.dart';
import 'virtual_pet.dart';

// ============================================================================
// DATA & WARNA URGENSI
// ============================================================================

/// Satu baris kegiatan / tugas di Home.
/// Datanya diambil dari MipoStore (dibentuk ulang di getter _schedules/_tasks).
class _Entry {
  final String title;
  final String tag;
  final DateTime deadline;
  final String status; // dipakai untuk tugas: 'To Do' / 'In Progress'

  const _Entry({
    required this.title,
    required this.tag,
    required this.deadline,
    this.status = '',
  });
}

enum _Urgency { calm, alert, worry, panic }

DateTime _dateOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// Biru: masih jauh | Kuning: H-5..H-4 | Oranye: H-3..H-1 | Merah: hari H / lewat
_Urgency _urgencyOf(DateTime deadline) {
  final days = _dateOnly(deadline).difference(_dateOnly(DateTime.now())).inDays;
  if (days <= 0) return _Urgency.panic;
  if (days <= 3) return _Urgency.worry;
  if (days <= 5) return _Urgency.alert;
  return _Urgency.calm;
}

Color _urgencyColor(_Urgency u) {
  switch (u) {
    case _Urgency.calm:
      return AppColors.urgencyCalm;
    case _Urgency.alert:
      return AppColors.urgencyAlert;
    case _Urgency.worry:
      return AppColors.urgencyWorry;
    case _Urgency.panic:
      return AppColors.urgencyPanic;
  }
}

// ============================================================================
// GAYA TEKS & EFEK (satu font: Huninn, dibedakan lewat ketebalan saja)
// ============================================================================

TextStyle _text(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color? color,
}) {
  return TextStyle(
    fontFamily: 'Huninn',
    fontSize: size,
    fontWeight: weight,
    color: color ?? AppColors.textDark,
  );
}

Color get _softBorder => AppColors.softBorder;

List<BoxShadow> _blueShadow({
  double blur = 8,
  double dy = 2,
  double alpha = 0.45,
}) {
  return [
    BoxShadow(
      color: AppColors.sekunder.withValues(alpha: alpha),
      blurRadius: blur,
      offset: Offset(0, dy),
    ),
  ];
}

List<String> get _monthNames => AppStrings.monthNames;

List<String> get _shortMonths => AppStrings.shortMonths;

String _dateLabel(DateTime d) => '${d.day} ${_shortMonths[d.month - 1]}';

// ============================================================================
// HALAMAN HOME
// ============================================================================

class HomeView extends StatefulWidget {
  const HomeView({super.key});

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _scroll = ScrollController();

  /// true = navigation bar sudah berubah jadi ikon bulat (halaman di-scroll)
  bool _collapsed = false;

  late DateTime _focusedDate;

  // Foto hasil jepretan user untuk mengerjakan tugas (URL).
  // Kosong = tampil kotak kosong. Nanti diisi dari penyimpanan Supabase.
  List<FileRecord> get _recentPhotos =>
      MipoStore.instance.files.where((f) => f.isPhoto && f.url != null).take(4).toList();

  // --------------------------------------------------------------------------
  // DATA: diambil dari MipoStore (satu sumber untuk semua halaman)
  // --------------------------------------------------------------------------
  final _store = MipoStore.instance;

  /// Kegiatan hari ini dan seterusnya.
  List<_Entry> get _schedules => _store.upcomingSchedules
      .map((s) => _Entry(title: s.title, tag: 'Acara', deadline: s.date))
      .toList();

  /// Tugas yang belum selesai (yang berstatus Done tidak ditampilkan).
  List<_Entry> get _tasks => _store.pendingTasks
      .map(
        (t) => _Entry(
          title: t.title,
          tag: 'Tugas',
          deadline: t.deadline,
          status: t.status == ProgressStatus.inProgress
              ? 'In Progress'
              : 'To Do',
        ),
      )
      .toList();

  /// Dipanggil setiap data di store berubah, supaya Home digambar ulang.
  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStoreChanged);
    final now = DateTime.now();
    _focusedDate = DateTime(now.year, now.month, 1);
    _scroll.addListener(() {
      final shouldCollapse = _scroll.hasClients && _scroll.offset > 24;
      if (shouldCollapse != _collapsed) {
        setState(() => _collapsed = shouldCollapse);
      }
    });
  }

  @override
  void dispose() {
    _store.removeListener(_onStoreChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _go(Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  void _changeMonth(int increment) {
    setState(() {
      _focusedDate = DateTime(
        _focusedDate.year,
        _focusedDate.month + increment,
        1,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);

    // Urutkan dari deadline paling dekat ke paling jauh.
    final schedules = [..._schedules]
      ..sort((a, b) => a.deadline.compareTo(b.deadline));
    final tasks = [..._tasks]..sort((a, b) => a.deadline.compareTo(b.deadline));
    final marked = {
      for (final e in [...schedules, ...tasks]) _dateOnly(e.deadline),
    };

    // Tinggi area Mipo dibuat tetap, supaya tinggi panel di bawahnya
    // bisa dihitung pasti (sisa layar).
    final petHeight = media.padding.top + 310;
    final panelMinHeight = media.size.height > petHeight
        ? media.size.height - petHeight
        : 0.0;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: AppColors.primer,
      drawerScrimColor: Colors.black.withValues(alpha: 0.35),
      drawer: const AppSidebar(),
      body: Stack(
        children: [
          SingleChildScrollView(
            controller: _scroll,
            physics: const BouncingScrollPhysics(),
            child: Stack(
              children: [
                // 1. Lapisan bawah: Wallpaper + gurita
                _buildPetSection(petHeight, media.padding.top),
                // 2. Lapisan atas: Panel putih ditaruh tepat di posisi petHeight (menutup 32px bawah wallpaper)
                Padding(
                  padding: EdgeInsets.only(top: petHeight),
                  child: _buildMainPanel(
                    media.padding.bottom,
                    panelMinHeight,
                    schedules,
                    tasks,
                    marked,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: media.padding.top + 8,
            left: 16,
            right: 16,
            child: _buildFloatingHeader(),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------------------------------
  // HEADER MELAYANG: hamburger + navigation bar yang berubah jadi ikon chat
  // --------------------------------------------------------------------------
  Widget _buildFloatingHeader() {
    const circle = 46.0;
    const gap = 10.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final expandedWidth = constraints.maxWidth - circle - gap;

        return Row(
          children: [
            TapScale(
              pressedScale: 0.9,
              onTap: () => _scaffoldKey.currentState?.openDrawer(),
              child: Container(
                width: circle,
                height: circle,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: _softBorder, width: 1.2),
                  boxShadow: _blueShadow(blur: 4, dy: 1, alpha: 0.2),
                ),
                child: Icon(
                  Icons.menu_rounded,
                  color: AppColors.tersier,
                  size: 24,
                ),
              ),
            ),
            const SizedBox(width: gap),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: TapScale(
                  pressedScale: 0.96,
                  onTap: () => _go(SmartAiView(userId: context.read<AuthProvider>().userId ?? 1)),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 450),
                    curve: Curves.easeInOutCubic,
                    width: _collapsed ? circle : expandedWidth,
                    height: circle,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(circle / 2),
                      border: Border.all(color: _softBorder, width: 1.2),
                      boxShadow: _blueShadow(),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(circle / 2),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // Tampilan bar penuh (memudar saat mengecil)
                          AnimatedOpacity(
                            opacity: _collapsed ? 0 : 1,
                            duration: const Duration(milliseconds: 200),
                            child: OverflowBox(
                              alignment: Alignment.centerLeft,
                              minWidth: expandedWidth,
                              maxWidth: expandedWidth,
                              child: Padding(
                                padding: const EdgeInsets.only(left: 16),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.search_rounded,
                                      size: 20,
                                      color: AppColors.textDark.withValues(
                                        alpha: 0.45,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      AppStrings.t('ask_anything'),
                                      style: _text(
                                        14,
                                        color: AppColors.textDark.withValues(
                                          alpha: 0.5,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          // Ikon bubble chat (muncul saat sudah bulat)
                          AnimatedOpacity(
                            opacity: _collapsed ? 1 : 0,
                            duration: const Duration(milliseconds: 250),
                            child: Icon(
                              Icons.chat_bubble_outline_rounded,
                              size: 22,
                              color: AppColors.tersier,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  // --------------------------------------------------------------------------
  // PET MIPO + KALIMAT SINGKAT
  // Warna dan pesan ditentukan oleh deadline terdekat di MipoStore
  // (tugas belum selesai + kegiatan mendatang), sama dengan Virtual Pet.
  // --------------------------------------------------------------------------
  String _petMessage() {
    final d = _store.nearestDeadline;
    if (d == null) return AppStrings.t('pet_all_done');
    switch (_urgencyOf(d)) {
      case _Urgency.panic:
        return AppStrings.t('pet_panic');
      case _Urgency.worry:
        return AppStrings.t('pet_worry');
      case _Urgency.alert:
        return AppStrings.t('pet_alert');
      case _Urgency.calm:
        return AppStrings.t('pet_calm');
    }
  }

  String _petGif() {
    final d = _store.nearestDeadline;
    if (d == null) return 'assets/images/mipo_biru.gif';
    switch (_urgencyOf(d)) {
      case _Urgency.panic:
        return 'assets/images/mipo_merah.gif';
      case _Urgency.worry:
        return 'assets/images/mipo_oranye.gif';
      case _Urgency.alert:
        return 'assets/images/mipo_kuning.gif';
      case _Urgency.calm:
        return 'assets/images/mipo_biru.gif';
    }
  }

  Widget _buildPetSection(double height, double topInset) {
    return Container(
      width: double.infinity,
      height: height + 32, // Tambah 32px agar wallpaper masuk ke belakang lengkungan kalender
      decoration: const BoxDecoration(
        image: DecorationImage(
          image: AssetImage(
            'assets/images/bg_home.png',
          ), // <-- Ganti sesuai nama file PNG kamu
          fit: BoxFit.cover, // Mengisi penuh area atas tanpa gepeng
          alignment: Alignment.topCenter,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(top: topInset + 88),
        child: Column(
          children: [
            TapScale(
              pressedScale: 0.96,
              onTap: () => _go(const VirtualPetView()),
              child: Image.asset(
                _petGif(),
                width: 165,
                height: 165,
                fit: BoxFit.contain,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 32),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: _softBorder, width: 1.2),
              ),
              child: Text(
                _petMessage(),
                textAlign: TextAlign.center,
                style: _text(12.5, weight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------------------------------
  // TABEL 1: kalender (memanjang sampai ujung bawah layar)
  // --------------------------------------------------------------------------
  Widget _buildMainPanel(
    double bottomInset,
    double minHeight,
    List<_Entry> schedules,
    List<_Entry> tasks,
    Set<DateTime> marked,
  ) {
    return Container(
      width: double.infinity,
      constraints: BoxConstraints(minHeight: minHeight),
      padding: EdgeInsets.fromLTRB(16, 20, 16, 28 + bottomInset),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        boxShadow: _blueShadow(blur: 14, dy: -3, alpha: 0.3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildCalendar(marked),
          const SizedBox(height: 18),
          _buildSchedulePanel(schedules),
          const SizedBox(height: 16),
          _buildTaskPanel(tasks),
        ],
      ),
    );
  }

  Widget _buildCalendar(Set<DateTime> marked) {
    final year = _focusedDate.year;
    final month = _focusedDate.month;
    final offset = DateTime(year, month, 1).weekday % 7; // Minggu = 0
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final weeks = ((daysInMonth + offset) / 7).ceil();

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _monthArrow(Icons.chevron_left_rounded, () => _changeMonth(-1)),
            Text(
              '${_monthNames[month - 1]} $year',
              style: _text(15, weight: FontWeight.w700),
            ),
            _monthArrow(Icons.chevron_right_rounded, () => _changeMonth(1)),
          ],
        ),
        const SizedBox(height: 10),
        // Menyentuh area tanggal membuka halaman Calendar.
        TapScale(
          pressedScale: 0.985,
          onTap: () => _go(const CalendarView()),
          child: Column(
            children: [
              Row(
                children: AppStrings.dayShortSunFirst
                    .map(
                      (d) => Expanded(
                        child: Center(
                          child: Text(
                            d,
                            style: _text(
                              10.5,
                              weight: FontWeight.w600,
                              color: AppColors.textDark.withValues(alpha: 0.5),
                            ),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 4),
              for (int w = 0; w < weeks; w++)
                Row(
                  children: [
                    for (int d = 0; d < 7; d++)
                      _dayCell(
                        DateTime(year, month, 1 - offset + w * 7 + d),
                        marked,
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _monthArrow(IconData icon, VoidCallback onTap) {
    return TapScale(
      pressedScale: 0.85,
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: AppColors.primer.withValues(alpha: 0.45),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 22, color: AppColors.textDark),
      ),
    );
  }

  Widget _dayCell(DateTime day, Set<DateTime> marked) {
    final inMonth = day.month == _focusedDate.month;
    final now = DateTime.now();
    final isToday =
        day.year == now.year && day.month == now.month && day.day == now.day;
    final hasEntry = inMonth && marked.contains(_dateOnly(day));

    return Expanded(
      child: SizedBox(
        height: 42,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isToday ? AppColors.tersier : Colors.transparent,
              ),
              child: Text(
                '${day.day}',
                style: _text(
                  12,
                  weight: inMonth ? FontWeight.w600 : FontWeight.w400,
                  color: isToday
                      ? AppColors.onAccent
                      : AppColors.textDark.withValues(
                          alpha: inMonth ? 1 : 0.28,
                        ),
                ),
              ),
            ),
            const SizedBox(height: 3),
            // Titik kecil = ada kegiatan/tugas di tanggal itu (warna sesuai urgensi)
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: hasEntry
                    ? _urgencyColor(_urgencyOf(day))
                    : Colors.transparent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------------------------------
  // TABEL 2: jadwal kegiatan (kiri) + foto (kanan)
  // --------------------------------------------------------------------------
  Widget _buildSchedulePanel(List<_Entry> schedules) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color.fromARGB(255, 224, 241, 255).withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _softBorder, width: 1.2),
        boxShadow: _blueShadow(blur: 4, dy: 1, alpha: 0.2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionTitle(
                  AppStrings.t('home_activities'),
                  () => _go(const CalendarView()),
                ),
                const SizedBox(height: 10),
                if (schedules.isEmpty)
                  _emptyText(AppStrings.t('empty_activities'))
                else
                  for (final e in schedules.take(3))
                    _entryBar(
                      e,
                      background: AppColors.softFill,
                      onTap: () => _go(const CalendarView()),
                    ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionTitle(
                  AppStrings.t('home_photos'),
                  () => _go(const FileView()),
                ),
                const SizedBox(height: 10),
                _buildPhotoGrid(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotoGrid() {
    // 3 baris x 2 kotak persegi.
    return Column(
      children: [
        for (int row = 0; row < 3; row++) ...[
          if (row > 0) const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _photoTile(row * 2)),
              const SizedBox(width: 8),
              Expanded(child: _photoTile(row * 2 + 1)),
            ],
          ),
        ],
      ],
    );
  }

  Widget _photoTile(int i) {
    final photos = _recentPhotos;
    final hasPhoto = i < photos.length;
    return TapScale(
      pressedScale: 0.9,
      onTap: () => _go(const FileView()),
      child: AspectRatio(
        aspectRatio: 1,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.softFill,
            borderRadius: BorderRadius.circular(12),
          ),
          child: hasPhoto
              ? Image.network(
                  photos[i].url!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _photoPlaceholder(),
                )
              : _photoPlaceholder(),
        ),
      ),
    );
  }

  Widget _photoPlaceholder() {
    return Center(
      child: Icon(
        Icons.photo_outlined,
        size: 18,
        color: AppColors.tersier.withValues(alpha: 0.5),
      ),
    );
  }

  // --------------------------------------------------------------------------
  // TABEL 3 (biru): daftar tugas
  // --------------------------------------------------------------------------
  Widget _buildTaskPanel(List<_Entry> tasks) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle(
            AppStrings.t('home_tasks'),
            () => _go(const ProgressView()),
          ),
          const SizedBox(height: 10),
          if (tasks.isEmpty)
            _emptyText(AppStrings.t('empty_tasks_home'))
          else
            for (final e in tasks.take(4))
              _entryBar(
                e,
                background: AppColors.surface,
                onTap: () => _go(const ProgressView()),
                trailing: _statusPill(e.status),
              ),
        ],
      ),
    );
  }

  Widget _statusPill(String status) {
    final label = status == 'In Progress'
        ? AppStrings.t('st_progress')
        : (status == 'To Do' ? AppStrings.t('st_todo') : status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.primer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(label, style: _text(10, weight: FontWeight.w600)),
    );
  }

  // --------------------------------------------------------------------------
  // KOMPONEN BERSAMA
  // --------------------------------------------------------------------------
  Widget _sectionTitle(String title, VoidCallback onTap) {
    return TapScale(
      pressedScale: 0.96,
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: _text(14, weight: FontWeight.w700)),
          const SizedBox(width: 2),
          Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: AppColors.textDark.withValues(alpha: 0.6),
          ),
        ],
      ),
    );
  }

  Widget _emptyText(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        text,
        style: _text(12, color: AppColors.textDark.withValues(alpha: 0.5)),
      ),
    );
  }

  /// Satu bar: garis urgensi kecil di kiri + nama, tag, dan tanggal deadline.
  Widget _entryBar(
    _Entry e, {
    required Color background,
    required VoidCallback onTap,
    Widget? trailing,
  }) {
    final color = _urgencyColor(_urgencyOf(e.deadline));

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TapScale(
        pressedScale: 0.97,
        onTap: onTap,
        child: Container(
          height: 52,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              const SizedBox(width: 8),
              Container(
                width: 4,
                margin: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text(12.5, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${AppStrings.tag(e.tag)} · ${_dateLabel(e.deadline)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text(
                        10.5,
                        color: AppColors.textDark.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 6), trailing],
              const SizedBox(width: 10),
            ],
          ),
        ),
      ),
    );
  }
}
