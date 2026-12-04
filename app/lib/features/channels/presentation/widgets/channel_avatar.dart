import 'package:flutter/material.dart';

import '../../../../core/design_system/tokens.dart';
import '../../domain/entities/channel.dart';

/// 채널 머리글자 아바타 (수집 중이면 포인트 그라디언트).
class ChannelAvatar extends StatelessWidget {
  const ChannelAvatar({super.key, required this.channel, this.size = 40});

  final Channel channel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: channel.isActive ? AppAccent.gradient : null,
        color: channel.isActive ? null : c.surfaceAlt,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Text(
        channel.title.isEmpty ? '?' : channel.title.characters.first,
        style: TextStyle(
          color: channel.isActive ? Colors.white : c.textTertiary,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.4,
        ),
      ),
    );
  }
}
