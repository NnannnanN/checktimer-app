# CheckTimer

Android / iOS 向けのバックグラウンド時報アプリ（Flutter + Kotlin / Swift ネイティブ連携）です。
時計の区切りに合わせてバックグラウンドで時報を鳴らし、音楽や動画を再生中の場合は一時的に音量を下げて（ダッキング）から時報・時刻読み上げを行います。

## 主な機能

- **ワンタップで簡単 ON / OFF**: ホーム画面中央の大型ボタンで即座に切り替え可能。Android では常駐通知の「停止」ボタンからもオフにできます。
- **時計基準の間隔設定**: 1 / 5 / 10 / 15 / 30 / 60 分のプリセットと、1〜180 分のカスタム間隔に対応。例: 15 分おきなら毎時 `00` / `15` / `30` / `45` 分に鳴ります。
- **チャイム音 & 日本語時刻読み上げ（TTS）**:
  - チャイムのみ / 音声のみ / 両方（チャイム → 読み上げ）を選択可能
  - チャイム音色は「時報ビープ」「ソフトベル」「ツートーン」の 3 種類を内蔵（`tool/generate_sounds.py` で生成）
  - 読み上げは毎時 00 分が「○時ちょうどです」、それ以外が「○時○分です」
- **自動ダッキング（音楽音量の一時低下）**:
  - 再生中の音楽や動画の音量を下げて時報を鳴らし、再生終了後に自動で元の音量へ戻します
  - 「テスト再生（音量低下の確認）」ボタンでいつでも実機確認が可能
- **おやすみ時間**: 指定した時間帯（例: `23:00`〜`07:00` の日跨ぎも対応）は時報をスキップします。

## 動作の仕組み

### Android (`android/app/src/main/kotlin/com/nnannnann/checktimer_app/`)
- `ChimeForegroundService` (`foregroundServiceType="mediaPlayback"`) と `AlarmManager`（`setExactAndAllowWhileIdle` / 権限未許可時は `setAndAllowWhileIdle` にフォールバック）＋ `Handler` バックアップでバックグラウンド動作します。
- `ChimeAudioPlayer` が `AudioFocusRequest` (`AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK`, `USAGE_ASSISTANCE_NAVIGATION_GUIDANCE`) を取得して他アプリの音楽をダッキングし、再生完了後に必ずフォーカスを解放して元の音量へ戻します。
- 早期起床・大幅遅延・同一スロット二重発火のガードを組み込み、読み上げ時刻はスケジュールされた目標時刻を使用します。
- Android 11+ で日本語 TTS を確実に利用できるよう、`AndroidManifest.xml` の `<queries>` に `android.intent.action.TTS_SERVICE` を宣言しています。

### iOS (`ios/Runner/`)
- `Info.plist` に `UIBackgroundModes: ["audio"]` を設定し、`ChimeEngine` が無音ループ (`Sounds/silence_1s.wav`) を `.playback` + `[.mixWithOthers]` で維持して待機します（待機中は他アプリの音楽音量を下げず、`MPNowPlayingInfoCenter` も操作しないためロック画面の操作を奪いません）。
- 発火時は `DispatchSourceTimer`（`wallDeadline`）で起床し、`beginBackgroundTask` 保護下で `[.mixWithOthers, .duckOthers]` に切り替えてからチャイム / `AVSpeechSynthesizer`（`usesApplicationAudioSession = true`, `ja-JP`）を再生します。
- 再生後は無音プレイヤーを一時停止し、`setActive(false, options: .notifyOthersOnDeactivation)` で他アプリの音量制限を確実に解除してから、稼働中であれば `.mixWithOthers` の待機ループへ復帰します。
- 通話割り込み・オーディオルート変更・時刻変更通知を監視して自動復旧します。

> **iOS 配布に関する注意**: `UIBackgroundModes: audio` と無音ループを使ったバックグラウンド待機は、個人利用・TestFlight 検証向けの方式です。App Store の一般公開審査では無音オーディオ維持が指摘される可能性がある点にご注意ください。

## 構成

- `lib/models/chime_config.dart` — 設定・権限・状態のイミュータブルモデル
- `lib/services/chime_schedule_calculator.dart` — 時計基準スケジュール計算・おやすみ時間・日本語フォーマット
- `lib/services/chime_platform_service.dart` — `MethodChannel` / `EventChannel` ブリッジ（フォールバック永続化付き）
- `lib/state/chime_controller.dart` — 状態管理（`ChangeNotifier`）
- `lib/screens/home_screen.dart` — 1 画面完結の UI
- `tool/generate_sounds.py` — 16-bit 44.1kHz モノラル PCM WAV 生成スクリプト

## ビルド・実行手順

### 必要環境
- Flutter 3.50 以降 / Dart 3.14 以降
- Android: Android Studio / Android SDK（API 35+）、JDK 17+
- iOS: macOS + Xcode（実機検証推奨）

### 依存取得・音源再生成
```bash
flutter pub get
python3 tool/generate_sounds.py
```

### Android 実行 / APK ビルド
```bash
flutter run -d android
flutter build apk --debug
```
初回起動後、通知権限および必要に応じて「正確なアラーム」権限を許可してください。

### iOS 実行（macOS / Xcode）
```bash
flutter run -d ios
```
Xcode で `ios/Runner.xcworkspace` を開き、Signing & Capabilities でご自身の Team を設定して実機へインストールしてください。

### 音楽ダッキングの動作確認手順
1. Spotify / Apple Music / YouTube Music などで音楽を再生します。
2. CheckTimer を開き、「音楽の音量を一時的に下げる」が ON になっていることを確認します。
3. 「テスト再生（音量低下の確認）」をタップし、音楽が一時的に小さくなって時報・時刻読み上げが流れ、終了後に音楽が元の音量に戻ることを確認します。
4. 時報を ON にし、アプリをバックグラウンド（または画面オフ）にしても次の時計区切りで同様に動作することを確認します。

## テスト・静的解析コマンド

```bash
dart analyze
flutter test
(cd android && ./gradlew :app:testDebugUnitTest)
flutter build apk --debug
```

## GitHub Releases での配布

[GitHub Actions ワークフロー](.github/workflows/release.yml) により、`v*` タグのプッシュまたは Actions タブからの手動実行（`workflow_dispatch`）で Android APK と iOS IPA を自動ビルドし、GitHub Releases に公開します。

### 配布ファイル
- `CheckTimer-<tag>-android.apk` — Android 用リリースビルド APK（Secrets 未設定時はデバッグ署名）
- `CheckTimer-<tag>-ios-unsigned.ipa` — iOS 用署名なし IPA（AltStore / SideStore / Sideloadly などでインストール可能）
  - iOS 署名用 Secrets を設定した場合は自動で署名済み `CheckTimer-<tag>-ios.ipa` が出力されます
- `SHA256SUMS.txt` — 各配布ファイルの SHA-256 チェックサム

### 新しいリリースの作成手順
```bash
git tag -a v1.0.1 -m "Release v1.0.1"
git push origin v1.0.1
```
または、GitHub リポジトリの **Actions → Build and Release → Run workflow** からタグ名を指定して実行できます。

### 任意の署名用 GitHub Secrets
未設定でも動作しますが、正式なリリース署名を行いたい場合は **Settings → Secrets and variables → Actions** に以下を登録してください。

#### Android（4項目すべて揃った場合のみリリース署名を有効化）
- `ANDROID_KEYSTORE_BASE64` — `.jks` / `.keystore` ファイルを Base64 エンコードした文字列
- `ANDROID_KEYSTORE_PASSWORD` — キーストアのパスワード
- `ANDROID_KEY_ALIAS` — 鍵エイリアス
- `ANDROID_KEY_PASSWORD` — 鍵パスワード

#### iOS（必須3項目すべて揃った場合のみ署名済み IPA を生成）
- `IOS_CERTIFICATE_BASE64` — `.p12` 配布証明書を Base64 エンコードした文字列
- `IOS_CERTIFICATE_PASSWORD` — `.p12` 証明書のパスワード
- `IOS_PROVISIONING_PROFILE_BASE64` — `.mobileprovision` ファイルを Base64 エンコードした文字列
- `IOS_EXPORT_METHOD`（任意、デフォルト `ad-hoc`）— `ad-hoc` / `development` / `enterprise` / `app-store` など
