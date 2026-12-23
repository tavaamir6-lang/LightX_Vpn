import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_sing_box/flutter_sing_box.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'features/subscription/subscription_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final engine = FlutterSingBox();
  try {
    await engine.init();
  } catch (error) {
    debugPrint('sing-box initialization failed: $error');
  }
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
        colorScheme: ColorScheme.fromSeed(
          seedColor: blue,
          brightness: Brightness.dark,
          surface: const Color(0xFF111A28),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF080D16),
          centerTitle: true,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF111A28),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xFF26364B)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xFF26364B)),
          ),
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
  final _repository = SubscriptionRepository();
  final _restoringGroups = <String>{};

  Timer? _refreshTimer;
  StreamSubscription<ClientStatus>? _trafficSubscription;
  StreamSubscription<List<ClientGroup>>? _groupsSubscription;
  StreamSubscription<ProxyState>? _proxySubscription;

  SubscriptionSnapshot? _snapshot;
  List<ClientGroup> _groups = [];
  Map<String, String> _manualSelections = {};

  int _upload = 0;
  int _download = 0;
  int _uploadRate = 0;
  int _downloadRate = 0;
  bool _busy = false;
  bool _testing = false;
  bool _connected = false;
  String _message = 'لینک اشتراک خود را وارد کنید';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _trafficSubscription = widget.engine.connectedStatusStream.listen((status) {
      if (!mounted) return;
      setState(() {
        _uploadRate = status.uplink;
        _downloadRate = status.downlink;
        _upload = status.uplinkTotal;
        _download = status.downlinkTotal;
      });
    }, onError: (Object error) {
      if (mounted) setState(() => _message = 'دریافت آمار ترافیک با خطا روبه‌رو شد: $error');
    });

    _groupsSubscription = widget.engine.groupStream.listen(_onGroups, onError: (Object error) {
      if (mounted) setState(() => _message = 'دریافت فهرست سرورها ناموفق بود: $error');
    });

    _proxySubscription = widget.engine.proxyStateStream.listen(_onProxyState);

    _refreshTimer = Timer.periodic(const Duration(minutes: 15), (_) {
      if (_urlController.text.trim().isNotEmpty && !_busy) {
        _importSubscription(silent: true);
      }
    });

    _restore();
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString(SubscriptionRepository.savedUrlKey) ?? '';
    final savedSnapshot = prefs.getString(SubscriptionRepository.snapshotKey);
    final savedSelections = prefs.getString('manual_selections');

    if (!mounted) return;
    _urlController.text = savedUrl;

    if (savedSnapshot != null) {
      try {
        _snapshot = SubscriptionSnapshot.fromJson(
          jsonDecode(savedSnapshot) as Map<String, dynamic>,
        );
      } catch (_) {
        _snapshot = null;
      }
    }

    if (savedSelections != null) {
      try {
        final decoded = jsonDecode(savedSelections) as Map<String, dynamic>;
        _manualSelections = decoded.map((key, value) => MapEntry(key, value.toString()));
      } catch (_) {
        _manualSelections = {};
      }
    }

    if (mounted) {
      setState(() {});
      _restoreManualSelections(_groups);
    }
    if (savedUrl.isNotEmpty) await _importSubscription(silent: true);
  }

  void _onGroups(List<ClientGroup> groups) {
    if (!mounted) return;
    setState(() => _groups = groups);
    _restoreManualSelections(groups);
  }

  Future<void> _restoreManualSelections(List<ClientGroup> groups) async {
    for (final group in groups) {
      if (!group.selectable || _restoringGroups.contains(group.tag)) continue;
      final saved = _manualSelections[group.tag];
      if (saved == null || saved == group.selected) continue;
      final exists = group.items?.any((item) => item.tag == saved) ?? false;
      if (!exists) continue;

      _restoringGroups.add(group.tag);
      try {
        await widget.engine.selectOutbound(groupTag: group.tag, outboundTag: saved);
      } catch (error) {
        debugPrint('Could not restore selected server for ${group.tag}: $error');
      } finally {
        _restoringGroups.remove(group.tag);
      }
    }
  }

  void _onProxyState(ProxyState state) {
    if (!mounted) return;
    switch (state) {
      case ProxyStopped(:final errMessage):
        setState(() {
          _connected = false;
          _busy = false;
          _message = errMessage == null || errMessage.isEmpty
              ? 'اتصال VPN متوقف شد.'
              : 'هسته VPN متوقف شد: $errMessage';
        });
      case ProxyStarting():
        setState(() {
          _busy = true;
          _message = 'در حال راه‌اندازی هسته VPN...';
        });
      case ProxyStarted():
        setState(() {
          _connected = true;
          _busy = false;
          _message = 'اتصال VPN برقرار شد.';
        });
      case ProxyStopping():
        setState(() {
          _busy = true;
          _message = 'در حال قطع اتصال VPN...';
        });
    }
  }

  Future<void> _importSubscription({bool silent = false}) async {
    final raw = _urlController.text.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasAuthority || (uri.scheme != 'https' && uri.scheme != 'http')) {
      _notify('لطفاً یک لینک معتبر HTTP یا HTTPS وارد کنید.');
      return;
    }

    setState(() {
      _busy = true;
      if (!silent) _message = 'در حال دریافت و اعتبارسنجی اشتراک...';
    });

    try {
      final imported = await _repository.importSubscription(uri);
      if (!mounted) return;
      setState(() {
        _snapshot = imported;
        _busy = false;
        _message = imported.skippedOutbounds.isEmpty
            ? 'اشتراک دریافت و اعتبارسنجی شد؛ ${imported.nodeCount} سرور شناسایی شد.'
            : '${imported.nodeCount} سرور قابل استفاده شناسایی شد و ${imported.skippedOutbounds.length} مورد نامعتبر کنار گذاشته شد.';
      });

      if (_connected) {
        try {
          await widget.engine.serviceReload();
        } catch (error) {
          if (mounted) {
            setState(() => _message = 'اشتراک ذخیره شد، اما بارگذاری مجدد هسته ناموفق بود: $error');
          }
        }
      }
    } on SubscriptionDownloadException catch (error) {
      if (mounted) setState(() { _busy = false; _message = error.message; });
    } on SubscriptionParseException catch (error) {
      if (mounted) setState(() { _busy = false; _message = error.message; });
    } catch (error) {
      if (mounted) setState(() { _busy = false; _message = 'خطای پیش‌بینی‌نشده در اشتراک: $error'; });
    }
  }

  Future<void> _connect() async {
    if (_busy) return;
    final requestedUrl = _urlController.text.trim();
    if (_snapshot == null || _snapshot!.url != requestedUrl) {
      await _importSubscription();
      if (_snapshot == null || _snapshot!.url != requestedUrl) return;
    }

    setState(() { _busy = true; _message = 'درخواست اتصال به سرویس VPN ارسال شد...'; });
    try {
      await widget.engine.startVpn();
      // وضعیت نهایی اتصال از proxyStateStream دریافت می‌شود.
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _connected = false;
        _busy = false;
        _message = 'شروع سرویس VPN ناموفق بود: $error';
      });
    }
  }

  Future<void> _disconnect() async {
    if (_busy) return;
    setState(() { _busy = true; _message = 'درخواست قطع اتصال ارسال شد...'; });
    try {
      await widget.engine.stopVpn();
    } catch (error) {
      if (!mounted) return;
      setState(() { _busy = false; _message = 'قطع اتصال ناموفق بود: $error'; });
    }
  }

  Future<void> _selectServer(ClientGroup group, ClientGroupItem item) async {
    if (!group.selectable || _busy) return;
    try {
      await widget.engine.selectOutbound(groupTag: group.tag, outboundTag: item.tag);
      _manualSelections[group.tag] = item.tag;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('manual_selections', jsonEncode(_manualSelections));
      if (mounted) setState(() => _message = 'سرور «${item.tag}» انتخاب شد.');
    } catch (error) {
      if (mounted) setState(() => _message = 'انتخاب سرور انجام نشد: $error');
    }
  }

  Future<void> _testAllServers() async {
    if (_testing || _groups.isEmpty) return;
    final groups = _groups.where((group) => group.items?.isNotEmpty == true).toList();
    if (groups.isEmpty) {
      _notify('بعد از دریافت اشتراک و راه‌اندازی هسته، فهرست سرورها نمایش داده می‌شود.');
      return;
    }

    setState(() { _testing = true; _message = 'تست پینگ سرورها شروع شد...'; });
    var completed = 0;
    try {
      // تست‌ها عمداً ترتیبی اجرا می‌شوند تا تعداد زیاد سرورها گوشی را درگیر نکند.
      for (final group in groups) {
        await widget.engine.urlTest(groupTag: group.tag);
        completed++;
        if (!mounted) return;
        setState(() => _message = 'تست گروه‌ها: $completed از ${groups.length}');
      }
      if (mounted) setState(() => _message = 'تست پینگ گروه‌های سرور به پایان رسید.');
    } catch (error) {
      if (mounted) setState(() => _message = 'تست پینگ کامل نشد: $error');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  String _bytes(int value) {
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var amount = value.toDouble();
    var index = 0;
    while (amount >= 1024 && index < units.length - 1) {
      amount /= 1024;
      index++;
    }
    return '${amount.toStringAsFixed(index == 0 ? 0 : 1)} ${units[index]}';
  }

  String _expiryLabel(DateTime? date) {
    if (date == null) return 'نامشخص';
    return DateFormat('yyyy/MM/dd').format(date.toLocal());
  }

  void _notify(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _urlController.text.trim().isNotEmpty &&
        !_busy) {
      _importSubscription(silent: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    _trafficSubscription?.cancel();
    _groupsSubscription?.cancel();
    _proxySubscription?.cancel();
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        'LightX VPN',
        style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.4),
      ),
      actions: [
        IconButton(
          tooltip: 'به‌روزرسانی اشتراک',
          onPressed: _busy ? null : () => _importSubscription(),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          _connectionCard(),
          const SizedBox(height: 18),
          TextField(
            controller: _urlController,
            keyboardType: TextInputType.url,
            textDirection: ui.TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'لینک اشتراک',
              hintText: 'https://...',
              prefixIcon: Icon(Icons.link_rounded),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _busy ? null : () => _importSubscription(),
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.cloud_download_rounded),
            label: Text(_busy ? 'لطفاً صبر کنید...' : 'دریافت / به‌روزرسانی اشتراک'),
          ),
          const SizedBox(height: 16),
          _subscriptionCard(),
          const SizedBox(height: 16),
          _trafficCard(),
          const SizedBox(height: 16),
          _serverSection(),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, color: Color(0xFF35B6FF)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_message, style: const TextStyle(color: Color(0xFFB7C7DA)))),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _connectionCard() => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF173A5B), Color(0xFF101A2A), Color(0xFF111A28)],
      ),
      border: Border.all(color: const Color(0xFF245078)),
    ),
    child: Column(
      children: [
        Container(
          width: 78,
          height: 78,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF35B6FF).withValues(alpha: 0.12),
            border: Border.all(color: const Color(0xFF35B6FF), width: 1.5),
          ),
          child: Icon(
            _connected ? Icons.shield_rounded : Icons.shield_outlined,
            size: 40,
            color: const Color(0xFF35B6FF),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          _connected ? 'اتصال فعال' : 'اتصال امن LightX',
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 5),
        const Text('Powered by sing-box', style: TextStyle(color: Colors.white60)),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _connected ? const Color(0xFFB88A35) : const Color(0xFF168ED1),
              padding: const EdgeInsets.symmetric(vertical: 15),
            ),
            onPressed: _busy ? null : (_connected ? _disconnect : _connect),
            child: Text(
              _busy ? 'لطفاً صبر کنید...' : (_connected ? 'قطع اتصال' : 'اتصال VPN'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _subscriptionCard() {
    final snapshot = _snapshot;
    if (snapshot == null) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('اطلاعات حجم و انقضا بعد از دریافت اشتراک نمایش داده می‌شود.'),
        ),
      );
    }

    final total = snapshot.userInfo?.total;
    final remaining = snapshot.remainingBytes;
    final used = snapshot.usedBytes;
    final progress = total == null || total <= 0 ? 0.0 : (used / total).clamp(0.0, 1.0);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(snapshot.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            _statRow('سرورهای قابل استفاده', '${snapshot.nodeCount}'),
            _statRow('مصرف‌شده', _bytes(used)),
            _statRow('حجم کل', snapshot.isUnlimited ? 'نامحدود' : (total == null ? 'نامشخص' : _bytes(total))),
            _statRow('باقی‌مانده', snapshot.isUnlimited ? 'نامحدود' : (remaining == null ? 'نامشخص' : _bytes(remaining))),
            _statRow('تاریخ انقضا', _expiryLabel(snapshot.expiresAt)),
            _statRow('وضعیت اشتراک', snapshot.accountStatus ?? 'نامشخص'),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: snapshot.isUnlimited || total == null || total <= 0 ? null : progress,
                minHeight: 8,
                backgroundColor: const Color(0xFF26364B),
              ),
            ),
            if (snapshot.skippedOutbounds.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                '${snapshot.skippedOutbounds.length} کانفیگ نامعتبر یا ناسازگار شناسایی شد.',
                style: const TextStyle(color: Color(0xFFFFC56D)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _trafficCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('آمار ترافیک زنده', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
          const SizedBox(height: 12),
          _statRow('سرعت دانلود', '${_bytes(_downloadRate)}/s'),
          _statRow('سرعت آپلود', '${_bytes(_uploadRate)}/s'),
          _statRow('دریافت‌شده در نشست', _bytes(_download)),
          _statRow('ارسال‌شده در نشست', _bytes(_upload)),
        ],
      ),
    ),
  );

  Widget _serverSection() {
    final groups = _groups.where((group) => group.items?.isNotEmpty == true).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('سرورها و انتخاب مسیر', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                ),
                TextButton.icon(
                  onPressed: _testing || _busy ? null : _testAllServers,
                  icon: _testing
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.speed_rounded),
                  label: const Text('تست پینگ'),
                ),
              ],
            ),
            if (groups.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('پس از اتصال موفق، گروه‌ها و سرورهای اشتراک اینجا نمایش داده می‌شوند.'),
              )
            else
              ...groups.map(_groupCard),
          ],
        ),
      ),
    );
  }

  Widget _groupCard(ClientGroup group) {
    final items = group.items ?? const <ClientGroupItem>[];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(group.tag, style: const TextStyle(fontWeight: FontWeight.w700))),
              if (group.type.toLowerCase() == 'urltest')
                const Text('انتخاب خودکار', style: TextStyle(color: Color(0xFF35B6FF), fontSize: 12)),
              if (group.selected.isNotEmpty)
                Text(group.selected, style: const TextStyle(color: Colors.white60, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 6),
          ...items.map((item) {
            final selected = item.tag == group.selected;
            final delay = item.urlTestDelay > 0 ? '${item.urlTestDelay} ms' : 'بدون تست';
            return ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                color: selected ? const Color(0xFF35B6FF) : Colors.white54,
              ),
              title: Text(item.tag, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(delay),
              trailing: selected ? const Icon(Icons.check_circle, color: Color(0xFF35B6FF), size: 18) : null,
              onTap: group.selectable ? () => _selectServer(group, item) : null,
            );
          }),
        ],
      ),
    );
  }

  Widget _statRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(color: Colors.white60))),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );
}
