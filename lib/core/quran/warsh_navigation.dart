import 'dart:convert';

import 'package:flutter/services.dart';

const warshNavigationAssetPath = 'assets/quran/warsh/warsh_navigation_v1.json';
const warshNavigationPackId =
    'warsh-nafi-algerian-official-thumun-navigation-v2';

class WarshNavigationPosition {
  const WarshNavigationPosition({
    required this.id,
    required this.hizb,
    required this.positionInHizb,
    required this.startAyahId,
    required this.surah,
    required this.ayah,
    required this.page,
  });

  /// Global thumun number, from 1 through 480.
  final int id;
  final int hizb;

  /// Zero-based eighth inside the hizb, from 0 through 7.
  final int positionInHizb;
  final int startAyahId;
  final int surah;
  final int ayah;
  final String page;

  factory WarshNavigationPosition.fromJson(Map<String, dynamic> json) {
    return WarshNavigationPosition(
      id: json['id'] as int,
      hizb: json['hizb'] as int,
      positionInHizb: json['positionInHizb'] as int,
      startAyahId: json['startAyahId'] as int,
      surah: json['surah'] as int,
      ayah: json['ayah'] as int,
      page: json['page'] as String,
    );
  }
}

class WarshNavigationPack {
  const WarshNavigationPack({required this.positions});

  final List<WarshNavigationPosition> positions;

  static Future<WarshNavigationPack> loadAsset() async {
    final source = await rootBundle.loadString(warshNavigationAssetPath);
    return WarshNavigationPack.fromJson(
      jsonDecode(source) as Map<String, dynamic>,
    );
  }

  WarshNavigationPosition position(int hizb, int positionInHizb) {
    if (hizb < 1 || hizb > 60 || positionInHizb < 0 || positionInHizb > 7) {
      throw RangeError('Invalid hizb position: $hizb/$positionInHizb');
    }
    return positions[(hizb - 1) * 8 + positionInHizb];
  }

  /// Returns the latest subdivision reached at the beginning of [page].
  WarshNavigationPosition atAyahId(int ayahId) {
    var result = positions.first;
    for (final position in positions) {
      if (position.startAyahId > ayahId) break;
      result = position;
    }
    return result;
  }

  factory WarshNavigationPack.fromJson(Map<String, dynamic> json) {
    final counts = json['counts'] as Map<String, dynamic>;
    if (json['schemaVersion'] != 1 ||
        json['packId'] != warshNavigationPackId ||
        json['quranPack'] != 'warsh-nafi-kfgqpc-v10-full-quran' ||
        counts['hizbs'] != 60 ||
        counts['thumuns'] != 480) {
      throw const FormatException('Incompatible Warsh navigation data pack.');
    }

    final positions = (json['positions'] as List<dynamic>)
        .map(
          (item) => WarshNavigationPosition.fromJson(
            item as Map<String, dynamic>,
          ),
        )
        .toList(growable: false);
    if (positions.length != 480 ||
        positions.indexed.any(
          (entry) =>
              entry.$2.id != entry.$1 + 1 ||
              entry.$2.hizb != entry.$1 ~/ 8 + 1 ||
              entry.$2.positionInHizb != entry.$1 % 8 ||
              !_isValidPageLabel(entry.$2.page) ||
              entry.$2.surah < 1 ||
              entry.$2.surah > 114 ||
              entry.$2.ayah < 1,
        ) ||
        positions.indexed.skip(1).any(
              (entry) =>
                  entry.$2.startAyahId <= positions[entry.$1 - 1].startAyahId,
            )) {
      throw const FormatException('Invalid Warsh hizb boundary sequence.');
    }
    return WarshNavigationPack(positions: List.unmodifiable(positions));
  }
}

bool _isValidPageLabel(String label) {
  final match = RegExp(r'^(\d+)(?:-(\d+))?$').firstMatch(label);
  if (match == null) return false;
  final first = int.parse(match.group(1)!);
  final last = int.parse(match.group(2) ?? match.group(1)!);
  return first >= 1 && first <= 604 && last >= first && last <= 604;
}
