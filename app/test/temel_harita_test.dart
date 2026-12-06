import 'dart:async';

import 'package:ailemnerede/map/aile_haritasi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('harita stili bir kez istenir: yeniden çizimde stil değişip harita yeniden yüklenmez', (t) async {
    var n = 0;
    final bekle = Completer<String>();
    haritaStiliYukleyici = () {
      n++;
      return bekle.future;
    };
    addTearDown(() => haritaStiliYukleyici = varsayilanStilYukleyici);

    late StateSetter yenile;
    await t.pumpWidget(MaterialApp(
      home: StatefulBuilder(builder: (context, setState) {
        yenile = setState;
        return TemelHarita(
          baslangic: const CameraPosition(target: LatLng(41, 29)),
          onMapCreated: (_) {},
          onStyleLoaded: () {},
        );
      }),
    ));
    yenile(() {});
    await t.pump();
    yenile(() {});
    await t.pump();
    expect(n, 1);
  });
}
