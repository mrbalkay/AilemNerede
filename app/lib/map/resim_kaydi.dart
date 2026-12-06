/// Bir haritaya eklenmiş resimlerin kaydı. Resim yalnızca eklenince kayda girer;
/// aynı anda istenen resim bir kez eklenir. Stil yeniden yüklenince resimler
/// haritadan düştüğü için kayıt da sıfırlanır; o an süren eklemeler eski stile
/// gittiğinden yeni kayda dokunmaz.
class ResimKaydi {
  var _eklenen = <String>{};
  var _suruyor = <String, Future<void>>{};

  void sifirla() {
    _eklenen = {};
    _suruyor = {};
  }

  Future<void> ekle(String ad, Future<void> Function() ekle) {
    if (_eklenen.contains(ad)) return Future.value();
    final eklenen = _eklenen, suruyor = _suruyor;
    return suruyor[ad] ??= () async {
      try {
        await ekle();
        eklenen.add(ad);
      } finally {
        suruyor.remove(ad);
      }
    }();
  }
}
