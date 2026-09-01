# PackedTreeCoords128 — 上游事实提取(移植实施依据)

**来源**:上游 `/Users/billyq/Dev/UnityProjects/Spoke`(C#),逐行提取自 `Spoke.Runtime/PackedTreeCoords.cs`、`Epoch.cs`、`Ticker.cs`、`Dock.cs`、`SpokeTree.cs`、`SpokeRuntime.cs` 及 `Tests~/RuntimeTests/PackedTreeCoordsTests.cs` / `TickerTests.cs` / `DockTests.cs`。
**服务的 ticket**:[#12 移植 PackedTreeCoords 值类型与坐标测试](http://lzxsvn:3000/qinyuanj/spoke-lua/issues/12)(设计决议见 #3 与 ADR 0001);#7/#8 的 Epoch/Ticker 接线部分同样以此为准。

## A. 位预算与布局(PackedTreeCoords.cs:11-47)

两个 ulong + 一个 depth 字节:**16 层 × 每层 8 bit,装进两个 64 位字**。`MaxIndex = 255`,`MaxDepth = 16`。root = `default`(全零,depth 0);Invalid = `depth == 255`,且 `IsValid => depth < 255`。

```csharp
const int BitsPerIndex = 8;
const int LayersPerWord = 64 / BitsPerIndex;   // = 8
public const int MaxIndex = (1 << BitsPerIndex) - 1;   // 255
public const int MaxDepth = LayersPerWord * 2;         // 16
public static PackedTreeCoords128 Invalid => new(0, 0, byte.MaxValue);
```

子坐标派生(`Extend`,37-47 行):

```csharp
public PackedTreeCoords128 Extend(long idx) {
    if (!IsValid || depth == MaxDepth || idx < 0 || idx > MaxIndex) return Invalid;
    // 每层从字的最高有效字节往下填,整数比较即为树位置字典序
    if (depth < LayersPerWord) {
        return new(hi | ((ulong)idx << ((LayersPerWord - 1 - depth) * BitsPerIndex)), lo, (byte)(depth + 1));
    }
    return new(hi, lo | ((ulong)idx << ((MaxDepth - 1 - depth) * BitsPerIndex)), (byte)(depth + 1));
}
```

要点:层 0 占 `hi` 的 bit[63..56](MSB 优先),层 7 占 `hi` 的 bit[7..0],层 8 占 `lo` 的 bit[63..56],层 15 占 `lo` 的 bit[7..0]。是 **OR 而非整体移位**——零初始 + 浅坐标是深坐标前缀(下方字节全零),所以永不覆写已写字节。超预算(depth 16、idx<0、idx>255、extend Invalid)一律返回 Invalid;**Invalid 吸收**。

## B. 比较语义(PackedTreeCoords.cs:49-59)

```csharp
public int CompareTo(PackedTreeCoords128 other) {
    int cmp = hi.CompareTo(other.hi);      // 无符号
    if (cmp != 0) return cmp;
    cmp = lo.CompareTo(other.lo);
    if (cmp != 0) return cmp;
    return depth.CompareTo(other.depth);
}
```

- `ulong.CompareTo` 是**无符号**比较:层值 ≥128 会占 bit 63,Lua 侧**必须用 `math.ult`**,不能用 `<`。
- depth 决胜使前缀在前:`[0] < [0,0]`(hi/lo 相等,depth 定序)。**祖先恒排在后代前**。
- 整字比较 ⇒ 浅层分叉恒压制深层(测试:`[0,9,...] < [1,0,...]`)。
- Invalid(hi=lo=0, depth=255)在 hi/lo 上小于一切有效坐标,但它本不应进入此比较器——`Epoch.CompareTo` 会短路(见 C)。

## C. 溢出回退(Epoch.cs:74-98)

`Epoch.CompareTo` 是坐标比较的**唯一消费者**:

```csharp
public int CompareTo(Epoch other) {
    if (tree != other.tree) return tree.CompareTo(other.tree);
    if (tickCursor.IsValid && other.tickCursor.IsValid) return tickCursor.CompareTo(other.tickCursor);
    return CompareCursors(this, other);
}
```

任一 `tickCursor` Invalid 时回退为 **parent 链行走**(86-98 行):

```csharp
static int CompareCursors(Epoch a, Epoch b) {
    if (a == b) return 0;
    var lenA = a.depth; var lenB = b.depth;
    long componentA = a.tickIndex;      // 末段分量是 tickIndex 而非 coordIndex
    long componentB = b.tickIndex;
    for (var d = lenA; d > lenB; d--) { componentA = a.coordIndex; a = a.parent; }
    for (var d = lenB; d > lenA; d--) { componentB = b.coordIndex; b = b.parent; }
    while (a != b) { componentA = a.coordIndex; componentB = b.coordIndex; a = a.parent; b = b.parent; }
    var cmp = componentA.CompareTo(componentB);
    // 兄弟分量从不相等;相等意味着一方是另一方前缀,前缀在前
    return cmp != 0 ? cmp : lenA.CompareTo(lenB);
}
```

深的先走到同深(沿途记录 coordIndex),再同步上行至汇合,比较分叉层分量(完整 `long`,有符号;**tickIndex 可为 -1**,小于任何真实索引——Init 未完成的 epoch 排在兄弟之前,与 packed 路径 `Extend(-1) → Invalid` 一致)。分量为完整 long ⇒ 回退同时兜住索引 ≥256 的宽度溢出。不报错,深/宽树仅退化为 O(depth) 比较。依赖 epoch 同一性(`a != b`,Lua 侧 `rawequal`)与独立维护的 `depth`/`coordIndex`/`tickIndex` 字段(Epoch.cs:50-54)。

## D. 兄弟计数器:不存在,索引来自容器

- 普通 `Epoch.Call` 子:索引 = 父 `attachEvents` 列表位置(Epoch.cs:305)。Cleanup/Use/Handle/Export 也占槽,所以索引天然有限;超 256 只是坐标 Invalid → 走回退,正确性不受影响。
- `Dock` 子:索引 = `childSlots` 槽位(Dock.cs:58-63)。Drop 留 null 墓碑。槽位 >255 **且**半数以上可回收时压缩(Dock.cs:54-56):

  ```csharp
  if (childSlots.Count > PackedTreeCoords128.MaxIndex && slotByKey.Count * 2 <= childSlots.Count) {
      (this as Friend).Compact(reindexAll: false);
  }
  ```

  `Compact`(Dock.cs:90-103)扫除 null、对存活者重新编号,每个被移动的子 `Reindex` → `RefreshCoords()`(Epoch.cs:142-152)从 parent 链递归重算整棵子树的坐标。所以 >256 的 dock 不会停留在 invalid:索引空间被压回可打包范围。

## E. 生命周期

- **生成**:attach 时。`Epoch.Friend.Attach`(113-132 行):`coordIndex = index`、`depth = parent.depth + 1`(root = 0)、`coords = tickCursor = parent != null ? parent.coords.Extend(index) : default`(118 行)。
- **tickCursor 细化**:Init 完成后,`tickIndex = attachEvents.Count`,`tickCursor = coords.Extend(tickIndex)`(167-168 行)。tickCursor = 自身坐标 extend 上 Tick 期 attachment 的起始槽位 ⇒ Init 期挂的子(索引 < tickIndex)排在父的 Tick 之前——"children tick before their parents"。
- **重排**:Dock 压缩 → `Reindex` → `RefreshCoords` 重算并递归 Call 类子,级联进嵌套 Dock 的 `Compact(reindexAll: true)`(Epoch.cs:135-152)。
- **持有者**:`Epoch` 持有 `coords`、`tickCursor`、`coordIndex`、`depth`、`tickIndex`(Epoch.cs:50-54)。
- **Ticker 消费**:`Ticker.pending = new Heap<Epoch>((a, b) => a.CompareTo(b))`(Ticker.cs:22),二叉最小堆。`Schedule` 入堆(空→非空时请求 tick);`TickNext` 做 `RemoveMin`;`HasPending` 惰性弹出顶端已 detach 的。
- **Flush 循环**:SpokeTree.OnTick(SpokeTree.cs:75-97)`while (ports.HasPending) { next = ports.PeekNext(); if (prev != null && prev.CompareTo(next) > 0) passCount++; prev = next; s.TickNext(); }`——每次 PeekNext 都比较坐标以数 pass(振荡守卫 1000 pass),堆内部 sift 亦每次 Insert/RemoveMin 比较。pass = tick 顺序回绕(下一坐标 < 上一坐标)。
- 树与树之间另有排序:SpokeTree.CompareTo 按 FlushLayer 再按 TimeStamp(SpokeTree.cs:175-180);SpokeRuntime 持第二个堆(SpokeRuntime.cs:47-62)。

## F. 测试钉死的不变量(移植必须保持)

坐标单元测试(PackedTreeCoordsTests.cs):
1. 父在深子前(depth 决胜,反对称)——9-14 行。
2. 左兄弟在右兄弟前——17-21 行。
3. 完整 DFS 序:`[] < [0] < [0,0] < [0,0,0] < [0,0,1] < [0,1] < [0,1,0] < [0,1,1]`——24-47 行。
4. 跨 hi/lo 缝:层 11(lo 内)分叉正确;层 0 分叉压制一切深层;缝上前缀/扩展(depth 8 vs 9)定序精确——52-67 行。
5. 满容量:16 次 Extend(255) 仍 Valid,第 17 次 Invalid——70-75 行。
6. 索引界:Extend(256)、Extend(-1) → Invalid;extend Invalid → Invalid——78-86 行。

行为不变量(TickerTests / DockTests,属 #7/#8/#9 的验收):
7. 乱序重新武装后仍按坐标序 tick(TickerTests 33-51, 74-79)。
8. 深度 24(超 16 packed 层)仍保序——parent 链回退必须精确(54-80)。
9. 300 兄弟(超 255 宽)仍保序(83-101)。
10. 强不变量:每次 TickNext 弹出的是当前 pending 中坐标最小者,含 flush 中途混沌重武装(104-139)。
11. Dock 槽位翻腾过 256 后压缩,后代仍按坐标序 tick;嵌套 dock 在外层扫除后正确重排(DockTests 184-259)。
12. Init 期子先于父 tick(tickIndex/tickCursor 语义)。

## Lua 5.4 移植注记

- 两个 64 位整数 + depth 直接映射为 Lua 整数;`|` 与 `<<` 原生支持,`idx << shift`(shift ≤ 56)无碍。
- **全部 hi/lo 比较用 `math.ult(a, b)`**;层字节 ≥128 占 bit 63 后有符号 `<` 即错。
- depth 决胜是普通无符号字节比较;Invalid 保持 depth == 255。
- 回退比较器需要 epoch 同一性(`rawequal`)、逐 epoch 的 `coordIndex`/`depth`/`tickIndex`/`parent` 字段——即使 packed 坐标覆盖常见路径,这些字段也必须保留。
- tickCursor = coords:extend(tickIndex),tickIndex = Init 结束时 `#attachEvents`;tickIndex = -1(Init 未完成/失败)在回退中必须小于 0。
