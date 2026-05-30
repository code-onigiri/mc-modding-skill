# Mod アセット用画像生成

Mod に必要なテクスチャ、パックアイコン、リリースバナー、コンセプトアートなどを生成・発注する際、構造化されたブリーフで一貫性とレビュー効率を高めます。このドキュメントはプロンプトスキーマとブリーフ雛型のスキャフォールドスクリプトを提供します。

---

## アセットタイプ

| タイプ | 推奨サイズ | 用途 |
|------|-----------|----------|
| `pack-icon` | 64x64 または 128x128（正方形） | ランチャー / Mod 一覧のアイコン |
| `release-banner` | 1920x400（横長） | CurseForge / Modrinth ヘッダー画像 |
| `block-texture` | 16x16 または 32x32（正方形、シームレス） | ゲーム内ブロックテクスチャ |
| `item-texture` | 16x16 または 32x32（正方形） | ゲーム内アイテムテクスチャ |
| `gui-element` | 可変 | スクリーンショット、パネル、スロット |
| `concept-art` | 1024x1024+ | プロモーションアート、サムネイル |

---

## プロンプトスキーマ

画像生成プロンプトは以下のフィールドで構成します：

1. **スタイル** — `vanilla-faithful`、`cartoon`、`realistic`、`pixel-art`、`low-poly`
2. **被写体** — 画像に描くもの（例：「石に埋め込まれた輝く結晶鉱石」）
3. **配色** — 支配的な色と雰囲気（例：「オレンジの発光アクセントを持つクールブルー」）
4. **構図** — フレーミング、角度、背景（例：「等角投影、暗い洞窟の背景」）
5. **詳細** — 具体的な視覚的要件（例：「シームレスなタイリング、目立つグリッド線なし」）
6. **除外事項** — 避けるべきもの（例：「ウォーターマークなし、テキストなし、人物なし」）

プロンプト例：
```
vanilla-faithful pixel-art style, a 16x16 seamless block texture of 
ancient rune-carved stone with faint blue glowing cracks, 
cool grey palette with cyan emissive accents, 
isometric view, dark background, 
no text, no watermarks, no aliasing
```

---

## ブリーフのスキャフォールド

バンドルスクリプトでレビュー用ブリーフファイルを作成します：

```bash
./scripts/scaffold-asset-brief.sh --type pack-icon --name starforge
./scripts/scaffold-asset-brief.sh --type release-banner --name skylands --out docs/briefs
```

スクリプトは以下のセクションを持つ Markdown ブリーフを出力します：
- 目的
- Minecraft コンテクスト
- 主被写体
- 必須事項 / 避けるべき事項
- 構図
- 配色
- テキスト
- レビューノート（小さなサイズでの可読性、モバイル切り抜き、引き継ぎ先）

画像生成・発注前にテンプレートを埋めてください。

---

## テクスチャワークフロー

1. 目標解像度でベース画像を生成または描画する
2. ブロック / アイテムテクスチャの場合：タイリングプレビューでシームレスを確認する
3. 必要に応じて透明な PNG として書き出す
4. `src/main/resources/assets/<modid>/textures/...` に配置する
5. モデル JSON からテクスチャを参照する（`"textures": { "all": "<modid>:block/my_block" }`）
6. `./scripts/validate-resource-pack.sh --root src/main/resources` を実行してビルド前に参照ミスを捕捉する

---

## 参考

- Minecraft Wiki — リソースパック: https://minecraft.wiki/w/Resource_pack
- ブロックテクスチャスタイルガイド：バニラ 16x16 グリッドに沿い、限定パレットを使用し、遠距離でぼやける過度に複雑なディテールは避ける
