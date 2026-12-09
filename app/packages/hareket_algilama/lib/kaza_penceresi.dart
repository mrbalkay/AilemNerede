/// Kaza algılamanın yerel örnekleyiciden gelen verisi. Saf Dart (Flutter'a bağlı değil): dedektör
/// ve testler doğrudan kullanır. Kanal ayrıntıları için bkz. `kaza_sensoru.dart`.
library;

/// İvmeölçer örneği: [ax], [ay], [az] m/sn², yerçekimi dahil (telefonun kendi eksenlerinde)
class IvmeOrnegi {
  const IvmeOrnegi(this.zaman, this.ax, this.ay, this.az);

  final DateTime zaman;
  final double ax;
  final double ay;
  final double az;

  @override
  String toString() => 'IvmeOrnegi($zaman, $ax, $ay, $az)';
}

/// Yerel örnekleyicinin ön tetikte (≥ 2,5 g ya da sensör tavanı) gönderdiği pencere: tetikten
/// önceki ve sonraki ~2'şer sn. Ham veri telefondan çıkmaz; yalnızca dedektör okur.
class KazaPenceresi {
  const KazaPenceresi({required this.tetik, required this.ornekler, this.tavan});

  /// Ön tetiğin anı (örneklerin zamanı buna göre)
  final DateTime tetik;

  /// Zamana göre sıralı örnekler
  final List<IvmeOrnegi> ornekler;

  /// Sensörün ölçebildiği en büyük değer (m/sn², eksen başına); bilinmiyorsa null
  final double? tavan;

  /// Yerel olayı çözer:
  /// `{'tetik': int (Unix ms, UTC), 'tavan': double? (m/sn²), 'ornekler': Float64List [dt, ax, ay, az, ...]}`
  /// dt: tetiğe göre ms (öncesi eksi, kesirli olabilir); ax/ay/az m/sn², yerçekimi dahil.
  /// Biçim bozuksa null.
  static KazaPenceresi? cozumle(Object? olay) {
    if (olay is! Map) return null;
    final tetikMs = olay['tetik'];
    final duz = olay['ornekler'];
    if (tetikMs is! num || duz is! List || duz.isEmpty || duz.length % 4 != 0) return null;
    if (duz.any((v) => v is! num)) return null;
    final tetik = DateTime.fromMillisecondsSinceEpoch(tetikMs.toInt(), isUtc: true);
    final ornekler = <IvmeOrnegi>[
      for (var i = 0; i < duz.length; i += 4)
        IvmeOrnegi(
          tetik.add(Duration(microseconds: ((duz[i] as num) * 1000).round())),
          (duz[i + 1] as num).toDouble(),
          (duz[i + 2] as num).toDouble(),
          (duz[i + 3] as num).toDouble(),
        ),
    ]..sort((a, b) => a.zaman.compareTo(b.zaman));
    final tavan = olay['tavan'];
    return KazaPenceresi(tetik: tetik, ornekler: ornekler, tavan: tavan is num && tavan > 0 ? tavan.toDouble() : null);
  }
}
