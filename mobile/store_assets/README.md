# Asset Google Play — Quay Là Dzô (CKH-23)

Bộ asset Play Store và icon launcher Android cho bản 1.0. Phong cách: Flat 2D "Party Night", màu lấy đúng từ `lib/ui/theme.dart` và hình vòng quay từ `lib/ui/wheel.dart`.

## File

| File | Kích thước | Dùng ở đâu |
| --- | --- | --- |
| `play/icon_512x512.png` | 512×512, PNG 24-bit, không alpha | Play Console → App icon |
| `play/feature_graphic_1024x500.png` | 1024×500, PNG 24-bit, không alpha | Play Console → Feature graphic |
| `src/icon.svg`, `src/feature_graphic.svg` | vector | Nguồn của 2 file trên |
| `src/ic_launcher_foreground.svg` | 108dp | Lớp trước của adaptive icon (nội dung nằm trong vòng tròn an toàn 66dp) |
| `src/ic_launcher_legacy.svg` | 48dp | Icon cho Android < 8.0 |
| `../android/app/src/main/res/mipmap-*/ic_launcher*.png`, `mipmap-anydpi-v26/ic_launcher.xml` | mdpi → xxxhdpi | Icon launcher trong app (nền `#10172A` ở `values/ic_launcher_background.xml`) |
| `../android/app/src/main/res/mipmap-*/ic_launcher_round.png`, `mipmap-anydpi-v26/ic_launcher_round.xml` | mdpi → xxxhdpi | Icon tròn (`roundIcon`); PNG legacy cắt tròn từ `ic_launcher.png` (CKH-32) |
| `../android/app/src/main/res/values-v31/styles.xml`, `values-night-v31/`, `drawable*/launch_background.xml` | — | Splash: Android 12+ dùng `windowSplashScreenAnimatedIcon` (lớp trước adaptive icon) trên nền `#10172A`; < 12 dùng `launch_background` cùng nền + icon (CKH-32) |

Ảnh chụp màn hình Play Store không để trong repo (đính kèm trên issue CKH-23), vì phải chụp lại mỗi khi UI đổi.

## Tạo lại

```bash
python3 mobile/store_assets/gen_svgs.py mobile/store_assets/src   # chỉ khi đổi hình/màu
mobile/store_assets/render.sh                                      # SVG → PNG (Play + mipmap)
```

Cần `rsvg-convert` (librsvg) và ImageMagick 7. `render.sh` dùng font Roboto đi kèm Flutter SDK (`bin/cache/artifacts/material_fonts`), nên kết quả không phụ thuộc font của máy.

## Nguồn và giấy phép

- Toàn bộ hình (vòng quay, kim, tia burst, chip) là tác phẩm gốc, vẽ bằng code cho dự án LuckyDrink. Không dùng asset bên thứ ba, không ảnh chụp, không hình chai/lon rượu bia hay người say.
- Font chữ trong feature graphic: **Roboto** (Google, Apache License 2.0), chỉ dùng để xuất ảnh, không đóng gói vào app.
- Chi phí license: 0 đồng.
