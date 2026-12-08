// Harita kamerasının kendiliğinden izlemesi: konumlar değiştikçe herkesi ya da seçilen üyeyi izler,
// kullanıcı haritayı elle oynatınca karışmaz.
import 'package:ailemnerede/api/models.dart';
import 'package:ailemnerede/screens/map_tab.dart';
import 'package:flutter_test/flutter_test.dart';

Member _uye(int id, double? lat, {double lng = 29.0}) => Member(
      id: id,
      name: 'Üye $id',
      avatarColor: '#17A398',
      role: 'member',
      isMe: id == 1,
      sharingEnabled: true,
      location: lat == null ? null : MemberLocation(lat: lat, lng: lng),
    );

void main() {
  test('İlk veride herkese sığdırılır; konum değişmezse kamera oynamaz', () {
    final t = HaritaTakibi();
    final h = t.konumlarGeldi([_uye(1, 41.0), _uye(2, 41.01)]);
    expect(h, isNotNull);
    expect(h!.uyeKonumu, isNull, reason: 'herkes');
    expect(t.konumlarGeldi([_uye(1, 41.0), _uye(2, 41.01)]), isNull, reason: 'aynı konumlar (yeni nesne) için hareket yok');
  });

  test('Biri hareket edince yeniden sığdırılır', () {
    final t = HaritaTakibi()..konumlarGeldi([_uye(1, 41.0), _uye(2, 41.01)]);
    final h = t.konumlarGeldi([_uye(1, 41.0), _uye(2, 41.02)]);
    expect(h, isNotNull);
    expect(h!.uyeKonumu, isNull);
  });

  test('Kullanıcı haritayı elle oynatınca izleme durur; "Herkesi göster" yeniden başlatır', () {
    final t = HaritaTakibi()..konumlarGeldi([_uye(2, 41.0)]);
    t.elleOynatildi();
    expect(t.konumlarGeldi([_uye(2, 41.05)]), isNull);
    expect(t.konumlarGeldi([_uye(2, 41.06)]), isNull);
    // Düğmeye basılınca kamera hemen sığdırılıyor: aynı konumlar için ikinci hareket yok
    t.herkesiGoster([_uye(2, 41.06)]);
    expect(t.kullaniciOynatti, isFalse);
    expect(t.konumlarGeldi([_uye(2, 41.06)]), isNull);
    expect(t.konumlarGeldi([_uye(2, 41.07)])?.uyeKonumu, isNull);
  });

  test('Seçilen üye izlenir: o üyenin konumuna kayılır', () {
    final t = HaritaTakibi()..uyeyiIzle(2, [_uye(1, 41.0), _uye(2, 41.01)]);
    expect(t.konumlarGeldi([_uye(1, 41.0), _uye(2, 41.01)]), isNull, reason: 'odaklanma zaten yapıldı');
    final h = t.konumlarGeldi([_uye(1, 41.0), _uye(2, 41.03, lng: 29.1)]);
    expect(h?.uyeKonumu?.latitude, 41.03);
    expect(h?.uyeKonumu?.longitude, closeTo(29.1, 1e-9));
  });

  test('İzlenen üyenin konumu kaybolursa herkese dönülür', () {
    final t = HaritaTakibi()..uyeyiIzle(2);
    final h = t.konumlarGeldi([_uye(1, 41.0), _uye(2, null)]);
    expect(h, isNotNull);
    expect(h!.uyeKonumu, isNull);
    expect(t.izlenen, isNull);
  });

  test('Uygulama öne gelince elle oynatma unutulur ve kamera yeniden ayarlanır', () {
    final t = HaritaTakibi()..konumlarGeldi([_uye(2, 41.0)]);
    t.elleOynatildi();
    expect(t.konumlarGeldi([_uye(2, 41.01)]), isNull);
    t.yenidenBasla();
    expect(t.konumlarGeldi([_uye(2, 41.01)]), isNotNull, reason: 'konum aynı olsa da öne gelince yeniden sığdırılır');
  });

  test('Kimsenin konumu yoksa kamera oynamaz', () {
    expect(HaritaTakibi().konumlarGeldi([_uye(1, null)]), isNull);
  });
}
