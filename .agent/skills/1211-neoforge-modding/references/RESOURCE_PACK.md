# Resource Pack Assets（Mod用アセット）

Modは `src/main/resources/assets/<modid>/`（またはDataGen生成先 `src/generated/resources/assets/<modid>/`）にリソースパックと同じ形式のアセットを配置します。

## ディレクトリ構成

```
assets/<modid>/
  blockstates/          # ブロック状態 → モデル対応
  models/
    block/              # ブロックモデル
    item/               # アイテムモデル
  textures/
    block/              # ブロックテクスチャ
    item/               # アイテムテクスチャ
  sounds.json           # サウンド定義
  lang/
    en_us.json          # 言語ファイル（DataGen推奨）
```

## Block Model JSON

### 基本（立方体全方向同じテクスチャ）

```json
{
  "parent": "block/cube_all",
  "textures": {
    "all": "mymod:block/example_block"
  }
}
```

### 柱（上下と横で異なるテクスチャ）

```json
{
  "parent": "block/cube_column",
  "textures": {
    "end": "mymod:block/example_top",
    "side": "mymod:block/example_side"
  }
}
```

### クロス（植物・草など）

```json
{
  "parent": "block/cross",
  "textures": {
    "cross": "mymod:block/example_plant"
  }
}
```

### カスタムジオメトリ（elements）

```json
{
  "parent": "block/block",
  "textures": {
    "particle": "mymod:block/example",
    "texture": "mymod:block/example"
  },
  "elements": [
    {
      "from": [0, 0, 0],
      "to": [16, 8, 16],
      "faces": {
        "down": { "uv": [0, 0, 16, 16], "texture": "#texture" },
        "up":   { "uv": [0, 0, 16, 16], "texture": "#texture" },
        "north":{ "uv": [0, 8, 16, 16], "texture": "#texture" },
        "south":{ "uv": [0, 8, 16, 16], "texture": "#texture" },
        "west": { "uv": [0, 8, 16, 16], "texture": "#texture" },
        "east": { "uv": [0, 8, 16, 16], "texture": "#texture" }
      }
    }
  ]
}
```

### よく使う親モデル

| 親モデル | 用途 |
|---|---|
| `block/cube_all` | 6面同じテクスチャのブロック |
| `block/cube_column` | 柱（上下と横が異なる） |
| `block/cube_bottom_top` | 上下と側面が異なる |
| `block/cross` | 植物（クロスポリゴン2枚） |
| `block/crop` | 作物（7段階成長） |
| `block/tinted_cross` | 色づけ植物（草・葉っぱなど） |
| `block/orientable` | 前面だけ異なる（かまど・ディスペンサー風） |
| `block/orientable_with_bottom` | 前面・下面・側面が異なる |
| `block/template_farmland` | 耕地 |
| `block/template_glass_pane_post` | ガラス板 |

## Item Model JSON

### 基本（インベントリ表示）

```json
{
  "parent": "item/generated",
  "textures": {
    "layer0": "mymod:item/example_item"
  }
}
```

### 手持ちアイテム（剣・ツール）

```json
{
  "parent": "item/handheld",
  "textures": {
    "layer0": "mymod:item/example_sword"
  }
}
```

### 多層テクスチャ（樽・ポーション瓶など）

```json
{
  "parent": "item/generated",
  "textures": {
    "layer0": "mymod:item/bottle",
    "layer1": "mymod:item/bottle_overlay"
  }
}
```

### ブロックアイテム（BlockItem）

```json
{
  "parent": "mymod:block/example_block"
}
```

### 条件付きモデル（custom_model_dataなど）

```json
{
  "parent": "item/generated",
  "textures": {
    "layer0": "mymod:item/example"
  },
  "overrides": [
    {
      "predicate": { "custom_model_data": 1 },
      "model": "mymod:item/example_variant"
    }
  ]
}
```

### よく使う親モデル

| 親モデル | 用途 |
|---|---|
| `item/generated` | 一般的なアイテム（平置き表示） |
| `item/handheld` | 手持ちツール・武器（斜め表示） |
| `item/handheld_rod` | 釣竿・スティック類 |
| `item/bow` | 弓（引き具合アニメーションあり） |
| `item/shield` | 盾（ブロックングアニメーションあり） |
| `item/trident` | トライデント |
| `item/generated` + `layer0`/`layer1` | 多層テクスチャ |

## BlockState JSON

### variants（プロパティごとにモデルを切り替え）

```json
{
  "variants": {
    "facing=north": { "model": "mymod:block/example_block", "y": 0 },
    "facing=east":  { "model": "mymod:block/example_block", "y": 90 },
    "facing=south": { "model": "mymod:block/example_block", "y": 180 },
    "facing=west":  { "model": "mymod:block/example_block", "y": 270 }
  }
}
```

### multipart（複数モデルを組み合わせ）

フェンス・火・接続ブロックなどで使用：

```json
{
  "multipart": [
    { "apply": { "model": "mymod:block/fence_post" } },
    {
      "when": { "north": "true" },
      "apply": { "model": "mymod:block/fence_side", "uvlock": true }
    },
    {
      "when": { "east": "true" },
      "apply": { "model": "mymod:block/fence_side", "y": 90, "uvlock": true }
    }
  ]
}
```

## Texture（テクスチャ画像）

- **フォーマット**: PNG（RGBA or RGB）
- **推奨サイズ**: 16x16、32x32、64x64、128x128（2のべき乗）
- **配置**: `assets/<modid>/textures/block/` または `textures/item/`
- **命名**: 小文字スネークケースのみ（`example_block.png`）

### アニメーション（MCMETA）

```json
{
  "animation": {
    "frametime": 2,
    "frames": [0, 1, 2, 3, 2, 1]
  }
}
```

`example_block.png.mcmeta` として同じディレクトリに配置。

- `frametime` — 1フレームのティック数（デフォルト1 = 0.05秒）
- `frames` — フレームインデックスの配列。省略すると順番再生。
- `interpolate` — `true` でフレーム間補完。

## sounds.json（サウンド定義）

```json
{
  "block.mymod.example_block.place": {
    "sounds": [
      "mymod:block/example_place"
    ],
    "subtitle": "subtitles.block.mymod.example_block.place"
  },
  "item.mymod.example_item.use": {
    "sounds": [
      { "name": "mymod:item/example_use", "pitch": 1.2 }
    ]
  }
}
```

- サウンドファイル: `assets/<modid>/sounds/` に `.ogg` 形式で配置。
- `subtitle` — アクセシビリティ用字幕キー。`LanguageProvider` で翻訳登録する。

## Languageファイル

`assets/<modid>/lang/en_us.json`:

```json
{
  "block.mymod.example_block": "Example Block",
  "item.mymod.example_item": "Example Item",
  "subtitles.block.mymod.example_block.place": "Block placed"
}
```

**DataGenで生成するのが推奨**（`LanguageProvider` を使用）。手書きJSONはミスの元。

## DataGenとの関係

実務では以下のProviderで上記JSONを自動生成する：

- `BlockStateProvider` → `blockstates/` + `models/block/`
- `ItemModelProvider` → `models/item/`
- `LanguageProvider` → `lang/`

`BlockModelProvider` / `SoundDefinitionsProvider` も存在するが、比較的小規模Modでは手書きで十分なことも多い。

## 検証スクリプト

ビルド前にバンドルされた検証スクリプトでモデル・テクスチャの参照ミスを捕捉します：

```bash
./scripts/validate-resource-pack.sh --root src/main/resources

# 警告をエラーとして扱う厳格モード:
./scripts/validate-resource-pack.sh --root src/main/resources --strict
```

チェック内容:
- `pack.mcmeta` と `assets/**/*.json` の JSON 正当性
- モデル `parent` 参照が実在の `.json` に解決すること
- モデル `textures` 参照が実在の `.png` に解決すること
- ブロック状態 `model` 参照が実在の `.json` に解決すること
- アイテム定義 `model` 参照が正しく解決すること（1.21.1 では従来形式を使用）
- `sounds.json` 参照が実在の `.ogg` に解決すること
- フォントプロバイダ `file` 参照が実在のテクスチャに解決すること
- `.png.mcmeta` に対応する `.png` が存在すること
