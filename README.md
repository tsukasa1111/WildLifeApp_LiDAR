# いのしかとーる

動物の足跡を撮影し、位置・環境情報と画像上の足跡マーカーを保存するiOSアプリです。`FootprintCapture27` は調査対象の27版を基にしています。

[改善履歴・計測結果・検証手順・優先バックログ](QUALITY.md)

## 動作環境

- 撮影: LiDARスキャナ、A14 Bionic以降、iOS / iPadOS 18以降を備えた実機
- ビルド: Xcode 16.4以降
- シミュレータ: ビルドと撮影不可時のキャプチャ一覧表示を確認できます。撮影と3D復元は実機が必要です。

## 主な流れ

1. アプリを開き、カメラ権限を許可して撮影します。
2. 足跡の有無、動物、天候、地面の状態などを入力します。
3. 必要に応じて画像を選び、足跡マーカーを配置して保存します。
4. 3Dモデルを生成するか、写真とメタデータを下書きとして保存します。
5. 一覧で動物名、メモ、日付を検索します。詳細から写真と印を見比べたり、点群を表示したり、後から3Dモデルを生成したりできます。

記録はアプリのDocuments内のキャプチャフォルダに保存します。主なファイルは `Images/`、`metadata.json`、`annotated_footprints.jpg`、`footprint_annotations.json`、`Models/` です。

## 3D生成時の点群を確認する

詳細で「点群データを表示」を開きます。RealityKitのObject Captureで再構成した記録では、次のデータを区別します。

- **3D生成時の点群**　保存したUSDZのメッシュ識別子と一致する `Checkpoint/<UUID>/point_cloud.ply` を優先します。対応するファイルがある場合に限ります。
- **写真の特徴点**　[PhotogrammetrySession.PointCloud](https://developer.apple.com/documentation/realitykit/photogrammetrysession/pointcloud) が返す疎な点群です。以前からのファイル名 `ultra_high_density_pointcloud.ply` もこの種類です。
- **対応未確認**　生成元が一致するか分からないファイルは候補として選べます。異なる座標系のデータが混ざらないよう、別々に開きます。

「詳細」では端末により50万〜100万点まで表示します。「軽量」では描画する点を1万〜5万点までに絞ります。詳細データはメモリに残し、視点やズームを保ったまま切り替えられます。「PLY」で、画面上の表示点数にかかわらず選択した元ファイルを共有できます。過去の版で削除されたファイルは復元できません。

これらは3D再構成に伴うデータです。ARKitの深度マップを読む試作画面はメイン画面から開けません。研究データとして扱う前に、実機で座標、縮尺、精度を検証してください。

## ビルド確認

`.github/workflows/ios-build.yml` で保存処理・点群読み込みの回帰検査、iPhone向けの署名なしReleaseビルド、iOSシミュレータ向けビルドを実行します。実機へのインストールと撮影には別途署名と端末が必要です。合成データを使って、検索・写真移動・編集・再起動・点群表示と書き出したJPEGも確認します。手元では次のコマンドでビルドできます。

```sh
xcodebuild -project FootprintCapture27/GuidedCaptureSample.xcodeproj \
  -scheme GuidedCaptureSample \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

実機での撮影手順の基になったAppleの資料: [Discover area mode for Object Capture](https://developer.apple.com/wwdc24/10107/)
