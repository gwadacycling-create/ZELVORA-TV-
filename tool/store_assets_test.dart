// Génère les visuels des boutiques (icône, bannières, captures) avec la
// playlist de démonstration. Lancer : ASSETS_OUT=dossier flutter test tool/store_assets_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:zelvora_tv/core/theme/app_theme.dart';
import 'package:zelvora_tv/core/widgets/visuals.dart';

import '../test/helpers.dart';

const demo = '''#EXTM3U
#EXTINF:-1 group-title="Démonstration",Big Buck Bunny
https://example.com/live/1.m3u8
#EXTINF:-1 group-title="Démonstration",Sintel
https://example.com/live/2.m3u8
#EXTINF:-1 group-title="Démonstration",Tears of Steel
https://example.com/live/3.m3u8
#EXTINF:-1 group-title="Découverte",Flux de test HLS
https://example.com/live/4.m3u8
#EXTINF:-1 group-title="Découverte",Elephants Dream
https://example.com/live/5.m3u8
#EXTINF:-1 group-title="Animation",Spring
https://example.com/live/6.m3u8
#EXTINF:-1 group-title="Animation",Cosmos Laundromat
https://example.com/live/7.m3u8
''';

final out = Platform.environment['ASSETS_OUT'] ?? 'build/store_assets';

Future<void> fonts(WidgetTester tester) async {
  final dir = '${Platform.environment['HOME']}/flutter/bin/cache/artifacts/material_fonts';
  await tester.runAsync(() async {
    for (final f in ['Roboto-Regular', 'Roboto-Medium', 'Roboto-Bold', 'Roboto-Black']) {
      final file = File('$dir/$f.ttf');
      if (!file.existsSync()) continue;
      await (FontLoader('Roboto')..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())))).load();
    }
    await (FontLoader('MaterialIcons')
          ..addFont(Future.value(ByteData.sublistView(File('$dir/MaterialIcons-Regular.otf').readAsBytesSync()))))
        .load();
  });
}

Future<void> shot(WidgetTester tester, String name, {Finder? of, double ratio = 1}) async {
  await tester.runAsync(() async {
    final b = tester.renderObject<RenderRepaintBoundary>(of ?? find.byType(RepaintBoundary).first);
    final img = await b.toImage(pixelRatio: ratio);
    final d = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(d!.buffer.asUint8List());
  });
}

class Logo extends StatelessWidget {
  const Logo({super.key, required this.size, this.radius = 0.26});
  final double size;
  final double radius;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFFF7A00), Color(0xFFFFA940)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(size * radius),
        ),
        alignment: Alignment.center,
        child: Text('Z', style: TextStyle(fontSize: size * 0.62, fontWeight: FontWeight.w900, color: Colors.black, height: 1)),
      );
}

Widget banner(double w, double h, {bool tagline = true}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: Material(
        color: Colors.transparent,
        child: Center(
        child: RepaintBoundary(
          key: const Key('art'),
          child: SizedBox(
            width: w,
            height: h,
            child: Stack(fit: StackFit.expand, children: [
              const ColoredBox(color: AppColors.background),
              HeroHeader(height: h, sunX: 0.78, child: const SizedBox()),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: w * 0.07),
                child: Row(children: [
                  Logo(size: h * 0.30),
                  SizedBox(width: h * 0.07),
                  Expanded(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text.rich(
                        TextSpan(children: [
                          const TextSpan(text: 'ZELVORA', style: TextStyle(fontWeight: FontWeight.w900)),
                          TextSpan(text: ' TV', style: TextStyle(color: AppColors.accent, fontWeight: FontWeight.w900)),
                        ]),
                        style: TextStyle(fontSize: h * 0.16, color: Colors.white, height: 1),
                      ),
                      if (tagline) ...[
                        SizedBox(height: h * 0.04),
                        Text('Votre lecteur IPTV, simple et premium',
                            style: TextStyle(fontSize: h * 0.06, color: const Color(0xFFE4E4E7))),
                      ],
                    ]),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
      ),
    );

void main() {
  androidLauncher();
  testWidgets('icône 512', (tester) async {
    await fonts(tester);
    tester.view.physicalSize = const Size(512, 512);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const Directionality(
        textDirection: TextDirection.ltr,
        child: DefaultTextStyle(
            style: TextStyle(fontFamily: 'Roboto'), child: Center(child: RepaintBoundary(child: Logo(size: 512, radius: 0))))));
    await shot(tester, 'icon-512');
  });

  for (final (name, w, h, tag) in [('feature-1024x500', 1024.0, 500.0, true), ('tv-banner-1280x720', 1280.0, 720.0, true)]) {
    testWidgets(name, (tester) async {
      await fonts(tester);
      tester.view.physicalSize = Size(w, h);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(banner(w, h, tagline: tag));
      await tester.pumpAndSettle();
      await shot(tester, name, of: find.byKey(const Key('art')));
    });
  }

  // Captures : (nom, taille logique, densité).
  for (final (name, size, dpr) in [
    ('windows', const Size(1600, 1000), 1.0),
    ('tv', const Size(960, 540), 2.0),
    ('tablette', const Size(1280, 800), 2.0),
    ('telephone', const Size(412, 800), 2.625),
  ]) {
    testWidgets('captures $name', (tester) async {
      await fonts(tester);
      await pumpApp(tester, client: fakeHttp(demo), size: size, dpr: dpr);
      Future<void> go(String path) async {
        GoRouter.of(tester.element(find.byType(Scaffold).first)).go(path);
        await tester.pumpAndSettle();
      }
      await go('/settings');
      await tester.tap(find.text('Playlist M3U / M3U8'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('m3u-url')), 'https://example.com/playlist.m3u');
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ajouter'));
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first)).clearSnackBars();
      await tester.pumpAndSettle();
      await go('/');
      await shot(tester, 'capture-$name-1-accueil', ratio: dpr);
      await go('/live');
      await shot(tester, 'capture-$name-2-tv-direct', ratio: dpr);
      await go('/guide');
      await shot(tester, 'capture-$name-3-guide', ratio: dpr);
      await go('/settings');
      await shot(tester, 'capture-$name-4-reglages', ratio: dpr);
    });
  }
}

/// Icônes du lanceur Android (icône adaptative + bannière Android TV), écrites
/// directement dans android/app/src/main/res. Lancer avec ANDROID_RES=1.
void androidLauncher() {
  if (Platform.environment['ANDROID_RES'] == null) return;
  const res = 'android/app/src/main/res';
  Future<void> render(WidgetTester tester, Widget w, Size size, String path) async {
    await fonts(tester);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: DefaultTextStyle(
        style: const TextStyle(fontFamily: 'Roboto'),
        child: Center(child: RepaintBoundary(key: const Key('art'), child: SizedBox.fromSize(size: size, child: w))),
      ),
    ));
    await tester.runAsync(() async {
      final b = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('art')));
      final img = await b.toImage();
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      File(path)
        ..createSync(recursive: true)
        ..writeAsBytesSync(d!.buffer.asUint8List());
    });
  }

  const gradient = LinearGradient(colors: [Color(0xFFFF7A00), Color(0xFFFFA940)], begin: Alignment.topLeft, end: Alignment.bottomRight);
  for (final (dir, px) in [('mdpi', 108.0), ('hdpi', 162.0), ('xhdpi', 216.0), ('xxhdpi', 324.0), ('xxxhdpi', 432.0)]) {
    testWidgets('icône adaptative $dir', (tester) async {
      // Calque de fond : le dégradé orange du logo.
      await render(tester, const DecoratedBox(decoration: BoxDecoration(gradient: gradient)), Size(px, px),
          '$res/mipmap-$dir/ic_launcher_background.png');
      // Calque avant : le Z noir, dans la zone sûre (66/108).
      await render(
          tester,
          Center(
            child: Text('Z',
                style: TextStyle(fontSize: px * 0.42, fontWeight: FontWeight.w900, color: Colors.black, height: 1)),
          ),
          Size(px, px),
          '$res/mipmap-$dir/ic_launcher_foreground.png');
    });
  }
  for (final (dir, w) in [('xhdpi', 320.0), ('xxhdpi', 480.0), ('xxxhdpi', 640.0)]) {
    testWidgets('bannière TV $dir', (tester) async {
      final h = w * 9 / 16;
      await render(
        tester,
        ColoredBox(
          color: AppColors.background,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: w * 0.075),
            child: Row(children: [
              Logo(size: h * 0.46),
              SizedBox(width: h * 0.09),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(children: [
                      const TextSpan(text: 'ZELVORA', style: TextStyle(color: Colors.white)),
                      TextSpan(text: ' TV', style: TextStyle(color: AppColors.accent)),
                    ]),
                    style: TextStyle(fontSize: h * 0.2, fontWeight: FontWeight.w900, height: 1, letterSpacing: 0.5),
                  ),
                ),
              ),
            ]),
          ),
        ),
        Size(w, h),
        '$res/drawable-$dir/banner.png',
      );
    });
  }
}
