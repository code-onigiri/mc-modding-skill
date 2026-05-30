# Networking（Payload System）

NeoForge 1.21.1 では **Payload System**（`CustomPacketPayload` + `StreamCodec` + `PayloadRegistrar`）を使用します。

## Payload クラス

Payload は `record` で実装し、`CustomPacketPayload` を実装します。

```java
public record MyPacket(BlockPos pos, int value) implements CustomPacketPayload {

    public static final CustomPacketPayload.Type<MyPacket> TYPE =
        new CustomPacketPayload.Type<>(ResourceLocation.fromNamespaceAndPath(MODID, "my_packet"));

    public static final StreamCodec<ByteBuf, MyPacket> STREAM_CODEC = StreamCodec.composite(
        BlockPos.STREAM_CODEC, MyPacket::pos,
        ByteBufCodecs.INT, MyPacket::value,
        MyPacket::new
    );

    @Override
    public Type<? extends CustomPacketPayload> type() {
        return TYPE;
    }
}
```

### 重要なポイント

- `TYPE` は `CustomPacketPayload.Type<T>` で、一意の `ResourceLocation` を持つ。
- `STREAM_CODEC` は `StreamCodec` を実装し、バイト列とオブジェクトの相互変換を定義する。
- NeoForge 1.21.x では `ByteBufCodecs` や各種 `STREAM_CODEC`（`BlockPos.STREAM_CODEC` など）が標準で提供される。

## Payload の登録

`RegisterPayloadHandlersEvent` で `PayloadRegistrar` を取得し、Payload を登録します。

```java
@SubscribeEvent
public static void registerPayloadHandlers(RegisterPayloadHandlersEvent event) {
    PayloadRegistrar registrar = event.registrar(MODID);

    // クライアント→サーバー
    registrar.playToServer(
        MyPacket.TYPE,
        MyPacket.STREAM_CODEC,
        (data, context) -> context.enqueueWork(() -> {
            // メインスレッドで処理
            ServerPlayer player = (ServerPlayer) context.player();
            // ...
        })
    );

    // サーバー→クライアント
    registrar.playToClient(
        MyOtherPacket.TYPE,
        MyOtherPacket.STREAM_CODEC,
        (data, context) -> context.enqueueWork(() -> {
            // クライアント側処理
        })
    );

    // 両方向
    registrar.playBidirectional(
        MyBidirectionalPacket.TYPE,
        MyBidirectionalPacket.STREAM_CODEC,
        (data, context) -> context.enqueueWork(() -> {
            // ...
        })
    );
}
```

メインModクラス：

```java
public MyMod(IEventBus modEventBus) {
    modEventBus.addListener(ModPayloads::registerPayloadHandlers);
}
```

## Payload の送信

```java
// クライアントからサーバーへ
PacketDistributor.sendToServer(new MyPacket(pos, value));

// サーバーから特定プレイヤーへ
PacketDistributor.sendToPlayer(player, new MyOtherPacket(...));

// サーバーからチャンクを監視している全プレイヤーへ
PacketDistributor.sendToPlayersTrackingChunk(level.getChunkAt(pos), new MyOtherPacket(...));

// サーバーからレベル内の全プレイヤーへ
PacketDistributor.sendToPlayersInDimension(level, new MyOtherPacket(...));
```

## スレッド安全性

Payload handler のデフォルト実行スレッドは **MAIN** ですが、NETWORK スレッドで呼ばれる可能性もあります。必ず `context.enqueueWork()` でメインスレッドに戻してワールド変更を行ってください。

```java
(data, context) -> context.enqueueWork(() -> {
    // 安全にワールドを変更できる
})
```


