import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../services/itell_controller.dart';
import '../theme/glass.dart';

class PairingScreen extends StatefulWidget {
  final ItellController controller;

  const PairingScreen({super.key, required this.controller});

  @override
  State<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends State<PairingScreen> {
  final _codeCtrl = TextEditingController();
  bool _busy = false;
  bool _showScanner = false;
  String? _error;

  Future<void> _pairFromText(String text) async {
    final dev = ItellDevice.tryParse(text);
    if (dev == null) {
      setState(() => _error = 'کد جفت‌سازی معتبر نیست؛ کد کامل را از برنامه اندروید کپی کنید.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await widget.controller.pairWith(dev);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = ok ? null : (widget.controller.lastError ?? 'جفت‌سازی ناموفق بود.');
      if (ok) _showScanner = false;
    });
  }

  Widget _step(BuildContext context, String number, String body) {
    final p = GlassPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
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
                  blurRadius: 10,
                  spreadRadius: -3,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Text(
              number,
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              body,
              style: TextStyle(fontSize: 12.5, height: 1.65, color: p.muted),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = GlassPalette.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 4),
              // Hero glass panel with glossy blue gradient
              GlassPanel(
                radius: 32,
                blur: 24,
                padding: const EdgeInsets.fromLTRB(22, 26, 22, 24),
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: p.primaryGradient,
                ),
                child: Column(
                  children: [
                    GlassIconBadge(
                      icon: Icons.link_rounded,
                      size: 76,
                      radius: 26,
                      gradient: [
                        Colors.white.withValues(alpha: 0.38),
                        Colors.white.withValues(alpha: 0.14),
                      ],
                      iconColor: Colors.white,
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'iTell iOS',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'گوشی اندرویدی که سیم‌کارت در آن است را با بلوتوث به این آیفون وصل کنید؛ '
                      'تماس‌ها و پیامک‌هایش همین‌جا می‌آیند.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.94),
                        fontSize: 13,
                        height: 1.7,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              GlassButton(
                label: _showScanner ? 'بستن دوربین' : 'اسکن QR کد روی اندروید',
                icon: _showScanner ? Icons.close_rounded : Icons.qr_code_scanner_rounded,
                height: 54,
                onPressed: _busy ? null : () => setState(() => _showScanner = !_showScanner),
              ),
              if (_showScanner) ...[
                const SizedBox(height: 14),
                GlassPanel(
                  radius: 28,
                  blur: 20,
                  padding: const EdgeInsets.all(8),
                  child: SizedBox(
                    height: 300,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: MobileScanner(
                        onDetect: (capture) {
                          for (final barcode in capture.barcodes) {
                            final raw = barcode.rawValue;
                            if (raw == null || raw.isEmpty || _busy) continue;
                            _pairFromText(raw);
                            break;
                          }
                        },
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(child: Divider(color: p.glassBorder, height: 1)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text('یا', style: TextStyle(color: p.muted, fontSize: 12.5)),
                  ),
                  Expanded(child: Divider(color: p.glassBorder, height: 1)),
                ],
              ),
              const SizedBox(height: 18),
              GlassPanel(
                radius: 26,
                blur: 18,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _codeCtrl,
                      maxLines: 2,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(color: p.text, fontSize: 13),
                      decoration: glassInput(
                        context: context,
                        label: 'کد جفت‌سازی را وارد یا بچسبانید',
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      ),
                    ),
                    const SizedBox(height: 12),
                    GlassButton(
                      label: 'اتصال با کد',
                      icon: Icons.key_rounded,
                      primary: false,
                      height: 48,
                      onPressed: _busy ? null : () => _pairFromText(_codeCtrl.text),
                    ),
                    if (_busy) ...[
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          minHeight: 4,
                          backgroundColor: p.field,
                          color: p.accent,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                GlassPanel(
                  radius: 22,
                  blur: 16,
                  tint: p.red,
                  tintStrength: 0.20,
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline_rounded, color: p.red, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _error!,
                          style: TextStyle(color: p.text, fontSize: 12.5, height: 1.6),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              GlassPanel(
                radius: 28,
                blur: 18,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const GlassIconBadge(
                          icon: Icons.smartphone_rounded,
                          size: 38,
                          radius: 13,
                          gradient: [Color(0xFFA5B4FC), Color(0xFF6366F1), Color(0xFF4338CA)],
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'مراحل روی گوشی اندروید:',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: p.text),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _step(
                      context,
                      '۱',
                      'برنامه iTell Gateway را روی گوشی سیم‌کارت‌دار باز کنید، دسترسی‌ها را تأیید و «شروع سرویس» را بزنید',
                    ),
                    _step(
                      context,
                      '۲',
                      'QR نمایش‌داده‌شده در همان صفحه را اسکن کنید (یا متن زیر آن را کپی کنید)',
                    ),
                    _step(
                      context,
                      '۳',
                      'بلوتوث هر دو گوشی روشن باشد (برای صدای HD، وای‌فای/هات‌اسپات مشترک لازم است)',
                    ),
                    _step(
                      context,
                      '۴',
                      'برای صدای مکالمه، گوشی اندروید باید روت باشد یا رام اجازه ضبط VOICE_DOWNLINK بدهد',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
