# Alt 生成くん (Alt Assistant App)

Gemini AIを活用して、画像の代替テキスト（Alt Text）を瞬時に生成し、AIと対話できる Android 専用アプリです。

## 概要

「Alt 生成くん」は、視覚情報を言語化する作業をAIの力で効率化します。画像をライブラリから選択またはカメラで撮影するだけで、アクセシビリティに配慮した説明文を生成します。

## スクリーンショット

| 初期画面 | 生成結果画面 |
| :---: | :---: |
| ![初期画面](docs/images/alt-assistant01.webp) | ![生成結果画面](docs/images/alt-assistant02.webp) |

## ダウンロード (Android)

Android 版は以下の Releases ページから最新の APK ファイルをダウンロードしてインストールできます（リリース APK は `arm64-v8a` 対応 Android 端末専用です）。

[最新のAPKをダウンロード](https://github.com/shodoi/alt-assistant-app/releases)

## 主要機能

- **AIによる代替テキスト生成**: Google の Gemini AI が画像を解析し、自然な日本語で説明文を作成します。
- **単一最新モデル対応**: 最新の `gemini-4-hydrogen` モデルを採用し、シンプルで安定した代替テキスト生成・チャット体験を提供します。
- **画像最適化と Gemini Files API 連携**: 画像選択時に Android ネイティブ処理で回転補正・長辺 1536px 縮小・Lossy WebP（品質 80）への一発変換および EXIF 等メタデータの完全除去を行い、単一の MIME タイプ（`image/webp`）として Gemini Files API へ生バイナリで 1 回だけアップロードします。変換完了後はキャッシュ内の元画像一時ファイルを即座に削除し、追加チャットや推論失敗時の再生成ではファイル URI を再利用して画像の再アップロードをゼロにし、リセット・画像変更・画面離脱・API キー変更時にはバックグラウンドでベストエフォート削除を行います。
- **AIチャット機能**: 生成されたテキストに対して、「もっと短くして」「SNSの投稿文にして」など、チャット形式で追加の指示や最新応答の再生成を行えます。
- **選択可能テキストとワンタップコピー**: チャット本文は選択可能テキスト（`SelectableText`）で表示され、部分選択・コピーと Copy ボタンの両方を利用できます。
- **カメラ・ライブラリ対応**: Android の標準画像ピッカーとカメラ撮影に対応し、選択画像の全画面プレビューも行えます。
- **セキュアな設定**: Gemini API キーやカスタム初期プロンプトは端末内の暗号化ストレージ（`flutter_secure_storage` / Android Keystore）に保存されます。

## 特徴

- **Android 専用・軽量設計**: Android（リリースビルドは `arm64-v8a` 単一 ABI）に特化し、R8 によるコード・リソース縮小と Dart デバッグシンボル分離・難読化により APK サイズを抑えています。
- **不安定な通信環境への高い耐性**:
  - Google Play Services 版 `cronet_http` により Android ネイティブの HTTP/2・HTTP/3（QUIC）・接続再利用・システムプロキシに対応（非対応端末では永続 `IOClient` に自動フォールバック）
  - 全 API 操作に 30 秒タイムアウトおよびリセット・画面離脱時の確実な通信中断（`AbortableRequest`）を適用
  - 一時的な通信断やサーバー混雑（HTTP 429 / 502 / 503 / 504）のみ 30 秒枠内で最大 2 回自動リトライ
  - 6 区分（タイムアウト / 通信エラー / API キー無効 / サーバー混雑 / 安全性ポリシー / その他）の分かりやすい日本語エラー表示と機密情報マスク済みの技術詳細ラベルを併記
- **モダンなUI/UX**:
  - 直感的な画像選択（中央エリアのタップからボトムシートで選択）
  - 処理段階（「画像を準備中...」→「画像をアップロード中...」→「Altテキストを生成中...」）のリアルタイム表示
  - システムナビゲーションバーを考慮した SafeArea 設計

## セットアップ

### 必要条件
- [Flutter SDK](https://docs.flutter.dev/get-started/install)
- Android SDK / Android 実機またはエミュレータ
- [Gemini API Key](https://aistudio.google.com/app/apikey)

### インストール
1. リポジトリをクローンします。
   ```bash
   git clone https://github.com/shodoi/alt-assistant-app.git
   ```
2. 依存関係をインストールします。
   ```bash
   flutter pub get
   ```
3. Android デバイスでアプリを起動します。
   ```bash
   flutter run
   ```

## 技術スタック
- **Framework**: Flutter (Dart) — Android 専用
- **AI**: Google Generative AI (`google_generative_ai` / Gemini API・Gemini Files API)
- **Networking**: `cronet_http` (Google Play Services 版 Cronet / フォールバック: `IOClient`), `http` (`AbortableRequest` / `RetryClient`)
- **Storage**: `flutter_secure_storage`
- **Media**: `image_picker`

## ビルドコマンドガイド (Android)

- **デバイス確認**
  ```bash
  flutter devices
  ```
  実行結果の例:
  `A401OP (mobile) • VSVWGMWOQKPJNZFA • android-arm64 ...`
  - 左側 (`A401OP`): **デバイス名**
  - 中央 (`VSVWGMWOQKPJNZFA`): **Device ID** (一意の識別子)

- **検証 (Debug)**
  デバイス名または Device ID を指定して実行します（Debug ビルドは ABI 制限を受けないためエミュレータ等でも検証できます）。
  ```bash
  flutter run -d <Device ID>
  # 例 (ID指定・推奨): flutter run -d VSVWGMWOQKPJNZFA
  # 例 (名前指定):    flutter run -d A401OP
  ```

- **本番 (Release — `arm64-v8a` 専用)**
  R8 によるコード・リソース縮小、Dart のデバッグシンボル分離、および難読化を有効にして `arm64-v8a` 専用 APK をビルドします。リリースビルドには事前署名設定が必要です（未設定時はビルド開始前にエラーで停止します。Debug ビルドおよびユニットテストはリリース鍵なしで実行できます）。
  ```bash
  flutter build apk --release --target-platform android-arm64 --split-debug-info=build/app/outputs/symbols --obfuscate
  # APK 出力先: build/app/outputs/flutter-apk/app-release.apk (arm64-v8a 専用)
  # デバッグシンボル出力先: build/app/outputs/symbols (Git 管理対象外)
  # インストール: flutter install -d <Device ID>
  ```

### リリース署名と Application ID の設定

デフォルトの Application ID は `com.shodoi.alt_assistant_app` です。別環境でビルドしたリリース APK でも同一署名で上書きアップデートできるよう、以下のいずれかの方法でリリース署名を設定してください（環境変数が設定されている場合は環境変数が優先されます）。

1. **プロパティファイルを使う場合（ローカル開発向け）**
   `android/key.properties.example` を `android/key.properties` にコピーし、キーストア情報を設定します（`android/key.properties` および `*.jks` / `*.keystore` / `*.p12` は Git 管理対象外です）。
   ```properties
   storeFile=/path/to/upload-keystore.jks
   storePassword=your-keystore-password
   keyAlias=upload
   keyPassword=your-key-password
   # 必要に応じて Application ID を上書きする場合:
   # applicationId=com.example.custom_app_id
   ```

2. **環境変数を使う場合（CI/CD 向け）**
   ```bash
   export ANDROID_KEYSTORE_PATH=/path/to/upload-keystore.jks
   export ANDROID_KEYSTORE_PASSWORD=your-keystore-password
   export ANDROID_KEY_ALIAS=upload
   export ANDROID_KEY_PASSWORD=your-key-password
   # 必要に応じて Application ID を上書きする場合:
   # export ANDROID_APPLICATION_ID=com.example.custom_app_id
   ```

---
Created with ❤️ by shodoi
