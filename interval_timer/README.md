# 間歇跑（interval_timer）

跑步用的間歇訓練計時器，Android（Flutter）。

## 功能（v1）

- 設定預備、跑步、休息時間與組數，即時顯示總時間（最後一組後不休息）
- 每次切換階段前 3 秒短嗶三聲，接著長嗶作為開始信號：開始跑步是高音、開始休息是低音、全部完成是三聲長嗶
- 嗶聲以 transient may-duck 取得音訊焦點，音樂只會被壓低音量，不會被暫停
- 計時與嗶聲在前台服務的獨立 isolate 中執行，鎖定螢幕或關閉 App 畫面都會繼續；通知列可暫停、繼續、結束

## 結構

- `lib/workout/workout_plan.dart`：純 Dart 的課表、時間軸、提示音排程、時鐘（有單元測試）
- `lib/service/`：前台服務 TaskHandler、嗶聲產生與播放、UI 端控制器
- `lib/ui/`：設定頁、跑步中頁、完成頁

## 開發

```sh
flutter test
flutter run
```
