import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/models.dart';

/// 本地数据存储抽象；默认实现为原子写入的 JSON 文件。
abstract class DataStore {
  Future<AppData?> load();
  Future<void> save(AppData data);
  Future<String> filePath();
}

class FileDataStore implements DataStore {
  final String? customPath;
  final String fileName;

  FileDataStore({this.customPath, this.fileName = 'icost_clone_data.json'});

  String? _cachedPath;

  @override
  Future<String> filePath() async {
    if (customPath != null) return customPath!;
    if (_cachedPath != null) return _cachedPath!;
    final dir = await getApplicationDocumentsDirectory();
    _cachedPath = p.join(dir.path, fileName);
    return _cachedPath!;
  }

  @override
  Future<AppData?> load() async {
    final path = await filePath();
    final f = File(path);
    if (!await f.exists()) return null;
    try {
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return null;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return AppData.fromJson(map);
    } catch (e) {
      // 损坏文件另存一份，避免覆盖丢数据
      try {
        final bak = File(
          '$path.corrupt_${DateTime.now().millisecondsSinceEpoch}',
        );
        await f.copy(bak.path);
      } catch (_) {}
      return null;
    }
  }

  @override
  Future<void> save(AppData data) async {
    final path = await filePath();
    final dir = Directory(p.dirname(path));
    if (!await dir.exists()) await dir.create(recursive: true);
    final tmp = File('$path.tmp');
    final json = const JsonEncoder.withIndent('  ').convert(data.toJson());
    await tmp.writeAsString(json, flush: true);
    if (await File(path).exists()) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
    await tmp.rename(path);
  }
}

/// 内存存储（测试用）
class MemoryDataStore implements DataStore {
  AppData? value;
  @override
  Future<String> filePath() async => 'memory://icost';
  @override
  Future<AppData?> load() async => value;
  @override
  Future<void> save(AppData data) async => value = data;
}
