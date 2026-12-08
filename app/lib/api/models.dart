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

  CircleDetail({
    required this.id,
    required this.name,
    required this.myRole,
    required this.mySharingEnabled,
    required this.invite,
    required this.members,
    this.plan = Plan.ucretsiz,
  });

  bool get isAdmin => myRole == 'admin';
  Member? get me => members.where((m) => m.isMe).firstOrNull;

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

/// Kişinin kendi satın aldığı, hâlâ geçerli Pro aboneliği hangi çemberde (GET /features premium.own)
class KendiAbonelik {
  const KendiAbonelik({required this.cemberId, required this.cemberAdi, required this.platform});

  final int cemberId;
  final String cemberAdi;

  /// apple | google
  final String platform;

  static KendiAbonelik? fromJson(Object? j) => j is Map<String, dynamic>
      ? KendiAbonelik(cemberId: (j['circle_id'] as num).toInt(), cemberAdi: j['circle_name'] as String? ?? '', platform: j['platform'] as String? ?? '')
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
