import 'package:country_flags/country_flags.dart';
import 'package:flutter/material.dart';

import '../../domain/country.dart';

/// Petit drapeau du pays (image, car Windows n'affiche pas les drapeaux emoji).
/// Globe pour une région ou les chaînes non classées.
class CountryFlagIcon extends StatelessWidget {
  const CountryFlagIcon({super.key, required this.code, this.width = 30});
  final String code;
  final double width;

  @override
  Widget build(BuildContext context) {
    final h = width * 0.7;
    if (code.isEmpty || Country.isRegion(code)) {
      return SizedBox(width: width, height: h, child: Icon(Icons.public_rounded, color: Colors.white, size: h + 4));
    }
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 4, offset: Offset(0, 1))],
      ),
      child: CountryFlag.fromCountryCode(code, theme: ImageTheme(width: width, height: h, shape: const RoundedRectangle(4))),
    );
  }
}
