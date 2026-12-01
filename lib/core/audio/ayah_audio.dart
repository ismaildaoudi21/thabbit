import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../quran/ayah_resources.dart';

const preferredAyahReciterKey = 'audio.ayah_reciter.v1';

class AyahAudio {
  static const channel = MethodChannel('thabbit/ayah_audio');
  final _preferences = SharedPreferencesAsync();
  Future<WarshReciter> preferredReciter() async =>
      WarshReciter.byId(await _preferences.getString(preferredAyahReciterKey));
  Future<void> selectReciter(WarshReciter reciter) =>
      _preferences.setString(preferredAyahReciterKey, reciter.id);
  Future<Map<String, dynamic>> cache(Map<String, Object> surah) async =>
      await channel.invokeMapMethod<String, dynamic>('cacheSurah', surah) ?? {};
  Future<void> download(Map<String, Object> surah) async =>
      channel.invokeMethod<void>('downloadSurah', surah);
  Future<void> delete(Map<String, Object> surah) async =>
      channel.invokeMethod<void>('deleteSurah', surah);
  Future<void> play(AyahAudioPlan plan, {required bool repeat}) async =>
      channel.invokeMethod<void>('play', plan.arguments(repeat: repeat));
  Future<Map<String, dynamic>> status() async =>
      await channel.invokeMapMethod<String, dynamic>('status') ?? {};
  Future<void> command(String name, [Map<String, Object>? args]) async =>
      channel.invokeMethod<void>(name, args);
}
