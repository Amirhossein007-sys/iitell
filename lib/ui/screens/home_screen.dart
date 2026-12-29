import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/itell_controller.dart';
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
      appBar: AppBar(
        title: const Text('iTell • پل تماس و پیامک'),
        actions: [
          IconButton(
            tooltip: 'تلاش مجدد اتصال',
            icon: Icon(
              Icons.bluetooth_connected_rounded,
              color: c.bleConnected ? Colors.green : null,
            ),
            onPressed: c.rescan,
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'unpair') await c.unpair();
              if (v == 'sync') await c.requestSync();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'sync', child: Text('همگام‌سازی مجدد')),
              PopupMenuItem(value: 'unpair', child: Text('قطع جفت‌سازی')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          _connectionStrip(context, c),
          if (c.bleConnected && !c.gatewayShellReady)
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.tertiaryContainer,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Text(
                c.adbConnected
                    ? 'حالت Wireless Debugging فعال است؛ در تماس بعدی صدای مکالمه از مسیر ADB منتقل می‌شود.'
                    : 'گوشی اندروید روت نیست: تماس و پیامک منتقل می‌شود. برای صدای مکالمه بدون روت، «اشکال‌زدایی بی‌سیم» را در تب «اتصالات» راه‌اندازی کنید.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onTertiaryContainer,
                ),
              ),
            ),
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
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.call_outlined), label: 'تماس‌ها'),
          NavigationDestination(icon: Icon(Icons.dialpad_rounded), label: 'شماره‌گیر'),
          NavigationDestination(icon: Icon(Icons.contacts_outlined), label: 'مخاطبین'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline_rounded), label: 'پیام‌ها'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'اتصالات'),
        ],
      ),
    );
  }

  Widget _connectionStrip(BuildContext context, ItellController c) {
    final cs = Theme.of(context).colorScheme;
    final label = c.bleConnected
        ? 'متصل${c.device != null ? ' • ${c.device!.name}' : ''}'
        : (c.bleDetail.isNotEmpty
            ? c.bleDetail
            : (c.bleScanning ? 'در حال جستجوی گوشی اندروید…' : 'قطع'));
    final color = c.bleConnected ? Colors.green : cs.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: cs.surfaceContainerHighest,
      child: Row(
        children: [
          Icon(Icons.bluetooth_rounded, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.bold),
              overflow: TextOverflow.ellipsis,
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
              size: 18,
              color: color,
            ),
            Text(_fa('${c.gatewayBattery}٪'), style: TextStyle(color: color, fontSize: 12)),
          ],
        ],
      ),
    );
  }

  Widget _errorBanner(BuildContext context, ItellController c) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: cs.errorContainer,
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: cs.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              c.lastError ?? '',
              style: TextStyle(color: cs.error, fontSize: 12.5),
            ),
          ),
          IconButton(
            tooltip: 'بستن',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close_rounded, size: 18, color: cs.error),
            onPressed: c.clearError,
          ),
        ],
      ),
    );
  }

  Widget _activeCallCard(BuildContext context, ItellController c) {
    final cs = Theme.of(context).colorScheme;
    final title = (c.ringingName?.isNotEmpty == true ? c.ringingName! : c.ringingNumber ?? '');
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: c.callIsActive
              ? [const Color(0xFF0F766E), const Color(0xFF1D4ED8)]
              : [cs.primaryContainer, cs.secondaryContainer],
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: c.callIsActive ? Colors.white.withValues(alpha: 0.2) : Colors.green,
                foregroundColor: Colors.white,
                child: Icon(c.callIsActive ? Icons.phone_in_talk_rounded : Icons.ring_volume_rounded),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.callIsActive
                          ? 'مکالمه فعال روی آیفون • ${_callDurationText(c.callStartedAtMs)}'
                          : 'تماس ورودی از خط اندروید',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: c.callIsActive ? Colors.white70 : cs.primary,
                      ),
                    ),
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: c.callIsActive ? Colors.white : null,
                      ),
                    ),
                    if (c.audioRelayMessage != null && c.callIsActive)
                      Text(
                        c.audioRelayMessage!,
                        style: const TextStyle(fontSize: 11, color: Colors.white70),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (!c.callIsActive) ...[
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.green.shade600),
                    onPressed: c.answerOnIphone,
                    icon: const Icon(Icons.phone_iphone_rounded, size: 18),
                    label: const Text('پاسخ روی آیفون'),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
                  onPressed: c.hangup,
                  icon: const Icon(Icons.call_end_rounded, size: 18),
                  label: Text(c.callIsActive ? 'پایان تماس' : 'رد تماس'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _callsTab(BuildContext context, ItellController c) {
    if (c.callLog.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.call_outlined, size: 52, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 10),
            const Text('هنوز تماسی از گوشی اندروید نیامده است.'),
          ],
        ),
      );
    }
    return ListView.separated(
      itemCount: c.callLog.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (ctx, i) {
        final e = c.callLog[i];
        final icon = e.kind == 'outgoing'
            ? Icons.call_made_rounded
            : e.kind == 'missed'
                ? Icons.call_missed_rounded
                : Icons.call_received_rounded;
        final color = e.kind == 'missed' ? Colors.red : Colors.green;
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.14),
            child: Icon(icon, color: color, size: 20),
          ),
          title: Text(e.name.isNotEmpty ? e.name : e.number, textDirection: TextDirection.rtl),
          subtitle: Text(e.number, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_time(e.timestamp), style: Theme.of(ctx).textTheme.labelSmall),
              IconButton(
                icon: const Icon(Icons.call_rounded, color: Colors.green),
                onPressed: () => c.dial(e.number),
              ),
            ],
          ),
          onTap: () => c.dial(e.number),
        );
      },
    );
  }

  Widget _dialerTab(BuildContext context, ItellController c) {
    final cs = Theme.of(context).colorScheme;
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
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Directionality(
            textDirection: TextDirection.ltr,
            child: TextField(
              controller: _dialCtrl,
              keyboardType: TextInputType.phone,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 26, letterSpacing: 3, fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                hintText: 'شماره',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (suggestions.isNotEmpty)
            ...suggestions.map(
              (s) => ListTile(
                dense: true,
                title: Text(s.displayTitle),
                subtitle: Text(s.number, textDirection: TextDirection.ltr),
                onTap: () => setState(() => _dialCtrl.text = s.number),
              ),
            ),
          const SizedBox(height: 12),
          Expanded(
            child: GridView.count(
              crossAxisCount: 3,
              childAspectRatio: 1.65,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              shrinkWrap: true,
              children: ['1', '2', '3', '4', '5', '6', '7', '8', '9', '*', '0', '#']
                  .map((k) => FilledButton.tonal(
                        onPressed: () {
                          setState(() => _dialCtrl.text += k);
                          // DTMF tones only make sense while a call is actually up.
                          if (c.callIsActive) c.sendDtmf(k);
                        },
                        child: Text(k, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                      ))
                  .toList(),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.green.shade600,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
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
                  icon: const Icon(Icons.call_rounded),
                  label: const Text('تماس از خط اندروید (مکالمه روی آیفون)'),
                ),
              ),
              IconButton(
                onPressed: () {
                  if (_dialCtrl.text.isNotEmpty) {
                    setState(() {
                      _dialCtrl.text = _dialCtrl.text.substring(0, _dialCtrl.text.length - 1);
                    });
                  }
                },
                icon: const Icon(Icons.backspace_outlined),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'تماس از خط اندروید گرفته می‌شود؛ صدا با کیفیت HD از هات‌اسپات/وای‌فای (و در صورت نبودن، از بلوتوث) به آیفون منتقل می‌شود.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _contactsTab(BuildContext context, ItellController c) {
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
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'جستجو در مخاطبین (${_fa("${c.contacts.length}")})...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onChanged: (v) => setState(() => _contactQuery = v.trim()),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                onPressed: () => c.requestSync(),
                icon: const Icon(Icons.sync_rounded),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Text(c.contacts.isEmpty
                      ? 'مخاطبی همگام نشده است.'
                      : 'مخاطبی پیدا نشد.'),
                )
              : ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (ctx, i) {
                    final ct = filtered[i];
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: Theme.of(ctx).colorScheme.primaryContainer,
                        child: Text(ct.displayTitle.isNotEmpty ? ct.displayTitle[0] : '?'),
                      ),
                      title: Text(ct.displayTitle, textDirection: TextDirection.rtl),
                      subtitle: Text(ct.number, textDirection: TextDirection.ltr),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.chat_bubble_outline_rounded, size: 20),
                            onPressed: () {
                              // Use the controller's thread so sent/received messages show up.
                              final t = c.threadFor(ct.number, ct.name);
                              Navigator.of(ctx).push(MaterialPageRoute(
                                builder: (_) => ChatScreen(controller: c, thread: t),
                              ));
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.call_rounded, color: Colors.green),
                            onPressed: () => c.dial(ct.number),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _messagesTab(BuildContext context, ItellController c) {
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
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: TextField(
            decoration: InputDecoration(
              hintText: 'جستجو در پیامک‌ها...',
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onChanged: (v) => setState(() => _smsQuery = v.trim()),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.chat_bubble_outline_rounded,
                          size: 52, color: Theme.of(context).colorScheme.outline),
                      const SizedBox(height: 10),
                      const Text('پیامکی همگام نشده است.'),
                    ],
                  ),
                )
              : ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (ctx, i) {
                    final t = filtered[i];
                    final last = t.messages.isNotEmpty ? t.messages.last : null;
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: Theme.of(ctx).colorScheme.primaryContainer,
                        child: Text(t.title.isNotEmpty ? t.title[0] : '?'),
                      ),
                      title: Text(t.title, textDirection: TextDirection.rtl),
                      subtitle: Text(
                        (last?['body'] ?? '').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Text(_time((last?['ts'] as num?)?.toInt() ?? 0),
                          style: Theme.of(ctx).textTheme.labelSmall),
                      onTap: () {
                        Navigator.of(ctx).push(MaterialPageRoute(
                          builder: (_) => ChatScreen(controller: c, thread: t),
                        ));
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _statusTab(BuildContext context, ItellController c) {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: (c.bleConnected ? Colors.green : cs.outline).withValues(alpha: 0.15),
                      child: Icon(Icons.smartphone_rounded,
                          color: c.bleConnected ? Colors.green : cs.onSurfaceVariant),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.device?.name ?? 'Android',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          Text(
                            c.bleConnected
                                ? 'اتصال BLE فعال'
                                : (c.bleDetail.isNotEmpty
                                    ? c.bleDetail
                                    : (c.bleScanning ? 'در حال جستجو…' : 'قطع')),
                            style: TextStyle(fontSize: 12, color: c.bleConnected ? Colors.green : cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text('سیم‌کارت تعریف‌شده روی اندروید', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: -1, label: Text('همه')),
                    ButtonSegment(value: 0, label: Text('سیم ۱')),
                    ButtonSegment(value: 1, label: Text('سیم ۲')),
                  ],
                  selected: {c.selectedSimSlot},
                  onSelectionChanged: c.bleConnected ? (v) => c.setSimSlot(v.first) : null,
                ),
                const SizedBox(height: 14),
                const Text('قدرت سیگنال بلوتوث'),
                const SizedBox(height: 6),
                Row(
                  children: List.generate(5, (i) => Expanded(
                    child: Container(
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: i < c.signal ? Colors.green : cs.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  )),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: c.rescan,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('اتصال مجدد'),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () => c.requestSync(),
                      icon: const Icon(Icons.sync_rounded, size: 18),
                      label: const Text('همگام‌سازی'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.usb_rounded, color: c.adbConnected ? Colors.green : cs.onSurfaceVariant),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'اشکال‌زدایی بی‌سیم (Wireless Debugging)',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  c.adbConnected
                      ? 'ADB متصل است${c.adbHost.isNotEmpty ? ' • ${c.adbHost}:${c.adbPort}' : ''}'
                      : 'با این حالت صدای مکالمه بدون روت از طریق ADB منتقل می‌شود و دسترسی‌های گیت‌وی خودکار تنظیم می‌شوند.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: c.adbConnected ? Colors.green : cs.onSurfaceVariant,
                  ),
                ),
                if (c.adbLog.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    c.adbLog,
                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    FilledButton.icon(
                      onPressed: () => _showAdbSheet(context, c),
                      icon: const Icon(Icons.link_rounded, size: 18),
                      label: Text(c.adbConnected ? 'مدیریت اتصال ADB' : 'جفت‌سازی / اتصال'),
                    ),
                    const SizedBox(width: 10),
                    if (c.adbConnected)
                      OutlinedButton.icon(
                        onPressed: c.adbBusy ? null : () => c.adbDisconnect(),
                        icon: const Icon(Icons.link_off_rounded, size: 18),
                        label: const Text('قطع'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('رویدادهای لینک (عیب‌یابی)', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (c.eventFeed.isEmpty)
                  const Text('—'),
                for (final line in c.eventFeed.take(12))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(line, style: const TextStyle(fontSize: 10, fontFamily: 'monospace')),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showAdbSheet(BuildContext context, ItellController c) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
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
        final cs = Theme.of(ctx).colorScheme;
        final busy = c.adbBusy;
        final msg = _msg ?? c.adbLog;
        return Padding(
          padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'اتصال با Wireless Debugging',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                const Text(
                  '۱) روی اندروید: تنظیمات ← گزینه‌های برنامه‌نویس ← «اشکال‌زدایی بی‌سیم» را روشن کنید.\n'
                  '۲) «جفت‌سازی دستگاه با کد جفت‌سازی» را بزنید؛ IP:پورت و کد ۶ رقمی نمایش داده می‌شود.\n'
                  '۳) همان IP:پورت و کد را اینجا وارد کنید و «جفت‌سازی و اتصال» را بزنید.\n'
                  '۴) پس از جفت‌سازی، برنامه پورت اتصال را خودش روی شبکه پیدا می‌کند؛ اگر پیدا نشد، IP:پورت صفحهٔ اصلی «اشکال‌زدایی بی‌سیم» را وارد و «اتصال خودکار/اتصال» را بزنید.',
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _hostCtrl,
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'IP:پورت (مثلاً 192.168.1.20:37421)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _codeCtrl,
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'کد ۶ رقمی جفت‌سازی',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                if (msg != null && msg.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(msg, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                  ),
                const SizedBox(height: 12),
                FilledButton.icon(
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
                  icon: busy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.lock_open_rounded, size: 18),
                  label: const Text('جفت‌سازی و اتصال'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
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
                  icon: const Icon(Icons.link_rounded, size: 18),
                  label: const Text('اتصال با IP:پورت وارد شده (پورت صفحهٔ اصلی)'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          setState(() => _msg = 'در حال جستجوی پورت اتصال روی شبکه…');
                          final conn = await c.adbConnect();
                          setState(() => _msg = conn['message']?.toString() ?? '');
                        },
                  icon: const Icon(Icons.wifi_find_rounded, size: 18),
                  label: const Text('اتصال خودکار (پیدا کردن پورت با mDNS)'),
                ),
                if (c.adbConnected) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () async {
                            await c.adbDisconnect();
                            setState(() => _msg = 'اتصال ADB قطع شد');
                          },
                    icon: const Icon(Icons.link_off_rounded, size: 18),
                    label: const Text('قطع اتصال ADB'),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
