import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const native = MethodChannel('com.parking.parking/device');
const blue = Color(0xFF3557A0);

class ParkingRecord {
  const ParkingRecord({required this.floor, required this.zone, required this.note,
    required this.time, this.lat, this.lng, this.accuracy, this.pressure, this.photo});
  final String floor, zone, note;
  final DateTime time;
  final double? lat, lng, accuracy, pressure;
  final String? photo;
  Map<String, dynamic> toJson() => {'floor': floor, 'zone': zone, 'note': note,
    'time': time.toIso8601String(), 'lat': lat, 'lng': lng,
    'accuracy': accuracy, 'pressure': pressure, 'photo': photo};
  factory ParkingRecord.fromJson(Map<String, dynamic> j) => ParkingRecord(
    floor: j['floor'] as String, zone: j['zone'] as String,
    note: j['note'] as String, time: DateTime.parse(j['time'] as String),
    lat: (j['lat'] as num?)?.toDouble(), lng: (j['lng'] as num?)?.toDouble(),
    accuracy: (j['accuracy'] as num?)?.toDouble(),
    pressure: (j['pressure'] as num?)?.toDouble(), photo: j['photo'] as String?);
}

abstract class RecordStorage {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> remove();
}
class LocalRecordStorage implements RecordStorage {
  final prefs = SharedPreferencesAsync();
  @override Future<String?> read() => prefs.getString('parking_record');
  @override Future<void> write(String value) => prefs.setString('parking_record', value);
  @override Future<void> remove() => prefs.remove('parking_record');
}
class ParkingStore extends ChangeNotifier {
  ParkingStore(this.prefs);
  final RecordStorage prefs;
  ParkingRecord? record;
  bool busy = false;
  String? error;
  Future<void> load() async {
    try {
      final raw = await prefs.read();
      if (raw != null) record = ParkingRecord.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) { error = '저장된 기록을 읽지 못했습니다. 앱을 다시 열어 주세요.'; }
    notifyListeners();
  }
  Future<void> save(ParkingRecord value) async {
    busy = true; notifyListeners();
    try {
      await prefs.write(jsonEncode(value.toJson()));
      final oldPhoto = record?.photo;
      record = value; error = null;
      try { await native.invokeMethod<void>('cancelNotification'); } catch (_) {}
      if (oldPhoto != null && oldPhoto != value.photo) {
        try { await File(oldPhoto).delete(); } catch (_) {}
      }
    } finally { busy = false; notifyListeners(); }
  }
  Future<void> clear() async {
    await prefs.remove();
    final old = record?.photo;
    record = null; notifyListeners();
    if (old != null) { try { await File(old).delete(); } catch (_) {} }
    try { await native.invokeMethod<void>('cancelNotification'); } catch (_) {}
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = ParkingStore(LocalRecordStorage());
  await store.load();
  runApp(ParkingApp(store: store));
}
class ParkingApp extends StatelessWidget {
  const ParkingApp({super.key, required this.store});
  final ParkingStore store;
  @override Widget build(BuildContext context) => MaterialApp(
    title: 'parking', debugShowCheckedModeBanner: false,
    theme: ThemeData(useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: blue),
      scaffoldBackgroundColor: const Color(0xFFF4F6FB),
      inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16))),
    ), home: ParkingHome(store: store));
}
class ParkingHome extends StatefulWidget {
  const ParkingHome({super.key, required this.store});
  final ParkingStore store;
  @override State<ParkingHome> createState() => _ParkingHomeState();
}
class _ParkingHomeState extends State<ParkingHome> {
  final floor = TextEditingController(), zone = TextEditingController(), note = TextEditingController();
  final form = GlobalKey<FormState>();
  Position? position;
  double? pressure;
  String? photo;
  bool locating = false, measuring = false, taking = false;
  bool get working => locating || measuring || taking || widget.store.busy;
  @override void initState() {
    super.initState();
    final r = widget.store.record;
    floor.text = r?.floor ?? ''; zone.text = r?.zone ?? '';
    // Start a fresh draft: never silently reuse yesterday's GPS or photo.
    if (Platform.isAndroid) recoverPhoto();
  }
  void message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
  Future<void> recoverPhoto() async {
    try {
      final lost = await ImagePicker().retrieveLostData();
      if (lost.files?.isNotEmpty == true) {
        final saved = await persistPhoto(lost.files!.first);
        if (mounted) { setState(() => photo = saved); message('촬영한 사진을 복구했습니다. 주차 저장을 눌러 주세요.'); }
      }
    } catch (_) { message('중단된 사진을 복구하지 못했습니다. 다시 촬영해 주세요.'); }
  }
  Future<String> persistPhoto(XFile file) async {
    final dir = await getApplicationDocumentsDirectory();
    final target = '${dir.path}/parking_${DateTime.now().microsecondsSinceEpoch}.jpg';
    await file.saveTo(target);
    return target;
  }
  Future<void> gps() async {
    setState(() { locating = true; position = null; });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        message('휴대폰 위치 서비스를 켜 주세요. 층·구역만으로도 저장할 수 있습니다.'); return;
      }
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
        message('위치 권한이 없습니다. 휴대폰 설정에서 허용하거나 층·구역만 저장해 주세요.'); return;
      }
      final value = await Geolocator.getCurrentPosition(locationSettings:
        const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)));
      if (mounted) setState(() => position = value);
    } catch (_) { message('GPS를 받지 못했습니다. 실내·지하에서는 수신이 어려울 수 있습니다.'); }
    finally { if (mounted) setState(() => locating = false); }
  }
  Future<void> barometer() async {
    setState(() { measuring = true; pressure = null; });
    try {
      final p = await native.invokeMethod<double>('pressure');
      if (mounted) setState(() => pressure = p);
      if (p == null) message('기압계가 없거나 측정할 수 없습니다. 층은 직접 입력해 주세요.');
    } catch (_) { message('기압을 측정할 수 없습니다. 센서 및 권한을 확인해 주세요.'); }
    finally { if (mounted) setState(() => measuring = false); }
  }
  Future<void> camera() async {
    setState(() => taking = true);
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 80, maxWidth: 1600);
      if (x != null) {
        final saved = await persistPhoto(x);
        final old = photo;
        if (mounted) setState(() => photo = saved);
        if (old != null && old != widget.store.record?.photo) {
          try { await File(old).delete(); } catch (_) {}
        }
      }
    } catch (_) { message('카메라를 열 수 없습니다. 카메라 권한을 확인해 주세요.'); }
    finally { if (mounted) setState(() => taking = false); }
  }
  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    final r = ParkingRecord(floor: floor.text.trim(), zone: zone.text.trim(), note: note.text.trim(),
      time: DateTime.now(), lat: position?.latitude, lng: position?.longitude,
      accuracy: position?.accuracy, pressure: pressure, photo: photo);
    try {
      await widget.store.save(r);
      if (mounted) setState(() { position = null; pressure = null; photo = null; note.clear(); });
      message('주차 위치를 저장했습니다.');
    } catch (_) { message('저장하지 못했습니다. 다시 시도해 주세요.'); }
  }
  Future<void> notify(ParkingRecord r) async {
    try {
      final ok = await native.invokeMethod<bool>('notify', {'text': '${r.floor} · ${r.zone}'});
      message(ok == true ? '주차 위치 알림을 표시했습니다.' : '알림 권한이 꺼져 있습니다. 휴대폰 설정에서 허용해 주세요.');
    } catch (_) { message('알림을 표시하지 못했습니다.'); }
  }
  Future<void> map(ParkingRecord r) async {
    if (r.lat == null || r.lng == null) return;
    final uri = Uri.https('www.google.com', '/maps/search/', {'api':'1', 'query':'${r.lat},${r.lng}'});
    try { if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) message('지도를 열 수 없습니다.'); }
    catch (_) { message('지도 앱이나 브라우저를 확인해 주세요.'); }
  }
  Future<void> clear() async {
    final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('주차 기록을 지울까요?'), content: const Text('저장된 위치와 사진이 삭제됩니다.'),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소')),
        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('삭제'))]));
    if (yes == true) {
      try { await widget.store.clear(); } catch (_) { message('기록을 지우지 못했습니다.'); }
    }
  }
  Widget line(IconData icon, String text) => Padding(padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(children: [Icon(icon, size: 19, color: blue), const SizedBox(width: 10), Expanded(child: Text(text))]));
  Widget picture(String path) => ClipRRect(borderRadius: BorderRadius.circular(16),
    child: Image.file(File(path), height: 180, width: double.infinity, fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => const Text('사진 파일을 찾을 수 없습니다.')));
  @override Widget build(BuildContext context) => ListenableBuilder(listenable: widget.store,
    builder: (context, _) {
      final r = widget.store.record;
      return Scaffold(appBar: AppBar(title: const Text('parking', style: TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: const Color(0xFFF4F6FB)), body: SafeArea(child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
          const Text('내 차가 있는 곳', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: Color(0xFF192B50))),
          const SizedBox(height: 8), const Text('층과 구역을 적고, 주차 위치를 남겨두세요.'), const SizedBox(height: 24),
          if (widget.store.error != null) Text(widget.store.error!, style: const TextStyle(color: Colors.red)),
          if (r != null) Card(color: Colors.white, child: Padding(padding: const EdgeInsets.all(20), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('저장된 주차 위치', style: TextStyle(color: blue, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12), Text('${r.floor}   ${r.zone}', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
              line(Icons.schedule, r.time.toLocal().toString().split('.').first),
              if (r.note.isNotEmpty) line(Icons.notes, r.note),
              line(Icons.location_on_outlined, r.lat == null ? 'GPS 미저장' : '${r.lat!.toStringAsFixed(6)}, ${r.lng!.toStringAsFixed(6)} (오차 약 ${r.accuracy?.round() ?? 0}m)'),
              line(Icons.speed, r.pressure == null ? '기압 미저장' : '${r.pressure!.toStringAsFixed(1)} hPa'),
              if (r.photo != null) picture(r.photo!),
              const SizedBox(height: 12), Wrap(spacing: 8, children: [
                OutlinedButton.icon(onPressed: r.lat == null ? null : () => map(r), icon: const Icon(Icons.map_outlined), label: const Text('지도 보기')),
                OutlinedButton.icon(onPressed: () => notify(r), icon: const Icon(Icons.notifications_none), label: const Text('알림 표시')),
                TextButton(onPressed: working ? null : clear, child: const Text('기록 삭제'))]),
            ]))),
          const SizedBox(height: 20), Form(key: form, child: Column(children: [
            TextFormField(controller: floor, maxLength: 20, decoration: const InputDecoration(labelText: '층', hintText: '예: B2 / 지상 3층'),
              validator: (v) => v == null || v.trim().isEmpty ? '주차한 층을 입력해 주세요.' : null),
            const SizedBox(height: 10), TextFormField(controller: zone, maxLength: 40,
              decoration: const InputDecoration(labelText: '구역·기둥 번호', hintText: '예: A구역 23번 기둥'),
              validator: (v) => v == null || v.trim().isEmpty ? '구역이나 기둥 번호를 입력해 주세요.' : null),
            const SizedBox(height: 10), TextFormField(controller: note, maxLength: 200, maxLines: 2,
              decoration: const InputDecoration(labelText: '메모 (선택)', hintText: '예: 엘리베이터 오른쪽')),
          ])),
          Wrap(spacing: 8, runSpacing: 4, children: [
            OutlinedButton.icon(onPressed: working ? null : gps, icon: const Icon(Icons.my_location), label: Text(locating ? '위치 확인 중' : 'GPS 측정')),
            OutlinedButton.icon(onPressed: working ? null : barometer, icon: const Icon(Icons.speed), label: Text(measuring ? '측정 중' : '기압 측정')),
            OutlinedButton.icon(onPressed: working ? null : camera, icon: const Icon(Icons.camera_alt_outlined), label: const Text('사진 촬영'))]),
          if (position != null) line(Icons.check_circle_outline, 'GPS 준비됨 · 오차 약 ${position!.accuracy.round()}m'),
          if (pressure != null) line(Icons.check_circle_outline, '기압 ${pressure!.toStringAsFixed(1)} hPa'),
          if (photo != null) picture(photo!),
          const SizedBox(height: 20), FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: blue,
            minimumSize: const Size.fromHeight(56)), onPressed: working ? null : save,
            icon: const Icon(Icons.local_parking), label: Text(r == null ? '주차 위치 저장' : '새 위치로 덮어쓰기')),
          const SizedBox(height: 16), const Text('GPS와 기압은 선택 사항입니다. 실내에서는 GPS가 부정확할 수 있으며, 기압 수치로 층수를 자동 판정하지 않습니다. 기록은 이 휴대폰에만 저장됩니다.',
            style: TextStyle(fontSize: 12, color: Colors.blueGrey, height: 1.6)),
        ])));
    });
  @override void dispose() { floor.dispose(); zone.dispose(); note.dispose(); super.dispose(); }
}
