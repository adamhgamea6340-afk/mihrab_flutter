
import 'dart:async';
import 'package:adhan_dart/adhan_dart.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart' as intl;
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

const Color bg = Color(0xFF0D191D);
const Color panel = Color(0xFF17272B);
const Color gold = Color(0xFFD7B56D);
const Color muted = Color(0xFF9AAEAC);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar');
  runApp(const MihrabApp());
}

class MihrabApp extends StatelessWidget {
  const MihrabApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'مِحراب',
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          scaffoldBackgroundColor: bg,
          colorScheme: ColorScheme.fromSeed(
            seedColor: gold,
            brightness: Brightness.dark,
          ),
          fontFamily: 'sans-serif',
        ),
        home: const HomePage(),
      );
}

class PrayerItem {
  final String name;
  final DateTime time;
  const PrayerItem(this.name, this.time);
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  double? lat, lon;
  String locationLabel = 'اضغط لتحديد موقعك';
  String status = 'يتم استخدام موقعك لحساب مواقيت الصلاة بدقة';
  bool loading = false;
  bool hanafi = false;
  String method = 'الخليج';
  List<PrayerItem> prayers = [];
  DateTime now = DateTime.now();
  Timer? ticker;

  @override
  void initState() {
    super.initState();

    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => now = DateTime.now());
    });

    _restore();
  }

  @override
  void dispose() {
    ticker?.cancel();
    super.dispose();
  }

  Future<void> _restore() async {
    final p = await SharedPreferences.getInstance();
    final a = p.getDouble('lat');
    final b = p.getDouble('lon');

    method = p.getString('method') ?? method;
    hanafi = p.getBool('hanafi') ?? hanafi;

    if (a != null && b != null) {
      lat = a;
      lon = b;
      _calculate();

      if (mounted) {
        setState(() => locationLabel = 'موقع محفوظ');
      }
    } else {
      await _getLocation();
    }
  }

  Future<void> _getLocation() async {
    if (loading) return;

    setState(() {
      loading = true;
      status = 'جارٍ تحديد موقعك…';
    });

    try {
      final enabled = await Geolocator.isLocationServiceEnabled();

      if (!enabled) {
        if (mounted) {
          setState(() => status = 'فعّل خدمة الموقع GPS ثم حاول مرة أخرى');
        }
        await Geolocator.openLocationSettings();
        return;
      }

      var permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          setState(() =>
              status = 'إذن الموقع غير متاح. افتح إعدادات التطبيق واسمح بالموقع.');
        }

        if (permission == LocationPermission.deniedForever) {
          await Geolocator.openAppSettings();
        }
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 25),
        ),
      );

      lat = pos.latitude;
      lon = pos.longitude;

      final p = await SharedPreferences.getInstance();
      await p.setDouble('lat', lat!);
      await p.setDouble('lon', lon!);

      _calculate();

      if (mounted) {
        setState(() {
          locationLabel =
              '${lat!.toStringAsFixed(3)}, ${lon!.toStringAsFixed(3)}';
          status = 'تم تحديد موقعك بنجاح';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() =>
            status = 'تعذر تحديد موقعك. تأكد من تشغيل GPS والإنترنت ثم أعد المحاولة.');
      }
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  CalculationParameters _parameters() {
    CalculationParameters p;

    switch (method) {
      case 'المصري':
        p = CalculationMethodParameters.egyptian();
        break;
      case 'أم القرى':
        p = CalculationMethodParameters.ummAlQura();
        break;
      case 'كراتشي':
        p = CalculationMethodParameters.karachi();
        break;
      case 'رابطة العالم الإسلامي':
        p = CalculationMethodParameters.muslimWorldLeague();
        break;
      default:
        p = CalculationMethodParameters.gulfRegion();
    }

    p.madhab = hanafi ? Madhab.hanafi : Madhab.shafi;
    return p;
  }

  void _calculate() {
    if (lat == null || lon == null) return;

    final coords = Coordinates(lat!, lon!);

    final calc = PrayerTimes(
      coordinates: coords,
      date: DateTime.now(),
      calculationParameters: _parameters(),
    );

    prayers = [
      PrayerItem('الفجر', calc.fajr.toLocal()),
      PrayerItem('الشروق', calc.sunrise.toLocal()),
      PrayerItem('الظهر', calc.dhuhr.toLocal()),
      PrayerItem('العصر', calc.asr.toLocal()),
      PrayerItem('المغرب', calc.maghrib.toLocal()),
      PrayerItem('العشاء', calc.isha.toLocal()),
    ];

    if (mounted) setState(() {});
  }

  PrayerItem? get nextPrayer {
    for (final p in prayers.where((e) => e.name != 'الشروق')) {
      if (p.time.isAfter(now)) return p;
    }

    if (prayers.isNotEmpty) {
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      final coords = Coordinates(lat!, lon!);

      final c = PrayerTimes(
        coordinates: coords,
        date: tomorrow,
        calculationParameters: _parameters(),
      );

      return PrayerItem('الفجر', c.fajr.toLocal());
    }

    return null;
  }

  String _fmt(DateTime d) =>
      intl.DateFormat('hh:mm', 'en').format(d);

  String _remaining(DateTime d) {
    var diff = d.difference(now);

    if (diff.isNegative) diff = Duration.zero;

    final h = diff.inHours.toString().padLeft(2, '0');
    final m = (diff.inMinutes % 60).toString().padLeft(2, '0');
    final s = (diff.inSeconds % 60).toString().padLeft(2, '0');

    return '$h:$m:$s';
  }

  Future<void> _settings() async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'الإعدادات',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: gold,
                ),
              ),
              const SizedBox(height: 22),
              const Text(
                'طريقة حساب مواقيت الصلاة',
                textAlign: TextAlign.right,
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: method,
                dropdownColor: panel,
                items: [
                  'الخليج',
                  'المصري',
                  'أم القرى',
                  'كراتشي',
                  'رابطة العالم الإسلامي'
                ]
                    .map((e) => DropdownMenuItem(
                          value: e,
                          child: Text(e),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setSheet(() => method = v);
                },
              ),
              SwitchListTile(
                title: const Text('العصر على المذهب الحنفي'),
                value: hanafi,
                activeThumbColor: gold,
                onChanged: (v) => setSheet(() => hanafi = v),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () async {
                  final p = await SharedPreferences.getInstance();
                  await p.setString('method', method);
                  await p.setBool('hanafi', hanafi);

                  _calculate();

                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('حفظ الإعدادات'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final next = nextPrayer;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: bg,
          title: const Text(
            'مِحراب',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: gold,
              letterSpacing: 1,
            ),
          ),
          centerTitle: true,
          actions: [
            IconButton(
              onPressed: _settings,
              icon: const Icon(Icons.tune_rounded, color: gold),
            ),
          ],
        ),
        body: SafeArea(
          child: RefreshIndicator(
            color: gold,
            onRefresh: _getLocation,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 25,
                    horizontal: 18,
                  ),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFF20383A),
                        Color(0xFF142529),
                      ],
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                    ),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: gold.withValues(alpha: .25),
                    ),
                  ),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.mosque_rounded,
                        size: 54,
                        color: gold,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        intl.DateFormat(
                          'EEEE، d MMMM yyyy',
                          'ar',
                        ).format(now),
                        style: const TextStyle(
                          color: muted,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        next?.name ?? 'مواقيت الصلاة',
                        style: const TextStyle(
                          fontSize: 20,
                          color: gold,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        next == null ? '--:--' : _fmt(next.time),
                        style: const TextStyle(
                          fontSize: 43,
                          fontWeight: FontWeight.w300,
                          letterSpacing: 2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'الوقت المتبقي للصلاة القادمة',
                        style: TextStyle(
                          color: muted,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        next == null
                            ? 'حدّد موقعك لعرض المواقيت'
                            : _remaining(next.time),
                        style: const TextStyle(
                          fontSize: 23,
                          color: gold,
                          fontFeatures: [
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'مواقيت اليوم',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      intl.DateFormat('d/M/yyyy').format(now),
                      style: const TextStyle(color: muted),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (prayers.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: panel,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'حدّد موقعك لعرض مواقيت الصلاة بدقة.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted),
                    ),
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: prayers.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 2.25,
                    ),
                    itemBuilder: (ctx, i) {
                      final item = prayers[i];
                      final active = next?.name == item.name;

                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xFF34443C)
                              : panel,
                          borderRadius: BorderRadius.circular(17),
                          border: Border.all(
                            color: active
                                ? gold.withValues(alpha: .7)
                                : Colors.white10,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.access_time_rounded,
                              size: 18,
                              color: active ? gold : muted,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                mainAxisAlignment:
                                    MainAxisAlignment.center,
                                children: [
                                  Text(
                                    item.name,
                                    style: TextStyle(
                                      color: active ? gold : Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    _fmt(item.time),
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                const SizedBox(height: 20),
                InkWell(
                  onTap: _getLocation,
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: panel,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.my_location_rounded,
                          color: gold,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'الموقع الجغرافي',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                locationLabel,
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                status,
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (loading)
                          const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          )
                        else
                          const Icon(
                            Icons.refresh_rounded,
                            color: gold,
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                const Center(
                  child: Text(
                    'مِحراب • رفيقك للصلاة',
                    style: TextStyle(
                      color: muted,
                      fontSize: 12,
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
}
