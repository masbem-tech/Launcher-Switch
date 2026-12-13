# Nintendo Switch Launcher Compiler (Ryujinx) — Windows GUI

<p align="center">
  <img src="./preview.jpg" alt="Switch Launcher Compiler GUI" width="700" />
</p>

Aplikasi Windows GUI standalone untuk membuat file launcher executable (`.exe`) yang menjalankan file aplikasi **Nintendo Switch** (`.nsp`, `.xci`, `.nro`, `.nca`, `.nso`) secara langsung melalui emulator **Ryujinx** menggunakan path relatif.

> **Catatan:** Repositori ini hanya berisi utilitas pembuat launcher (compiler GUI & skrip rebuild). Tidak ada file game, ROM, firmware, atau decryption keys (`prod.keys` / `title.keys`) yang disertakan.

---

## Fitur Utama

- **Standalone (Tanpa File `.cs` Terpisah):** Template sumber C# untuk Ryujinx sudah tertanam langsung di dalam `Launcher_kompilasi.exe`. *(Jika ingin kustomisasi, letakkan `SwitchLauncher.cs` di folder yang sama sebagai override opsional.)*
- **3 Mode Lokasi Konten:**
  - **Portable (`portable\games\`):** Memindai file `.nsp`, `.xci`, `.nro`, `.nca`, `.nso` di dalam folder portable Ryujinx (`portable\games\[NamaFile.nsp]`).
  - **Folder Games (`games\`):** Untuk struktur `games\[NamaFile.nsp]`.
  - **Path Relatif Kustom:** Input bebas atau browse langsung file target di dalam folder Ryujinx.
- **Opsi Peluncuran Ryujinx:**
  - `Fullscreen (--fullscreen)`
  - `Sembunyikan Kursor (--hide-cursor)`
  - `Keluar via Stik (Select + Start)` menggunakan pemantauan XInput Player 1
- **Icon Multi-Resolusi Hybrid (Fit Tanpa Crop):** Mengonversi `.png`, `.jpg`, `.bmp`, atau `.ico` menjadi `.ico` berisi 7 ukuran (`16–48 px` DIB/BMP 32-bit + AND mask, dan `64–256 px` PNG) secara proporsional tanpa memotong gambar.
- **Rincian Properti Program Windows (Tab Details):** Mengisi *File Description*, *File Version*, *Product Name*, *Product Version*, *Copyright*, *Language* (LCID resmi seperti Indonesia `0x0421`, English US `0x0409`, Bahasa Netral `0x0000`, dll.), *Company*, dan *Comments*.
- **Drag & Drop & Auto-Save Preset:** Seret gambar atau file konten langsung ke jendela GUI; pengaturan terakhir tersimpan di `%LocalAppData%\SwitchLauncherCompiler\settings.ini`.

---

## Daftar File

| File | Fungsi |
| :--- | :--- |
| `Launcher_kompilasi.exe` | Aplikasi GUI utama (standalone) untuk mengompilasi launcher `.exe`. |
| `Rebuild_Launcher_kompilasi.bat` | Skrip opsional untuk mengompilasi ulang `Launcher_kompilasi.exe` dari kode sumber. |
| `icon.png` | Ikon default dari folder root yang otomatis dimuat oleh GUI. |
| `Launcher_readme.pdf` | Panduan pemakaian versi PDF. |

---

## Persyaratan Sistem

- Windows 10 / Windows 11 (64-bit atau 32-bit).
- **.NET Framework v4.0.30319** (bawaan Windows) dengan `csc.exe` di `C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe` (atau `Framework\`).
- Saat menjalankan file `.exe` hasil kompilasi, tempatkan bersama `Ryujinx.exe` di folder root Ryujinx:

```text
Folder_Ryujinx/
├── Ryujinx.exe
├── MyAppLauncher.exe                <-- Output launcher hasil kompilasi
└── portable/
    ├── Config.json
    └── games/
        └── MyContent.nsp            <-- File konten (.nsp / .xci / .nro)
```

---

## Cara Pakai

1. Jalankan **`Launcher_kompilasi.exe`**.
2. Pilih mode lokasi (`Portable`, `Folder Games`, atau `Path Relatif Kustom`) lalu ketik atau pilih file target.
3. Masukkan nama output `.exe` (atau klik **`= Nama Game`**) dan pilih opsi Ryujinx (`--fullscreen`, `--hide-cursor`, `Select + Start`).
4. Atur ikon (default `icon.png` atau `Browse...`) serta isi properti program Windows.
5. Klik **`Kompilasi Launcher (.exe)`**, lalu pindahkan file `.exe` hasil kompilasi ke folder root Ryujinx.

### Rebuild GUI Compiler (Opsional)

Jika Anda memodifikasi kode sumber di dalam `Rebuild_Launcher_kompilasi.bat`:
1. Tutup `Launcher_kompilasi.exe` jika sedang terbuka.
2. Jalankan `Rebuild_Launcher_kompilasi.bat` (mendukung flag CLI `--launch` dan `--no-pause`).

---

## Disclaimer

Proyek ini dibuat semata-mata sebagai alat bantu kompilasi launcher untuk emulator Ryujinx. Pengguna bertanggung jawab penuh atas legalitas konten dan file cadangan pribadi yang digunakan bersama emulator.
