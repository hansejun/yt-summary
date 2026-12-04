import 'package:flutter/material.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../domain/entities/channel.dart';

/// 채널 아바타: YouTube 채널 이미지, 없거나 못 불러오면 머리글자 (수집 중이면 포인트 그라디언트).
class ChannelAvatar extends StatelessWidget {
  const ChannelAvatar({super.key, required this.channel, this.size = 40});

  final Channel channel;
  final double size;

  @override
  Widget build(BuildContext context) => InitialAvatar(
        title: channel.title,
        highlighted: channel.isActive,
        size: size,
        imageUrl: channel.thumbnailUrl,
      );
}

/// YouTube 프로필처럼 동그란 아바타. [imageUrl]이 있으면 이미지를, 없으면 제목 첫 글자를 보여준다.
class InitialAvatar extends StatelessWidget {
  const InitialAvatar({
    super.key,
    required this.title,
    this.highlighted = true,
    this.size = 40,
    this.imageUrl,
  });

  final String title;
  final bool highlighted;
  final double size;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final initial = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: highlighted ? AppAccent.gradient : null,
        color: highlighted ? null : c.surfaceAlt,
        shape: BoxShape.circle,
      ),
      child: Text(
        title.isEmpty ? '?' : title.characters.first,
        style: TextStyle(
          color: highlighted ? Colors.white : c.textTertiary,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.4,
        ),
      ),
    );
    final url = imageUrl;
    if (url == null || url.isEmpty || !ThumbnailImage.networkImagesEnabled) {
      return initial;
    }
    // 흰 배경 로고도 원형이 보이도록 얇은 테두리를 두른다
    return Container(
      foregroundDecoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: c.border),
      ),
      child: ClipOval(
        child: Image.network(
          url,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => initial,
          loadingBuilder: (_, child, progress) =>
              progress == null ? child : initial,
        ),
      ),
    );
  }
}
