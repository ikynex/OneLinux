# OneLinux

Bootloader kilidi kapalı, **KernelSU** (LKM / exploit tabanlı) aktif Android cihazlarda **Gentoo ARM64 (OpenRC)** kök dosya sistemini yönetmek ve başlatmak için geliştirilen açık kaynak Android aracı.

## Referans Hedef Donanım
- **Cihaz:** POCO Pad X1 (`25099RP08G` / `uke`)
- **Çekirdek:** `6.1.157-android14-11` (HyperOS 3.0)
- **Root:** KernelSU (`uid=0`, Jailbreak/LKM modu)
- **Grafik:** `/dev/dri/card0` & `/dev/dri/renderD128`
- **Dokunmatik:** `/dev/input/event11` (`NVTCapacitiveTouchScreen` — Android servislerinden bağımsız)

## Temel İşlevler
1. **Sistem & Donanım Kontrolü:** KernelSU (`uid=0`), SELinux durumu, DRM ve dokunmatik düğümlerini doğrular.
2. **Betik Kurulumu (`onelinux_root.sh`):** APK içine gömülü kök betiğini `/data/local/tmp/onelinux/` dizinine çıkarır.
3. **Gentoo Bağlama (`Launch`):** `gentoo.img` (`ext4` loop) imajını `/data/local/tmp/onelinux_guest` altına `suid,dev,exec` ile bağlar.
4. **Kurtarma (`Recover`):** Tüm `dev/proc/sys` bağlama noktalarını güvenli şekilde (`umount -l`) temizler.

## Sürümleme ve İndirme
Her yeni APK doğrudan **[Releases](../../releases)** sayfasında yayınlanır:
- `v0.0.x` — Erken prototip / test sürümleri *(Pre-release)*
- `v0.1.x` — Wayland / Weston ve otomatik Stage3 yöneticisi sürümleri
- `v1.0.0` — İlk kararlı sürüm

## Uyarı
Bu proje root (`uid=0`) yetkisiyle çekirdek ve dosya sistemi bağlama işlemleri yapar. Deneysel sürümleri kullanmadan önce verilerinizi yedekleyin.
