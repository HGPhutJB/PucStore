# pucstore

Trình cài IPA cho iOS 12 đã jailbreak (rootful, arm64), gộp sẵn AppSync Unified và AFC2.

## Build
Tab **Actions** → **Build DEB** → tải `pucstore-deb` ở mục Artifacts.

## Thêm app vào kho
Vào **Releases** → tạo release mới, đính kèm file `.ipa` (phần mô tả release là mô tả app), bấm **Publish**.
Workflow **Update source** tự viết lại `repo.json` và `icons/`. Chỉ chia sẻ app bạn có quyền phân phối.

## Giấy phép và ghi công
GPL-3.0. Gồm mã từ [AppSync Unified](https://github.com/akemin-dayo/AppSync) (Karen/あけみ, Linus Yang),
[afc2d-arm64](https://github.com/Cannathea/afc2d-arm64) (saurik, Cannathea) và minizip (zlib).
