# Touhou Little Maid — Mod実例

> ソース: `mods-references/TouhouLittleMaid/` | ライセンス: MIT (コード), ARR (アセット)

## 設計パターン別関連

| パターン | 主な着目点 |
|----------|-----------|
| [BE実装](../patterns/BE_IMPLEMENTATION.md) | 標準BE継承、カスタムパケット+IndexDispatch同期 |
| [AI/エンティティ](../patterns/AI_ENTITY.md) | Brain+Activity+Schedule、LLM/TTS/STT AIサービス抽象化 |
| [レンダリング](../patterns/RENDERING.md) | GeckoLib GeoRender + MoLang条件式、BedrockModel互換 |
| [ネットワーク/同期](../patterns/NETWORK_SYNC.md) | IndexベースNetworkHandler(0-58)、カスタムパケット |

## 登録構造

```java
// ネットワーク: Indexベース登録
// 0: MaidModelMessage 1: ChairModelMessage ... 58: TTSAudioToClientMessage
CHANNEL.registerMessage(0, MaidModelMessage.class, ..., Optional.of(PLAY_TO_SERVER));
CHANNEL.registerMessage(1, ChairModelMessage.class, ..., Optional.of(PLAY_TO_SERVER));
// ...
CHANNEL.registerMessage(38, TTSAudioToClientMessage.class, ..., Optional.of(PLAY_TO_CLIENT));
```

- `NetworkHandler` がIndex(0-58)ベースのメッセージレジストリ
- カスタムパケット + 定型処理を1ファイルに集約

## 主要クラス階層

```
EntityMaid (メイドエンティティ本体)
  └─ Brain (AI) + Activity (状態) + Schedule (定期行動)

LLMClient (AIプロバイダ抽象)
  ├─ OpenAILLMClient
  └─ SiliconFlowLLMClient

FunctionCallRegister (LLMアクション定義)
  └─ IFunctionCall

Site (サービス設定)
  ├─ LLMSite / TTSSite / STTSite
  └─ SerializableSite<T> (ポリモーフィックシリアライズ)
```

## 主要ワークフロー

1. **メイドAI**: `Brain` 状態管理 → `Activity` 切替 → `LLMClient` 対話処理 → `FunctionCall` 実行
2. **アニメーション**: GeckoLib `GeoRenderer` + `MoLang条件` → 条件式評価 → アニメーション選択
3. **ネットワーク**: `NetworkHandler.sendToTrackingEntity()` → Index解決 → 各メッセージ処理
4. **関数呼び出し**: LLMレスポンス → `FunctionCallRegister` パース → `IFunctionCall.execute()`  → ゲーム内アクション

## BE設計の特徴

- **メイドはEntity**: メイドはBEではなくEntity (LivingEntity/AbstractMaid)
- **BE用途**: Chair/Workstation等の周辺ブロックに限定的
- **Indexネットワーク**: 全メッセージタイプをIndex(0-58)で一元管理
- **シリアライズSite**: `SerializableSite<T>` でLLM/TTS/STTの設定をポリモーフィックネットワーク転送

## Addon開発

- `EntityMaid` のカスタムモデル/アニメーション追加 (資源パック)
- `IFunctionCall` 実装でLLMアクション追加
- `LLMClient` 継承で新AIプロバイダ追加
- `TTSSite` / `STTSite` 継承で音声/認識サービス追加
- `tlm_custom_pack/` に資源パック配置

## NeoForge 1.21.1 移行

| 変更点 | Before | After |
|--------|--------|-------|
| Entityデータ | NBT持久化 | `AttachmentType<MaidData>` (Codec) |
| ネットワーク | `SimpleChannel` Index登録 | `Payload System` |
| リソース | `new ResourceLocation(...)` | `ResourceLocation.fromNamespaceAndPath(...)` |
| AI(Brain/Activity) | 不変 | 不変 |
