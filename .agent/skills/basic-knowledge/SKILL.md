---
name: basic-knowledge
description: Minecraft Moddingの基本概念。対応バージョン・ModLoader・基本要素の概要。
license: MIT
metadata:
  author: code-onigiri
  version: "2.0.0"
---

## 対応環境

| Version | ModLoader | JDK | 状態 |
|---|---|---|---|
| 1.20.1 | Forge | 17+ | ✅ 対象 |
| 1.21.1 | NeoForge | 21+ | ✅ 対象 |
| 1.17~1.19 | — | — | ⚠️ 参考程度 |
| ~1.12.2 | — | — | ❌ 非対応 |
| 1.21.2~26.x | — | — | ❌ 非対応 |
| Bedrock Edition | — | — | ❌ 対象外 |

Note: 1.21.1の次は26.1となります（バージョン番号が飛びます）。

## 改造の2要素

- **Resource Pack / Data Pack**: テクスチャ・モデル・レシピ・ワールド生成など。DataGenでJavaから生成可能。
- **Java コード**: Block・Item・Entity・Capability など、ゲームロジックの直接実装。

## ✅ やるべきこと

- 対象バージョン（1.20.1 Forge / 1.21.1 NeoForge）の資料に従う
- DataGen で JSON を生成する（手書きはミスの元）
- Resource Pack / Data Pack の仕様を理解してから書く
- GUI のサイズ・位置は定量的に測る

## ❌ やってはいけないこと

- 古いバージョン（~1.12.2）のチュートリアルを鵜呑みにする
- Bedrock Edition 向けに Mod を書こうとする
- Data Pack JSON を手書きして構文エラーを出す（DataGen 推奨）
- GUI レイアウトを「目測」で組む