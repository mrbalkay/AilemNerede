# Apple başvuruları — yapıştırmaya hazır metinler

Hazırlayan: Mehmet BALKAY

Bu formlar Apple Developer hesabına giriş ister ve yalnızca **Account Holder** gönderebilir.
App Store Connect API'sinde bu başvurular için uç nokta yoktur. Bu yüzden formları siz
doldurursunuz; metinleri aşağıdan kopyalayın. Formlar İngilizcedir.

Formların içini girişsiz göremedim. Alan adları başka geliştiricilerin aktardıklarına göredir;
formdaki soru farklıysa en yakın metni kullanın.

## 0. Önce yapılması gerekenler (ücretli abonelik için)

Abonelik ürünleri, bunlar tamamlanmadan satışa çıkamaz:

1. **App Store Connect → İş (Business) → Paid Apps Agreement**: sözleşmeyi kabul edin.
   Banka bilgisi (TRY IBAN) ve vergi formlarını (W-8BEN; Türkiye için) doldurun.
2. **App Store Small Business Program** başvurusu:
   https://developer.apple.com/app-store/small-business-program/
   Yıllık geliri 1 milyon doların altındaki geliştiricilerde Apple'ın payı %30 yerine %15'tir.
3. **App Store Connect API anahtarının rolü**: abonelik ve fiyat oluşturmak için **App Manager**
   veya **Admin** olmalı. (Kullanıcılar ve Erişim → Entegrasyonlar → anahtarın rolü.)
4. **In-App Purchase anahtarı (.p8)**: Kullanıcılar ve Erişim → Entegrasyonlar →
   In-App Purchase. Sunucunun Apple satın alımlarını doğrulaması için gereklidir.
   Dosyayı sohbete yapıştırmayın; sunucuya kurulum adımlarını ayrıca veririm.

## 1. Critical Alerts (sessiz modu aşan acil bildirim)

Form: https://developer.apple.com/contact/request/notifications-critical-alerts-entitlement/

**App name / Bundle ID:** Ailem Nerede? / net.balkay.ailemnerede

**App description:**
> Ailem Nerede? is a family safety app for Türkiye. Members of a private, invite-only family
> circle share their location with each other by explicit consent. Any member can trigger an
> SOS, and the app can detect a probable vehicle crash on the member's phone and, if the member
> does not cancel a countdown, alert the rest of the circle.

**Which notifications will be sent as critical alerts:**
> Only two types: (1) an SOS raised manually by a circle member; (2) an unconfirmed crash
> alert, sent when the member's phone detects a probable vehicle crash and the member did not
> cancel the on-device countdown. No location, geofence, arrival, chat, marketing or
> engagement notification will ever be sent as critical.

**Recipients:**
> Only members of the same family circle as the person in distress. Each recipient must
> separately opt in within the app and grant the Critical Alerts permission in the iOS prompt,
> and can turn it off at any time.

**Frequency:**
> Rare and event-driven: expected well under one per user per month. Server-side rate limits
> prevent repeats (at most one critical alert per incident per recipient).

**Why critical alerts are needed:**
> When a family member is in an emergency, for example after a crash or when they press SOS,
> the people who can help are often asleep or have their phone on silent or in a Focus mode.
> A missed alert can delay calling emergency services for an injured or unconscious person.
> We already send these as Time Sensitive notifications, but a Sleep or Do Not Disturb Focus
> that does not allow Time Sensitive notifications, and the ring/silent switch, can still
> silence them. Critical Alerts would be used only for these two life-safety events, never for
> anything else.

Onaydan sonra kodda yapılacaklar (onay gelince bana söyleyin):
- `app/ios/Runner/Runner.entitlements` içine `com.apple.developer.usernotifications.critical-alerts`.
- Uygulama izni yalnızca SOS ve kaza için ister.
- Sunucu, yalnızca `acil` ve `sos` kanallarında `sound: {critical: 1}` gönderir.

## 2. SafetyKit — iPhone'un kendi kaza algılaması

Form: https://developer.apple.com/contact/request/vehicular-crash-events/

**Use case:**
> Family safety. When iPhone Crash Detection detects a severe crash and the user has chosen
> Ailem Nerede? as their crash-detection app, we notify the user's family circle members with
> the crash time and location, so they can check on the person and call for help. This
> complements, and never replaces, Apple's Emergency SOS call. Location and event data are
> shared only with the user's own circle members, who were approved by the user, and are never
> sold or shared with third parties. On devices without Crash Detection we use our own
> on-device accelerometer heuristics.

Bu başvuruda sigortadan hiç söz etmeyin.

## 3. Location Push Service Extension (yalnızca gerekirse)

Önce bulut derlemesinin bu yeteneği otomatik imzalamayla eklemesini deneriz. Apple reddederse:

Form: https://developer.apple.com/contact/request/location-push-service-extension/

> Ailem Nerede? lets people share their location only with family members they have
> explicitly invited and approved. When a circle member requests a member's current location,
> for example when the last known location is stale or during an SOS, our server sends a
> location push so the extension can return one fresh location without the app running
> continuously in the background, which saves battery. Requires Always permission; limited to
> approved circle members; rate-limited server-side.

## 4. Başvuru gerekmeyenler

- **Time Sensitive bildirimler:** başvuru yok; `Runner.entitlements` içinde zaten açık.
- **Abonelik ürünleri, fiyatlar, deneme süresi, inceleme ekran görüntüsü, sunucu bildirim adresi:**
  form yok. GitHub'daki `asc-abonelik` iş akışı bunları App Store Connect API'si ile kurar
  (bkz. `docs/MAGAZA.md`).
