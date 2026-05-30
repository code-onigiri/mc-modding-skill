# データパックリファレンス（Modder 向け）

Mod はデータパック JSON（レシピ、ルートテーブル、タグ、進捗など）を内包する場合があります。また、バニラのデータパック形式を理解していないと正しく連携できません。
このドキュメントは Minecraft 1.21.x のデータパック形式に焦点を当て、Modder が知るべき内容をまとめます。

---

## パックメタデータ（1.21.x）

1.21 / 1.21.1 では `pack_format` は `48` です。

---

## ディレクトリ構成（1.21.x）

```
my-datapack/
├── pack.mcmeta
└── data/
    └── <namespace>/           ← 自分のパック名（例: mypack）
        ├── function/            ← 1.21 では単数形
        │   ├── main.mcfunction
        │   └── tick.mcfunction
        ├── advancement/
        │   └── custom_advancement.json
        ├── recipe/                ← 1.21 では単数形
        │   └── custom_recipe.json
        ├── loot_table/            ← 1.21 では単数形
        │   └── custom_loot.json
        ├── predicate/
        │   └── is_night.json
        ├── item_modifier/
        │   └── add_name.json
        └── tags/
            ├── block/             ← 1.21 では単数形
            │   └── climbable.json
            ├── entity_type/
            │   └── bosses.json
            └── function/          ← 1.21 では単数形
                ├── load.json      ← /reload 時に実行
                └── tick.json      ← 毎 tick 実行
```

> **重要**: 1.21.1 では `function/`、`recipe/`、`loot_table/`、`tags/block/` など**単数形**が正しいです。

---

## `pack.mcmeta`

```json
{
  "pack": {
    "pack_format": 48,
    "description": "My Custom Datapack v1.0"
  }
}
```

---

## 関数タグ（load / tick）

### `data/<namespace>/tags/function/load.json`
```json
{
  "values": [
    "<namespace>:setup"
  ]
}
```

### `data/<namespace>/tags/function/tick.json`
```json
{
  "values": [
    "<namespace>:tick"
  ]
}
```

### `data/<namespace>/function/setup.mcfunction`
```mcfunction
# /reload 時に一度実行
scoreboard objectives add deaths deathCount
scoreboard objectives add kills playerKillCount
tellraw @a {"text":"[MyPack] Loaded!","color":"green"}
```

### `data/<namespace>/function/tick.mcfunction`
```mcfunction
# 毎 tick 実行 — 短く保つこと
execute as @a[scores={deaths=1..}] run function mypack:on_death_check
```

---

## コマンドと関数構文

### execute サブコマンド
```mcfunction
# 連鎖 execute — 条件付きプレイヤーごとのロジックに一般的
execute as @a[gamemode=!spectator] at @s if block ~ ~-1 ~ #minecraft:logs run give @s minecraft:apple

# スコアボードに結果を格納（NBT とスコアボードの橋渡し）
execute store result score @s mypack.health run data get entity @s Health

# in: 別ディメンションで実行
execute in minecraft:the_nether run say This runs in the Nether
```

### Storage NBT（データパックのグローバル状態）
```mcfunction
# Storage は /reload を跨いで持続するネイティブなキーバリューストア
data modify storage mypack:data config.difficulty set value "hard"
data get storage mypack:data config.difficulty

# エンティティデータを Storage にコピー（マクロや関数間の状態共有）
data modify storage mypack:log last_player_pos set from entity @s Pos
```

---

## マクロ

マクロ関数は動的な引数を関数に渡せます。

### マクロ関数の定義
```mcfunction
# マクロ引数: $(name)
$tellraw @a {"text":"Welcome $(name)!","color":"gold"}
$scoreboard players set $(name) points 0
```

### `run function` + `with` で呼び出し
```mcfunction
# Storage から値を渡す
data modify storage mypack:tmp input set value {name:"Steve"}
function mypack:greet with storage mypack:tmp input

# エンティティ NBT から値を渡す
function mypack:greet with entity @p {}
```

---

## 進捗（Advancements）

### `data/<namespace>/advancement/my_advancement.json`
```json
{
  "display": {
    "icon": {
      "id": "minecraft:diamond"
    },
    "title": {"text": "Diamond Hunter"},
    "description": {"text": "Mine your first diamond"},
    "frame": "task",
    "show_toast": true,
    "announce_to_chat": true,
    "hidden": false
  },
  "criteria": {
    "mined_diamond": {
      "trigger": "minecraft:item_picked_up",
      "conditions": {
        "item": {
          "items": ["minecraft:diamond"]
        }
      }
    }
  },
  "rewards": {
    "function": "mypack:on_diamond_obtained",
    "experience": 10
  }
}
```

> **1.21 の変更点**: アイコンは `"id"`、トリガーは `item_picked_up` など。

### 一般的な進捗トリガー
| トリガー | 発火タイミング |
|---------|-------------|
| `minecraft:impossible` | 手動付与専用（決して達成されない） |
| `minecraft:tick` | プレイヤーがオンラインの間毎 tick |
| `minecraft:player_killed_entity` | プレイヤーがエンティティをキル |
| `minecraft:entity_killed_player` | エンティティがプレイヤーをキル |
| `minecraft:item_picked_up` | アイテムを拾う |
| `minecraft:placed_block` | ブロックを設置 |
| `minecraft:inventory_changed` | インベントリが変更 |
| `minecraft:changed_dimension` | ディメンション移動 |
| `minecraft:consume_item` | アイテム消費 |
| `minecraft:location` | 特定の場所にいる |
| `minecraft:recipe_unlocked` | レシピ解禁 |

---

## カスタムレシピ

### 定型クラフト
```json
{
  "type": "minecraft:crafting_shaped",
  "pattern": [
    "DDD",
    "D D",
    "DDD"
  ],
  "key": {
    "D": { "item": "minecraft:diamond" }
  },
  "result": {
    "id": "minecraft:diamond_block",
    "count": 1
  }
}
```

> **注意**: 1.21.1 では `result.id` を使用します。

### 不定形クラフト
```json
{
  "type": "minecraft:crafting_shapeless",
  "ingredients": [
    { "item": "minecraft:wheat" },
    { "item": "minecraft:wheat" },
    { "item": "minecraft:wheat" }
  ],
  "result": {
    "id": "minecraft:bread",
    "count": 2
  }
}
```

### 精錬 / 溶鉱 / 燻製 / 焚き火
```json
{
  "type": "minecraft:smelting",
  "ingredient": { "item": "minecraft:beef" },
  "result": { "id": "minecraft:cooked_beef" },
  "experience": 0.35,
  "cookingtime": 200
}
```

### バニラレシピの無効化
同じパスに空の JSON `{}` を置く：
```json
{}
```
例: `data/minecraft/recipe/piston.json`

### 鍛冶型変換（Smithing Transform）
```json
{
  "type": "minecraft:smithing_transform",
  "template": { "item": "minecraft:netherite_upgrade_smithing_template" },
  "base": { "item": "minecraft:diamond_sword" },
  "addition": { "item": "minecraft:netherite_ingot" },
  "result": { "id": "minecraft:netherite_sword" }
}
```

---

## ルートテーブル

### `data/<namespace>/loot_table/custom_chest.json`
```json
{
  "type": "minecraft:chest",
  "pools": [
    {
      "rolls": { "type": "minecraft:uniform", "min": 3, "max": 8 },
      "entries": [
        {
          "type": "minecraft:item",
          "name": "minecraft:diamond",
          "weight": 5,
          "functions": [
            {
              "function": "minecraft:set_count",
              "count": { "type": "minecraft:uniform", "min": 1, "max": 3 }
            }
          ]
        },
        {
          "type": "minecraft:item",
          "name": "minecraft:gold_ingot",
          "weight": 20
        },
        {
          "type": "minecraft:empty",
          "weight": 30
        }
      ]
    }
  ]
}
```

---

## 述語（Predicates）

### `data/<namespace>/predicate/is_daytime.json`
```json
{
  "condition": "minecraft:time_check",
  "value": { "min": 0, "max": 12000 }
}
```

### 関数での使用
```mcfunction
execute if predicate mypack:is_daytime run say It is daytime!
execute unless predicate mypack:player_has_diamond run tell @s You need a diamond!
```

---

## タグ

### ブロックタグ
```json
{
  "replace": false,
  "values": [
    "minecraft:ladder",
    "minecraft:vine",
    "#minecraft:wool"
  ]
}
```

`"replace": false` で既存タグに追加。`true` で完全上書き（バニラタグには注意）。

---

## インストールとテスト

```bash
# ワールドフォルダに配置
/datapacks/my-datapack/

# zip でも可
/datapacks/my-datapack.zip

# ゲーム内コマンド
/datapack list               # 全データパック一覧
/datapack enable "file/my-datapack"
/datapack disable "file/my-datapack"
/reload                      # 再起動せずにホットリロード
```

---

## 一般的なエラー

| エラー | 原因 | 修正 |
|-------|------|------|
| `Unknown or invalid command` | 関数構文エラー | 空白、セレクタ、末尾の空白を確認 |
| `Datapack did not load` | JSON 不正 | `jq . < file.json` で検証 |
| `pack metadata mismatch` | `pack_format` 誤り | 対象バージョンの `pack_format` を使用 |
| 関数が tick 時に実行されない | tick タグ欠落または名前空間誤り | `tags/function/tick.json` パスを確認 |
| マクロエラー | `$` 行に `with` がない | `with storage/entity/block` を提供 |

---

## 検証スクリプト

データパック更新前にバンドルされた検証スクリプトを実行してください：

```bash
# スキルディレクトリから実行:
./scripts/validate-datapack.sh --root /path/to/datapack

# 警告をエラーとして扱う厳格モード:
./scripts/validate-datapack.sh --root /path/to/datapack --strict
```

チェック内容:
- `pack.mcmeta` と `data/**/*.json` の JSON 正当性
- 旧形式の複数形パス（`loot_tables/`、`tags/blocks/` など）の検出
- `tags/function/load.json` と `tags/function/tick.json` の参照先が実際の `.mcfunction` に解決すること

---

## 参考

- Minecraft Wiki — データパック: https://minecraft.wiki/w/Data_pack
- Minecraft Wiki — 関数: https://minecraft.wiki/w/Function_(Java_Edition)
- Minecraft Wiki — コマンド: https://minecraft.wiki/w/Commands
- パックフォーマット履歴: https://minecraft.wiki/w/Pack_format
- NBT 形式: https://minecraft.wiki/w/NBT_format
- 述語条件: https://minecraft.wiki/w/Predicate
- ルートテーブル形式: https://minecraft.wiki/w/Loot_table
