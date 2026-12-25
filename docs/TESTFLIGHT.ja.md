# 自分の Apple Developer チームで TestFlight に出す

フォークを自分の（個人の）Apple Developer チームで Archive し、App Store Connect にアップロードして内部 TestFlight で配る手順です。upstream の設定（`com.neighbor.musedive`）は変えません。

## 1. ローカルの xcconfig に頭とチームを書く

`Config/AdvPilot.local.xcconfig`（git には入りません）に次を書きます。見本は `Config/AdvPilot.local.xcconfig.example` です。

```
ADVPILOT_BUNDLE_ID_PREFIX = com.example.yourname
DEVELOPMENT_TEAM = XXXXXXXXXX
// 任意: ホーム画面に出る名前を変える（英字で始まる 3〜12 文字の英数字だけ）
// ADVPILOT_DISPLAY_NAME = MyDive
```

- Release の bundle ID はこの頭から作られます。アプリ `<頭>.musedive`、キーボード `<頭>.musedive.keyboard`、ウィジェット `<頭>.musedive.widgets`。
- `DEVELOPMENT_TEAM` は 3 つのターゲットすべての署名に使われます（Team ID は developer.apple.com の Membership で確認）。
- 表示名はアプリが Spotlight に打ち込んで自分を開くのにも使うため、英数字だけにします。App Store に出る名前は App Store Connect 側で別に決められます。
- Debug ビルド（`Scripts/device.sh`）の bundle ID はこれまでどおり `gg.neighbor.advpilot` 系のままです。

## 2. Identifier を 3 つ登録する

[Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list) で App ID を 3 つ作ります（Xcode の自動署名に任せても作られますが、先に作ると確実です）。

| ターゲット | Bundle ID | Capability |
|---|---|---|
| AdvPilot（アプリ） | `<頭>.musedive` | なし（画面収録の entitlement は Debug だけで使う） |
| AgentFlickKeyboard | `<頭>.musedive.keyboard` | なし |
| AdvPilotWidgets | `<頭>.musedive.widgets` | なし |

続けて [App Store Connect](https://appstoreconnect.apple.com/apps) の「新規 App」で、アプリの Bundle ID（`<頭>.musedive`）を選んで App を作ります。名前は他の App と重ならないものにします。

## 3. Archive してアップロードする

1. Xcode で `AdvPilot.xcodeproj` を開き、スキーム `AdvPilot`、実行先 **Any iOS Device (arm64)** を選ぶ。
2. 必要なら `Config/Info.plist` などの `CFBundleVersion` を前回のアップロードより大きくする（3 つの Info.plist で同じ値にする）。
3. **Product › Archive**。
4. Organizer で **Distribute App › App Store Connect › Upload**。署名は「Automatically manage signing」のままでよい。

アップロード前の確認（署名なし・Release・自分の頭で）:

```bash
xcodebuild -project AdvPilot.xcodeproj -scheme AdvPilot -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build
plutil -p build/DerivedData/Build/Products/Release-iphoneos/AdvPilot.app/Info.plist | grep -E 'CFBundle(Identifier|DisplayName)'
```

## 4. 内部 TestFlight

1. App Store Connect の対象 App › **TestFlight** で、処理が終わったビルドを待つ（数分〜数十分）。
2. **輸出コンプライアンス**の質問に答える。このアプリは Muse との通信に CryptoKit（OS 内蔵）で Noise XX（X25519・AES-GCM・SHA-256）を使うため、`ITSAppUsesNonExemptEncryption` はあえて Info.plist に入れていません。毎回の質問で、自分の状況に合う答えを選んでください。
3. **内部テスト** のグループを作り、自分（App Store Connect のユーザー）を追加してビルドを割り当てる。
4. iPhone の TestFlight アプリからインストールする。

App Store Connect の「App のプライバシー」は `Sources/App/PrivacyInfo.xcprivacy` に合わせ、「その他のユーザーコンテンツ」（画面の文字と画面の画像を Muse に送る）と「オーディオデータ」（話した声を Muse に送る）を、App の機能のため・ユーザーに紐付けない・トラッキングしない、で申告します。
