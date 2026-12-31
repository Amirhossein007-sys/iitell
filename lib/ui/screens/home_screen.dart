import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/itell_controller.dart';
import '../theme/glass.dart';
import 'chat_screen.dart';

class HomeScreen extends StatefulWidget {
  final ItellController controller;

  const HomeScreen({super.key, required this.controller});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  final _dialCtrl = TextEditingController();
  String _contactQuery = '';
  String _smsQuery = '';
  Timer? _callTicker;

  static const _faDigits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];

  @override
  void initState() {
    super.initState();
    _callTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (widget.controller.callIsActive && mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _callTicker?.cancel();
    _dialCtrl.dispose();
    super.dispose();
  }

  String _fa(String s) {
    for (var i = 0; i < 10; i++) {
      s = s.replaceAll('$i', _faDigits[i]);
    }
    return s;
  }

  String _time(int ts) {
    if (ts <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ts);
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return _fa('$hh:$mm');
  }

  String _callDurationText(int startMs) {
    if (startMs <= 0) return '۰۰:۰۰';
    final sec = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(startMs))
        .inSeconds
        .clamp(0, 86400);
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return _fa('$m:$s');
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _topBar(context, c),
            if (c.bleConnected && !c.gatewayShellReady) _noticePanel(context, c),
            if (c.lastError != null) _errorBanner(context, c),
            if (c.ringingNumber != null) _activeCallCard(context, c),
            Expanded(
              child: IndexedStack(
                index: _tab,
                children: [
                  _callsTab(context, c),
                  _dialerTab(context, c),
                  _contactsTab(context, c),
                  _messagesTab(context, c),
                  _statusTab(context, c),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _bottomNav(context, c),
    );
  }

  // ---- header ----

  Widget _topBar(BuildContext context, ItellController c) {
    final p = GlassPalette.of(context);
    final connected = c.bleConnected;
    final label = connected
        ? 'متصل${c.device != null ? ' • ${c.device!.name}' : ''}'
        : (c.bleDetail.isNotEmpty
            ? c.bleDetail
            : (c.bleScanning ? 'در حال جستجوی گوشی اندروید…' : 'قطع'));
    final dot = connected ? p.green : (c.bleScanning ? p.blue : p.muted);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
      child: Row(
        children: [
          const GlassIconBadge(icon: Icons.phone_iphone_rounded, size: 46, radius: 16),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'iTell',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                    letterSpacing: 0.2,
                  ),
                ),
                Text(
                  'پل تماس و پیامک',
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
              ],
            ),
          ),
          Flexible(
            child: Tooltip(
              message: 'تلاش مجدد اتصال',
              child: GlassPanel(
                radius: 100,
                blur: 14,
                shadow: false,
                gloss: false,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                onTap: c.rescan,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: dot,
                        boxShadow: [
                          BoxShadow(color: dot.withValues(alpha: 0.65), blurRadius: 8, spreadRadius: 1),
                        ],
                      ),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.text),
                      ),
                    ),
                    if (c.gatewayBattery >= 0) ...[
                      const SizedBox(width: 8),
                      Icon(
                        c.gatewayBattery > 60
                            ? Icons.battery_full_rounded
                            : c.gatewayBattery > 25
                                ? Icons.battery_4_bar_rounded
                                : Icons.battery_2_bar_rounded,
                        size: 16,
                        color: p.accent,
                      ),
                      Text(_fa('${c.gatewayBattery}٪'), style: TextStyle(color: p.muted, fontSize: 11)),
                    ],
                    const SizedBox(width: 6),
                    Icon(Icons.refresh_rounded, size: 14, color: p.muted),
                  ],
                ),
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'گزینه‌ها',
            icon: Icon(Icons.more_horiz_rounded, color: p.text),
            onSelected: (v) async {
              if (v == 'unpair') await c.unpair();
              if (v == 'sync') await c.requestSync();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'sync',
                child: Row(
                  children: [
                    Icon(Icons.sync_rounded, size: 18, color: p.accent),
                    const SizedBox(width: 8),
                    Text('همگام‌سازی مجدد', style: TextStyle(color: p.text)),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'unpair',
                child: Row(
                  children: [
                    Icon(Icons.link_off_rounded, size: 18, color: p.red),
                    const SizedBox(width: 8),
                    Text('قطع جفت‌سازی', style: TextStyle(color: p.red)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---- banners ----

  Widget _noticePanel(BuildContext context, ItellController c) {
    final p = GlassPalette.of(context);
    final tint = c.adbConnected ? p.blue : p.amber;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
      child: GlassPanel(
        radius: 20,
        blur: 16,
        tint: tint,
        tintStrength: 0.18,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(c.adbConnected ? Icons.usb_rounded : Icons.info_outline_rounded, size: 18, color: tint),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                c.adbConnected
                    ? 'حالت Wireless Debugging فعال است؛ در تماس بعدی صدای مکالمه از مسیر ADB منتقل می‌شود.'
                    : 'گوشی اندروید روت نیست: تماس و پیامک منتقل می‌شود. برای صدای مکالمه بدون روت، «اشکال‌زدایی بی‌سیم» را در تب «اتصالات» راه‌اندازی کنید.',
                style: TextStyle(fontSize: 12, height: 1.55, color: p.text),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorBanner(BuildContext context, ItellController c) {
    final p = GlassPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
      child: GlassPanel(
        radius: 20,
        blur: 16,
        tint: p.red,
        tintStrength: 0.20,
        padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, size: 18, color: p.red),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                c.lastError ?? '',
                style: TextStyle(color: p.text, fontSize: 12.5, height: 1.5),
              ),
            ),
            IconButton(
              tooltip: 'بستن',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close_rounded, size: 18, color: p.red),
              onPressed: c.clearError,
            ),
          ],
        ),
      ),
    );
  }

  Widget _activeCallCard(BuildContext context, ItellController c) {
    final p = GlassPalette.of(context);
    final title = (c.ringingName?.isNotEmpty == true ? c.ringingName! : c.ringingNumber ?? '');
    final active = c.callIsActive;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: GlassPanel(
        radius: 26,
        blur: 20,
        tint: active ? null : p.green,
        tintStrength: 0.20,
        gradient: active
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: p.primaryGradient,
              )
            : null,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                GlassIconBadge(
                  icon: active ? Icons.phone_in_talk_rounded : Icons.ring_volume_rounded,
                  size: 44,
                  radius: 15,
                  gradient: active
                      ? [Colors.white.withValues(alpha: 0.36), Colors.white.withValues(alpha: 0.14)]
                      : p.successGradient,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        active
                            ? 'مکالمه فعال روی آیفون • ${_callDurationText(c.callStartedAtMs)}'
                            : 'تماس ورودی از خط اندروید',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: active ? Colors.white70 : p.green,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        title,
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: active ? Colors.white : p.text,
                        ),
                      ),
                      if (c.audioRelayMessage != null && active)
                        Text(
                          c.audioRelayMessage!,
                          style: const TextStyle(fontSize: 11, color: Colors.white70),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (!active) ...[
                  Expanded(
                    child: GlassButton(
                      label: 'پاسخ روی آیفون',
                      icon: Icons.phone_iphone_rounded,
                      gradient: p.successGradient,
                      height: 46,
                      fontSize: 13.5,
                      onPressed: c.answerOnIphone,
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: GlassButton(
                    label: active ? 'پایان تماس' : 'رد تماس',
                    icon: Icons.call_end_rounded,
                    gradient: p.dangerGradient,
                    height: 46,
                    fontSize: 13.5,
                    onPressed: c.hangup,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---- bottom navigation ----

  Widget _bottomNav(BuildContext context, ItellController c) {
    final p = GlassPalette.of(context);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: GlassPanel(
        radius: 30,
        blur: 24,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          height: 64,
          backgroundColor: Colors.transparent,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          indicatorColor: p.accent.withValues(alpha: p.dark ? 0.24 : 0.14),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.call_outlined),
              selectedIcon: Icon(Icons.call_rounded),
              label: 'تماس‌ها',
            ),
            NavigationDestination(icon: Icon(Icons.dialpad_rounded), label: 'شماره‌گیر'),
            NavigationDestination(
              icon: Icon(Icons.contacts_outlined),
              selectedIcon: Icon(Icons.contacts_rounded),
              label: 'مخاطبین',
            ),
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline_rounded),
              selectedIcon: Icon(Icons.chat_bubble_rounded),
              label: 'پیام‌ها',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded),
              label: 'اتصالات',
            ),
          ],
        ),
      ),
    );
  }

  // ---- shared pieces ----

  Widget _emptyState(
    BuildContext context, {
    required IconData icon,
    required String title,
    String? subtitle,
    List<Color>? gradient,
  }) {
    final p = GlassPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 330),
          child: GlassPanel(
            radius: 28,
            blur: 18,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassIconBadge(icon: icon, size: 58, radius: 20, gradient: gradient ?? p.violetGradient),
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.text),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, height: 1.6, color: p.muted),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _searchField(
    BuildContext context, {
    required String hint,
    required ValueChanged<String> onChanged,
  }) {
    final p = GlassPalette.of(context);
    return TextField(
      style: TextStyle(color: p.text, fontSize: 13.5),
      decoration: glassInput(
        context: context,
        hint: hint,
        prefixIcon: Icon(Icons.search_rounded, size: 20, color: p.muted),
      ),
      onChanged: onChanged,
    );
  }

  // ---- tabs ----

  Widget _callsTab(BuildContext context, ItellController c) {
    final p = GlassPalette.of(context);
    if (c.callLog.isEmpty) {
      return _emptyState(
        context,
        icon: Icons.call_outlined,
        title: 'هنوز تماسی از گوشی اندروید نیامده است.',
        subtitle: 'تماس‌های خط اندروید همین‌جا نمایش داده می‌شوند و می‌توانید مستقیم از آیفون پاسخ دهید.',
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
      itemCount: c.callLog.length,
      itemBuilder: (ctx, i) {
        final e = c.callLog[i];
        final icon = e.kind == 'outgoing'
            ? Icons.call_made_rounded
            : e.kind == 'missed'
                ? Icons.call_missed_rounded
                : Icons.call_received_rounded;
        final grad = e.kind == 'missed' ? p.dangerGradient : p.successGradient;
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: GlassPanel(
            radius: 22,
            blur: 16,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            onTap: () => c.dial(e.number),
            child: Row(
              children: [
                GlassIconBadge(icon: icon, size: 42, radius: 14, gradient: grad),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.name.isNotEmpty ? e.name : e.number,
                        textDirection: TextDirection.rtl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.text),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        e.number,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                    ],
                  ),
                ),
                Text(_time(e.timestamp), style: TextStyle(fontSize: 11, color: p.muted)),
                const SizedBox(width: 8),
                GlassIconButton(
                  icon: Icons.call_rounded,
                  size: 40,
                  gradient: p.successGradient,
                  tooltip: 'تماس',
                  onTap: () => c.dial(e.number),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _dialerTab(BuildContext context, ItellController c) {
    final p = GlassPalette.of(context);
    final cleanBuf = ItellController.normalizePhone(_dialCtrl.text);
    final suggestions = cleanBuf.isEmpty
        ? <ItellContact>[]
        : c.contacts
            .where((ct) =>
                ItellController.normalizePhone(ct.number).contains(cleanBuf) ||
                ct.name.toLowerCase().contains(_dialCtrl.text.toLowerCase()))
            .take(2)
            .toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Column(
        children: [
          GlassPanel(
            radius: 24,
            blur: 18,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Column(
              children: [
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: TextField(
                    controller: _dialCtrl,
                    keyboardType: TextInputType.phone,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 26,
                      letterSpacing: 3,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                    decoration: InputDecoration(
                      hintText: 'شماره را وارد کنید',
                      hintStyle: TextStyle(color: p.muted, fontSize: 15, letterSpacing: 0),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                if (suggestions.isNotEmpty) ...[
                  Divider(height: 1, color: p.glassBorder),
                  ...suggestions.map(
                    (s) => Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => setState(() => _dialCtrl.text = s.number),
                        child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                        child: Row(
                          children: [
                            GlassIconBadge(
                              icon: Icons.person_rounded,
                              size: 32,
                              radius: 11,
                              gradient: p.violetGradient,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.displayTitle,
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.text),
                                  ),
                                  Text(
                                    s.number,
                                    textDirection: TextDirection.ltr,
                                    style: TextStyle(fontSize: 11.5, color: p.muted),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: GridView.count(
              crossAxisCount: 3,
              childAspectRatio: 1.55,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              shrinkWrap: true,
              children: ['1', '2', '3', '4', '5', '6', '7', '8', '9', '*', '0', '#']
                  .map(
                    (k) => GlassPanel(
                      radius: 22,
                      blur: 16,
                      padding: EdgeInsets.zero,
                      onTap: () {
                        setState(() => _dialCtrl.text += k);
                        // DTMF tones only make sense while a call is actually up.
                        if (c.callIsActive) c.sendDtmf(k);
                      },
                      child: Center(
                        child: Text(
                          k,
                          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: p.text),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: GlassButton(
                  label: 'تماس از خط اندروید (مکالمه روی آیفون)',
                  icon: Icons.call_rounded,
                  gradient: p.successGradient,
                  height: 54,
                  fontSize: 13.5,
                  onPressed: _dialCtrl.text.isEmpty
                      ? null
                      : () async {
                          final ok = await c.dial(_dialCtrl.text, talkOnIphone: true);
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(ok
                                  ? 'شماره‌گیری از خط اندروید آغاز شد'
                                  : (c.lastError ?? 'ارسال دستور تماس ناموفق بود')),
                            ),
                          );
                        },
                ),
              ),
              const SizedBox(width: 10),
              GlassIconButton(
                icon: Icons.backspace_outlined,
                size: 54,
                iconColor: p.text,
                tooltip: 'حذف رقم',
                onTap: () {
                  if (_dialCtrl.text.isNotEmpty) {
                    setState(() {
                      _dialCtrl.text = _dialCtrl.text.substring(0, _dialCtrl.text.length - 1);
                    });
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'تماس از خط اندروید گرفته می‌شود؛ صدا با کیفیت HD از هات‌اسپات/وای‌فای (و در صورت نبودن، از بلوتوث) به آیفون منتقل می‌شود.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, height: 1.55, color: p.muted),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _contactsTab(BuildContext context, ItellController c) {
    final p = GlassPalette.of(context);
    final q = _contactQuery.toLowerCase();
    final filtered = q.isEmpty
        ? c.contacts
        : c.contacts
            .where((ct) =>
                ct.name.toLowerCase().contains(q) ||
                ItellController.normalizePhone(ct.number).contains(ItellController.normalizePhone(q)))
            .toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: _searchField(
                  context,
                  hint: 'جستجو در مخاطبین (${_fa("${c.contacts.length}")})...',
                  onChanged: (v) => setState(() => _contactQuery = v.trim()),
                ),
              ),
              const SizedBox(width: 8),
              GlassIconButton(
                icon: Icons.sync_rounded,
                size: 46,
                tooltip: 'همگام‌سازی مخاطبین',
                onTap: () => c.requestSync(),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? _emptyState(
                  context,
                  icon: Icons.contacts_rounded,
                  title: c.contacts.isEmpty ? 'مخاطبی همگام نشده است.' : 'مخاطبی پیدا نشد.',
                  subtitle: c.contacts.isEmpty
                      ? 'برای دریافت مخاطبین گوشی اندروید، دکمه همگام‌سازی را بزنید.'
                      : null,
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final ct = filtered[i];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: GlassPanel(
                        radius: 20,
                        blur: 14,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [p.accent2, p.accent],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: p.accent.withValues(alpha: 0.3),
                                    blurRadius: 12,
                                    spreadRadius: -3,
                                    offset: const Offset(0, 5),
                                  ),
                                ],
                              ),
                              child: Text(
                                ct.displayTitle.isNotEmpty ? ct.displayTitle[0] : '?',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    ct.displayTitle,
                                    textDirection: TextDirection.rtl,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.text),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    ct.number,
                                    textDirection: TextDirection.ltr,
                                    style: TextStyle(fontSize: 12, color: p.muted),
                                  ),
                                ],
                              ),
                            ),
                            GlassIconButton(
                              icon: Icons.chat_bubble_outline_rounded,
                              size: 40,
                              tooltip: 'پیام',
                              onTap: () {
                                // Use the controller's thread so sent/received messages show up.
                                final t = c.threadFor(ct.number, ct.name);
                                Navigator.of(ctx).push(MaterialPageRoute(
                                  builder: (_) => ChatScreen(controller: c, thread: t),
                                ));
                              },
                            ),
                            const SizedBox(width: 6),
                            GlassIconButton(
                              icon: Icons.call_rounded,
                              size: 40,
                              gradient: p.successGradient,
                              tooltip: 'تماس',
                              onTap: () => c.dial(ct.number),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _messagesTab(BuildContext context, ItellController c) {
    final p = GlassPalette.of(context);
    final filtered = _smsQuery.isEmpty
        ? c.threads
        : c.threads
            .where((t) =>
                t.title.toLowerCase().contains(_smsQuery.toLowerCase()) ||
                t.address.contains(_smsQuery))
            .toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: _searchField(
            context,
            hint: 'جستجو در پیامک‌ها...',
            onChanged: (v) => setState(() => _smsQuery = v.trim()),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? _emptyState(
                  context,
                  icon: Icons.chat_bubble_outline_rounded,
                  title: 'پیامکی همگام نشده است.',
                  subtitle: 'پیامک‌های خط اندروید اینجا نمایش داده می‌شوند و می‌توانید پاسخ دهید.',
                  gradient: p.cyanGradient,
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final t = filtered[i];
                    final last = t.messages.isNotEmpty ? t.messages.last : null;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: GlassPanel(
                        radius: 20,
                        blur: 14,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        onTap: () {
                          Navigator.of(ctx).push(MaterialPageRoute(
                            builder: (_) => ChatScreen(controller: c, thread: t),
                          ));
                        },
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(15),
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: p.cyanGradient,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: p.accent2.withValues(alpha: 0.3),
                                    blurRadius: 12,
                                    spreadRadius: -3,
                                    offset: const Offset(0, 5),
                                  ),
                                ],
                              ),
                              child: Text(
                                t.title.isNotEmpty ? t.title[0] : '?',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          t.title,
                                          textDirection: TextDirection.rtl,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            color: p.text,
                                          ),
                                        ),
                                      ),
                                      Text(_time((last?['ts'] as num?)?.toInt() ?? 0),
                                          style: TextStyle(fontSize: 11, color: p.muted)),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    (last?['body'] ?? '').toString(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12.5, color: p.muted),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _statusTab(BuildContext context, ItellController c) {
    final p = GlassPalette.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        GlassPanel(
          radius: 26,
          blur: 18,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  GlassIconBadge(
                    icon: Icons.smartphone_rounded,
                    size: 46,
                    radius: 16,
                    gradient: c.bleConnected ? p.successGradient : p.violetGradient,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.device?.name ?? 'Android',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: p.text),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          c.bleConnected
                              ? 'اتصال BLE فعال'
                              : (c.bleDetail.isNotEmpty
                                  ? c.bleDetail
                                  : (c.bleScanning ? 'در حال جستجو…' : 'قطع')),
                          style: TextStyle(
                            fontSize: 12,
                            color: c.bleConnected ? p.green : p.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (c.bleConnected)
                    GlassPanel(
                      radius: 100,
                      blur: 10,
                      shadow: false,
                      gloss: false,
                      tint: p.green,
                      tintStrength: 0.22,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      child: Text(
                        'آنلاین',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.green),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'سیم‌کارت تعریف‌شده روی اندروید',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: p.text),
              ),
              const SizedBox(height: 8),
              SegmentedButton<int>(
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith(
                    (s) => s.contains(WidgetState.selected)
                        ? p.accent.withValues(alpha: 0.18)
                        : Colors.white.withValues(alpha: p.dark ? 0.06 : 0.42),
                  ),
                  foregroundColor: WidgetStateProperty.resolveWith(
                    (s) => s.contains(WidgetState.selected) ? p.accent : p.text,
                  ),
                  side: WidgetStatePropertyAll(BorderSide(color: p.glassBorder)),
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  textStyle: const WidgetStatePropertyAll(
                    TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                segments: const [
                  ButtonSegment(value: -1, label: Text('همه')),
                  ButtonSegment(value: 0, label: Text('سیم ۱')),
                  ButtonSegment(value: 1, label: Text('سیم ۲')),
                ],
                selected: {c.selectedSimSlot},
                onSelectionChanged: c.bleConnected ? (v) => c.setSimSlot(v.first) : null,
              ),
              const SizedBox(height: 16),
              Text(
                'قدرت سیگنال بلوتوث',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: p.text),
              ),
              const SizedBox(height: 8),
              Row(
                children: List.generate(
                  5,
                  (i) => Expanded(
                    child: Container(
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: i < c.signal
                            ? null
                            : (p.dark ? Colors.white.withValues(alpha: 0.10) : const Color(0xFFDCE7F8)),
                        gradient: i < c.signal
                            ? LinearGradient(colors: [p.accent2, p.accent])
                            : null,
                        borderRadius: BorderRadius.circular(5),
                        boxShadow: i < c.signal
                            ? [BoxShadow(color: p.accent.withValues(alpha: 0.35), blurRadius: 8)]
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: GlassButton(
                      label: 'اتصال مجدد',
                      icon: Icons.refresh_rounded,
                      primary: false,
                      height: 46,
                      fontSize: 13,
                      onPressed: c.rescan,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GlassButton(
                      label: 'همگام‌سازی',
                      icon: Icons.sync_rounded,
                      primary: false,
                      height: 46,
                      fontSize: 13,
                      onPressed: () => c.requestSync(),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassPanel(
          radius: 26,
          blur: 18,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  GlassIconBadge(
                    icon: Icons.usb_rounded,
                    size: 38,
                    radius: 13,
                    gradient: c.adbConnected ? p.successGradient : p.primaryGradient,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'اشکال‌زدایی بی‌سیم (Wireless Debugging)',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: p.text),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                c.adbConnected
                    ? 'ADB متصل است${c.adbHost.isNotEmpty ? ' • ${c.adbHost}:${c.adbPort}' : ''}'
                    : 'با این حالت صدای مکالمه بدون روت از طریق ADB منتقل می‌شود و دسترسی‌های گیت‌وی خودکار تنظیم می‌شوند.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.6,
                  color: c.adbConnected ? p.green : p.muted,
                ),
              ),
              if (c.adbLog.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.field,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.glassBorder),
                  ),
                  child: Text(
                    c.adbLog,
                    style: TextStyle(fontSize: 11.5, height: 1.5, color: p.muted),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: GlassButton(
                      label: c.adbConnected ? 'مدیریت اتصال ADB' : 'جفت‌سازی / اتصال',
                      icon: Icons.link_rounded,
                      height: 46,
                      fontSize: 13,
                      onPressed: () => _showAdbSheet(context, c),
                    ),
                  ),
                  if (c.adbConnected) ...[
                    const SizedBox(width: 10),
                    GlassButton(
                      label: 'قطع',
                      icon: Icons.link_off_rounded,
                      primary: false,
                      expand: false,
                      height: 46,
                      fontSize: 13,
                      onPressed: c.adbBusy ? null : () => c.adbDisconnect(),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassPanel(
          radius: 26,
          blur: 18,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.receipt_long_rounded, size: 18, color: p.accent),
                  const SizedBox(width: 8),
                  Text(
                    'رویدادهای لینک (عیب‌یابی)',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: p.text),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.field,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.glassBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (c.eventFeed.isEmpty)
                      Text('—', style: TextStyle(fontSize: 11, color: p.muted))
                    else
                      for (final line in c.eventFeed.take(12))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            line,
                            style: TextStyle(fontSize: 10, fontFamily: 'monospace', color: p.muted),
                          ),
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _showAdbSheet(BuildContext context, ItellController c) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      barrierColor: GlassPalette.of(context).sheetBarrier,
      builder: (_) => _AdbSheet(controller: c),
    );
  }
}

class _AdbSheet extends StatefulWidget {
  final ItellController controller;
  const _AdbSheet({required this.controller});

  @override
  State<_AdbSheet> createState() => _AdbSheetState();
}

class _AdbSheetState extends State<_AdbSheet> {
  final _hostCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  String? _msg;

  @override
  void dispose() {
    _hostCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  (String, int)? _parseHostPort(String raw) {
    final s = raw.trim().replaceAll(' ', '');
    if (s.isEmpty) return null;
    final idx = s.lastIndexOf(':');
    if (idx <= 0 || idx == s.length - 1) return null;
    final host = s.substring(0, idx);
    final port = int.tryParse(s.substring(idx + 1));
    if (port == null || port <= 0 || port > 65535) return null;
    return (host, port);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (ctx, _) {
        final p = GlassPalette.of(ctx);
        final busy = c.adbBusy;
        final msg = _msg ?? c.adbLog;
        return Padding(
          padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + MediaQuery.of(ctx).viewInsets.bottom),
          child: GlassPanel(
            radius: 32,
            blur: 30,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: p.dark ? Colors.white.withValues(alpha: 0.28) : const Color(0xFFB9CCEA),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      const GlassIconBadge(icon: Icons.usb_rounded, size: 40, radius: 13),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'اتصال با Wireless Debugging',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: p.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '۱) روی اندروید: تنظیمات ← گزینه‌های برنامه‌نویس ← «اشکال‌زدایی بی‌سیم» را روشن کنید.\n'
                    '۲) «جفت‌سازی دستگاه با کد جفت‌سازی» را بزنید؛ IP:پورت و کد ۶ رقمی نمایش داده می‌شود.\n'
                    '۳) همان IP:پورت و کد را اینجا وارد کنید و «جفت‌سازی و اتصال» را بزنید.\n'
                    '۴) پس از جفت‌سازی، برنامه پورت اتصال را خودش روی شبکه پیدا می‌کند؛ اگر پیدا نشد، IP:پورت صفحهٔ اصلی «اشکال‌زدایی بی‌سیم» را وارد و «اتصال خودکار/اتصال» را بزنید.',
                    style: TextStyle(fontSize: 12.5, height: 1.7, color: p.muted),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _hostCtrl,
                    textDirection: TextDirection.ltr,
                    keyboardType: TextInputType.url,
                    style: TextStyle(color: p.text, fontSize: 13.5),
                    decoration: glassInput(
                      context: ctx,
                      label: 'IP:پورت (مثلاً 192.168.1.20:37421)',
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _codeCtrl,
                    textDirection: TextDirection.ltr,
                    keyboardType: TextInputType.number,
                    style: TextStyle(color: p.text, fontSize: 13.5),
                    decoration: glassInput(
                      context: ctx,
                      label: 'کد ۶ رقمی جفت‌سازی',
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (msg != null && msg.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.field,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: p.glassBorder),
                      ),
                      child: Text(
                        msg,
                        style: TextStyle(fontSize: 12, height: 1.5, color: p.muted),
                      ),
                    ),
                  const SizedBox(height: 14),
                  GlassButton(
                    label: 'جفت‌سازی و اتصال',
                    icon: busy ? null : Icons.lock_open_rounded,
                    height: 50,
                    onPressed: busy
                        ? null
                        : () async {
                            final parsed = _parseHostPort(_hostCtrl.text);
                            if (parsed == null) {
                              setState(() => _msg = 'IP:پورت را به شکل 192.168.1.20:37421 وارد کنید');
                              return;
                            }
                            final code = _codeCtrl.text.trim();
                            if (code.length < 4) {
                              setState(() => _msg = 'کد جفت‌سازی ۶ رقمی را وارد کنید');
                              return;
                            }
                            setState(() => _msg = 'در حال جفت‌سازی…');
                            final pair = await c.adbPair(host: parsed.$1, port: parsed.$2, code: code);
                            if (pair['ok'] != true) {
                              setState(() => _msg = pair['message']?.toString() ?? 'جفت‌سازی ناموفق بود');
                              return;
                            }
                            setState(() => _msg = 'جفت‌سازی موفق بود؛ در حال اتصال…');
                            final conn = await c.adbConnect(host: parsed.$1, port: 0);
                            setState(() => _msg = conn['message']?.toString() ?? '');
                          },
                  ),
                  if (busy) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        minHeight: 4,
                        backgroundColor: p.field,
                        color: p.accent,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  GlassButton(
                    label: 'اتصال با IP:پورت وارد شده (پورت صفحهٔ اصلی)',
                    icon: Icons.link_rounded,
                    primary: false,
                    height: 48,
                    fontSize: 13,
                    onPressed: busy
                        ? null
                        : () async {
                            final parsed = _parseHostPort(_hostCtrl.text);
                            if (parsed == null) {
                              setState(() => _msg = 'IP:پورت صفحهٔ اصلی «اشکال‌زدایی بی‌سیم» را وارد کنید');
                              return;
                            }
                            setState(() => _msg = 'در حال اتصال به ${parsed.$1}:${parsed.$2}…');
                            final conn = await c.adbConnect(host: parsed.$1, port: parsed.$2);
                            setState(() => _msg = conn['message']?.toString() ?? '');
                          },
                  ),
                  const SizedBox(height: 8),
                  GlassButton(
                    label: 'اتصال خودکار (پیدا کردن پورت با mDNS)',
                    icon: Icons.wifi_find_rounded,
                    primary: false,
                    height: 48,
                    fontSize: 13,
                    onPressed: busy
                        ? null
                        : () async {
                            setState(() => _msg = 'در حال جستجوی پورت اتصال روی شبکه…');
                            final conn = await c.adbConnect();
                            setState(() => _msg = conn['message']?.toString() ?? '');
                          },
                  ),
                  if (c.adbConnected) ...[
                    const SizedBox(height: 8),
                    GlassButton(
                      label: 'قطع اتصال ADB',
                      icon: Icons.link_off_rounded,
                      primary: false,
                      height: 48,
                      fontSize: 13,
                      onPressed: busy
                          ? null
                          : () async {
                              await c.adbDisconnect();
                              setState(() => _msg = 'اتصال ADB قطع شد');
                            },
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
