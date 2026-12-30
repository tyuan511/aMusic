import 'dart:convert';

import 'json_utils.dart';

/// "作词: 唐恬" style credit taken from the JSON header lines NetEase embeds at
/// the top of `lrc` / `yrc`.
class LyricCredit {
  const LyricCredit({required this.role, required this.names});

  final String role;
  final List<String> names;

  @override
  String toString() => '$role: ${names.join(' / ')}';
}

/// Raw lyric documents returned by OpenAPI
/// `/openapi/music/basic/song/lyric/get/v2`.
class LyricPayload {
  const LyricPayload({
    this.lrc,
    this.translation,
    this.romaji,
    this.yrc,
    this.yrcTranslation,
    this.yrcRomaji,
    this.pureMusic = false,
    this.uncollected = false,
    this.credits = const [],
    this.lyricUser,
    this.translationUser,
  });

  final String? lrc;
  final String? translation;
  final String? romaji;
  final String? yrc;
  final String? yrcTranslation;
  final String? yrcRomaji;
  final bool pureMusic;
  final bool uncollected;
  final List<LyricCredit> credits;
  final String? lyricUser;
  final String? translationUser;

  bool get hasLrc => lrc != null;
  bool get hasYrc => yrc != null;
  bool get hasTranslation => translation != null || yrcTranslation != null;
  bool get hasRomaji => romaji != null || yrcRomaji != null;
  bool get isEmpty => lrc == null && yrc == null;

  static const String _pureMusicMarker = '纯音乐，请欣赏';

  /// Parses OpenAPI `song/lyric/get/v2` `data` object:
  /// `{lyric, transLyric, romalrc, pureMusic, noLyric, txtLyric}`.
  factory LyricPayload.fromOpenApi(Map<String, dynamic> data) {
    final lrc = jsonText(data['lyric']);
    final translation = jsonText(data['transLyric']);
    final romaji = jsonText(data['romalrc']);
    final pure =
        jsonBool(data['pureMusic']) ||
        (lrc != null &&
            lrc.contains(_pureMusicMarker) &&
            lrc.split('\n').where((l) => l.trim().isNotEmpty).length <= 2);
    return LyricPayload(
      lrc: lrc,
      translation: translation,
      romaji: romaji,
      pureMusic: pure,
      uncollected: jsonBool(data['noLyric']) || jsonBool(data['uncollected']),
      credits: parseCredits(lrc),
    );
  }

  /// Reads `{"t":0,"c":[{"tx":"作词: "},{"tx":"唐恬"}]}` header lines.
  static List<LyricCredit> parseCredits(String? document) {
    if (document == null) return const [];
    final credits = <LyricCredit>[];
    for (final line in const LineSplitter().convert(document)) {
      final trimmed = line.trim();
      if (!trimmed.startsWith('{')) continue;
      Object? decoded;
      try {
        decoded = jsonDecode(trimmed);
      } on FormatException {
        continue;
      }
      final parts = [
        for (final part in jsonMaps(jsonMap(decoded)?['c']))
          (jsonString(part['tx']) ?? '').trim(),
      ].where((part) => part.isNotEmpty).toList();
      if (parts.length < 2) continue;
      final role = parts.first.replaceAll(RegExp(r'[:：]\s*$'), '').trim();
      final names = parts
          .skip(1)
          .map((name) => name.replaceAll(RegExp(r'^[/、,，]+|[/、,，]+$'), ''))
          .map((name) => name.trim())
          .where((name) => name.isNotEmpty)
          .toList(growable: false);
      if (role.isEmpty || names.isEmpty) continue;
      credits.add(LyricCredit(role: role, names: names));
    }
    return credits;
  }
}
