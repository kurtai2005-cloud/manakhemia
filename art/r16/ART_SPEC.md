# r16 美術包規格（遊美，2026-12-04）

未改工程檔。遊程接入後先出 10–15 秒入引擎預檢；本包附美術預檢片 `previews/r16_viz_preview.mp4`（12 秒，唔係實機）。

## 清單（4/4）

| 檔 | 尺寸 | 接入建議 | 狀態 |
|---|---|---|---|
| `sprites/carry_harvest.png` | 32×32 RGBA | `CarryAnchor (0, 48, 0)`，`CarrySprite.pixel_size = 0.55`，`BILLBOARD_FIXED_Y`，置中。拎起完成再加 0.25s 頭頂跳（Tween 遊程，配 `sfx_furn_pickup`） | PASS |
| `sprites/smoke_stove_sheet.png`（另有 f0–f3） | 192×64（4 格 48×64） | 爐頭煙囪頂，`BILLBOARD_FIXED_Y`，`pixel_size = 0.70`（世界約 33.6×44.8 wu）。循環 0.50s（每格 125ms）。`COOK` 期間播，離態即藏。 | PASS |
| `sprites/bubbles/bubble_{water,carry,cook,hungry,rest}.png` | 各 64×56，沿用現有 need 氣泡金邊海軍框 | 澆水／搬運中／煮飯／肚餓／休息。建議獨立 `BubbleAnchor (0, 72, 0)`（高過搬運圖），`pixel_size = 0.50`（世界約 32×28 wu），`BILLBOARD_FIXED_Y`。同時只出一個。 | PASS 5/5 |
| `sprites/select_ring.png` | 64×64 RGBA 正圓（2026-12-04 15:59 替換；舊 64×32 只留未接入的 `select_ring_64x32_ellipse.png`） | 平放（`rotation_degrees.x = -90`，唔用 billboard），`pixel_size = 0.42` → 世界 **26.9 × 26.9 wu**，`position.y = 1.0`，`scale = (1, 1, 1)`。斜鏡頭自然壓扁，唔好再乘 Z*2。點選判定外擴 **+10 wu**，對齊團絨腳位。 | PASS |

## 唔做（本包）

食盆唔重畫（用現有模型，位置遊程補 `Vector3`）。社區頂欄／寵物卡、浮苔、新種族唔做。r15 室內門對位唔納入 r16。

## 跟手注意

- 搬運圖對齊花槽熟成（綠葉＋紅果），取代而家頭頂粉紅圓點。
- 煙係暖灰煮煙，唔係白蒸氣。
- 氣泡圖示同舊 `bubble_need_*` 同一套框，方便混用。
- 本包以美術稿計 4/4 PASS；入引擎比例、遮擋、光圈同腳位對齊要等遊程接完先評，Note10+ 標 UNVERIFIED。
