# PeeGrid — Durum Tablosu

| İş | Sorumlu | Durum | Bağımlılık | Doğrulama |
|---|---|---|---|---|
| API sözleşmesi (`PeeGridCore`) | Gemini + Codex | Tamamlandı | - | `gpt-6.3-astra` ile onaylandı |
| `PeeGridCore` + birim testleri | Codex + Gemini | Tamamlandı | `Package.swift` | `swift test`: **22/22 geçti** (`computeFromSparseWeeklyCounts` dahil) |
| `PeeGridApp` Kişisel v1 & `PeeGrid.xcodeproj` | Gemini | Tamamlandı | API sözleşmesi | `xcodebuild build` (`iPhone 17e`, Swift 6) geçti |
| **Aşama 2: Supabase SQL şeması, RLS & 22 RPC** | Codex (`gpt-6.3-astra`) | Tamamlandı | Ürün kapsamı | PostgreSQL 17.5 (PGlite): senaryolar **03–09** 2x geçti, 0 indekssiz FK, **22/22 RPC eşleşmesi** |
| **Aşama 2: `PeeGridSync` (`SupabaseHTTPClient` + `LocalMultiUserBackend`)** | Codex (`gpt-6.3-astra`) | Tamamlandı | `PeeGridCore` | `swift test`: **24/24 geçti** (12 HTTP mock + 12 çok kullanıcılı kabul testi) |
| **Aşama 2: E-posta/şifre giriş, Keychain, arkadaşlar, ortak tablolar, çevrimdışı kuyruk UI** | Gemini | Tamamlandı | `PeeGridSync` | `xcodebuild test` (`iPhone 17e`): **16/16 geçti** (`PeeGridAppTests` 15/15 + `PeeGridSmokeTests` 1/1) |
| Aşama 2 `PeeGridApp/` kod incelemesi & düzeltmeler | Codex + Gemini | Tamamlandı | `PeeGridApp` | Kritik/Orta bulgular düzeltildi (`uploadStarted`, `sessionGeneration`, fail-closed çıkış kilidi, `migrateLocalLogs = false`, çevrimdışı üyelik önbelleği) |
| Simülatör görsel doğrulama (açık/koyu tema) | Gemini | Tamamlandı | `xcodebuild build` | `iPhone 17e` açık ve koyu tema ekran görüntüleri doğrulandı (`tabTint` kontrastı dahil) |

## Toplam Doğrulama Özeti
- **`PeeGridCoreTests`**: 22/22 geçti
- **`PeeGridSyncTests`**: 24/24 geçti
- **`PeeGridTests` (`iPhone 17e`)**: 16/16 geçti
- **Toplam otomatik Swift testi**: **62/62 geçti** (0 hata)
- **PostgreSQL 17.5 SQL doğrulaması**: 10 tablo, RLS aktif, `retained_counts` tamamen isimsiz, senaryolar 03–09 2x geçti
- **Gizlilik / Yapılandırma**: `Info.plist` içinde konum izni yok; `DEVELOPMENT_TEAM = 99Q44XSMVP` korundu; mevcut canlı Supabase projelerine (`project-jam`, `scentindex`, `ulupoll`) dokunulmadı.

## Ertelenen / Canlı Bulut Kurulumu Bekleyenler
- **Lüks / Premium görsel yeniden tasarım**: Ürün sahibi isteğiyle ertelendi; sosyal katman canlıya bağlandıktan sonra ayrı tasarım sprinti olarak yapılacak.
- **Sign in with Apple**: Apple Developer hesabı aktifleştiğinde mevcut `PeeGridBackendClient` / `AuthSession` katmanı üzerine ikinci giriş yöntemi olarak eklenecek.
- **Canlı Supabase bağlantısı**: Onay verildiğinde ayrı bir `peegrid` projesi oluşturulacak, `0001_peegrid_v1.sql` uygulanacak, `get_advisors` çalıştırılacak, URL ve publishable anahtarı `Config/Supabase.local.xcconfig` dosyasına yazılacak.
- **Canlı bulut aşamasında tamamlanacak ekler**: `auth.users` kimliğini de silen Edge Function hesap silme uç noktası, kişisel geçmişi buluttan geri indirme RPC’si ve alıcı onaylı sahiplik devri akışı.
