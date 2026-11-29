import '../domain/channel.dart';
import '../domain/country.dart';

/// Lecture des playlists M3U / M3U8 « étendues » (format IPTV courant).
///
/// Gère : #EXTINF avec attributs (tvg-id, tvg-name, tvg-logo, group-title),
/// #EXTGRP, #EXTVLCOPT (user-agent, referrer), BOM, fins de ligne Windows,
/// et les playlists simples (une URL par ligne).
class M3uParser {
  static final _attr = RegExp(r'([\w-]+)="([^"]*)"');

  /// Lien du guide TV déclaré dans l'en-tête (#EXTM3U url-tvg="..." ou x-tvg-url="...").
  static String? epgUrl(String content) {
    final head = content.length > 4096 ? content.substring(0, 4096) : content;
    final line = head.split(RegExp(r'\r?\n')).firstWhere((l) => l.contains('#EXTM3U'), orElse: () => '');
    for (final m in _attr.allMatches(line)) {
      final k = m.group(1)!.toLowerCase();
      if (k == 'url-tvg' || k == 'x-tvg-url' || k == 'tvg-url') {
        final first = m.group(2)!.split(',').first.trim();
        if (first.startsWith('http')) return first;
      }
    }
    return null;
  }

  static List<Channel> parse(String content) {
    final channels = <Channel>[];
    var text = content;
    if (text.startsWith('﻿')) text = text.substring(1);

    Map<String, String> attrs = {};
    String? title;
    String? group;
    var headers = <String, String>{};
    // Les mêmes catégories reviennent des milliers de fois : une seule copie
    // en mémoire pour chacune (playlists de 50 000 chaînes et plus).
    final shared = <String, String>{};
    String share(String v) => shared.putIfAbsent(v, () => v);

    void reset() {
      if (attrs.isNotEmpty) attrs = {};
      title = null;
      group = null;
      if (headers.isNotEmpty) headers = {};
    }

    // Lecture ligne par ligne sans découper tout le texte d'un coup
    // (plus rapide et beaucoup moins de mémoire sur les grosses playlists).
    final len = text.length;
    var pos = 0;
    while (pos < len) {
      var end = pos;
      while (end < len) {
        final c = text.codeUnitAt(end);
        if (c == 10 || c == 13) break;
        end++;
      }
      final line = text.substring(pos, end).trim();
      pos = end + 1;
      if (end < len && text.codeUnitAt(end) == 13 && pos < len && text.codeUnitAt(pos) == 10) pos++;
      if (line.isEmpty) continue;

      if (line.startsWith('#EXTINF')) {
        reset();
        final colon = line.indexOf(':');
        final body = colon >= 0 ? line.substring(colon + 1) : '';
        final comma = _titleComma(body);
        final meta = comma >= 0 ? body.substring(0, comma) : body;
        title = comma >= 0 ? body.substring(comma + 1).trim() : null;
        for (final m in _attr.allMatches(meta)) {
          attrs[m.group(1)!.toLowerCase()] = m.group(2)!.trim();
        }
      } else if (line.startsWith('#EXTGRP:')) {
        group = line.substring(8).trim();
      } else if (line.startsWith('#EXTVLCOPT:')) {
        final opt = line.substring(11);
        final eq = opt.indexOf('=');
        if (eq > 0) {
          final k = opt.substring(0, eq).trim().toLowerCase();
          final v = opt.substring(eq + 1).trim();
          if (k == 'http-user-agent') headers['User-Agent'] = v;
          if (k == 'http-referrer' || k == 'http-referer') headers['Referer'] = v;
        }
      } else if (line.startsWith('#')) {
        continue; // #EXTM3U, #KODIPROP, commentaires...
      } else {
        // Une ligne de flux doit suivre un #EXTINF ou ressembler à un lien.
        if (title == null && attrs.isEmpty && !line.contains('://')) continue;
        final name = (title?.isNotEmpty ?? false)
            ? title!
            : (attrs['tvg-name']?.isNotEmpty ?? false)
                ? attrs['tvg-name']!
                : _nameFromUrl(line);
        final g = share(attrs['group-title']?.isNotEmpty ?? false ? attrs['group-title']! : (group ?? ''));
        final logo = attrs['tvg-logo'];
        final tvgId = (attrs['tvg-id']?.isEmpty ?? true) ? null : attrs['tvg-id'];
        channels.add(Channel(
          name: name,
          url: line,
          group: g,
          logo: (logo == null || logo.isEmpty) ? null : logo,
          tvgId: tvgId,
          headers: headers.isEmpty ? const {} : Map.unmodifiable(headers),
          country: Country.detect(name: name, group: g, tvgId: tvgId, tvgCountry: attrs['tvg-country']),
        ));
        reset();
      }
    }
    return channels;
  }

  /// Trouve la virgule qui sépare les attributs du nom, en ignorant
  /// les virgules placées entre guillemets.
  static int _titleComma(String s) {
    var inQuotes = false;
    for (var i = 0; i < s.length; i++) {
      final c = s[i];
      if (c == '"') inQuotes = !inQuotes;
      if (c == ',' && !inQuotes) return i;
    }
    return -1;
  }

  static String _nameFromUrl(String url) {
    final uri = Uri.tryParse(url);
    final seg = uri?.pathSegments.where((s) => s.isNotEmpty).toList() ?? const [];
    return seg.isEmpty ? url : seg.last;
  }
}
