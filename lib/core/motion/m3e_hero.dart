import 'package:material_ui/material_ui.dart';

import 'm3e_spring.dart';

/// 精准共享元素 Hero：只包裹「被点中的具体子元素」（图标 / 标题 / 封面），
/// 而不是整个按钮或整张卡片，避免整块缩放。
///
/// 显式写出 [Hero.curve] 与 [Hero.reverseCurve] 为 [M3ESpringMotion.heroSymmetricCurve]
/// （`easeInOut`），使 `flipped == 自身 == 逆函数`，正向与逆向严格同路径、
/// 同速度分布，保证「从哪来回哪去」对称。
class M3EHero extends StatelessWidget {
  const M3EHero({
    super.key,
    required this.tag,
    required this.child,
  });

  final Object tag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: tag,
      curve: M3ESpringMotion.heroSymmetricCurve,
      reverseCurve: M3ESpringMotion.heroSymmetricCurve,
      child: child,
    );
  }
}

/// 设置入口图标 ↔ 子页标题前导图标的共享 Hero tag。
Object settingsHeroTag(String entry) => 'settings-entry:$entry';

/// 游戏库卡片图标 ↔ 画廊/存档页标题前导图标的共享 Hero tag。
Object libraryGameHeroTag(String gameId) => 'library-game:$gameId';

/// 画廊缩略图 ↔ 全屏预览图的共享 Hero tag（精准锁定单张图片）。
Object galleryImageHeroTag(String key) => 'gallery-image:$key';
