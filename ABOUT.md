# About OneLinux

**OneLinux**, başlangıçta Samsung One UI cihazlara yönelik tasarlanan OneOS yaklaşımının, hem Samsung harici ARM64 Android cihazlara (özellikle **POCO Pad X1 / `uke`**) ve **Gentoo Linux** ekosistemine uyarlanmış bağımsız sürümüdür.

## Neden Ayrı Bir Proje?
- Stok OneOS imajları `SM8850` için derlenen `SVE/SVE2` ve `SME` komutlarına bağımlıdır; bu komutları desteklemeyen işlemcilerde çalışmaz.
- OneOS betikleri Samsung `installd`, Knox ve `input.tsp` yollarına sıkı bağlıdır.
- OneLinux, gereksiz üretici bağımlılıklarını temizleyerek standart Linux çekirdek düğümleri (`/dev/dri/card0`, `/dev/input/event11`, `ext4` loop imajı ve Gentoo OpenRC `stage3`) üzerine kurulur.

## Yol Haritası
- [x] `v0.0.0` — Temel APK iskeleti, 1L vektör logosu, KSU/donanım kontrolü ve GitHub Actions otomatik release
- [ ] `v0.0.x` — `MainActivity.kt` içinde canlı sürüm göstergesi ve otomatik `gentoo_stage3.tar.xz` açma
- [ ] `v0.1.0` — DRM/Wayland (Weston) masaüstü başlatıcı ve `event11` dokunmatik eksen kalibrasyonu
- [ ] `v1.0.0` — Kararlı sürüm

## Geliştirici
- **ikynex** — [github.com/ikynex/OneLinux](https://github.com/ikynex/OneLinux)
