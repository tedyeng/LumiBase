# DNG 原生 DCP 色彩管線計畫（草案）

狀態：計畫＋離線試作驗證中（2026-11-30）。尚未動 app 程式碼，未 push。

## 問題

LumiBase 目前的 RAW／DNG 顏色來自 Apple CIRAWFilter 的預設轉換：

- `AdobeColorPipeline` 持有 `dcpManager` 屬性但從未呼叫（死引用）。
- `DCPProfileManager.profile(for:)` 在 render 路徑上沒有任何呼叫者；只有 UI 標籤用 `locateDCPProfile` 檢查檔案存在與否。
- `DCPProfileParser` 只解析 ColorMatrix／ForwardMatrix／ProfileToneCurve，未解析 HueSatMap（50938/50939）與 LookTable（50981/50982）。
- 預設 XMP tone curve 為 linear，管線不套用任何預設曲線；預設色調完全由 CIRAWFilter 的 `boostAmount = 1.0` 決定。

結果：XMP 裡的 `CameraProfile`（例如 Adobe Landscape）對輸出像素沒有影響，使用者切換 profile 無感；與 Lightroom 以相同 DNG＋相同 XMP 輸出的結果相比，顏色差距明顯（基準案例 DSC01982：MAE 9.5／255）。

## 目標

對 **DNG 輸入**新增一條原生色彩路徑，照 DNG 規格套用 Adobe DCP 描述檔，使預設渲染接近 Camera Raw／Lightroom 選擇同一描述檔時的結果。非 DNG 的 RAW（ARW 等）維持現行 CIRAWFilter 路徑不變（其 demosaic 與線性化不在本計畫範圍）。

## 管線設計（DNG 路徑）

1. **讀線性 raster**：以 ImageIO／自家 TIFF 讀取器取得 DNG 主影像的線性 RGB（已 demosaic 的 linear DNG），連同標籤：AsShotNeutral、BaselineExposure、BlackLevel／WhiteLevel、CalibrationIlluminant1/2。
   - 注意：DxO 輸出的 DNG 1.7 主影像為 JPEG XL 壓縮（compression 52546），讀取器需支援；ImageIO 在 macOS 26 可解，須實測確認。
2. **正規化與白平衡**：(值 − BlackLevel)／(WhiteLevel − BlackLevel)，乘 AsShotNeutral 的倒數增益，再乘 2^BaselineExposure。
3. **色溫估計與表格插值**：由 AsShotNeutral 推估場景色溫，在 DCP 的雙光源（StdA／D65）矩陣與 HueSat 表之間插值（沿用既有 `DCPProfile` 的插值邏輯，擴充到表格）。
4. **HueSat 修正**：在白平衡後的相機線性 RGB 上轉 HSV，以三線性插值套用插值後的 HueSatMap（Δhue、satScale、valScale）。
5. **矩陣轉換**：ForwardMatrix（插值後）× 相機 RGB → CIE XYZ（D50），再以既有 `sRGBColorMatrix` 內的 D50→sRGB（含 Bradford 適應）矩陣得到線性 sRGB。
6. **LookTable**：在 gamma 編碼後的 sRGB 上轉 HSV 套用 LookTable（依 ProfileLookTableEncoding）。
7. **Tone curve**：DCP 有 ProfileToneCurve 時用它；沒有時用 ACR 預設的 PV2012 film curve（`DCPProfileManager.adobeStandardToneCurve` 的控制點，目前亦為死碼）。
8. 之後接回既有 `AdobeColorPipeline` 的 PV2012 調整（曝光、對比、HSL 等），其輸入改為上述步驟的輸出，而非 CIRAWFilter 的輸出。

## 需要擴充的既有元件

- `DCPProfileParser`：解析 HueSatMapDims／Data（50938/50939 一帶的標籤，含 dims 標籤）、LookTableDims／Data（50981/50982）、ProfileLookTableEncoding；`DCPProfile` 結構加上對應欄位與插值 API。
- `DCPProfileManager`：`profile(for:requestedProfile:)` 需支援 XMP `CameraProfile` 名稱（Adobe Standard／Adobe Color／Adobe Landscape／Camera 系列）到檔案的對應；注意 Adobe Color／Landscape 在新版 ACR 不以散裝 .dcp 形式存在（見「風險」）。
- `RAWImageLoader`：DNG 且啟用原生路徑時，走新讀取器產生線性 CIImage（working space 標記為 linear sRGB），並把 AsShotNeutral／BaselineExposure 寫入 `BaseImageHolder` 供管線使用。
- `AdobeColorPipeline.process`：在步驟 1（曝光）之前插入 DCP 階段（矩陣＋HueSat＋LookTable＋預設曲線），僅對原生 DNG 路徑啟用；以 feature flag（PerformanceSettings）控制，可隨時退回 CIRAW 路徑。

## 驗證方法

- 基準案例：DSC01982-DXO6.dng（DxO linear DNG，ILCE-7RM5）＋其 XMP（CameraProfile=Adobe Landscape、Exposure +0.50 等），對照 Lightroom 輸出 JPG。
- 指標：全圖 MAE（0–255）；另做「只擬合全域增益」後的 MAE，隔離 LR 的曝光編輯對色調的影響，單獨看顏色接近程度。
- 離線試作（Python 參考實作）先行驗證數學，再移植 Swift；Swift 版以同組檔案做輸出對照，數字需與參考實作一致（±1 MAE 內）。

### 離線試作結果（2026-11-30，Python 參考實作）

管線機械面全部打通：JPEG XL 的 DNG 1.7 主影像可解碼；LinearizationTable（1024 項）正確還原線性值（中位數 0.086、p99 0.49，符合日光場景）；AsShotNeutral 白平衡、BaselineExposure +0.35、ForwardMatrix 插值、HueSat 與 LookTable 三線性套用皆可運行，輸出色相與 Adobe 同族（天空 P3 (123,183,225) vs Adobe (117,169,222)）。

但對現有基準照的總 MAE 未勝現行 app 輸出（P3 24.8 vs LumiBase 9.6），且吸收色調差後的殘差亦然（13.5 vs 5.2）。主因是基準不乾淨，而非管線方向錯誤：

- 對照的 LR 輸出用的是 **Adobe Landscape** 描述檔＋整套 develop 編輯（Exposure +0.50、Shadows +50、Highlights −50、Vibrance +10 等）；試作套的是 **Adobe Standard** 且零 develop 編輯。P3 在中低階系統性偏暗（磚牆 63 vs 107）正是缺 Shadows +50 與 ACR 預設曲線的形狀。
- 試作的色相誤差（飽和加權）5.0° vs LumiBase 2.7°、飽和 MAE 15.7 vs 12.8：差距部分來自 Landscape 本身比 Standard 更飽和，以及 LumiBase 那張有套用 XMP 的 Vibrance +10、試作沒有 develop 階段。

**結論：機械驗證通過，色彩準確度未定論。** 需要一張乾淨對照才能判定：同一個 DNG 在 Lightroom 以「全部預設值＋Adobe Standard」輸出。在拿到之前，不應以現有數字調整管線參數（會對著 Landscape＋編輯的目標過擬合）。

### 離線試作結果（續，2026-11-30 晚：取得 Adobe Standard 對照後）

用戶提供同 DNG、同 develop 編輯、僅描述檔改 Adobe Standard 的 LR 輸出（`DSC01982-DXO6_raw-2.jpg`；面板確認 WB As Shot = 5800K／Tint +25，雙光源插值權重定為 0.905）。補充事實：只換描述檔（Landscape→Standard）本身就差 MAE 13.4 — 描述檔是顏色差距的一級來源。

色調不變指標（避開 develop 編輯的色調干擾）對 Adobe Standard 對照：

| 渲染 | 色度 MAE | 色相誤差（飽和像素） |
|---|---|---|
| LumiBase 現行輸出 | 2.98 | 2.99° |
| 試作管線（FM 矩陣＋曲線＋LookTable，不含 HueSat） | 4.26 | **2.80°** |
| 試作管線（含 HueSat，各種布局） | 3.4–7.9 | 3.2–6.6°（皆變差） |

- DCP 標籤結構已由原始 IFD 確認：0xC6F9 = HueSatMapDims **(90, 30, 1)**、0xC6FA/FB = 雙光源 HueSatMapData、0xC6FD = HueSatMapEncoding **0（linear）**、0xC725/26 = LookTableDims/Data。既有 parser 的標籤註解有多處錯誤（例如把 0xC6F8 註為 ProfileName 的十進位寫錯），擴充 parser 時需一併校正。
- **HueSat 是未解問題**：dims、軸序、符號、雙表配對共十餘種組合全部使色相變差；不套 HueSat 反而最好。推測我的 HSV 查表與 ACR 的實作細節有出入（飽和座標定義或套用域）。Swift 階段應對照 Adobe DNG SDK 的 `dng_hue_sat_map` 開源實作逐行核對，不要自行猜測；在核對完成前，HueSat 以 feature flag 預設關閉。
- 色度 MAE 仍落後 LumiBase（4.26 vs 2.98），主因是飽和度分布：試作在飽和像素上平均比對照高 21%（LumiBase 高 15%）— 與 develop 階段的 Vibrance／Saturation 對應方式有關，屬管線後段的 parity 問題，不是 DCP 階段本身。
- ColorMatrix 反矩陣路徑（未做色適應的 naive 版）色相誤差 61°，明確錯誤；ForwardMatrix 路徑為正確主線。

先行證據（2026-11-30）：
- 把 HueSat／LookTable 套在「已渲染的 sRGB 輸出」上：MAE 9.5 → 28.7，明確變差 — 證明表格只能在相機線性空間套用，捷徑不可行。
- 對 LumiBase 輸出做離線擬合（全域曲線＋3×3 矩陣）：MAE 9.5 → 4.0 — 證明差距主要來自曲線與色彩轉換層，本計畫的著力點正確。

## 風險與未決

- **Adobe Color／Landscape 的 DCP 來源**：新版 Camera Raw 不再以散裝 .dcp 提供這兩個描述檔（本機 CameraProfiles 只有 Adobe Standard 與 Camera 系列）。第一階段先支援「有 .dcp 檔」的描述檔（Adobe Standard、Camera 系列、自訂 DCP）；Adobe Color／Landscape 的等效重建（由其 LookTable 性質近似）另案處理。
- **Ted 的使用情境**：Ted 已停訂 Adobe，其機器上可能沒有 CameraRaw 的 DCP 目錄。DCP 可由免費的 Adobe DNG Converter 取得，文件需註明；或考慮隨 app 附帶常用相機的 Adobe Standard DCP（授權問題待查）。
- **JPEG XL DNG 讀取**：需確認 ImageIO 對 DNG 1.7／JPEG XL 的支援度；不行則需自帶解碼（成本大增，需另行評估）。
- **Opcode 與 DxO 既有校正**：DxO DNG 的 raster 已含 DxO 的鏡頭／降噪處理；本管線只接手色彩，不重做其校正。DNG 內的 OpcodeList 本階段忽略。
- 效能：HueSat／LookTable 為逐像素 HSV 轉換＋三線性插值，需以 CIColorCube 或自訂 kernel 實作並在 61MP 圖上量測。

## 分期

1. 離線參考實作＋驗證（本計畫附帶進行中）。
2. Parser 擴充＋單元測試（以 A7R V 的 Adobe Standard DCP 為 fixture）。
3. DNG 線性讀取＋管線接入（feature flag），以基準案例做 A/B。
4. UI：profile 選擇真正連動 render；無對應 DCP 時明確提示。

### Swift 實作結果（2026-11-30 深夜，取代上文 HueSat 未解的結論）

已完成分期 2、3：`DCPProfileParser` 擴充 HueSatMap／LookTable 解析；新增 `DNGDCPColorService`（TIFF 讀取、JPEG XL tile 解碼、DCP 色彩階段）；`RAWImageLoader` 在 DNG＋開關開啟時優先走新管線，失敗自動 fallback CIRAWFilter；開關為 UserDefaults `dcpColorPipelineEnabled`（未設定＝開啟）。Release build 成功，試用版在 `LumiBase-builds/DCP-Trial-20261130/`。

更正與定案：

- **HueSatMapEncoding 的 tag 是 51107（0xC6FB 之後的 0xC6FD 是別的欄位）**；本檔缺此 tag → linear 編碼，上文「0xC6FD = Encoding 0」作廢。
- **HueSat 未解之謎已解**：主因是離線 bench 的 hsv2rgb 條件覆寫 bug（identity table 誤差 0.98；改 band 條件後 1e-15）。對照 RawTherapee `rtengine/dcp.cc` 確認：HueSat 在 ProPhoto 線性空間套用、標準 HSV、trilinear 布局 [hue][sat][val]、矩陣走 DNG SDK neutralToXy 數學 — 修正後 bench 與此一致。
- **HueSat 預設改為 ON**：三張實測中 DJI_0853（curveFit 13.84→8.71）與 DSC02147（chroma 11.39→7.56）含 HueSat 明顯較好；DSC01982 不含 HueSat 略好（屬 develop 階段 parity 範圍）。照規格預設開啟。
- 矩陣採 V3 構造（FM 路徑＋D50 sRGB 矩陣 row-normalize roundtrip）；Swift 版算出的 cameraToXYZ 與 Python 參考實作小數 6 位完全一致，三張色溫 5787K／4966K／4458K 與 LR 顯示（5800K／4950K）吻合。

Swift harness（僅 DCP 基礎階段＋EV，未含 app 的 PV2012 develop 階段）對 LR 輸出的色調不變指標：

| 照片 | hueErr | curveFit MAE | chromaErr | （Python bench 同指標 hueErr／curveFit） |
|---|---|---|---|---|
| DSC01982（Adobe Standard 對照） | 3.90° | 12.67 | 11.28 | 5.02°／11.29（noHS 版） |
| DJI_0853 | 6.93° | 8.94 | 10.50 | 10.33°／13.35 |
| DSC02147 | 5.63° | 14.01 | 21.30 | 7.89°／17.25 |

Swift 版在 DJI 與 2147 兩張全面優於 Python bench。rawMAE 仍高（27–40）是預期的：harness 沒有 develop 編輯（曲線、Highlights/Shadows、Vibrance），app 內由既有 PV2012 階段補上。線性化解碼已逐項核對：Swift raster 各通道 percentiles 與 Python（tifffile）至小數 3–4 位一致。

實作陷阱（已在程式碼註解標明，後人勿再踩）：

1. **ProPhoto 矩陣必須成對**：XYZ→ProPhoto 用 DNG SDK 值時，其反矩陣 [1][1] 是 0.7118741，不是常見 ROMM 公布值的 1.3039675；混用會把綠軸放大約 1.83 倍，整圖偏綠。
2. **JPEG XL tile 解碼**：ImageIO 需要 `kCGImageSourceTypeIdentifierHint = public.jpeg-xl` 才認得裸 JXL codestream；CoreGraphics 無 3 通道 16-bit 整數 context，須畫入 RGBA 16-bit context 再拆通道；bitmap buffer 本身已是 top-first，**不要**再垂直翻轉（翻轉會產生 tile 列帶狀錯位）。
3. CGContext 顏色空間用 tile 影像自身的（Rec.2020 linear），值為 passthrough，不可指定別的空間以免被轉換。

## 後續（2026-11-30 晚）：develop 階段強度校準

試用回饋：Loupe 全管線下 DCP 路徑仍明顯比 LR 暗、色調不同。以完整管線 harness
（loadBaseHolder → renderProcessed → 真實 XMP）拆解後確認：

- 實際生效路徑不是 processDarkroom：NativeHighlightsService 預設開啟，
  Highlights < 0 的照片一律走 PV2012 路徑（process() 步驟 1–9）。
- 量測分解（DSC01982／DJI_0853）：色相誤差僅 3–5°、curveFit 3.5 左右，
  主差距是陰影／中階亮度不足（V 分位比 LR 低約 1.45 倍）與飽和度分布。
  原因：核心 kernels 當初是在 CIRAWFilter 已提亮的 display-referred base 上
  調的，套到 scene-linear 的 DCP base 上，曝光與陰影的反應強度遠不足。
- 修法：ACR 預設曲線烘入 DCP base（commit fed5e0f）；develop 強度按 base
  來源分流校準（AdobeColorPipeline.DevelopCalibration，僅 DCP base 生效：
  曝光 ×4.2、陰影 ×1.6、飽和 ×0.7；CIRAW base 維持原強度，輸出已驗證
  byte-identical）。BaseImageHolder 新增 isDCPBase 旗標傳遞來源。
- 結果（全管線 MAE vs LR）：DSC01982 32.5 → 8.7、DJI_0853 31.6 → 14.4、
  DSC02147 31.7 → 12.0（2147 的 LR 編輯未知，以 01982 相同參數試套）。
  BaselineToneKernel 經實測保留原預設（關閉或改 chroma 都更差）。
- 注意：照片格縮圖走 ThumbnailLoader（內嵌預覽／CIRAW），不在此管線範圍。

## 2026-11-30 後續決定：DNG 預設改回 CIRAWFilter

三張參考照與 ARW 對照徹查後的結論（詳見當日工作紀錄）：

- DNG 線性化解碼經獨立解碼器（LibRaw 解原始 ARW）交叉驗證無誤；Swift 服務與 Python 參考實作在相同操作點數值一致。
- 差距來源是「DCP 規格渲染 ≠ ACR 成品」：Adobe Standard 天空在規格運算下飽和約 0.53，LR 成品約 0.37；試過曲線空間、LookTable 域、gamma 空間套表、DNG 內嵌 ColorMatrix 經典路徑，皆無法重現 ACR。develop 階段另有亮+飽和像素往紫的色相位移（疑曝光 Reinhard 肩部），未修。
- CIRAWFilter 渲染同一批 DxO DNG 的天空為 (207°, S 0.44)，離 LR (211°, 0.37) 更近。

Kit 決定：`dcpColorPipelineEnabled` 預設改為 false，DNG 走 CIRAWFilter；DCP 管線保留為 opt-in 實驗（defaults 設 true 可開）。develop 校準常數只對 DCP base 生效，不受影響。

## 2026-11-30 晚追加：CIRAW 路徑的 LinearRaw DNG 暗部補償（Kit 選「只補亮度」）

診斷：CIRAW 解 DxO 線性 DNG 與解原始 RAW 的差距有三層 —(1) app 整體色調本就比 LR 暗（ARW 亦然，非 DNG 問題）；(2) Sony 天空色相 −5° 是 CIRAW 對線性 DNG 用檔案內嵌 ColorMatrix、對 ARW 用內建 profile 的矩陣差，色溫／tint 都修不了（tint 推天空會壞沙地），不修；(3) DJI 那張額外暗，是暗部被壓（分位比 p1 2.2× → p97 1.04×），主因 CIRAW 對 Bayer 原檔有黑位／增益圖解讀、線性路徑沒有。

修法（commit ef8d98d）：loader 與 NativeHighlightsService 兩處 holder 都依檔案 BaselineExposure 推補償強度 s = clamp((0.35 − BE)/0.35, 0, 1)（Sony BE 0.35 → 0、DJI BE 0 → 1），AdobeColorPipeline.process 起點以 LinearDNGShadowCompKernel（依 max 通道查分位比曲線、等比放大 RGB）套用，native-highlights 重渲路徑也覆蓋。DNGDCPColorService.linearDNGShadowCompensation 只讀 TIFF metadata，非 LinearRaw 回 0。

驗證（harness）：DJI 含編輯渲染 meanV 0.519 → 0.569，與 M3P 原始檔 app 渲染 0.569 完全一致（p50 0.624 vs 0.627、天空 V 0.81 vs 0.82）；Sony 01982／2147 渲染與 v4 byte-identical（MD5 相同）。零編輯時最深暗部（p5–p10）略過補約 15%，屬兩條 CIRAW 設定（loader darkroom vs service PV2012 式）共用一條曲線的折衷，含編輯路徑為準。
