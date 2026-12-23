import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_sing_box/flutter_sing_box.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final engine = FlutterSingBox();
  try { await engine.init(); } catch (error) { debugPrint('sing-box init: $error'); }
  runApp(LightXApp(engine: engine));
}

class LightXApp extends StatelessWidget {
  const LightXApp({required this.engine, super.key});
  final FlutterSingBox engine;

  @override
  Widget build(BuildContext context) {
    const blue = Color(0xFF35B6FF);
    return MaterialApp(
      title: 'LightX VPN',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF080D16),
        colorScheme: ColorScheme.fromSeed(seedColor: blue, brightness: Brightness.dark, surface: const Color(0xFF111A28)),
        appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF080D16), centerTitle: true),
        inputDecorationTheme: InputDecorationTheme(
          filled: true, fillColor: const Color(0xFF111A28),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFF26364B))),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFF26364B))),
        ),
      ),
      home: HomePage(engine: engine),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({required this.engine, super.key});
  final FlutterSingBox engine;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final _urlController = TextEditingController();
  final _profileService = ProfileService();
  Timer? _refreshTimer;
  StreamSubscription? _trafficSubscription;
  dynamic _profile;
  int? _profileId;
  int _upload = 0, _download = 0, _uploadRate = 0, _downloadRate = 0;
  bool _busy = false, _connected = false;
  String _message = 'لینک اشتراک خود را وارد کنید';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _trafficSubscription = widget.engine.connectedStatusStream.listen((status) {
      if (!mounted) return;
      setState(() {
        _uploadRate = _safeInt(() => status.uplink);
        _downloadRate = _safeInt(() => status.downlink);
        _upload = _safeInt(() => status.uplinkTotal);
        _download = _safeInt(() => status.downlinkTotal);
      });
    });
    _refreshTimer = Timer.periodic(const Duration(minutes: 15), (_) {
      if (_urlController.text.trim().isNotEmpty && !_busy) _importSubscription(silent: true);
    });
    _restore();
  }

  int _safeInt(int Function() read) { try { return read(); } catch (_) { return 0; } }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('subscription_url') ?? '';
    if (!mounted) return;
    _urlController.text = saved;
    if (saved.isNotEmpty) await _importSubscription(silent: true);
  }

  Future<void> _importSubscription({bool silent = false}) async {
    final raw = _urlController.text.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasAuthority || (uri.scheme != 'https' && uri.scheme != 'http')) {
      _notify('لطفاً یک لینک معتبر HTTP یا HTTPS وارد کنید.');
      return;
    }
    setState(() { _busy = true; if (!silent) _message = 'در حال دریافت و پردازش اشتراک...'; });
    try {
      final imported = await _profileService.importProfile(
        subscribeLink: uri, id: _profileId, userAgent: 'v2Box/10.1.5', autoUpdateInterval: 12,
      ).timeout(const Duration(seconds: 45));
      final dynamic profile = imported;
      _profile = profile;
      try { _profileId = profile.id as int?; } catch (_) {}
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('subscription_url', raw);
      if (!mounted) return;
      setState(() { _busy = false; _message = 'اشتراک با موفقیت دریافت شد.'; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _busy = false; _message = _friendlyError(error); });
    }
  }

  String _friendlyError(Object error) {
    final text = error.toString().toLowerCase();
    if (text.contains('socketexception') || text.contains('failed host lookup')) return 'ارتباط با سرور اشتراک برقرار نشد. اینترنت یا لینک را بررسی کنید.';
    if (text.contains('timeout')) return 'سرور اشتراک پاسخ نداد؛ دوباره تلاش کنید.';
    if (text.contains('certificate') || text.contains('handshake')) return 'خطای گواهی امنیتی HTTPS رخ داد.';
    return 'دریافت اشتراک ناموفق بود: $error';
  }

  Future<void> _connect() async {
    if (_busy) return;
    if (_profile == null) { await _importSubscription(); if (_profile == null) return; }
    setState(() { _busy = true; _message = 'در حال راه‌اندازی اتصال VPN...'; });
    try {
      await widget.engine.startVpn();
      if (!mounted) return;
      setState(() { _connected = true; _busy = false; _message = 'درخواست اتصال به sing-box ارسال شد.'; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _connected = false; _busy = false; _message = 'اتصال برقرار نشد: $error'; });
    }
  }

  Future<void> _disconnect() async {
    setState(() { _busy = true; _message = 'در حال قطع اتصال...'; });
    try {
      await widget.engine.stopVpn();
      if (!mounted) return;
      setState(() { _connected = false; _busy = false; _message = 'اتصال قطع شد.'; _uploadRate = 0; _downloadRate = 0; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _busy = false; _message = 'قطع اتصال ناموفق بود: $error'; });
    }
  }

  String _bytes(int value) {
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var amount = value.toDouble(), index = 0;
    while (amount >= 1024 && index < units.length - 1) { amount /= 1024; index++; }
    return '\${amount.toStringAsFixed(index == 0 ? 0 : 1)} \${units[index]}';
  }

  void _notify(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _urlController.text.trim().isNotEmpty && !_busy) _importSubscription(silent: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    _trafficSubscription?.cancel();
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('LightX VPN', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.4)),
      actions: [IconButton(tooltip: 'به‌روزرسانی اشتراک', onPressed: _busy ? null : () => _importSubscription(), icon: const Icon(Icons.refresh_rounded))],
    ),
    body: SafeArea(child: ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
      children: [
        _connectionCard(),
        const SizedBox(height: 18),
        TextField(
          controller: _urlController, keyboardType: TextInputType.url, textDirection: TextDirection.ltr,
          decoration: const InputDecoration(labelText: 'لینک اشتراک', hintText: 'https://...', prefixIcon: Icon(Icons.link_rounded)),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _busy ? null : () => _importSubscription(),
          icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.cloud_download_rounded),
          label: Text(_busy ? 'لطفاً صبر کنید...' : 'دریافت / به‌روزرسانی اشتراک'),
        ),
        const SizedBox(height: 16),
        _trafficCard(),
        const SizedBox(height: 16),
        Card(child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            const Icon(Icons.info_outline_rounded, color: Color(0xFF35B6FF)),
            const SizedBox(width: 10),
            Expanded(child: Text(_message, style: const TextStyle(color: Color(0xFFB7C7DA)))),
          ]),
        )),
      ],
    )),
  );

  Widget _connectionCard() => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF173A5B), Color(0xFF101A2A), Color(0xFF111A28)]),
      border: Border.all(color: const Color(0xFF245078)),
    ),
    child: Column(children: [
      Container(
        width: 78, height: 78,
        decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF35B6FF).withValues(alpha: 0.12), border: Border.all(color: const Color(0xFF35B6FF), width: 1.5)),
        child: Icon(_connected ? Icons.shield_rounded : Icons.shield_outlined, size: 40, color: const Color(0xFF35B6FF)),
      ),
      const SizedBox(height: 14),
      Text(_connected ? 'اتصال فعال' : 'اتصال امن LightX', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
      const SizedBox(height: 5),
      const Text('Powered by sing-box', style: TextStyle(color: Colors.white60)),
      const SizedBox(height: 18),
      SizedBox(width: double.infinity, child: FilledButton(
        style: FilledButton.styleFrom(backgroundColor: _connected ? const Color(0xFFB88A35) : const Color(0xFF168ED1), padding: const EdgeInsets.symmetric(vertical: 15)),
        onPressed: _busy ? null : (_connected ? _disconnect : _connect),
        child: Text(_busy ? 'در حال انجام...' : (_connected ? 'قطع اتصال' : 'اتصال VPN'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      )),
    ]),
  );

  Widget _trafficCard() => Card(child: Padding(
    padding: const EdgeInsets.all(16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('آمار ترافیک', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
      const SizedBox(height: 12),
      _statRow('سرعت دانلود', '\${_bytes(_downloadRate)}/s'),
      _statRow('سرعت آپلود', '\${_bytes(_uploadRate)}/s'),
      _statRow('دریافت‌شده', _bytes(_download)),
      _statRow('ارسال‌شده', _bytes(_upload)),
    ]),
  ));

  Widget _statRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      Expanded(child: Text(label, style: const TextStyle(color: Colors.white60))),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
    ]),
  );
}
