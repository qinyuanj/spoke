# 🔘 Spoke - _一个面向模拟世界的响应式框架_

**Spoke** 是一款面向 **C#** 和 **Unity** 的轻量级响应式引擎。<br>
它采用树状的声明式结构，执行顺序却保持命令式的确定性，专为在多系统交互、动态涌现的场景下驯服混乱而生。

- 在正确的时机启动和停止行为，保持与运行时状态同步。
- 管理深度嵌套的逻辑，同时保持内聚和清晰。

受 React 启发，Spoke 对执行顺序给出严格保证，适合游戏逻辑。它让间接、纠缠的逻辑变得近似命令式，提供 **自动的生命周期管理** 和 **自清理式的响应性**。

无需反复判断标志位；无需脆弱的事件链；无需手动清理。<br>
只要将 _有状态的逻辑块_ 表达成一棵树，它们会自行挂载与卸载。

- ✨ **控制复杂度** —— 书写清晰的响应式游戏逻辑
- 🧪 **随处可用** —— 从一个脚本、一套系统，到整个项目均可采用

---

## ⚡ 示例

_在最近的敌人头顶生成一个 HUD_

### 🟧 原生 Unity：

```csharp
GameObject currHUD;

void Awake() {
    OnNearestEnemyChanged.AddEventListener(NearestEnemyChangedHandler);
}

void OnDestroy() {
    OnNearestEnemyChanged.RemoveEventListener(NearestEnemyChangedHandler);
    if (currHUD != null) Destroy(currHUD);
}

void NearestEnemyChangedHandler(GameObject enemy) {
    if (currHUD != null) Destroy(currHUD);
    if (enemy != null) currHUD = SpawnHUD(enemy);
}
```

### 🟦 Spoke：

```csharp
void Init(EffectBuilder s) {
    if (s.D(NearestEnemy) == null) return;
    var hud = SpawnHUD(NearestEnemy.Now);
    s.OnCleanup(() => Destroy(hud));
}
```

👉 在 Spoke 中，整个行为被收拢到一个富有表达力的块里。初始化、响应和清理都会自动发生。

---

## 💡 为什么选择 Spoke？

Unity 的生命周期容易让逻辑四处分散：

- 逻辑分布在 `Awake`、`OnEnable`、`OnDisable`、`OnDestroy`
- 在 `Update` 里轮询状态只为检测变化
- 手动订阅/退订造成的脆弱事件链
- 组件依赖导致的初始化顺序问题
- 场景卸载时的混乱：访问已被销毁的对象

Spoke 将这些问题折叠为 **带作用域、可自清理的逻辑窗口。**<br>
你只需写：_“当此状态存在 —— 运行此行为 —— 结束后自动清理。”_

---

## 🔰 安装

克隆此仓库，或将 **Spoke.Runtime**、**Spoke.Reactive**、**Spoke.Unity** 拷贝到你的项目中。<br>
零依赖，零配置。

---

## 🚀 快速开始

继承 `SpokeBehaviour`，替代 `MonoBehaviour`：

```csharp
using Spoke;

public class MyBehaviour : SpokeBehaviour {

    // 取代 Awake、OnEnable、Start、OnDisable、OnDestroy
    protected override void Init(EffectBuilder s) {

        // 此处写 Awake 逻辑

        s.OnCleanup(() => {
            // 此处写 OnDestroy 逻辑
        });

        s.Phase(IsEnabled, s => {
            // 此处写 OnEnable 逻辑
            s.OnCleanup(() => {
                // 此处写 OnDisable 逻辑
            });
        });

        s.Phase(IsStarted, s => {
            // 此处写 Start 逻辑
        });
    }
}
```

[也可以在你自己的脚本里生成 SpokeTree。](./Docs/Core/07_SpokeTree.md#usage-with-spokebehaviour)

[查看快速开始 →](./Docs/Core/01_QuickStart.md)

---

## 🧠 核心概念

Spoke 的响应式模型基于几种简单的原语：

- **Trigger** —— 即发即弃的事件
- **State** —— 值的响应式容器
- **Effect** / **Phase** / **Reaction** —— 可自清理的逻辑块
- **Memo** —— 计算得到的响应式值
- **Dock** —— 动态响应式容器

---

## 🤔 “Spoke 风格”的响应性？

Spoke 与 **React**、**SolidJS** 等框架有共同基因。<br>
不同的是你不是在管理 DOM 树，而是在雕琢 **模拟逻辑**：行为树、有状态系统、涌现式玩法。

这些框架改变了我们编写 UI 的方式。<br>
Spoke 将同样的原则应用到 **游戏玩法逻辑** 上。

---

## 🎮 起源

Spoke 源于我开发 VR 机甲游戏 **Power Grip Dragoons** 的过程中。该游戏在 Meta Quest 硬件上对动态、事件驱动的逻辑有极高要求。6 年间我不断打磨这套架构，最终将其作为通用基础，Spoke 因此诞生。

---

## 🔍 真实场景模式

### 分散的资源管理

在 Unity 中管理可释放资源，往往要把逻辑分散到各个生命周期方法里。

```cs
// --- MonoBehaviour
public class MyBehaviour : MonoBehaviour {

    IDisposable myResource;

    void OnEnable() {
        myResource = new SomeCustomResource();
    }

    void OnDisable() {
        myResource.Dispose();
    }
}

// --- Spoke
public class MySpokeBehaviour : SpokeBehaviour {

    protected override void Init(EffectBuilder s) {
        s.Phase(IsEnabled, s => {
            s.Use(new SomeCustomResource());
        });
    }
}
```

在 Spoke 中，资源分配与清理被收拢到同一个作用域块里，再无散落的生命周期漏洞。

---

### 链式事件订阅

嵌套事件订阅（`EnemyDetected → EnemyDestroyed`）很快会失控。

```cs
// 当雷达检测到敌人，且该敌人被摧毁时，座舱语音 (BitchinBetty)
// 应播放语音：“Enemy Destroyed”。

// --- MonoBehaviour
public class MyBehaviour : MonoBehaviour {

    public UnityEvent<RadarBlip> EnemyDetected;
    public UnityEvent<RadarBlip> EnemyLost;

    void Awake() {
        EnemyDetected.AddListener(HandleEnemyDetected);
        EnemyLost.AddListener(HandleEnemyLost);
    }

    void OnDestroy() {
        EnemyDetected.RemoveListener(HandleEnemyDetected);
        EnemyLost.RemoveListener(HandleEnemyLost);
    }

    void HandleEnemyDetected(RadarBlip enemy) {
        enemy.OnDestroyed.AddListener(HandleEnemyDestroyed);
    }

    void HandleEnemyLost(RadarBlip enemy) {
        enemy.OnDestroyed.RemoveListener(HandleEnemyDestroyed);
    }

    void HandleEnemyDestroyed() {
        BitchinBetty.SpeakEnemyDestroyed();
    }
}

// --- Spoke
public class MySpokeBehaviour : SpokeBehaviour {

    public UnityEvent<RadarBlip> EnemyDetected;
    public UnityEvent<RadarBlip> EnemyLost;

    protected override void Init(EffectBuilder s) {
        var dock = s.Dock();
        s.Subscribe(EnemyDetected, enemy => dock.Effect(enemy, s => {
            s.Subscribe(enemy.OnDestroyed, BitchinBetty.SpeakEnemyDestroyed);
        }));
        s.Subscribe(EnemyLost, enemy => dock.Drop(enemy));
    }
}
```

在 Spoke 中，整个订阅链被收敛到同一块逻辑中。初始化与清理都是自动的，不会漏掉退订。

---

本质上，两种模式都是“生命周期窗口”。在 Spoke 里，你声明窗口里发生什么、窗口如何嵌套、以及结束时如何清理。

---

## 📘 文档

[阅读完整文档 →](./Docs/)

---

## 🔬 性能

[查看性能说明 →](./Docs/Topics/Performance.md)

---

## 🧰 环境要求

- Unity 2021.3 或更高版本（示例用）
- 无额外包，无依赖

---

## 📜 许可

MIT — 可自由用于个人或商业项目。
