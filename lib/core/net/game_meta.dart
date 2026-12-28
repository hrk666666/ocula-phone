import 'catalog.dart' show CatalogException;
import 'dart:convert';

/// 作品详情（清单条目 `metaUrl` 指向的 `meta.<hash8>.json`）。
///
/// 与发布端 `tools/legacy/catalog.py::build_meta` 字段对齐；页面只读展示，缺字段按空处理。
class GameMeta {
  const GameMeta({
    this.schema = 1,
    this.id = '',
    this.title = '',
    this.subtitle = '',
    this.developer = '',
    this.year,
    this.tags = const <String>[],
    this.description = '',
    this.characters = const <String>[],
    this.engine = '',
    this.minEngine = '',
    this.version = '',
    this.versionCode = 0,
    this.scenarios = 0,
    this.files = 0,
    this.sizeBytes = 0,
    this.license = '',
    this.source = '',
    this.updated = '',
  });

  final int schema;
  final String id;
  final String title;
  final String subtitle;
  final String developer;
  final int? year;
  final List<String> tags;
  final String description;
  final List<String> characters;
  final String engine;
  final String minEngine;
  final String version;
  final int versionCode;
  final int scenarios;
  final int files;
  final int sizeBytes;
  final String license;
  final String source;
  final String updated;

  static List<String> _strings(dynamic raw) {
    if (raw is! List) return const <String>[];
    return raw
        .map((dynamic e) => e.toString())
        .where((String s) => s.isNotEmpty)
        .toList(growable: false);
  }

  factory GameMeta.parse(String body) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      throw const CatalogException('作品详情不是有效 JSON');
    }
    if (decoded is! Map) {
      throw const CatalogException('作品详情格式不符');
    }
    final Map<String, dynamic> m = Map<String, dynamic>.from(decoded);
    final Map<String, dynamic> stats = m['stats'] is Map
        ? Map<String, dynamic>.from(m['stats'] as Map)
        : const <String, dynamic>{};
    int intOf(dynamic v) => v is num ? v.toInt() : 0;
    return GameMeta(
      schema: intOf(m['schema']),
      id: m['id']?.toString() ?? '',
      title: m['title']?.toString() ?? '',
      subtitle: m['subtitle']?.toString() ?? '',
      developer: m['developer']?.toString() ?? '',
      year: m['year'] is num ? (m['year'] as num).toInt() : null,
      tags: _strings(m['tags']),
      description: m['description']?.toString() ?? '',
      characters: _strings(m['characters']),
      engine: m['engine']?.toString() ?? '',
      minEngine: m['minEngine']?.toString() ?? '',
      version: m['version']?.toString() ?? '',
      versionCode: intOf(m['versionCode']),
      scenarios: intOf(stats['scenarios']),
      files: intOf(stats['files']),
      sizeBytes: intOf(stats['sizeBytes']),
      license: m['license']?.toString() ?? '',
      source: m['source']?.toString() ?? '',
      updated: m['updated']?.toString() ?? '',
    );
  }
}
