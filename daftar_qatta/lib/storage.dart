import 'package:flutter/services.dart';

class Storage {
  static const channel = MethodChannel('daftar/local');
  Future<Map<String, bool>> preferences() async {
    try {
      return Map<String, bool>.from(
        await channel.invokeMethod<Map>('preferences') ?? {},
      );
    } on MissingPluginException {
      return {};
    }
  }

  Future<bool> shareImages(List<Uint8List> images, String title) async =>
      await channel.invokeMethod<bool>('shareImages', {
        'images': images,
        'title': title,
      }) ??
      false;

  Future<String?> load() => channel.invokeMethod<String>('load');
  Future<void> save(String s) => channel.invokeMethod<void>('save', s);
  Future<bool> export(String s) async =>
      await channel.invokeMethod<bool>('export', s) ?? false;
  Future<String?> importFile() => channel.invokeMethod<String>('import');
  Future<bool> openUrl(String url) async {
    try {
      return await channel.invokeMethod<bool>('openUrl', url) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
