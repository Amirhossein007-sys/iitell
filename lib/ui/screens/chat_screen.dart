import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../services/itell_controller.dart';
import '../theme/glass.dart';

class ChatScreen extends StatefulWidget {
  final ItellController controller;
  final ItellThread thread;

  const ChatScreen({super.key, required this.controller, required this.thread});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _msgCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = GlassPalette.of(context);
    final t = widget.thread;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        title: Row(
          children: [
            Container(
              width: 40,
              height: 40,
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
                    color: p.accent.withValues(alpha: 0.35),
                    blurRadius: 12,
                    spreadRadius: -2,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Text(
                t.title.isNotEmpty ? t.title[0] : '?',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.text),
                  ),
                  Text(
                    t.address,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: 11, color: p.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: GlassIconButton(
              icon: Icons.call_rounded,
              size: 42,
              gradient: p.successGradient,
              tooltip: 'تماس با خط اندروید',
              onTap: () async {
                final ok = await widget.controller.dial(t.address, talkOnIphone: true);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(ok
                        ? 'شماره‌گیری از خط اندروید آغاز شد'
                        : (widget.controller.lastError ?? 'ارسال دستور تماس ناموفق بود')),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                _scrollDown();
                return t.messages.isEmpty
                    ? Center(
                        child: GlassPanel(
                          radius: 24,
                          blur: 16,
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                          child: Text(
                            'پیامی در این گفتگو نیست.',
                            style: TextStyle(fontSize: 13, color: p.muted),
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
                        itemCount: t.messages.length,
                        itemBuilder: (ctx, i) {
                          final m = t.messages[i];
                          final out = m['out'] == true;
                          final status = (m['status'] ?? '').toString();
                          return Align(
                            alignment: out ? Alignment.centerLeft : Alignment.centerRight,
                            child: Column(
                              crossAxisAlignment:
                                  out ? CrossAxisAlignment.start : CrossAxisAlignment.end,
                              children: [
                                _bubble(ctx, (m['body'] ?? '').toString(), out),
                                if (out)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8, right: 4),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          status == 'failed'
                                              ? Icons.error_outline_rounded
                                              : status == 'sent'
                                                  ? Icons.done_all_rounded
                                                  : Icons.schedule_rounded,
                                          size: 13,
                                          color: status == 'failed' ? p.red : p.muted,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          status == 'failed'
                                              ? 'ارسال نشد'
                                              : status == 'sent'
                                                  ? 'ارسال شد'
                                                  : 'در حال ارسال…',
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: status == 'failed' ? p.red : p.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      );
              },
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: GlassPanel(
              radius: 30,
              blur: 24,
              padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _msgCtrl,
                      minLines: 1,
                      maxLines: 4,
                      style: TextStyle(color: p.text, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'پیام از خط اندروید…',
                        hintStyle: TextStyle(color: p.muted, fontSize: 13.5),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GlassIconButton(
                    icon: Icons.send_rounded,
                    size: 44,
                    gradient: p.primaryGradient,
                    tooltip: 'ارسال',
                    onTap: _send,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(BuildContext context, String body, bool out) {
    final p = GlassPalette.of(context);
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(20),
      topRight: const Radius.circular(20),
      bottomLeft: Radius.circular(out ? 20 : 6),
      bottomRight: Radius.circular(out ? 6 : 20),
    );
    final maxWidth = MediaQuery.of(context).size.width * 0.78;
    if (out) {
      return Container(
        margin: const EdgeInsets.only(bottom: 2),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(maxWidth: maxWidth),
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: p.primaryGradient,
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.45), width: 1),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF2563EB).withValues(alpha: p.dark ? 0.35 : 0.28),
              blurRadius: 16,
              spreadRadius: -4,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white.withValues(alpha: 0.22), Colors.white.withValues(alpha: 0.0)],
            stops: const [0.0, 0.55],
          ),
        ),
        child: Text(
          body,
          style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.55),
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      constraints: BoxConstraints(maxWidth: maxWidth),
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(color: p.shadowSoft, blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [p.glassTop, p.glassBottom],
              ),
              border: Border.all(color: p.glassBorder, width: 1),
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white.withValues(alpha: p.dark ? 0.10 : 0.30),
                  Colors.white.withValues(alpha: 0.0),
                ],
                stops: const [0.0, 0.45],
              ),
            ),
            child: Text(
              body,
              style: TextStyle(color: p.text, fontSize: 13.5, height: 1.55),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _send() async {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;
    _msgCtrl.clear();
    final ok = await widget.controller.sendSms(widget.thread.address, text);
    _scrollDown();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.controller.lastError ?? 'ارسال پیامک ناموفق بود')),
      );
    }
  }
}
