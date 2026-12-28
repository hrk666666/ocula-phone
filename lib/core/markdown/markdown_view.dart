/// 轻量 Markdown 渲染（公告正文与更新日志用，零第三方依赖）。
///
/// 支持：`#`/`##`/`###` 标题、段落、`-`/`*` 无序列表、`1.` 有序列表、
/// `>` 引用、``` 代码块、`---` 分隔线；行内 `**粗体**`、`*斜体*` / `_斜体_`、
/// `` `代码` ``、`~~删除线~~`、`[文字](链接)`（点击回调 [MarkdownView.onLinkTap]）。
/// 其余语法按原文展示——公告是受控内容，不需要完整的 CommonMark 兼容。
library;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// 块级元素类型。
enum MdBlockType { heading, paragraph, listItem, quote, code, divider }

/// 一个块级元素。
class MdBlock {
  const MdBlock({
    required this.type,
    this.text = '',
    this.level = 0,
    this.ordered = false,
    this.index = 0,
  });

  final MdBlockType type;

  /// 文本内容（`code` 块保留换行；其余为行内 Markdown 原文）。
  final String text;

  /// 标题级别 1–3。
  final int level;

  /// 列表项是否有序（`index` 为序号）。
  final bool ordered;
  final int index;
}

final RegExp _headingRe = RegExp(r'^(#{1,3})\s+(.*)$');
final RegExp _ulRe = RegExp(r'^\s*[-*]\s+(.*)$');
final RegExp _olRe = RegExp(r'^\s*(\d+)\.\s+(.*)$');
final RegExp _dividerRe = RegExp(r'^\s*(-{3,}|\*{3,})\s*$');

/// 把 Markdown 文本解析成块列表。
List<MdBlock> parseMarkdown(String input) {
  final List<MdBlock> blocks = <MdBlock>[];
  final List<String> lines = input.replaceAll('\r\n', '\n').split('\n');
  final List<String> para = <String>[];
  final List<String> quote = <String>[];
  final List<String> code = <String>[];
  bool inCode = false;

  void flushPara() {
    if (para.isEmpty) return;
    blocks.add(MdBlock(type: MdBlockType.paragraph, text: para.join(' ')));
    para.clear();
  }

  void flushQuote() {
    if (quote.isEmpty) return;
    blocks.add(MdBlock(type: MdBlockType.quote, text: quote.join(' ')));
    quote.clear();
  }

  for (final String line in lines) {
    if (inCode) {
      if (line.trimLeft().startsWith('```')) {
        blocks.add(MdBlock(type: MdBlockType.code, text: code.join('\n')));
        code.clear();
        inCode = false;
      } else {
        code.add(line);
      }
      continue;
    }
    final String trimmed = line.trim();
    if (trimmed.startsWith('```')) {
      flushPara();
      flushQuote();
      inCode = true;
      continue;
    }
    if (trimmed.isEmpty) {
      flushPara();
      flushQuote();
      continue;
    }
    final RegExpMatch? h = _headingRe.firstMatch(trimmed);
    if (h != null) {
      flushPara();
      flushQuote();
      blocks.add(MdBlock(
        type: MdBlockType.heading,
        text: h.group(2) ?? '',
        level: h.group(1)!.length,
      ));
      continue;
    }
    if (_dividerRe.hasMatch(trimmed)) {
      flushPara();
      flushQuote();
      blocks.add(const MdBlock(type: MdBlockType.divider));
      continue;
    }
    if (trimmed.startsWith('>')) {
      flushPara();
      quote.add(trimmed.replaceFirst(RegExp(r'^>\s?'), ''));
      continue;
    }
    final RegExpMatch? ol = _olRe.firstMatch(line);
    if (ol != null) {
      flushPara();
      flushQuote();
      blocks.add(MdBlock(
        type: MdBlockType.listItem,
        text: ol.group(2) ?? '',
        ordered: true,
        index: int.tryParse(ol.group(1) ?? '') ?? 1,
      ));
      continue;
    }
    final RegExpMatch? ul = _ulRe.firstMatch(line);
    if (ul != null) {
      flushPara();
      flushQuote();
      blocks.add(MdBlock(
        type: MdBlockType.listItem,
        text: ul.group(1) ?? '',
        ordered: false,
      ));
      continue;
    }
    flushQuote();
    para.add(trimmed);
  }
  flushPara();
  flushQuote();
  if (code.isNotEmpty) {
    // 未闭合的代码块也按代码展示，不吞内容
    blocks.add(MdBlock(type: MdBlockType.code, text: code.join('\n')));
  }
  return blocks;
}

/// 把 Markdown 压成纯文本（列表摘要、通知栏预览用）。
String markdownToPlainText(String markdown) {
  final StringBuffer buffer = StringBuffer();
  for (final MdBlock block in parseMarkdown(markdown)) {
    if (block.type == MdBlockType.divider) continue;
    if (block.type == MdBlockType.code) {
      buffer.write(block.text);
      buffer.write(' ');
      continue;
    }
    for (final MdSpan span in parseInline(block.text)) {
      buffer.write(span.text);
    }
    buffer.write(' ');
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// 行内片段（供解析与测试独立断言）。
class MdSpan {
  const MdSpan(this.text,
      {this.bold = false,
      this.italic = false,
      this.strike = false,
      this.code = false,
      this.url = ''});

  final String text;
  final bool bold;
  final bool italic;
  final bool strike;
  final bool code;

  /// 非空表示这是一个链接片段。
  final String url;

  bool get isLink => url.isNotEmpty;
}

/// 行内 Markdown → 片段列表。
List<MdSpan> parseInline(String input) {
  final List<MdSpan> out = <MdSpan>[];
  final StringBuffer buffer = StringBuffer();

  void flush() {
    if (buffer.isEmpty) return;
    out.add(MdSpan(buffer.toString()));
    buffer.clear();
  }

  int i = 0;
  final int n = input.length;
  while (i < n) {
    final String ch = input[i];
    // 链接 [text](url)
    if (ch == '[') {
      final int close = input.indexOf('](', i + 1);
      if (close != -1) {
        final int end = input.indexOf(')', close + 2);
        if (end != -1) {
          final String label = input.substring(i + 1, close);
          final String url = input.substring(close + 2, end).trim();
          if (label.isNotEmpty && url.isNotEmpty) {
            flush();
            out.add(MdSpan(label, url: url));
            i = end + 1;
            continue;
          }
        }
      }
    }
    // 粗体 **...**
    if (ch == '*' && i + 1 < n && input[i + 1] == '*') {
      final int end = input.indexOf('**', i + 2);
      if (end != -1) {
        flush();
        for (final MdSpan inner in parseInline(input.substring(i + 2, end))) {
          out.add(MdSpan(inner.text,
              bold: true,
              italic: inner.italic,
              strike: inner.strike,
              code: inner.code,
              url: inner.url));
        }
        i = end + 2;
        continue;
      }
    }
    // 删除线 ~~...~~
    if (ch == '~' && i + 1 < n && input[i + 1] == '~') {
      final int end = input.indexOf('~~', i + 2);
      if (end != -1) {
        flush();
        for (final MdSpan inner in parseInline(input.substring(i + 2, end))) {
          out.add(MdSpan(inner.text,
              bold: inner.bold,
              italic: inner.italic,
              strike: true,
              code: inner.code,
              url: inner.url));
        }
        i = end + 2;
        continue;
      }
    }
    // 斜体 *...* 或 _..._（要求紧邻非空白，避免把 2*3*4 当斜体）
    if ((ch == '*' || ch == '_') &&
        i + 1 < n &&
        input[i + 1] != ' ' &&
        input[i + 1] != ch) {
      final int end = input.indexOf(ch, i + 2);
      if (end != -1) {
        final String inner = input.substring(i + 1, end);
        // 粗体优先已被上面分支处理；这里只处理单星号
        if (!inner.contains('\n') && inner.trim().isNotEmpty) {
          flush();
          out.add(MdSpan(inner, italic: true));
          i = end + 1;
          continue;
        }
      }
    }
    // 行内代码 `...`
    if (ch == '`') {
      final int end = input.indexOf('`', i + 1);
      if (end != -1) {
        flush();
        out.add(MdSpan(input.substring(i + 1, end), code: true));
        i = end + 1;
        continue;
      }
    }
    buffer.write(ch);
    i++;
  }
  flush();
  return out;
}

/// Markdown 渲染组件。
///
/// - [onLinkTap] 为空时链接仍高亮但不可点；页面侧一般传 `launchUrl`。
/// - 所有颜色取主题语义色，亮/暗两套主题自动适配。
class MarkdownView extends StatelessWidget {
  const MarkdownView({
    super.key,
    required this.markdown,
    this.onLinkTap,
    this.compact = false,
  });

  final String markdown;
  final void Function(String url)? onLinkTap;

  /// 紧凑模式（弹窗内使用）：字号与块间距略小。
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final List<MdBlock> blocks = parseMarkdown(markdown);
    final List<Widget> children = <Widget>[];
    for (int i = 0; i < blocks.length; i++) {
      final Widget child = _buildBlock(context, blocks[i]);
      if (i > 0) {
        children.add(SizedBox(height: compact ? 8 : 12));
      }
      children.add(child);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  Widget _buildBlock(BuildContext context, MdBlock block) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final double scale = compact ? 0.92 : 1.0;

    switch (block.type) {
      case MdBlockType.heading:
        final TextStyle? base = block.level == 1
            ? theme.textTheme.titleLarge
            : (block.level == 2
                ? theme.textTheme.titleMedium
                : theme.textTheme.titleSmall);
        return _RichLine(
          text: block.text,
          style: (base ?? const TextStyle()).copyWith(
            fontWeight: FontWeight.w700,
            fontSize: (base?.fontSize ?? 16) * scale,
            height: 1.35,
          ),
          onLinkTap: onLinkTap,
        );
      case MdBlockType.paragraph:
        return _RichLine(
          text: block.text,
          style: theme.textTheme.bodyMedium!.copyWith(
            fontSize: (theme.textTheme.bodyMedium?.fontSize ?? 14) * scale,
            height: 1.55,
          ),
          onLinkTap: onLinkTap,
        );
      case MdBlockType.quote:
        return Container(
          padding: const EdgeInsets.only(left: 12, top: 2, bottom: 2),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: cs.primary, width: 3),
            ),
          ),
          child: _RichLine(
            text: block.text,
            style: theme.textTheme.bodyMedium!.copyWith(
              color: cs.onSurfaceVariant,
              fontStyle: FontStyle.italic,
              height: 1.5,
              fontSize: (theme.textTheme.bodyMedium?.fontSize ?? 14) * scale,
            ),
            onLinkTap: onLinkTap,
          ),
        );
      case MdBlockType.listItem:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: block.ordered ? 24 : 18,
              child: Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Text(
                  block.ordered ? '${block.index}.' : '•',
                  style: theme.textTheme.bodyMedium!.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                    fontSize: (theme.textTheme.bodyMedium?.fontSize ?? 14) * scale,
                  ),
                ),
              ),
            ),
            Expanded(
              child: _RichLine(
                text: block.text,
                style: theme.textTheme.bodyMedium!.copyWith(
                  height: 1.5,
                  fontSize: (theme.textTheme.bodyMedium?.fontSize ?? 14) * scale,
                ),
                onLinkTap: onLinkTap,
              ),
            ),
          ],
        );
      case MdBlockType.code:
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(
              block.text,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                height: 1.45,
                color: cs.onSurface,
              ),
            ),
          ),
        );
      case MdBlockType.divider:
        return Divider(height: 8, color: cs.outlineVariant);
    }
  }
}

/// 一行富文本（解析行内片段并在 State 里管理链接手势识别器的释放）。
class _RichLine extends StatefulWidget {
  const _RichLine({
    required this.text,
    required this.style,
    this.onLinkTap,
  });

  final String text;
  final TextStyle style;
  final void Function(String url)? onLinkTap;

  @override
  State<_RichLine> createState() => _RichLineState();
}

class _RichLineState extends State<_RichLine> {
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];

  void _disposeRecognizers() {
    for (final TapGestureRecognizer r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  List<InlineSpan> _buildSpans(BuildContext context) {
    _disposeRecognizers();
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final List<InlineSpan> spans = <InlineSpan>[];
    for (final MdSpan part in parseInline(widget.text)) {
      TextStyle style = widget.style;
      if (part.bold) style = style.copyWith(fontWeight: FontWeight.w700);
      if (part.italic) style = style.copyWith(fontStyle: FontStyle.italic);
      if (part.strike) {
        style = style.copyWith(decoration: TextDecoration.lineThrough);
      }
      if (part.code) {
        style = style.copyWith(
          fontFamily: 'monospace',
          backgroundColor: cs.surfaceContainerHighest,
          color: cs.onSurface,
        );
      }
      if (part.isLink) {
        final TapGestureRecognizer? tap = widget.onLinkTap == null
            ? null
            : (TapGestureRecognizer()
              ..onTap = () => widget.onLinkTap!(part.url));
        if (tap != null) _recognizers.add(tap);
        spans.add(TextSpan(
          text: part.text,
          style: style.copyWith(
            color: cs.primary,
            decoration: TextDecoration.underline,
            decorationColor: cs.primary,
          ),
          recognizer: tap,
        ));
      } else {
        spans.add(TextSpan(text: part.text, style: style));
      }
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(TextSpan(children: _buildSpans(context)));
  }
}
