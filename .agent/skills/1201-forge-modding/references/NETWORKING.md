# Networking（パケット通信）

サーバーとクライアントの間でデータを送受信する際に使用。GUIの同期、ブロックエンティティの更新通知、独自アクションの通信などで必要。

## SimpleChannel 方式（1.20.1 Forge）

1.20.1 Forge では `SimpleChannel` を使用してパケットを管理する。

### Channel作成

```java
public class ModMessages {
    private static final String PROTOCOL_VERSION = "1";
    public static final SimpleChannel INSTANCE = NetworkRegistry.newSimpleChannel(
        new ResourceLocation(MODID, "main"),
        () -> PROTOCOL_VERSION,
        PROTOCOL_VERSION::equals,
        PROTOCOL_VERSION::equals
    );

    private static int packetId = 0;
    private static int id() { return packetId++; }

    public static void register() {
        INSTANCE.messageBuilder(MyPacket.class, id())
            .encoder(MyPacket::toBytes)
            .decoder(MyPacket::new)
            .consumerMainThread(MyPacket::handle)
            .add();
    }
}
```

### Packetクラス

```java
public class MyPacket {
    private final BlockPos pos;
    private final int value;

    public MyPacket(BlockPos pos, int value) {
        this.pos = pos;
        this.value = value;
    }

    public MyPacket(FriendlyByteBuf buf) {
        this.pos = buf.readBlockPos();
        this.value = buf.readInt();
    }

    public void toBytes(FriendlyByteBuf buf) {
        buf.writeBlockPos(pos);
        buf.writeInt(value);
    }

    public void handle(NetworkEvent.Context ctx) {
        ctx.enqueueWork(() -> {
            // メインスレッドで処理
            ServerPlayer player = ctx.getSender();
            // ...
        });
        ctx.setPacketHandled(true);
    }
}
```

### パケットの登録と送信

登録は `FMLCommonSetupEvent` 内で行う：

```java
@SubscribeEvent
public static void onCommonSetup(FMLCommonSetupEvent event) {
    event.enqueueWork(ModMessages::register);
}
```

送信：

```java
// サーバーからクライアントへ（特定プレイヤー）
ModMessages.INSTANCE.send(PacketDistributor.PLAYER.with(() -> player), new MyPacket(pos, value));

// サーバーからクライアントへ（ブロック近くの全プレイヤー）
ModMessages.INSTANCE.send(PacketDistributor.TRACKING_CHUNK.with(() -> level.getChunkAt(pos)), new MyPacket(pos, value));

// クライアントからサーバーへ
ModMessages.INSTANCE.sendToServer(new MyPacket(pos, value));
```

## 重要な注意点

- **Packet Handler内では必ずメインスレッドに戻す** — `ctx.enqueueWork()` を使う。ネットワークスレッドでワールド変更を行うと `ConcurrentModificationException` や整合性破壊が起きる。
- **`registerMessage` のID（int）が重複すると通信が破損する**。必ず一元管理（上記の `packetId` カウンターのように）する。
- クライアント側でのみ必要なPacket（S→C専用）は、サーバー側クラスに依存しないように設計する。
