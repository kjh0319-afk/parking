import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking/main.dart';
class MemoryPreferences implements RecordStorage {
  String? value;
  bool failWrite = false;
  @override Future<String?> read() async => value;
  @override Future<void> write(String text) async {
    if (failWrite) throw StateError('disk unavailable');
    value = text;
  }
  @override Future<void> remove() async { value = null; }
}
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Record preserves Korean text, coordinates and missing sensor values', () {
    final r = ParkingRecord(floor:'B2', zone:'가 구역', note:'출구 옆', time:DateTime(2026,1,1), lat:37.4,lng:127.1);
    final copy = ParkingRecord.fromJson(jsonDecode(jsonEncode(r.toJson())) as Map<String,dynamic>);
    expect(copy.zone,'가 구역'); expect(copy.lat,37.4); expect(copy.pressure,isNull);
  });
  test('Store restores saved record and failed save keeps previous record', () async {
    final memory = MemoryPreferences();
    final store = ParkingStore(memory);
    final old = ParkingRecord(floor:'B1',zone:'A',note:'',time:DateTime(2026));
    await store.save(old);
    final restored = ParkingStore(memory); await restored.load();
    expect(restored.record?.floor,'B1');
    memory.failWrite = true;
    await expectLater(store.save(ParkingRecord(floor:'B3',zone:'B',note:'',time:DateTime(2026))),throwsStateError);
    expect(store.record?.floor,'B1'); expect(store.busy,isFalse);
  });
  test('Corrupt stored JSON is reported without crashing startup', () async {
    final memory = MemoryPreferences(); memory.value='invalid json';
    final store=ParkingStore(memory); await store.load();
    expect(store.record,isNull); expect(store.error,isNotNull);
  });
}
