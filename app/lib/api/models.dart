// Sunucu yanıtlarının modelleri. Alan adları API ile birebir aynıdır (docs/API.md).

import '../services/hareket.dart';
import '../l10n/dil.dart';

DateTime? _date(dynamic v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
double? _dbl(dynamic v) => v is num ? v.toDouble() : null;

class User {
  final int id;
  final String name;
  final String email;
  final String avatarColor;
  final String ageGroup;
  final int? photoVersion;
  final bool notifyBatteryLow;
  final bool notifyTrips;

  User({
    required this.id,
    required this.name,
    required this.email,
    required this.avatarColor,
    required this.ageGroup,
    this.photoVersion,
    this.notifyBatteryLow = true,
    this.notifyTrips = true,
  });

  factory User.fromJson(Map<String, dynamic> j) => User(
        id: j['id'] as int,
        name: j['name'] as String,
        email: j['email'] as String? ?? '',
        avatarColor: j['avatar_color'] as String? ?? '#17A398',
        ageGroup: j['age_group'] as String? ?? 'adult',
        photoVersion: j['photo_version'] as int?,
        notifyBatteryLow: j['notify_battery_low'] as bool? ?? true,
        notifyTrips: j['notify_trips'] as bool? ?? true,
      );
}

class CircleSummary {
  final int id;
  final String name;
  final String role;
  final bool sharingEnabled;
  final int memberCount;

  CircleSummary({required this.id, required this.name, required this.role, required this.sharingEnabled, this.memberCount = 0});

  bool get isAdmin => role == 'admin';

  factory CircleSummary.fromJson(Map<String, dynamic> j) => CircleSummary(
        id: j['id'] as int,
        name: j['name'] as String,
        role: j['role'] as String? ?? 'member',
        sharingEnabled: j['sharing_enabled'] as bool? ?? true,
        memberCount: j['member_count'] as int? ?? 0,
      );
}

class Invite {
  final String code;
  final DateTime? expiresAt;
  final String url;

  Invite({required this.code, required this.expiresAt, required this.url});

  factory Invite.fromJson(Map<String, dynamic> j) =>
      Invite(code: j['code'] as String, expiresAt: _date(j['expires_at']), url: j['url'] as String? ?? '');
}

class MemberLocation {
  final double lat;
  final double lng;
  final double? accuracy;

  /// m/sn. Başkasınınki yalnızca yolculuk rızası güncelse dolu gelir (sunucu süzer).
  final double? speed;
  final double? heading;

  /// Hareket durumu (telefon algılar); eski sürüm ya da bayrak kapalıysa null
  final Hareket? activity;
  final DateTime? recordedAt;

  MemberLocation({required this.lat, required this.lng, this.accuracy, this.speed, this.heading, this.activity, this.recordedAt});

  factory MemberLocation.fromJson(Map<String, dynamic> j) => MemberLocation(
        lat: _dbl(j['lat'])!,
        lng: _dbl(j['lng'])!,
        accuracy: _dbl(j['accuracy']),
        speed: _dbl(j['speed']),
        heading: _dbl(j['heading']),
        activity: Hareket.apiden(j['activity'] as String?),
        recordedAt: _date(j['recorded_at']),
      );

  /// 1 m/s üstü ~ yürüyüş/araç
  bool get moving => (speed ?? 0) > 1.5;

  /// Aynı konum bilgisi, başka koordinatta (haritada kayan işaretin ara konumları)
  MemberLocation konumla(double lat, double lng) =>
      MemberLocation(lat: lat, lng: lng, accuracy: accuracy, speed: speed, heading: heading, activity: activity, recordedAt: recordedAt);
}

class PlaceRef {
  final int id;
  final String name;
  final String icon;

  /// Yere varış zamanı
  final DateTime? since;

  PlaceRef({required this.id, required this.name, required this.icon, this.since});

  factory PlaceRef.fromJson(Map<String, dynamic> j) =>
      PlaceRef(id: j['id'] as int, name: j['name'] as String, icon: j['icon'] as String? ?? 'pin', since: _date(j['since']));
}

class Member {
  final int id;
  final String name;
  final String avatarColor;
  final int? photoVersion;
  final String role;
  final bool isMe;
  final bool sharingEnabled;
  final MemberLocation? location;
  final int? batteryLevel;
  final bool batteryCharging;
  final PlaceRef? place;
  final int? sosId;

  Member({
    required this.id,
    required this.name,
    required this.avatarColor,
    this.photoVersion,
    required this.role,
    required this.isMe,
    required this.sharingEnabled,
    this.location,
    this.batteryLevel,
    this.batteryCharging = false,
    this.place,
    this.sosId,
  });

  String get initial => initialOf(name);

  /// Aynı üye, başka konum bilgisiyle
  Member konumla(MemberLocation? l) => Member(
        id: id,
        name: name,
        avatarColor: avatarColor,
        photoVersion: photoVersion,
        role: role,
        isMe: isMe,
        sharingEnabled: sharingEnabled,
        location: l,
        batteryLevel: batteryLevel,
        batteryCharging: batteryCharging,
        place: place,
        sosId: sosId,
      );

  factory Member.fromJson(Map<String, dynamic> j) {
    final b = j['battery'] as Map<String, dynamic>?;
    return Member(
      id: j['id'] as int,
      name: j['name'] as String,
      avatarColor: j['avatar_color'] as String? ?? '#17A398',
      photoVersion: j['photo_version'] as int?,
      role: j['role'] as String? ?? 'member',
      isMe: j['is_me'] as bool? ?? false,
      sharingEnabled: j['sharing_enabled'] as bool? ?? true,
      location: j['location'] is Map<String, dynamic> ? MemberLocation.fromJson(j['location'] as Map<String, dynamic>) : null,
      batteryLevel: b?['level'] as int?,
      batteryCharging: b?['charging'] as bool? ?? false,
      place: j['place'] is Map<String, dynamic> ? PlaceRef.fromJson(j['place'] as Map<String, dynamic>) : null,
      sosId: j['sos_id'] as int?,
    );
  }
}

/// Baş harf. Türkçede Türkçe büyük harf kuralı uygulanır (i → İ); İngilizcede i → I.
/// ı her iki dilde de I olur.
String initialOf(String name) {
  final t = name.trim();
  if (t.isEmpty) return '?';
  final c = String.fromCharCode(t.runes.first);
  if (c == 'i' && !Dil.ingilizce) return 'İ';
  if (c == 'ı') return 'I';
  return c.toUpperCase();
}

class CircleDetail {
  final int id;
  final String name;
  final String myRole;
  final bool mySharingEnabled;
  final Invite? invite;
  final List<Member> members;
  final Plan plan;

  /// Etkin afet kontrolü (afet modu); yoksa ya da bayrak kapalıysa null
  final AfetKontrol? disaster;

  CircleDetail({
    required this.id,
    required this.name,
    required this.myRole,
    required this.mySharingEnabled,
    required this.invite,
    required this.members,
    this.plan = Plan.ucretsiz,
    this.disaster,
  });

  bool get isAdmin => myRole == 'admin';
  Member? get me => members.where((m) => m.isMe).firstOrNull;

  /// Aynı çember, başka afet kontrolüyle (afet ekranı yenilemesi)
  CircleDetail afetle(AfetKontrol? k) => CircleDetail(
        id: id,
        name: name,
        myRole: myRole,
        mySharingEnabled: mySharingEnabled,
        invite: invite,
        members: members,
        plan: plan,
        disaster: k,
      );

  factory CircleDetail.fromJson(Map<String, dynamic> j) {
    final c = j['circle'] as Map<String, dynamic>;
    return CircleDetail(
      id: c['id'] as int,
      name: c['name'] as String,
      myRole: c['my_role'] as String? ?? 'member',
      mySharingEnabled: c['my_sharing_enabled'] as bool? ?? true,
      invite: c['invite'] is Map<String, dynamic> ? Invite.fromJson(c['invite'] as Map<String, dynamic>) : null,
      members: (j['members'] as List).map((m) => Member.fromJson(m as Map<String, dynamic>)).toList(),
      plan: c['plan'] is Map<String, dynamic> ? Plan.fromJson(c['plan'] as Map<String, dynamic>) : Plan.ucretsiz,
      // Tasarımda üst düzeyde; çember nesnesinin içinde gelirse de okunur
      disaster: AfetKontrol.jsondan(j['disaster'] ?? c['disaster']),
    );
  }
}

/// Çemberin paketi. Bir abonelik bütün çemberi kapsar; Gold, Pro'nun her şeyini içerir.
class Plan {
  final String tier; // free | pro | gold
  final int historyDays;
  final int maxPlaces;
  final bool drivingReport;

  const Plan({required this.tier, required this.historyDays, required this.maxPlaces, required this.drivingReport});

  /// Eski sunucu plan göndermezse
  static const ucretsiz = Plan(tier: 'free', historyDays: 30, maxPlaces: 30, drivingReport: false);

  bool get pro => tier == 'pro' || tier == 'gold';

  factory Plan.fromJson(Map<String, dynamic> j) => Plan(
        tier: j['tier'] as String? ?? 'free',
        historyDays: (j['history_days'] as num?)?.toInt() ?? 30,
        maxPlaces: (j['max_places'] as num?)?.toInt() ?? 30,
        drivingReport: j['driving_report'] == true,
      );
}

/// Kişinin kendi satın aldığı, hâlâ geçerli aboneliği hangi çemberde (GET /features premium.own).
/// Birden çoksa sunucu üst paketi (Gold) verir.
class KendiAbonelik {
  const KendiAbonelik({required this.cemberId, required this.cemberAdi, required this.platform, this.tier = 'pro', this.jetonOzeti});

  final int cemberId;
  final String cemberAdi;

  /// apple | google
  final String platform;

  /// pro | gold
  final String tier;

  /// Google Play satın alma jetonunun SHA-256 özeti (sunucudaki token_hash). Pro → Gold geçişinde yalnızca
  /// cihazdaki Play hesabında bu jetonla eşleşen abonelik değiştirilir.
  final String? jetonOzeti;

  static KendiAbonelik? fromJson(Object? j) => j is Map<String, dynamic>
      ? KendiAbonelik(
          cemberId: (j['circle_id'] as num).toInt(),
          cemberAdi: j['circle_name'] as String? ?? '',
          platform: j['platform'] as String? ?? '',
          tier: j['tier'] as String? ?? 'pro',
          jetonOzeti: j['token_hash'] as String?,
        )
      : null;
}

/// Gold ön gösterimi: sigorta teklif talebinin açık olup olmadığı ve acente bilgileri (GET /features)
class SigortaAyari {
  final bool available;
  final String? agencyName;
  final String? agencyLicense;
  final String? agencyPhone;
  final List<String> types;

  const SigortaAyari({this.available = false, this.agencyName, this.agencyLicense, this.agencyPhone, this.types = const []});

  factory SigortaAyari.fromJson(Map<String, dynamic> j) => SigortaAyari(
        available: j['available'] == true,
        agencyName: j['agency_name'] as String?,
        agencyLicense: j['agency_license'] as String?,
        agencyPhone: j['agency_phone'] as String?,
        types: (j['types'] as List?)?.whereType<String>().toList() ?? const [],
      );
}

/// Sürüş raporu (Pro): üyenin yolculukları ve özeti
class Yolculuk {
  final DateTime basladi;
  final DateTime bitti;
  final int sureSn;
  final int mesafeM;
  final double? enHizKmh;
  final double? ortHizKmh;

  const Yolculuk({required this.basladi, required this.bitti, required this.sureSn, required this.mesafeM, this.enHizKmh, this.ortHizKmh});

  factory Yolculuk.fromJson(Map<String, dynamic> j) => Yolculuk(
        basladi: DateTime.parse(j['started_at'] as String).toLocal(),
        bitti: DateTime.parse(j['ended_at'] as String).toLocal(),
        sureSn: (j['duration_s'] as num?)?.toInt() ?? 0,
        mesafeM: (j['distance_m'] as num?)?.toInt() ?? 0,
        enHizKmh: (j['max_speed_kmh'] as num?)?.toDouble(),
        ortHizKmh: (j['avg_speed_kmh'] as num?)?.toDouble(),
      );
}

class SurusRaporu {
  final int gun;
  final bool riza;
  final int yolculukSayisi;
  final int toplamM;
  final int toplamSn;
  final double? enHizKmh;
  final List<Yolculuk> yolculuklar;

  const SurusRaporu({required this.gun, required this.riza, required this.yolculukSayisi, required this.toplamM, required this.toplamSn, this.enHizKmh, required this.yolculuklar});

  factory SurusRaporu.fromJson(Map<String, dynamic> j) {
    final o = (j['summary'] as Map<String, dynamic>?) ?? const {};
    return SurusRaporu(
      gun: (j['days'] as num?)?.toInt() ?? 90,
      riza: j['consent'] != false,
      yolculukSayisi: (o['trips'] as num?)?.toInt() ?? 0,
      toplamM: (o['distance_m'] as num?)?.toInt() ?? 0,
      toplamSn: (o['duration_s'] as num?)?.toInt() ?? 0,
      enHizKmh: (o['max_speed_kmh'] as num?)?.toDouble(),
      yolculuklar: ((j['trips'] as List?) ?? const []).map((t) => Yolculuk.fromJson(t as Map<String, dynamic>)).toList(),
    );
  }
}

class Place {
  final int id;
  final int circleId;
  final String name;
  final String icon;
  final double lat;
  final double lng;
  final int radiusM;
  final bool notifyArrive;
  final bool notifyLeave;

  Place({
    required this.id,
    required this.circleId,
    required this.name,
    required this.icon,
    required this.lat,
    required this.lng,
    required this.radiusM,
    required this.notifyArrive,
    required this.notifyLeave,
  });

  factory Place.fromJson(Map<String, dynamic> j) => Place(
        id: j['id'] as int,
        circleId: j['circle_id'] as int,
        name: j['name'] as String,
        icon: j['icon'] as String? ?? 'pin',
        lat: _dbl(j['lat'])!,
        lng: _dbl(j['lng'])!,
        radiusM: j['radius_m'] as int? ?? 150,
        notifyArrive: j['notify_arrive'] as bool? ?? true,
        notifyLeave: j['notify_leave'] as bool? ?? true,
      );
}

class FeedEvent {
  final int id;
  final int circleId;
  final String type;
  final int? actorId;
  final int? refId;
  final String? title;
  final String body;
  final Map<String, dynamic> data;
  final DateTime? createdAt;

  FeedEvent({
    required this.id,
    required this.circleId,
    required this.type,
    required this.actorId,
    required this.refId,
    required this.title,
    required this.body,
    required this.data,
    required this.createdAt,
  });

  factory FeedEvent.fromJson(Map<String, dynamic> j) => FeedEvent(
        id: j['id'] as int,
        circleId: j['circle_id'] as int,
        type: j['type'] as String,
        actorId: j['actor_id'] as int?,
        refId: j['ref_id'] as int?,
        title: j['title'] as String?,
        body: j['body'] as String? ?? '',
        data: j['data'] is Map<String, dynamic> ? j['data'] as Map<String, dynamic> : const {},
        createdAt: _date(j['created_at']),
      );

  /// Akışta gösterilecek metin (başlığı olmayan olaylar için)
  String get display {
    final name = data['name'] ?? '';
    final place = data['place_name'] ?? '';
    switch (type) {
      case 'place_created':
        return tx('$name yeni bir yer ekledi: $place', '$name added a new place: $place');
      case 'arrive':
        return tx('$name vardı: $place', '$name arrived: $place');
      case 'leave':
        return tx('$name ayrıldı: $place', '$name left: $place');
      case 'trip_completed':
        return '$name $body';
      default:
        return [title, body].where((s) => s != null && s.isNotEmpty).join(' · ');
    }
  }
}

class HistoryPoint {
  final double lat;
  final double lng;
  final double? accuracy;
  final double? speed;
  final int? battery;
  final Hareket? activity;
  final DateTime? recordedAt;

  HistoryPoint({required this.lat, required this.lng, this.accuracy, this.speed, this.battery, this.activity, this.recordedAt});

  factory HistoryPoint.fromJson(Map<String, dynamic> j) => HistoryPoint(
        lat: _dbl(j['lat'])!,
        lng: _dbl(j['lng'])!,
        accuracy: _dbl(j['accuracy']),
        speed: _dbl(j['speed']),
        battery: j['battery'] as int?,
        activity: Hareket.apiden(j['activity'] as String?),
        recordedAt: _date(j['recorded_at']),
      );
}

class SosAlert {
  final int id;
  final int userId;
  final String name;
  final double? lat;
  final double? lng;
  final String? message;
  final String status;
  final DateTime? createdAt;

  SosAlert({
    required this.id,
    required this.userId,
    required this.name,
    this.lat,
    this.lng,
    this.message,
    required this.status,
    this.createdAt,
  });

  factory SosAlert.fromJson(Map<String, dynamic> j) => SosAlert(
        id: j['id'] as int,
        userId: j['user_id'] as int,
        name: j['name'] as String? ?? '',
        lat: _dbl(j['lat']),
        lng: _dbl(j['lng']),
        message: j['message'] as String?,
        status: j['status'] as String? ?? 'active',
        createdAt: _date(j['created_at']),
      );
}

// ---------------- Afet modu ----------------

/// Sayı ya da sayı metni (MySQL DECIMAL metin olarak gelebilir)
double? _sayi(dynamic v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v.replaceAll(',', '.')) : null);
int? _tamsayi(dynamic v) => v is int ? v : (v is num ? v.toInt() : (v is String ? int.tryParse(v) : null));
bool _dogru(dynamic v) => v == true || v == 1 || v == '1';
String? _metin(dynamic v) => v is String && v.trim().isNotEmpty ? v : null;

/// AFAD deprem bilgisi. Saatler sunucudan UTC gelir, yerel saate çevrilir.
class Deprem {
  final int id;
  final String source;
  final String? eventId;
  final double magnitude;
  final String? magType;
  final String location;
  final double? lat;
  final double? lng;
  final double? depthKm;
  final DateTime? occurredAt;

  /// Etki yarıçapı; yalnızca afet kontrolüne bağlı depremde dolu
  final int? radiusKm;
  final String attribution;

  const Deprem({
    required this.id,
    this.source = 'afad',
    this.eventId,
    required this.magnitude,
    this.magType,
    required this.location,
    this.lat,
    this.lng,
    this.depthKm,
    this.occurredAt,
    this.radiusKm,
    this.attribution = afadAtfi,
  });

  /// Deprem verisinin tek kaynağı
  static const afadAtfi = 'AFAD Deprem Dairesi Başkanlığı';

  factory Deprem.fromJson(Map<String, dynamic> j, {String? atif}) => Deprem(
        id: _tamsayi(j['id']) ?? 0,
        source: _metin(j['source']) ?? 'afad',
        eventId: j['event_id']?.toString(),
        magnitude: _sayi(j['magnitude']) ?? 0,
        magType: _metin(j['mag_type']),
        location: _metin(j['location']) ?? '',
        lat: _sayi(j['lat']),
        lng: _sayi(j['lng']),
        depthKm: _sayi(j['depth_km']),
        occurredAt: _date(j['occurred_at']),
        radiusKm: _tamsayi(j['radius_km']),
        attribution: _metin(j['attribution']) ?? atif ?? afadAtfi,
      );

  /// "5,2" (Türkçe) / "5.2" (İngilizce)
  String get buyuklukMetni {
    final m = magnitude.toStringAsFixed(1);
    return Dil.ingilizce ? m : m.replaceAll('.', ',');
  }
}

/// Yanıtla birlikte gönderilen konum (yalnızca yanıt satırında saklanır). Sunucu paylaşımı kapalı
/// üyeninkini (kendisi değilse) null döndürür. Zamanı yanıtın zamanıdır ([AfetUye.respondedAt]).
class AfetKonumu {
  final double lat;
  final double lng;
  final double? accuracy;

  const AfetKonumu({required this.lat, required this.lng, this.accuracy});

  /// Nesne değilse ya da enlem/boylam eksikse null
  static AfetKonumu? jsondan(Object? j) {
    if (j is! Map) return null;
    final lat = _sayi(j['lat']), lng = _sayi(j['lng']);
    if (lat == null || lng == null) return null;
    return AfetKonumu(lat: lat, lng: lng, accuracy: _sayi(j['accuracy']));
  }
}

/// Afet kontrolünde bir üyenin durumu
class AfetUye {
  final int userId;

  /// Etki alanındaydı (ya da elle başlatıldı): "İyi misin?" soruldu
  final bool asked;

  /// pending | safe | help
  final String status;
  final String? note;
  final DateTime? respondedAt;

  /// Depreme uzaklık; yalnızca konumu paylaşılan üyelerde
  final double? distanceKm;

  /// Yanıt anındaki konum; yalnızca konumu paylaşılan üyelerde (ya da kendisi)
  final AfetKonumu? location;

  const AfetUye({required this.userId, this.asked = false, this.status = 'pending', this.note, this.respondedAt, this.distanceKm, this.location});

  factory AfetUye.fromJson(Map<String, dynamic> j) => AfetUye(
        userId: _tamsayi(j['user_id']) ?? 0,
        asked: _dogru(j['asked']),
        status: switch (j['status']) { 'safe' => 'safe', 'help' => 'help', _ => 'pending' },
        note: _metin(j['note']),
        respondedAt: _date(j['responded_at']),
        distanceKm: _sayi(j['distance_km']),
        location: AfetKonumu.jsondan(j['location']),
      );

  bool get iyi => status == 'safe';
  bool get yardim => status == 'help';
  bool get bekliyor => status == 'pending';
}

/// Çemberin etkin afet kontrolü ("İyi misin?")
class AfetKontrol {
  final int id;

  /// earthquake | manual
  final String trigger;

  /// Deneme: bildirimler "Deneme: " önekiyle gider, ekranda DENEME etiketi
  final bool isTest;
  final DateTime? createdAt;
  final DateTime? endedAt;

  /// Elle başlatan üye
  final int? startedBy;
  final Deprem? earthquake;
  final List<AfetUye> members;
  final int askedCount;
  final int safeCount;
  final int helpCount;
  final int pendingCount;

  const AfetKontrol({
    required this.id,
    required this.trigger,
    this.isTest = false,
    this.createdAt,
    this.endedAt,
    this.startedBy,
    this.earthquake,
    this.members = const [],
    this.askedCount = 0,
    this.safeCount = 0,
    this.helpCount = 0,
    this.pendingCount = 0,
  });

  /// Sunucu nesnesi; null ya da nesne değilse null
  static AfetKontrol? jsondan(Object? j) => j is Map<String, dynamic> && j['id'] != null ? AfetKontrol.fromJson(j) : null;

  factory AfetKontrol.fromJson(Map<String, dynamic> j) {
    final uyeler = ((j['members'] as List?) ?? const []).whereType<Map<String, dynamic>>().map(AfetUye.fromJson).toList();
    final c = j['counts'] is Map ? j['counts'] as Map : const {};
    final sb = j['started_by'];
    return AfetKontrol(
      id: _tamsayi(j['id']) ?? 0,
      trigger: j['trigger'] == 'manual' ? 'manual' : 'earthquake',
      isTest: _dogru(j['is_test']),
      createdAt: _date(j['created_at']),
      endedAt: _date(j['ended_at']),
      startedBy: sb is Map ? _tamsayi(sb['id']) : _tamsayi(sb),
      earthquake: j['earthquake'] is Map<String, dynamic> ? Deprem.fromJson(j['earthquake'] as Map<String, dynamic>) : null,
      members: uyeler,
      // Sayılar gelmezse üye listesinden hesaplanır
      askedCount: _tamsayi(c['asked']) ?? uyeler.where((u) => u.asked).length,
      safeCount: _tamsayi(c['safe']) ?? uyeler.where((u) => u.iyi).length,
      helpCount: _tamsayi(c['help']) ?? uyeler.where((u) => u.yardim).length,
      pendingCount: _tamsayi(c['pending']) ?? uyeler.where((u) => u.asked && u.bekliyor).length,
    );
  }

  bool get elle => trigger == 'manual';
  bool get etkin => endedAt == null;

  /// Soru gidenlerden yanıt verenler. safe/help sayıları sorulmadan yanıt verenleri de içerir;
  /// "yanıt/sorulan" oranı onlarla aşılmasın diye sorulanlardan bekleyenler çıkarılır.
  int get yanitSayisi => (askedCount - pendingCount).clamp(0, askedCount);

  AfetUye? uye(int userId) => members.where((u) => u.userId == userId).firstOrNull;
}

/// Aile buluşma noktası (çember başına en fazla 3)
class BulusmaNoktasi {
  final int id;
  final int? circleId;
  final String name;
  final double lat;
  final double lng;
  final String? note;

  const BulusmaNoktasi({required this.id, this.circleId, required this.name, required this.lat, required this.lng, this.note});

  static const enFazla = 3;

  factory BulusmaNoktasi.fromJson(Map<String, dynamic> j) => BulusmaNoktasi(
        id: _tamsayi(j['id']) ?? 0,
        circleId: _tamsayi(j['circle_id']),
        name: _metin(j['name']) ?? '',
        lat: _sayi(j['lat']) ?? 0,
        lng: _sayi(j['lng']) ?? 0,
        note: _metin(j['note']),
      );
}

/// Resmî açık veriden toplanma alanı
class ToplanmaAlani {
  final int id;
  final String name;
  final String? address;
  final String? district;
  final String? province;
  final double lat;
  final double lng;
  final int? distanceM;
  final String? source;
  final String? license;
  final String? attribution;

  const ToplanmaAlani({
    required this.id,
    required this.name,
    this.address,
    this.district,
    this.province,
    required this.lat,
    required this.lng,
    this.distanceM,
    this.source,
    this.license,
    this.attribution,
  });

  factory ToplanmaAlani.fromJson(Map<String, dynamic> j) => ToplanmaAlani(
        id: _tamsayi(j['id']) ?? 0,
        name: _metin(j['name']) ?? '',
        address: _metin(j['address']),
        district: _metin(j['district']),
        province: _metin(j['province']),
        lat: _sayi(j['lat']) ?? 0,
        lng: _sayi(j['lng']) ?? 0,
        distanceM: _sayi(j['distance_m'])?.round(),
        source: _metin(j['source']),
        license: _metin(j['license']),
        attribution: _metin(j['attribution']),
      );
}

/// GET /assembly-areas yanıtı: en yakın alanlar ve bölgede kayıt olup olmadığı
class ToplanmaSonucu {
  final List<ToplanmaAlani> areas;
  final bool coverage;

  const ToplanmaSonucu({this.areas = const [], this.coverage = false});

  factory ToplanmaSonucu.fromJson(Map<String, dynamic> j) => ToplanmaSonucu(
        areas: ((j['areas'] as List?) ?? const []).whereType<Map<String, dynamic>>().map(ToplanmaAlani.fromJson).toList(),
        coverage: _dogru(j['coverage']),
      );

  /// Gösterilecek alan var
  bool get kapsamVar => coverage && areas.isNotEmpty;
}

/// GET /earthquakes yanıtı
class SonDepremler {
  final List<Deprem> earthquakes;
  final String attribution;

  const SonDepremler({this.earthquakes = const [], this.attribution = Deprem.afadAtfi});

  factory SonDepremler.fromJson(Map<String, dynamic> j) {
    final atif = _metin(j['attribution']) ?? Deprem.afadAtfi;
    return SonDepremler(
      earthquakes: ((j['earthquakes'] as List?) ?? const []).whereType<Map<String, dynamic>>().map((e) => Deprem.fromJson(e, atif: atif)).toList(),
      attribution: atif,
    );
  }
}
