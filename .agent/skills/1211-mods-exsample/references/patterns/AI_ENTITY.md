# AI/エンティティ — 設計パターン比較

> 対象: TouhouLittleMaid Brain, Botania Familiar, Ars Nouveau Familiar, Goety Summon
> Forge 1.20.1

## 概要

MinecraftのエンティティAI実装にはGoalSelectorとBrain/Activity/Scheduleの2系統がある。規模と複雑度に応じて選択する。

---

## 1. TouhouLittleMaid — Brain/Activity/Schedule

**参照**: `mods-references/TouhouLittleMaid/`

```
Brain ──► Activity(活動モード) ──► Task(個別行動)
            │
         Schedule(予定表) ── 時間/条件でActivity切替
```

BrainでActivity/Taskを分離することで拡張性が高く、複雑な状態遷移を扱いやすい。GoalSelectorより上位の抽象度。

---

## 2. 設計判断の比較

| 観点 | TouhouLittleMaid | Botania Familiar | Ars Familiar | Goety Summon |
|------|-----------------|------------------|-------------|--------------|
| AI方式 | Brain/Activity | GoalSelector | GoalSelector+Spell | 状態機械的 |
| 複雑度 | 高 | 低 | 中 | 中 |
| 拡張性 | Activity追加容易 | Goal追加 | スペル追加 | Entity追加 |
| エネルギー消費 | なし | Mana連携可能 | Source消費 | Soul Energy維持 |

---

## 3. Brain Provider パターン

```java
public interface BrainProvider<E extends LivingEntity> {
    Brain<E> createBrain(E entity);
    void registerActivities(Brain<E> brain);
    void registerSensors(Brain<E> brain);
    void registerMemoryModules(Brain<E> brain);
}

public class CustomBrainProvider implements BrainProvider<CustomEntity> {
    @Override
    public Brain<CustomEntity> createBrain(CustomEntity entity) {
        return Brain.<CustomEntity>builder()
            .memoryModules(registerMemoryModules(entity))
            .sensors(registerSensors(entity))
            .behaviorProviders(ImmutableList.of(
                new RunOne<>(
                    new RunSometimes<>(
                        new DoNothing(30, 60),
                        1
                    ),
                    ImmutableList.of(
                        Pair.of(new RandomWalking(entity, 0.6D), 4),
                        Pair.of(new LookAtEntity(entity, 8.0F), 3)
                    )
                )
            ))
            .build();
    }

    @Override
    public void registerActivities(Brain<CustomEntity> brain) {
        brain.addActivity(Activity.CORE, 0, ImmutableList.of(
            new FloatGoalWrapper(entity -> true)
        ));
    }
}
```

## 4. Brain.builder() — フルビルダー

```java
public class MaidBrainBuilder {
    public static Brain<MaidEntity> buildMaidBrain() {
        return Brain.<MaidEntity>builder()
            .memoryModules(ImmutableList.of(
                MemoryModuleType.HOME,
                MemoryModuleType.ATTACK_TARGET,
                MemoryModuleType.NEAREST_VISIBLE_LIVING_ENTITIES,
                MemoryModuleType.WALK_TARGET,
                MaidMemoryTypes.ACTIVITY,
                MaidMemoryTypes.SCHEDULE_INDEX,
                MaidMemoryTypes.TASK_COOLDOWN
            ))
            .sensors(ImmutableList.of(
                SensorType.NEAREST_LIVING_ENTITIES,
                SensorType.NEAREST_PLAYERS,
                MaidSensorTypes.WORK_CHECK,
                MaidSensorTypes.OWNER_CHECK
            ))
            .behaviorPackets(ImmutableList.of())
            .addActivity(Activity.IDLE, ImmutableList.of(
                new RunOne<>(ImmutableList.of(
                    Pair.of(new RandomWalking(entity, 0.6D), 4),
                    Pair.of(new LookAtEntity(entity, 8.0F), 3),
                    Pair.of(new WaitTask(entity, 100), 2)
                ))
            ))
            .addActivity(Activity.WORK, 5, ImmutableList.of(
                new MoveToTarget(entity, 1.0D, 2),
                new ProcessWorkTask(entity)
            ))
            .addActivity(Activity.FIGHT, 10, ImmutableList.of(
                new FollowTarget(entity, 1.2D),
                new MeleeAttack(entity, 1.0D, false)
            ))
            .build();
    }
}
```

## 5. カスタムセンサー実装

```java
public class WorkCheckSensor extends Sensor<MaidEntity> {
    private static final int SCAN_RATE = 20;
    private static final int WORK_RADIUS = 16;

    @Override
    protected void doTick(ServerLevel level, MaidEntity maid) {
        Brain<MaidEntity> brain = maid.getBrain();
        if (maid.tickCount % SCAN_RATE != 0) return;

        BlockPos workPos = brain.getMemory(MaidMemoryTypes.WORK_POS).orElse(null);
        if (workPos != null && maid.distanceToSqr(Vec3.atCenterOf(workPos)) > WORK_RADIUS * WORK_RADIUS) {
            brain.eraseMemory(MaidMemoryTypes.WORK_POS);
            brain.setMemory(MaidMemoryTypes.WORK_STATUS, WorkStatus.LOST);
            return;
        }

        if (workPos == null) {
            scanForWorkBlocks(level, maid).ifPresent(pos -> {
                brain.setMemory(MaidMemoryTypes.WORK_POS, pos);
                brain.setMemory(MaidMemoryTypes.WORK_STATUS, WorkStatus.FOUND);
            });
        }
    }

    private Optional<BlockPos> scanForWorkBlocks(ServerLevel level, MaidEntity maid) {
        BlockPos center = maid.blockPosition();
        for (int dx = -WORK_RADIUS; dx <= WORK_RADIUS; dx++) {
            for (int dz = -WORK_RADIUS; dz <= WORK_RADIUS; dz++) {
                for (int dy = -4; dy <= 4; dy++) {
                    BlockPos pos = center.offset(dx, dy, dz);
                    if (level.getBlockState(pos).is(Tags.Blocks.MINEABLE_WITH_PICKAXE)) {
                        return Optional.of(pos);
                    }
                }
            }
        }
        return Optional.empty();
    }

    @Override
    protected int scanRate() {
        return SCAN_RATE;
    }
}
```

## 6. GoalSelector — カスタムGoal実装

```java
public class MaidProcessTaskGoal extends Goal {
    private final MaidEntity maid;
    private int progressTicks;
    private static final int PROCESS_DURATION = 60;

    public MaidProcessTaskGoal(MaidEntity maid) {
        this.maid = maid;
        setFlags(EnumSet.of(Flag.MOVE, Flag.LOOK));
    }

    @Override
    public boolean canUse() {
        return maid.getBrain().getMemory(MaidMemoryTypes.WORK_POS).isPresent()
            && maid.getBrain().getMemory(MaidMemoryTypes.WORK_STATUS)
                .map(s -> s == WorkStatus.FOUND || s == WorkStatus.WORKING).orElse(false);
    }

    @Override
    public boolean canContinueToUse() {
        return progressTicks < PROCESS_DURATION
            && maid.getBrain().getMemory(MaidMemoryTypes.WORK_POS).isPresent();
    }

    @Override
    public void start() {
        progressTicks = 0;
        maid.getNavigation().stop();
        maid.getBrain().setMemory(MaidMemoryTypes.WORK_STATUS, WorkStatus.WORKING);
    }

    @Override
    public void stop() {
        maid.getBrain().setMemoryWithExpiry(MaidMemoryTypes.TASK_COOLDOWN, true, 100L);
        maid.getBrain().eraseMemory(MaidMemoryTypes.WORK_STATUS);
    }

    @Override
    public void tick() {
        progressTicks++;
        BlockPos workPos = maid.getBrain().getMemory(MaidMemoryTypes.WORK_POS).orElse(null);
        if (workPos == null) return;
        maid.getLookControl().setLookAt(Vec3.atCenterOf(workPos));
        if (progressTicks % 10 == 0) {
            maid.swing(InteractionHand.MAIN_HAND);
            maid.level().addParticle(ParticleTypes.CRIT, workPos.getX() + 0.5,
                workPos.getY() + 1.0, workPos.getZ() + 0.5, 0.0, 0.5, 0.0);
        }
    }

    @Override
    public boolean requiresUpdateEveryTick() {
        return true;
    }
}
```

## 7. エンドツーエンド — カスタムモブAI完全例

```java
public class WorkerGolemEntity extends TamableAnimal {
    private final Brain<WorkerGolemEntity> brain;
    private final MaidSchedule schedule;

    public WorkerGolemEntity(EntityType<? extends TamableAnimal> type, Level level) {
        super(type, level);
        this.brain = createBrain();
        this.schedule = MaidSchedule.defaultSchedule(this);
    }

    private Brain<WorkerGolemEntity> createBrain() {
        return Brain.<WorkerGolemEntity>builder()
            .memoryModules(ImmutableList.of(
                MemoryModuleType.HOME,
                MemoryModuleType.ATTACK_TARGET,
                MemoryModuleType.NEAREST_VISIBLE_LIVING_ENTITIES,
                MaidMemoryTypes.ACTIVITY,
                MaidMemoryTypes.WORK_POS
            ))
            .sensors(ImmutableList.of(
                SensorType.NEAREST_LIVING_ENTITIES,
                SensorType.NEAREST_PLAYERS,
                MaidSensorTypes.WORK_CHECK
            ))
            .build();
    }

    @Override
    protected void customServerAiStep() {
        ServerLevel level = (ServerLevel) level();
        Activity resolved = schedule.resolveActivity();
        brain.setMemory(MaidMemoryTypes.ACTIVITY, resolved);
        brain.tick(level, this);
        super.customServerAiStep();
    }

    @Override
    public boolean hurt(DamageSource source, float amount) {
        boolean result = super.hurt(source, amount);
        if (result && source.getEntity() instanceof LivingEntity attacker) {
            brain.setMemory(MemoryModuleType.ATTACK_TARGET, attacker);
        }
        return result;
    }

    @Override
    public Brain<WorkerGolemEntity> getBrain() {
        return brain;
    }
}
```
