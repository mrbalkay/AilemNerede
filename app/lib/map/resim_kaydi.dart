/// Bir haritaya eklenmiş resimlerin kaydı. Resim yalnızca eklenince kayda girer;
/// aynı anda istenen resim bir kez eklenir. Stil yeniden yüklenince resimler
/// haritadan düştüğü için kayıt da sıfırlanır.
class ResimKaydi {
  final _eklenen = <String>{};
  final _suruyor = <String, Future<void>>{};

  void sifirla() {
    _eklenen.clear();
    _suruyor.clear();
  }

  Future<void> ekle(String ad, Future<void> Function() ekle) {
    if (_eklenen.contains(ad)) return Future.value();
    return _suruyor[ad] ??= () async {
      try {
        await ekle();
        _eklenen.add(ad);
      } finally {
        _suruyor.remove(ad);
      }
    }();
  }
}
