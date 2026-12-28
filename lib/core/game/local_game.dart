/// 手机端本地已导入游戏（解密落地后的目录 + 元数据）。
///
/// 与手环端 `lib.json` 的条目结构对齐（id/title/versionCode/fileCount/size），
/// 便于双端比对与增量判断。
class LocalGame {
  const LocalGame({
    required this.id,
    required this.title,
    required this.versionCode,
    required this.fileCount,
    required this.sizeBytes,
    required this.importedAt,
    this.author = '',
    this.keyId = '',
  });

  final String id;
  final String title;
  final int versionCode;
  final int fileCount;
  final int sizeBytes;

  /// 导入时间（毫秒时间戳）。
  final int importedAt;
  final String author;
  final String keyId;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'title': title,
        'versionCode': versionCode,
        'fileCount': fileCount,
        'size': sizeBytes,
        'importedAt': importedAt,
        'author': author,
        'keyId': keyId,
      };

  factory LocalGame.fromJson(Map<String, dynamic> json) => LocalGame(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        versionCode: (json['versionCode'] as num?)?.toInt() ?? 0,
        fileCount: (json['fileCount'] as num?)?.toInt() ?? 0,
        sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
        importedAt: (json['importedAt'] as num?)?.toInt() ?? 0,
        author: json['author']?.toString() ?? '',
        keyId: json['keyId']?.toString() ?? '',
      );

  LocalGame copyWith({
    String? title,
    int? versionCode,
    int? fileCount,
    int? sizeBytes,
    int? importedAt,
  }) {
    return LocalGame(
      id: id,
      title: title ?? this.title,
      versionCode: versionCode ?? this.versionCode,
      fileCount: fileCount ?? this.fileCount,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      importedAt: importedAt ?? this.importedAt,
      author: author,
      keyId: keyId,
    );
  }
}
