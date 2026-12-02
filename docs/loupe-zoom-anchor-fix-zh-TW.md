# Loupe 100% 檢視跳到正中央 — 修復說明

## 症狀

在 Loupe／Develop 以左鍵按住（press-and-hold）看 100% 檢視時，偶爾會跳到
照片正中央，而不是滑鼠按下的位置。切換照片後快速按下時更容易發生，
一度懷疑與照片尚未載入完成有關。

## 根因（以 unified log 實測確認）

按下左鍵時手部通常有 1–2 px 的微小移動，AppKit 會立刻送出一個
`mouseDragged` 事件。時序競賽如下：

1. `mouseDown` → `InspectionState.begin()` 以點擊位置算好 center，`held = true`。
2. 畫面尚未重繪成放大狀態前（按下後 0–1 ms 內），drag 事件到達，
   它執行的是**上一份 render 的 closure**，其中 `clampSize` 還是
   fit 尺寸（小於視窗）。
3. drag closure 呼叫 `applyDrag`，其開頭的 `clamp()` 規則是：
   任一軸的顯示尺寸 ≤ 視窗時，該軸回傳 `0.5`。
   → center 被即時寫成 (0.5, 0.5)，100% 檢視跳到正中央。

log 對照：出事的按下，drag 都在 down 後 0–1 ms 到達；drag 在 17 ms
後到達（重繪已完成）的按下則正常。這也解釋了「偶發」與「按太快」
的相關性 — 是重繪時序競賽，不是圖片載入本身。

## 修法（`LoupeView.swift`）

1. **丟棄帶舊幾何的 drag**（主要修復）：drag closure 先以即時狀態
   算出 zoomed display size；若 closure 帶的 `clampSize` 比它小，
   判定為放大前 render 的舊幾何，直接丟棄該 drag。這類事件位移
   只有一兩 px，下一個 drag 會用新幾何，不影響正常拖曳平移。
2. **滑鼠切換 persistent zoom 保留點擊錨點**：雙擊觸發的
   `toggleZoom` 不再無條件把 center 設為 (0.5, 0.5)，改保留
   `begin()` 以點擊位置算出的 center；只有鍵盤 Z（無點擊位置）
   才置中。另外 `InspectionSurface` 在呈現的照片改變時重置
   雙擊配對狀態，避免上一張照片的短按與下一張湊成雙擊。
3. **未就緒幾何的 pending anchor**：按下時若新照片的 frame 幾何
   還是 1×1 佔位，先記住原始點擊點，待真正 frame 呈現後以
   `resolvePendingAnchor()` 補算 center。

## 驗證

- 以 `log stream` 抓 `com.lumibase.inspection` 子系統的 debug log，
  重現步驟：同一張照片、同一偏離中央位置，重複按住／放開。
- 修復前：17 次按下中 3–4 次置中，且置中的次數與 down 後
  0–1 ms 內到達的 drag 事件完全對應；同輪另一組 18 次按下中，
  第 1 次的 ROI 發布紀錄顯示 center 已被改成 (0.5, 0.5)。
- 修復後：同樣節奏重複測試，不再發生置中。
