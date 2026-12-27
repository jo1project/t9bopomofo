# 專案協作規則（AGENTS.md）

## TestFlight 版本號規則（重要）

- 本 App 已正式上架 App Store；App Store Connect 要求每次新上傳的 **`MARKETING_VERSION`（`CFBundleShortVersionString`，即前面那組版號）** 必須嚴格大於已上架／已上傳版本。只增加括號內的 `CURRENT_PROJECT_VERSION` 會導致上傳失敗。
- 每次準備推送並觸發 TestFlight（`.github/workflows/testflight.yml`）前，必須自動將 `project.yml` 中全部 3 處 `MARKETING_VERSION` 的最後一位 `+1`（例如 `1.0.8` → `1.0.9` → `1.0.10`），除非使用者明確指定主／次版本號（例如 `1.1.0`）。
- `CURRENT_PROJECT_VERSION` 可一併 `+1` 或維持現狀（CI 會自動遞增）；不要只改 `CURRENT_PROJECT_VERSION` 而忘記改 `MARKETING_VERSION`。
- CI（`Scripts/resolve_next_version.py`）也會查詢 App Store Connect 檢查目前最高版本作為防呆：
  - 若 `project.yml` 的 `MARKETING_VERSION` **已嚴格大於**線上最高版本，CI 會直接採用，**不會重複 `+1`**。
  - 若忘記更新（小於或等於線上最高版本），CI 會自動取線上最高版本將最後一位 `+1`。

## TestFlight 觸發與提交習慣

- 除非使用者要求，不要自行合併到 `main`；直接在目前開發分支推送後以 `gh workflow run testflight.yml --ref <current-branch>` 觸發。
- `git add` 時只加入本次相關檔案，避免誤加 `docs/` 下未追蹤的預覽圖檔。
