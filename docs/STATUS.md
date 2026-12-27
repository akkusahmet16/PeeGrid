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

## Canlı Supabase Özeti
- **Proje**: `peegrid` (`smtjwqwroglyrxbzppzg`), bölge: `eu-central-1`, durum: `ACTIVE_HEALTHY`
- **Duraklatılan proje**: `scentindex` (`zgkuvboisxdopapsxhzj` → `INACTIVE`)
- **Dokunulmayan projeler**: `ulupoll`, `project-jam`
- **Uygulanan migrasyonlar**:
  - `0001_peegrid_v1.sql` (`peegrid_v1_schema`)
  - `0002_log_shares_composite_fk_indexes.sql` (`log_shares_composite_fk_indexes`)
  - `0003_list_my_personal_state.sql` (`list_my_personal_state`)
  - `0004_ownership_transfer_requests.sql` (`ownership_transfer_requests`)
- **Edge Function**: `delete-account` (`ACTIVE`, `version: 1`, `verify_jwt: true` — önce JWT ile `delete_my_account_data()`, ardından sunucu tarafında `auth.admin.deleteUser()`)
- **Danışmanlar (`get_advisors`)**:
  - Performans: **0** indekslenmemiş FK (yalnızca düşük veri hacminde beklenen `unused_index` INFO kayıtları).
  - Güvenlik: Tüm 11 tabloda RLS açık, doğrudan tablo erişimi kapalı (RPC-only), tüm 25+ RPC `search_path=''` + `private.caller()` + `anon` için `REVOKE EXECUTE`. `transfer_grid_ownership` doğrudan çağrıya kapatıldı (`REVOKE`).
- **Xcode bağlantısı**: `Config/Supabase.xcconfig` projeye bağlandı; gerçek URL + `sb_publishable_...` anahtarı git dışındaki `Config/Supabase.local.xcconfig` dosyasında. `service_role` anahtarı yalnızca Supabase Edge Function ortamında bulunur.

## Toplam Doğrulama Özeti
- **`PeeGridCoreTests`**: **22/22 geçti**
- **`PeeGridSyncTests`**: **28/28 geçti** (`delete-account` Edge Function + 4 sahiplik devri RPC sözleşmesi + kabul testleri dahil)
- **`PeeGridTests` (`iPhone SE (3rd generation)`)**: **18/18 geçti** (alıcı onaylı sahiplik devri dahil)
- **Toplam otomatik Swift testi**: **68/68 geçti**
- **Canlı SQL doğrulaması**: `0004` dahil tüm kontroller `BEGIN ... ROLLBACK` içinde geçti; gerçek kullanıcı satırları korundu (`auth_users: 2`, `grids: 1`, `logs: 7`).

## Ertelenen / Sonraki Adımlar
- **Lüks / Premium görsel yeniden tasarım**: Ürün sahibi isteğiyle ertelenmişti; tüm v1 akışları tamamlandığı için artık başlanabilir.
- **Sign in with Apple**: Apple Developer hesabı aktifleştiğinde `PeeGridBackendClient` arkasından eklenecek.
- **TestFlight & 20 kişilik kapalı pilot**: Apple Developer hesabı sonrası.
