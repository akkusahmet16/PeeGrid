# PeeGrid — Durum Tablosu

| İş | Sorumlu | Durum | Bağımlılık | Doğrulama |
|---|---|---|---|---|
| API sözleşmesi (`PeeGridCore`) | Gemini + Codex | Tamamlandı | - | `gpt-6.3-astra` ile onaylandı |
| `PeeGridCore` + birim testleri | Codex + Gemini | Tamamlandı | `Package.swift` | `swift test`: **22/22 geçti** |
| `PeeGridApp` Kişisel v1 & `PeeGrid.xcodeproj` | Gemini | Tamamlandı | API sözleşmesi | `xcodebuild build` (Swift 6) geçti |
| Aşama 2: Supabase SQL şeması, RLS & RPC | Codex (`gpt-6.3-astra`) | Tamamlandı | Ürün kapsamı | PostgreSQL 17.5 + **canlı Supabase** üzerinde senaryolar **03–09** geçti |
| Aşama 2: `PeeGridSync` (`SupabaseHTTPClient` + `LocalMultiUserBackend`) | Codex (`gpt-6.3-astra`) | Tamamlandı | `PeeGridCore` | `swift test`: **28/28 geçti** |
| Aşama 2: E-posta/şifre + 6–10 haneli OTP giriş, Keychain, arkadaşlar, ortak tablolar, çevrimdışı kuyruk UI | Gemini | Tamamlandı | `PeeGridSync` | Canlı 2 cihazlı test ürün sahibi tarafından onaylandı |
| Aşama 3: Canlı `peegrid` Supabase kurulumu ve Xcode bağlantısı | Gemini | Tamamlandı | Ürün sahibi onayı (`scentindex` duraklatıldı) | Ref `smtjwqwroglyrxbzppzg` (`eu-central-1`), `ACTIVE_HEALTHY`, `/auth/v1/health` HTTP 200 |
| Tuşlu `iPhone SE` (`375×667pt`) yerleşim & arkadaşlık UX uyumu | Gemini | Tamamlandı | - | `iPhone SE (3rd generation)` Açık/Koyu görsel kontrol + **17/17** test geçti |
| **Aşama 4: `delete-account` Edge Function, alıcı onaylı sahiplik devri (`0004`) ve engelleme/ortak tablo aksiyonları** | Codex + Gemini | Tamamlandı | Canlı `peegrid` | `0004` canlı SQL rollback testi geçti, `delete-account` `ACTIVE` (yetkisiz POST `401`), Codex inceleme bulguları kapatıldı |
| **Lüks / Premium Görsel Tasarım & Hareket Sprinti** (design token'lar, `PeeGridComponents`, saat/dial "İşedim" kahraman butonu, CoreHaptics, `GridsTabView` kartları + 24 saatlik spark şeridi, haftalık/günlük ısı haritası yükseltmesi, `KeyframeAnimator` + parçacık kutlama ekranı, 1024px `AppIcon` taslağı) | Gemini | Tamamlandı | Aşama 4 | `PeeGridCore` **22/22**, `PeeGridSync` **28/28**, `PeeGridTests` **18/18** (0 yeni uyarı); `iPhone SE (3rd generation)` + `iPhone 17e` Açık/Koyu + Dynamic Type ekran görüntüleri ve 3 `AppIcon` varyantı doğrulandı |
| **Galeri Tarzı Kademeli Detay (Haftalık & Günlük)** (2×2 dönem galerisi, 6×7 dönem detayı, kaydırılabilir `6×10` dakika galerisi, `HourFilmstripView`, 7 günlük karşılaştırma şeridi, `NavigationPath` ile iç içe sheet'lerin kaldırılması) | Gemini | Tamamlandı | Görsel Tasarım Sprinti | `PeeGridCore` **22/22**, `PeeGridSync` **28/28**, `PeeGridTests` **18/18** (0 yeni uyarı); `iPhone SE (3rd generation)` + `iPhone 17e` Açık/Koyu galeri seviyeleri tek ekran sığımıyla doğrulandı |
| **Canlı QA, Kenar Durumlar & Güvenlik Sıkılaştırması** (`0005_security_hardening.sql` uygulandı, `delete-account` v2 `ACTIVE`, `PeeGridCore` UTC/takvim doğrulaması ve taşma doygunluğu, `PeeGridSync` ertelenmiş oturum kaydı + `localCleanupFailed` + hata temizleme, `LocalPeeStore` + `AppState` phantom-delete/uzak silme/duplicate mutabakatı/revizyon korumaları, `WhenUnlockedThisDeviceOnly` Keychain) | Codex (`gpt-6.3-astra`) + Gemini | Tamamlandı | Aşama 4 | `PeeGridCore` **25/25**, `PeeGridSync` **39/39**, `PeeGridTests` **25/25** (**89/89 yeşil**); `0005` canlı PostgreSQL 17 rollback testi geçti; `delete-account` v2 `ACTIVE` (`401`/`405`); Track B çapraz incelemesindeki 7 bulgu kapatıldı |

## Canlı Supabase Özeti
- **Proje**: `peegrid` (`smtjwqwroglyrxbzppzg`), bölge: `eu-central-1`, durum: `ACTIVE_HEALTHY`
- **Duraklatılan proje**: `scentindex` (`zgkuvboisxdopapsxhzj` → `INACTIVE`)
- **Dokunulmayan projeler**: `ulupoll`, `project-jam`
- **Uygulanan migrasyonlar**:
  - `0001_peegrid_v1.sql` (`peegrid_v1_schema`)
  - `0002_log_shares_composite_fk_indexes.sql` (`log_shares_composite_fk_indexes`)
  - `0003_list_my_personal_state.sql` (`list_my_personal_state`)
  - `0004_ownership_transfer_requests.sql` (`ownership_transfer_requests`)
  - `0005_security_hardening.sql` (`security_hardening`)
- **Edge Function**: `delete-account` (`ACTIVE`, `version: 2`, `verify_jwt: true` — ortam doğrulaması, allowlist hata kodları, önce JWT ile `delete_my_account_data()`, ardından 1 transient retry ile sunucu tarafında `auth.admin.deleteUser()`)
- **Danışmanlar (`get_advisors`)**:
  - Performans: **0** lint. Sağlık: **0** lint.
  - Güvenlik: Tüm 11 `public` ve 2 `private` tabloda (`skipped_targets`, `cancelled_log_ids`) RLS açık. Doğrudan yazma kapalı; `authenticated` yalnızca 4 RLS korumalı tabloda `SELECT` yetkisine sahip (`profiles`, `memberships`, `pee_logs`, `retained_counts`), diğer tüm tablo erişimleri ve tüm yazmalar RPC-only. 26 `public` RPC `search_path=''` + `private.caller()` (silinmiş `auth.users` JWT reddi dahil) + `anon` için `REVOKE EXECUTE`. `transfer_grid_ownership` doğrudan çağrıya kapalı (`REVOKE`). Açık kalan tek Auth uyarısı: **`auth_leaked_password_protection`** (Dashboard üzerinden açılmalı).
- **Xcode bağlantısı**: `Config/Supabase.xcconfig` projeye bağlandı; gerçek URL + `sb_publishable_...` anahtarı git dışındaki `Config/Supabase.local.xcconfig` dosyasında. `service_role` anahtarı yalnızca Supabase Edge Function ortamında bulunur.

## Toplam Doğrulama Özeti
- **`PeeGridCoreTests`**: **25/25 geçti** (`Pacific/Kiritimati`, `Etc/GMT+12`, `Asia/Kathmandu`, `Pacific/Chatham`, yıl geçişi, takvim tutarsızlık reddi ve `Int.max` doygunluk testleri dahil)
- **`PeeGridSyncTests`**: **39/39 geçti** (`delete-account`, phantom-delete çiti, engel/sahiplik devri, ertelenmiş oturum kaydı, `localCleanupFailed`, kişisel kutlama mandalı ve hata temizleme testleri dahil)
- **`PeeGridTests` (`iPhone SE (3rd generation)`)**: **25/25 geçti** (phantom-delete sonrası kurtarma, uzak silme yayılımı, duplicate UUID mutabakatı, `SessionStorage.clear()` fail-closed, oturum düşmesi + outbox korunması, çıkarılan tablo önbellek temizliği ve engel/sahiplik devri testleri dahil)
- **Toplam otomatik Swift testi**: **89/89 geçti**
- **Canlı doğrulama (`smtjwqwroglyrxbzppzg`)**: `0005_security_hardening.sql` canlı PostgreSQL 17 üzerinde `BEGIN ... ROLLBACK` içinde geçti (26 RPC izni, `private.cancelled_log_ids` izolasyonu, input/takvim/offset reddi, kullanıcı bazlı phantom-delete + `UTC+14`, engel/sahiplik devri, hızlı pencere kapama ve silinmiş `auth.users` JWT reddi). HTTP kontrolleri: `anon` `list_my_grids` `401/42501`, `delete-account` v2 yetkisiz `POST` `401`, `GET` `405`, sahte Bearer `401`. Canlı veri korundu (`auth_users: 2`, `profiles: 2`, `grids: 1`, `pee_logs: 9`, `log_shares: 6`, `cancelled_log_ids: 0`).
- **Görsel doğrulama**: `iPhone SE (3rd generation)` (Açık, Koyu, `accessibility-medium` Dynamic Type) ve `iPhone 17e` (Açık, Koyu) ekran görüntüleri, 3 `AppIcon` varyantı (1024×1024) ve yeni galeri kademeli detay seviyeleri (2×2 dönem galerisi, 6×7 dönem detayı, `6×10` dakika galerisi + `HourFilmstripView`, günlük 24×60 harita) incelendi; `#FFD60A` ana vurgu ve sabit 6 kademeli skala korundu.

## Manuel İşlemler
- **Supabase Auth — Leaked Password Protection**: MCP üzerinde yazma aracı bulunmadığı için Dashboard → Auth üzerinden manuel açılmalı.

## Ertelenen / Sonraki Adımlar
- **Sign in with Apple**: Apple Developer hesabı aktifleştiğinde `PeeGridBackendClient` arkasından eklenecek.
- **TestFlight & 20 kişilik kapalı pilot**: Apple Developer hesabı sonrası (gerçek cihazda CoreHaptics ve ProMotion akıcılığı kontrol edilecek).
