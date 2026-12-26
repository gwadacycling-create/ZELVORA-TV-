import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/country_flag.dart';
import '../../domain/free_tv.dart';

/// Drapeau du territoire, ou icône pour les catégories sans drapeau.
class FreeTvCategoryIcon extends StatelessWidget {
  const FreeTvCategoryIcon({super.key, required this.category, this.width = 28});
  final FreeTvCategory? category;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = category;
    if (c != null && c.flag.length == 2) return CountryFlagIcon(code: c.flag, width: width);
    final icon = switch (c?.icon) {
      'palm' => Icons.beach_access_rounded,
      'star' => Icons.favorite_rounded,
      _ => Icons.public_rounded,
    };
    return SizedBox(width: width, height: width * 0.7, child: Icon(icon, color: Colors.white, size: width * 0.8));
  }
}

/// Indicateur rouge « EN DIRECT ».
class RedLiveBadge extends StatelessWidget {
  const RedLiveBadge({super.key, this.small = false});
  final bool small;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: small ? 6 : 10, vertical: small ? 2 : 4),
      decoration: BoxDecoration(color: AppColors.live, borderRadius: BorderRadius.circular(6)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: small ? 6 : 8,
            height: small ? 6 : 8,
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
        SizedBox(width: small ? 4 : 6),
        Text('EN DIRECT',
            style: TextStyle(
                color: Colors.white, fontWeight: FontWeight.w800, fontSize: small ? 10 : 13, letterSpacing: 0.6)),
      ]),
    );
  }
}

/// Logo de la chaîne (autorisé par la chaîne) ou ses initiales.
class FreeTvLogo extends StatelessWidget {
  const FreeTvLogo({super.key, required this.channel, this.size = 64});
  final FreeTvChannel channel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initials = channel.name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0]).join().toUpperCase();
    final text = Center(
      child: Text(initials,
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.34)),
    );
    final logo = channel.logo;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.12),
      decoration: BoxDecoration(gradient: AppColors.accentGradient, borderRadius: BorderRadius.circular(size * 0.22)),
      child: logo == null
          ? text
          : Image.network(logo,
              fit: BoxFit.contain,
              cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
              errorBuilder: (_, _, _) => text),
    );
  }
}

String freeTvModeLabel(FreeTvMode m) => switch (m) {
      FreeTvMode.youtube => 'Direct YouTube officiel',
      FreeTvMode.dailymotion => 'Direct Dailymotion officiel',
      FreeTvMode.hls => 'Flux officiel',
      FreeTvMode.partner => 'Lecteur officiel',
    };
