import 'package:daftar_qatta/storage.dart';

class MemoryStore extends Storage {
  String? value;
  String? incoming;
  bool fail = false;
  bool reducedMotion = true;
  @override
  Future<Map<String, bool>> preferences() async => {
    'reduceMotion': reducedMotion,
  };
  @override
  Future<String?> load() async => value;
  @override
  Future<void> save(String s) async {
    if (fail) throw Exception();
    value = s;
  }

  @override
  Future<String?> importFile() async => incoming;
}
