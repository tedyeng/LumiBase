# CR3 NavigationFix：前景 queue admission 窄修正（本機驗證版）

## 已修正的範圍

`ThumbnailLoader.loadCameraPreview` 的 RAW、1600px 以上 camera JPEG proxy 改走獨立 OperationQueue，上限 2。原 Filmstrip/Grid queue 的上限公式不變（本機為 6），總共最多 8 個這兩類 decode；不是無界並行。JPEG 來源與 `loadThumbnail` 的 processed／edited 路徑保持原 queue。cache identity、來源版本檢查、取消檢查、processed 路徑既有 in-flight dedup 均未更動。原 camera-preview API 本來沒有 in-flight map，本次沒有假稱新增去重。

這是 camera JPEG proxy，不是 native/full-resolution RAW。沒有移除 full-resolution sharpness、修改持續按住 100%／放開 Fit、裁切幾何、ROI±2、Trash 或 Settings。Loupe neighbor 1600px prefetch 仍共用新的有界 lane，因此不保證 foreground 不會等待其他 Loupe proxy。

## 可重現 RED → GREEN

新增 `CR3ForegroundAdmissionTests.testSelectedProxyDoesNotWaitForQueuedFilmstripAdmission`。真實 CR3 21 張，全部在唯一 scratch 路徑複製：先將 production 背景 queue 暫停 admission，讓 20 個真正的 180px Filmstrip 請求排隊，再選第 21 張 IMG_4285.CR3 的 1600px proxy。沒有假 decode、sleep blocker 或造圖；暫停 admission 是可重複排程控制，不是自然負載效能 benchmark。每張 URL／asset ID 唯一、每種尺寸只發一次，輸出完整 request identity，無 trace 重複 request 配對歧義。

完全相同測試／資料／3 秒 gate：
- Baseline：逾時，背景 queue 21 項，2 個 assertion failures；解除 admission 後 selected ready 3435.38ms。
- Candidate：selected ready 155.37ms，背景仍精確 20 項，測試通過。selected proxy 確實在未釋放 Filmstrip admission 前完成。

`raw-identical-red.log`、`raw-green.log` 保留原始輸出。這證明移除 Filmstrip queue admission 依賴，不能拿人工 gate 的 3435→155ms 宣稱一般箭頭加速同樣幅度。

## 相同實際 Workspace 冷副本箭頭 A/B

每組動態列出並複製 297 CR3；actual WorkspaceView + Filmstrip + InspectionSurface，sharpness ON、histogram OFF、0…16 相鄰 selection；相同 450ms／35ms dwell，app-cache-cold、非 OS-cache-cold。本輪是 hosted model selection，不是實體鍵盤到 compositor latency。

| 16 次相鄰變更 | Baseline | Candidate |
|---|---:|---:|
| first host image median ms |48.19|44.94|
| first host image max ms |164.49|175.88|
| heartbeat max ms |128.06|112.21|
| process CPU peak % |132.2|138.2|
| RSS peak KiB |1017584|1019776|
| readyBeforeSelection=true max ms |50.02|50.58|

兩組 heartbeat 原 gate 250ms 都通過。本輪自然箭頭 max 沒有改善，不能宣稱全部停頓已修好；先前 resident proxy 304.57ms 問題沒有獨立修正。前面的 trial 含 heartbeat RED，全部仍在 evidence 目錄，不挑成綠燈報告。

## 全套測試與限制

指定**實際交付 App** 的 `Contents/Helpers/LumiBaseJPEGROIHelper`，先確認存在、可執行且 strict signature 有效，再跑 full Release。
- Final candidate：294 tests、48 skips、6 assertion failures，76.698s：histogram 1，held rapid-selection geometry 5；不是全套綠燈。
- 同一測試版本、相同 helper 的 baseline full 重跑兩次：294／48 skips／histogram 1 failure。
- Candidate 最後 geometry+ROI focused：15 tests、1 skip、0 failures（18.297s）；其中 ROI 5 tests／0 failures。先前 ROI13 failures 不再出現，確認 helper 環境確實影響先前結果。
- Held geometry full-suite 失敗不能只憑 focused 通過便豁免；歷史上已間歇出現，本輪 candidate 比 baseline 更易出現，因果未隔離。故此 artifact 僅為**queue-admission 實驗驗證版，非全回歸驗收版**。不放寬或移除 assertion。

## Release 與 packaged 實證

實際 Xcode project／App plist 是 1.15.1 (1.15.1)。`docs/1.15.2-darkroom-lumibase-workflow-parity-zhTW.md` 是工作流規劃，不是 plist／版本已升級的證據。本次保留 1.15.1，另用唯一 bundle ID `com.lumibase.LumiBase.FastLibrary.NavigationFix`、App 名稱 `LumiBase Fast Library CR3 Navigation`。Release arm64 App、arm64 helper，ad-hoc 簽章；不是 Developer ID 公證版。

外部 AX/cua capture 回傳空樹／0×0，不能當成功。本次改用 scratch 中、未打包的診斷 dylib，僅允許該唯一 bundle ID，在**實際 signed packaged binary** 內讀 NSApp.windows、呼叫 production OpenFolder／Loupe／Next／Previous notification（與 menu action 相同）、擷取實際 contentView bitmap。沒有重編 app 加測試捷徑，也沒有把 dylib 放入 App/ZIP。

`final-packaged-evidence`：01-workspace 是 visible=true 的 LumiBase v1.15.1；02-loupe 看見 IMG_4260.CR3 的 camera JPEG FIT；03-next 看見不同照片 IMG_4261.CR3；04-previous 回到 IMG_4260.CR3。畫面保留 Native JPEG 5760×3840 full-resolution sharpness overlay。這是實際 packaged window content readback，不是 process alive smoke，也不是外部桌面 compositor／實體按鍵 latency 證明。

原目錄只讀；297 個原檔與驗證副本 SHA-256 全部相同，原目錄 XMP sidecar 0。未刪 cache／prefs／sidecar，未操作使用者既有 App；只終止本輪 exact-path 所有的隔離 probe process。既有 App/ZIP 均未覆寫。較早的廣範圍候選留在 `CR3-NavigationFix-1.15.1-local` 作失敗歷程，**不要把它當最後交付版**。

## 證據與產物

- Evidence：`/Users/kitleong/.hermes/cache/scratch/lumibase-navigation-fix/`
- Final App：`/Users/kitleong/projects/LumiBase-builds/CR3-NavigationFix-1.15.1-raw-only/LumiBase Fast Library CR3 Navigation.app`
- ZIP／hash／完整 bytes 比對 manifest 隨該輸出目錄提供；ZIP 檔名明列 queue-admission-only 與回歸限制。
- 無 push／PR。所有失敗 logs 保留，不以本文件取代實測輸出。
