# PeeGrid — Durum Tablosu

| İş | Sorumlu | Durum | Bağımlılık | Doğrulama |
|---|---|---|---|---|
| API sözleşmesi (`PeeGridCore`) | Gemini + Codex | Tamamlandı | - | `gpt-6.3-astra` ile onaylandı |
| `PeeGridCore` + birim testleri | Codex + Gemini | Tamamlandı | `Package.swift` | `swift test`: **22/22 geçti** |
| `PeeGridApp` Kişisel v1 & `PeeGrid.xcodeproj` | Gemini | Tamamlandı | API sözleşmesi | `xcodebuild build` (`iPhone 17e`, Swift 6) geçti |
| Aşama 2: Supabase SQL şeması, RLS & 22 RPC | Codex (`gpt-6.3-astra`) | Tamamlandı | Ürün kapsamı | PostgreSQL 17.5 (PGlite) + **canlı Supabase** üzerinde senaryolar **03–09** geçti |
| Aşama 2: `PeeGridSync` (`SupabaseHTTPClient` + `LocalMultiUserBackend`) | Codex (`gpt-6.3-astra`) | Tamamlandı | `PeeGridCore` | `swift test`: **24/24 geçti** |
| Aşama 2: E-posta/şifre giriş, Keychain, arkadaşlar, ortak tablolar, çevrimdışı kuyruk UI | Gemini | Tamamlandı | `PeeGridSync` | `xcodebuild test` (`iPhone 17e`): **16/16 geçti** |
| **Aşama 3: Canlı `peegrid` Supabase kurulumu ve Xcode bağlantısı** | Gemini | Tamamlandı | Ürün sahibi onayı (`scentindex` duraklatıldı) | Ref `smtjwqwroglyrxbzppzg` (`eu-central-1`), `ACTIVE_HEALTHY`, `/auth/v1/health` HTTP 200, `Info.plist` doğrulandı |

## Canlı Supabase Özeti
- **Proje**: `peegrid` (`smtjwqwroglyrxbzppzg`), bölge: `eu-central-1`, durum: `ACTIVE_HEALTHY`
- **Duraklatılan proje**: `scentindex` (`zgkuvboisxdopapsxhzj` → `INACTIVE`)
- **Dokunulmayan projeler**: `ulupoll`, `project-jam`
- **Uygulanan migrasyonlar**: `0001_peegrid_v1.sql` (`peegrid_v1_schema`), `0002_log_shares_composite_fk_indexes.sql` (`log_shares_composite_fk_indexes`), `0003_list_my_personal_state.sql` (`list_my_personal_state`)
- **Canlı SQL doğrulaması**: `BEGIN ... ROLLBACK` içinde senaryolar **03–09**, RLS, arkadaşlıklar, sahiplik devri, A01/A02 kutlamaları ve hesap silme geçti; doğrulama sonrası `auth.users = 0`.
- **Danışmanlar (`get_advisors`)**:
  - Performans: 2 bileşik FK indeksi eklendi; kalan `unindexed_foreign_keys` **0** (boş tablolarda beklenen `unused_index` INFO kayıtları hariç).
  - Güvenlik: 7 tabloda `rls_enabled_no_policy` (tasarım gereği: doğrudan tablo erişimi kapalı, yalnızca RPC), 22 RPC'de `authenticated_security_definer_function_executable` (tasarım gereği: her RPC'de `search_path=''`, `auth.uid()` kontrolü ve `anon` için `REVOKE EXECUTE`).
- **Xcode bağlantısı**: `Config/Supabase.xcconfig` projeye bağlandı; gerçek URL + `sb_publishable_...` anahtarı git dışındaki `Config/Supabase.local.xcconfig` dosyasında. `service_role` anahtarı hiçbir yerde yok.

## Toplam Doğrulama Özeti
- **`PeeGridCoreTests`**: 22/22 geçti
- **`PeeGridSyncTests`**: 26/26 geçti (6 haneli OTP + `list_my_personal_state` dahil)
- **`PeeGridTests` (`iPhone 17e`)**: 17/17 geçti (çıkış/tekrar giriş kişisel geçmiş geri yükleme dahil)
- **Toplam otomatik Swift testi**: **65/65 geçti**
- **Canlı `Info.plist` kontrolü**: `SUPABASE_URL` ve `SUPABASE_PUBLISHABLE_KEY` genişletildi, konum izni yok, `DEVELOPMENT_TEAM = 99Q44XSMVP` korundu.

## Ertelenen / Sonraki Adımlar
- **Lüks / Premium görsel yeniden tasarım**: Ürün sahibi isteğiyle ertelendi.
- **Sign in with Apple**: Apple Developer hesabı aktifleştiğinde eklenecek.
- **Pilot öncesi bulut tamamlayıcıları**: `auth.users` kimliğini de silen Edge Function, kişisel geçmişi buluttan geri indirme RPC'si ve alıcı onaylı sahiplik devri.
- **E-posta doğrulama notu**: Hızlı pilot kaydı için Supabase Dashboard → Authentication → Providers → Email altında `Confirm email` kapatılabilir.
