# Love Alarm

Aplikasi Flutter Android/iOS dengan Supabase Auth, profil opt-in, sinyal anonim, dan pengaturan Perisai. Aplikasi ini belum meminta akses GPS/Bluetooth atau menjalankan pemindaian latar belakang.

## Siapkan database

Di Supabase Dashboard, buka **SQL Editor**, jalankan isi file `supabase/migrations/20261215000000_initial_schema.sql`, lalu pastikan tidak ada error. Migrasi membuat tabel profil, preferensi privat, sinyal, trigger pembuatan profil saat daftar, dan RLS.

`config/supabase.json` berisi URL dan publishable key untuk build lokal dan sudah dikecualikan dari Git. Publishable key memang untuk aplikasi klien; jangan pernah menambahkan `service_role` key ke aplikasi.

## Jalankan

Di terminal PowerShell pada mesin ini, siapkan lokasi Flutter dan Java:

```powershell
$env:PATH = 'D:\devtools\flutter\bin;' + $env:PATH
$env:PUB_CACHE = 'D:\devtools\pub-cache'
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
```

Gunakan cache Pub pada drive yang sama dengan proyek saat membangun APK.

```sh
flutter pub get
flutter run --dart-define-from-file=config/supabase.json
```

Buat APK debug:

```sh
flutter build apk --debug --dart-define-from-file=config/supabase.json
```

APK tersimpan di `build/app/outputs/flutter-apk/app-debug.apk`. Untuk membangun atau menguji iOS diperlukan macOS dan Xcode.

## Perilaku saat ini

- Pengguna bisa mendaftar/masuk dengan email dan kata sandi Supabase.
- Username bisa diubah dari tab **Saya**; format dan keunikan username divalidasi.
- Profil hanya muncul di daftar Temukan setelah pemiliknya mengaktifkan **Bisa ditemukan**.
- Perisai aktif secara default. Server menolak sinyal ketika Perisai penerima aktif.
- Satu akun hanya dapat mengirim satu sinyal ke akun yang sama. Penerima bisa menyetujui atau menolak.
- Daftar sinyal diperbarui saat layar dibuka atau ditarik untuk refresh; push notification belum dipasang.
- Aplikasi memeriksa GitHub Releases saat dibuka, ketika kembali ke foreground, dan setiap 6 jam selama proses aplikasi aktif. Jika versi rilis lebih baru dari versi terpasang, banner pembaruan muncul dengan tautan unduhan APK (jika release memiliki asset `.apk`) atau halaman rilis.
- Pemeriksaan versi memerlukan repo GitHub publik dan release stabil bertag versi baru, misalnya `v0.1.1`. Ini adalah pemberitahuan di dalam aplikasi; pemberitahuan sistem saat aplikasi ditutup memerlukan layanan push dan konfigurasi server terpisah.
- Pedang tidak melewati Perisai. Radar Jarak, GPS, dan BLE belum aktif; tidak ada koordinat yang disimpan.

## Coba alur dua akun

1. Jalankan migrasi SQL sebelum mendaftar.
2. Buat dua akun. Jika konfirmasi email aktif, verifikasi email lalu masuk.
3. Di akun penerima, aktifkan **Bisa ditemukan** dan matikan **Perisai**.
4. Di akun pengirim, tarik layar Temukan untuk memuat profil, lalu kirim sinyal.
5. Di akun penerima, buka Sinyal untuk menyetujui atau menolak.
