# Tree coordinates：全量 128bit 模拟，不砍位预算

移植上游 `PackedTreeCoords128`(128bit、16 层 × 256 宽）时，Lua 5.4 整数只有 64bit，看似必须缩减位预算（如 8 层 × 8bit)。但上游本身就是 `hi`/`lo` 两个 ulong + depth 字节的结构，Lua 侧用不可变值对象 `{hi, lo, depth}` 即可一对一镜像——容量一点不砍，比较按 `hi` → `lo` → `depth` 逐段走 `math.ult`（无符号）。决定不砍预算的理由：(a) 本 effort 取向是忠实全量移植，不做最小化裁剪；(b) 蛋仔场景的真实 epoch 树深度/扇出没有把握，砍容量等于拿未知数赌博；(c) 代价仅是每个坐标一张小表、比较多一两次 `math.ult`，相对单整数方案可忽略。

## Considered Options

- **单整数 64bit(8 层 × 8bit)** — 比较略快、少一次分配，但深度砍半，超预算即落入 parent 链慢回退；在树形态未知下风险不对等。已否决。
- **其他折中预算（12 层 × 5bit 等）** — 同样是拿未知树形赌博，且偏离上游测试钉死的 16 层/255 容量不变量。已否决。

## Consequences

- 溢出回退（parent 链逐层比较 `coordIndex`/`tickIndex`)、Invalid 吸收语义、Dock 槽位 >255 且半数死亡时的压缩重排，均随容量不变而**原样移植**；上游 depth-24 / width-300 / dock-churn 行为测试可逐条移植。
- 坐标生命周期镜像上游：Attach 时生成，Init 结束细化 `tickCursor = coords:extend(tickIndex)`,Ticker 最小堆与 SpokeTree flush 循环以坐标比较消费。

来源：wayfinder ticket [#3 设计 Tree Coordinates 的 Lua 位操作 packed 方案](http://lzxsvn:3000/qinyuanj/spoke-lua/issues/3)。
