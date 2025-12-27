using System;
using System.Collections.Generic;
using UnityEngine;
using Spoke;

namespace Game.SlotsAndDaggers {

    [Serializable]
    public struct MetaSave {
        public int Essence;
        public int HpLevel;
        public int DamageLevel;
        public int HealLevel;
        public int QteLevel;
    }

    public enum UpgradeType { Hp, Damage, Heal, Qte }

    /// <summary>Encapsulates game state, meta progression, and core combat/QTE logic.</summary>
    public class SlotsAndDaggersModel {
        public readonly SlotsAndDaggersConfig Config;

        // Reactive state (exposed for UI binding)
        public readonly State<int> PlayerHp = State.Create(0);
        public readonly State<int> PlayerMaxHp = State.Create(0);
        public readonly State<int> ShieldStacks = State.Create(0);
        public readonly State<int> EnemyHp = State.Create(0);
        public readonly State<int> EnemyMaxHp = State.Create(0);
        public readonly State<string> EnemyName = State.Create(string.Empty);
        public readonly State<int> EnemyIndex = State.Create(0);
        public readonly State<int> RunGold = State.Create(0);
        public readonly State<int> MetaEssence = State.Create(0);
        public readonly State<bool> RunEnded = State.Create(false);
        public readonly State<bool> QteActive = State.Create(false);
        public readonly State<float> QteProgress = State.Create(0f);
        public readonly State<float> QteWindow = State.Create(0.22f);
        public readonly State<string> SlotLabel = State.Create(string.Empty);
        public readonly State<string> LogText = State.Create(string.Empty);
        public readonly State<string> StatusText = State.Create(string.Empty);
        public readonly State<bool> Spinning = State.Create(false);
        public readonly State<int> TurnCount = State.Create(0);

        public readonly Trigger SpinTrigger = Trigger.Create();
        public readonly Trigger RestartTrigger = Trigger.Create();

        readonly List<string> recentLog = new List<string>();
        readonly System.Random rng;
        MetaSave meta;
        float qteTimer;
        float pendingDamage;
        float spinLockTimer;
        int currentTurn;
        int armorStacks;
        int poisonStacks;
        int burnStacks;
        List<PowerUp> activePowerUps = new List<PowerUp>();
        List<Modifier> activeModifiers = new List<Modifier>();
        const string MetaKey = "SlotsAndDaggers.Meta";

        public MetaSave Meta => meta;

        public SlotsAndDaggersModel(SlotsAndDaggersConfig config) {
            Config = config ?? SlotsAndDaggersConfig.CreateDefault();
            rng = new System.Random();
            LoadMeta();
        }

        public void StartRun() {
            var upgradedMaxHp = Config.BasePlayerHp + meta.HpLevel * 5;
            PlayerMaxHp.Set(upgradedMaxHp);
            PlayerHp.Set(upgradedMaxHp);
            ShieldStacks.Set(0);
            QteActive.Set(false);
            QteProgress.Set(0f);
            QteWindow.Set(Config.TargetWindow(meta.QteLevel));
            RunGold.Set(0);
            EnemyIndex.Set(0);
            TurnCount.Set(0);
            currentTurn = 0;
            armorStacks = 0;
            poisonStacks = 0;
            burnStacks = 0;
            activePowerUps.Clear();
            activeModifiers.Clear();
            StatusText.Set("第一章：命运转轮");
            SlotLabel.Set(DefaultSlotLabel());
            LogText.Set(string.Empty);
            recentLog.Clear();
            RunEnded.Set(false);
            Spinning.Set(false);
            spinLockTimer = 0f;
            pendingDamage = 0f;
            qteTimer = 0f;
            LoadEnemy(0);
        }

        public void Tick(float deltaTime, bool spaceDown, bool enterDown) {
            if (QteActive.Now) {
                qteTimer += deltaTime * Config.QteSpeed * (1f + 0.12f * meta.QteLevel);
                QteProgress.Set(Mathf.PingPong(qteTimer, 1f));
                if (spaceDown) HandleQteInput();
            }

            if (!RunEnded.Now && enterDown) {
                SpinTrigger.Invoke();
            }

            if (spinLockTimer > 0f) {
                spinLockTimer -= deltaTime;
                if (spinLockTimer <= 0f) Spinning.Set(false);
            }
        }

        public void DoSpin() {
            if (RunEnded.Now || QteActive.Now || Spinning.Now) return;

            if (PlayerHp.Now <= 0) {
                RunEnded.Set(true);
                StatusText.Set("你已倒下，重开以继续。");
                return;
            }

            Spinning.Set(true);
            spinLockTimer = Config.SpinCooldown;

            var roll = Roll();
            ResolveRoll(roll);
        }

        public void HandleRestartIfEnded() {
            if (RunEnded.Now) StartRun();
        }

        public bool TryBuyUpgrade(UpgradeType type, out string feedback) {
            int level = GetLevel(type);
            var cost = Config.UpgradeCost(level);
            if (meta.Essence < cost) {
                feedback = $"精华不足（需要 {cost}）。";
                return false;
            }

            meta.Essence -= cost;
            SetLevel(type, level + 1);
            SaveMeta();
            ApplyMetaToRun();
            feedback = $"升级完成！当前等级 {GetLevel(type)}。";
            return true;
        }

        public struct EnemyDamageResult {
            public int BaseDamage;
            public int FinalDamage;
            public float TurnMultiplier;
            public float RageMultiplier;
            public float EnemyIndexMultiplier;
            public float DifficultyMultiplier;
            public float TotalMultiplier;
            public bool IsRaging;
        }

        EnemyDamageResult CalculateEnemyDamage(EnemyData enemy) {
            var scaling = Config.DamageScaling;
            float baseDamage = enemy.Damage;
            
            // 1. 回合增长系数 (有上限)
            int effectiveTurn = Mathf.Min(currentTurn, scaling.TurnCapForGrowth);
            float turnMultiplier = 1f + (effectiveTurn * scaling.TurnGrowthRate);
            
            // 2. 怒气系数 (血量低于阈值时触发)
            bool isRaging = EnemyHp.Now < EnemyMaxHp.Now * scaling.RageThreshold && EnemyHp.Now > 0;
            float rageMultiplier = isRaging ? scaling.RageMultiplier : 1f;
            
            // 3. Boss 二阶段怒气 (仅对Boss生效)
            if (enemy.IsBoss && EnemyHp.Now < EnemyMaxHp.Now * enemy.BossRageThreshold2 && EnemyHp.Now > 0) {
                rageMultiplier *= enemy.BossRageMultiplier2;
            }
            
            // 4. 敌人阶段系数 (后期敌人更强)
            float enemyIndexMultiplier = 1f + (EnemyIndex.Now * scaling.EnemyIndexScaling);
            
            // 5. 难度修正
            float difficultyMultiplier = CalculateDifficultyModifier();
            
            // 计算总倍率和最终伤害
            float totalMultiplier = turnMultiplier * rageMultiplier * enemyIndexMultiplier * difficultyMultiplier;
            float rawDamage = baseDamage * totalMultiplier;
            float maxDamage = baseDamage * scaling.MaxDamageMultiplier;
            int finalDamage = Mathf.RoundToInt(Mathf.Clamp(rawDamage, baseDamage, maxDamage));
            
            return new EnemyDamageResult {
                BaseDamage = (int)baseDamage,
                FinalDamage = finalDamage,
                TurnMultiplier = turnMultiplier,
                RageMultiplier = rageMultiplier,
                EnemyIndexMultiplier = enemyIndexMultiplier,
                DifficultyMultiplier = difficultyMultiplier,
                TotalMultiplier = totalMultiplier,
                IsRaging = isRaging
            };
        }

        float CalculateDifficultyModifier() {
            int totalLevels = meta.HpLevel + meta.DamageLevel + meta.HealLevel + meta.QteLevel;
            var scaling = Config.DamageScaling;
            return 1f + (totalLevels / scaling.DifficultyLevelDivisor) * scaling.DifficultyScalingRate;
        }

        int GetSymbolBaseDamage(SlotSymbol type) {
            switch (type) {
                case SlotSymbol.Dagger: return Config.BaseDaggerDamage;
                case SlotSymbol.Sword: return Config.BaseDaggerDamage + 2;
                case SlotSymbol.Fire: return Config.BaseDaggerDamage + 1;
                case SlotSymbol.Poison: return Config.BaseDaggerDamage - 1;
                default: return 0;
            }
        }

        int CalculatePlayerDamage(int symbolCount, SlotSymbol type, List<PowerUp> powerUps, List<Modifier> modifiers) {
            // 基础伤害 (每个符号的基础伤害 + 升级加成)
            float baseDamage = symbolCount * (GetSymbolBaseDamage(type) + meta.DamageLevel * Config.DamageUpgradeBonus);
            
            // Power-up 加成
            float damageMultiplier = 1f;
            foreach (var pu in powerUps) {
                if (pu.Type == PowerUpType.DamageBoost)
                    damageMultiplier += pu.Value;
            }
            
            // 暴击计算 (3连 = 暴击, 5连 = 超级暴击)
            float critMultiplier = 1f;
            if (symbolCount >= 5) critMultiplier = 3f;      // Mega Critical
            else if (symbolCount >= 3) critMultiplier = 2f; // Critical
            
            // Modifier 加成
            float modifierBonus = 0f;
            float modifierMultiplier = 1f;
            foreach (var mod in modifiers) {
                if (mod.Effect == ModifierEffect.FlatDamage)
                    modifierBonus += mod.Value;
                if (mod.Effect == ModifierEffect.PercentDamage)
                    modifierMultiplier += mod.Value;
            }
            
            // 最终伤害
            float finalDamage = (baseDamage + modifierBonus) * damageMultiplier * critMultiplier * modifierMultiplier;
            
            return Mathf.RoundToInt(Mathf.Max(1, finalDamage));
        }

        void ResolveRoll(IReadOnlyList<SlotSymbol> roll) {
            int daggers = 0, swords = 0, fires = 0, poisons = 0;
            int shields = 0, armors = 0;
            int coins = 0, heals = 0;
            int skills = 0, respins = 0, multipliers = 0, wilds = 0;
            
            foreach (var sym in roll) {
                switch (sym) {
                    // 攻击类
                    case SlotSymbol.Dagger: daggers++; break;
                    case SlotSymbol.Sword: swords++; break;
                    case SlotSymbol.Fire: fires++; break;
                    case SlotSymbol.Poison: poisons++; break;
                    
                    // 防御类
                    case SlotSymbol.Shield: shields++; break;
                    case SlotSymbol.Armor: armors++; break;
                    
                    // 资源类
                    case SlotSymbol.Coin: coins++; break;
                    case SlotSymbol.Heal: heals++; break;
                    
                    // 特殊类
                    case SlotSymbol.SkillCheck: skills++; break;
                    case SlotSymbol.Respin: respins++; break;
                    case SlotSymbol.Multiplier: multipliers++; break;
                    case SlotSymbol.Wild: wilds++; break;
                }
            }

            // 防御类符号处理
            if (shields > 0) {
                ShieldStacks.Update(x => x + shields);
                PushLog($"获得 {shields} 层盾牌。");
            }
            
            if (armors > 0) {
                armorStacks += armors;
                PushLog($"获得 {armors} 层护甲（永久减伤）。");
            }

            // 资源类符号处理
            if (coins > 0) {
                RunGold.Update(x => x + coins);
                PushLog($"拾取 {coins} 金币。");
            }

            if (heals > 0) {
                var healVal = heals * (Config.BaseHealAmount + meta.HealLevel);
                // Apply heal boost from power-ups
                float healMultiplier = 1f;
                foreach (var pu in activePowerUps) {
                    if (pu.Type == PowerUpType.HealBoost)
                        healMultiplier += pu.Value;
                }
                healVal = Mathf.RoundToInt(healVal * healMultiplier);
                PlayerHp.Set(Mathf.Min(PlayerMaxHp.Now, PlayerHp.Now + healVal));
                PushLog($"治疗 {healVal} 点生命。");
            }

            // 特殊类符号处理
            if (respins > 0) {
                PushLog($"获得 {respins} 次重转（未实现）。");
            }
            
            if (multipliers > 0) {
                PushLog($"倍率符号 x{multipliers}（增强相邻符号，未实现）。");
            }
            
            if (wilds > 0) {
                PushLog($"万能符号 x{wilds}（可替代任意符号，未实现）。");
            }

            // 攻击类符号处理
            int totalDamage = 0;
            
            if (daggers > 0) {
                int dmg = CalculatePlayerDamage(daggers, SlotSymbol.Dagger, activePowerUps, activeModifiers);
                totalDamage += dmg;
                PushLog($"匕首 x{daggers} 造成 {dmg} 伤害。");
            }
            
            if (swords > 0) {
                int dmg = CalculatePlayerDamage(swords, SlotSymbol.Sword, activePowerUps, activeModifiers);
                totalDamage += dmg;
                PushLog($"剑 x{swords} 造成 {dmg} 伤害。");
            }
            
            if (fires > 0) {
                int dmg = CalculatePlayerDamage(fires, SlotSymbol.Fire, activePowerUps, activeModifiers);
                totalDamage += dmg;
                burnStacks += fires;
                PushLog($"火焰 x{fires} 造成 {dmg} 伤害并施加 {fires} 层灼烧。");
            }
            
            if (poisons > 0) {
                int dmg = CalculatePlayerDamage(poisons, SlotSymbol.Poison, activePowerUps, activeModifiers);
                totalDamage += dmg;
                poisonStacks += poisons;
                PushLog($"毒素 x{poisons} 造成 {dmg} 伤害并施加 {poisons} 层毒素。");
            }

            if (skills > 0) {
                StartQte(totalDamage * Mathf.Max(1, skills));
            } else {
                ApplyDamageToEnemy(totalDamage);
            }
        }

        void StartQte(float baseDamage) {
            QteActive.Set(true);
            qteTimer = UnityEngine.Random.Range(0.1f, 0.9f);
            pendingDamage = baseDamage;
            var window = Config.TargetWindow(meta.QteLevel);
            QteWindow.Set(window);
            PushLog($"技能检定！窗口宽度 {window:0.00}，伤害 {pendingDamage:0}。");
        }

        public void HandleQteInput() {
            if (!QteActive.Now) return;
            var progress = QteProgress.Now;
            var window = Config.TargetWindow(meta.QteLevel);
            var center = 0.5f;
            var min = center - window * 0.5f;
            var max = center + window * 0.5f;
            var success = progress >= min && progress <= max;
            var multiplier = success ? 2f : 0.5f;
            QteActive.Set(false);
            qteTimer = 0f;
            var totalDamage = Mathf.RoundToInt(pendingDamage * multiplier);
            pendingDamage = 0f;
            PushLog(success ? $"QTE 成功！造成 {totalDamage} 伤害。" : $"QTE 失败，伤害减半：{totalDamage}");
            ApplyDamageToEnemy(totalDamage);
        }

        void ApplyDamageToEnemy(int damage) {
            if (damage > 0 && EnemyHp.Now > 0) {
                EnemyHp.Set(Mathf.Max(0, EnemyHp.Now - damage));
            }

            if (EnemyHp.Now <= 0) {
                OnEnemyDefeated();
                Spinning.Set(false);
                return;
            }

            EnemyTurn();
            Spinning.Set(false);
        }

        void OnEnemyDefeated() {
            var reward = CurrentEnemy().RewardEssence + RunGold.Now;
            meta.Essence += reward;
            SaveMeta();
            PushLog($"击败 {EnemyName.Now}！ 获得精华 {reward}");

            var next = EnemyIndex.Now + 1;
            EnemyIndex.Set(next);
            if (next >= Config.Chapter1.Count) {
                StatusText.Set("章节完成！重开继续刷精华或购买升级。");
                RunEnded.Set(true);
                return;
            }

            LoadEnemy(next);
        }

        void EnemyTurn() {
            currentTurn++;
            TurnCount.Set(currentTurn);
            
            var enemy = CurrentEnemy();
            var damageResult = CalculateEnemyDamage(enemy);
            
            // Apply armor reduction
            int incoming = damageResult.FinalDamage;
            int armorReduction = Mathf.Min(incoming, armorStacks);
            incoming = Mathf.Max(0, incoming - armorReduction);
            
            // Apply shield blocking
            var blocked = Mathf.Min(incoming, ShieldStacks.Now);
            var damage = Mathf.Max(0, incoming - blocked);
            ShieldStacks.Set(Mathf.Max(0, ShieldStacks.Now - incoming));
            
            if (damage > 0) {
                PlayerHp.Set(Mathf.Max(0, PlayerHp.Now - damage));
            }
            
            string rageInfo = damageResult.IsRaging ? " [怒气]" : "";
            PushLog($"敌人造成 {damage} 伤害（基础 {damageResult.BaseDamage}, 回合 x{damageResult.TurnMultiplier:F2}, 格挡 {blocked}, 护甲 -{armorReduction}）{rageInfo}。");
            
            // Apply DoT (Damage over Time) to enemy
            int dotDamage = poisonStacks + burnStacks;
            if (dotDamage > 0 && EnemyHp.Now > 0) {
                EnemyHp.Set(Mathf.Max(0, EnemyHp.Now - dotDamage));
                PushLog($"持续伤害 {dotDamage}（毒 {poisonStacks} + 烧 {burnStacks}）。");
                
                // Check if enemy died from DoT
                if (EnemyHp.Now <= 0) {
                    OnEnemyDefeated();
                    Spinning.Set(false);
                    return;
                }
            }

            if (PlayerHp.Now <= 0) {
                RunEnded.Set(true);
                StatusText.Set("你被击败，重开继续。");
            }
        }

        void LoadEnemy(int index) {
            if (index < 0 || index >= Config.Chapter1.Count) {
                StatusText.Set("章节完成！按重开进入新一局。");
                RunEnded.Set(true);
                SaveMeta();
                return;
            }
            var e = Config.Chapter1[index];
            EnemyName.Set(e.Name);
            EnemyMaxHp.Set(e.MaxHp);
            EnemyHp.Set(e.MaxHp);
            
            // Reset DoT stacks for new enemy
            poisonStacks = 0;
            burnStacks = 0;
            
            string bossTag = e.IsBoss ? " [BOSS]" : "";
            StatusText.Set($"遭遇：{e.Name}（伤害 {e.Damage}）{bossTag}");
        }

        SlotSymbol[] Roll() {
            var result = new SlotSymbol[Config.Reels];
            for (int i = 0; i < Config.Reels; i++) {
                result[i] = Config.Weights.Roll(rng);
            }
            SlotLabel.Set(string.Join(" | ", Array.ConvertAll(result, s => s.ToString())));
            return result;
        }

        EnemyData CurrentEnemy() {
            var idx = Mathf.Clamp(EnemyIndex.Now, 0, Config.Chapter1.Count - 1);
            return Config.Chapter1[idx];
        }

        void ApplyMetaToRun() {
            var hpRatio = PlayerMaxHp.Now > 0 ? (float)PlayerHp.Now / PlayerMaxHp.Now : 1f;
            var newMax = Config.BasePlayerHp + meta.HpLevel * 5;
            PlayerMaxHp.Set(newMax);
            PlayerHp.Set(Mathf.Clamp(Mathf.RoundToInt(newMax * hpRatio), 1, newMax));
            QteWindow.Set(Config.TargetWindow(meta.QteLevel));
        }

        string DefaultSlotLabel() {
            var arr = new string[Config.Reels];
            for (int i = 0; i < Config.Reels; i++) arr[i] = SlotSymbol.Blank.ToString();
            return string.Join(" | ", arr);
        }

        int GetLevel(UpgradeType type) {
            switch (type) {
                case UpgradeType.Hp: return meta.HpLevel;
                case UpgradeType.Damage: return meta.DamageLevel;
                case UpgradeType.Heal: return meta.HealLevel;
                case UpgradeType.Qte: return meta.QteLevel;
                default: return 0;
            }
        }

        void SetLevel(UpgradeType type, int val) {
            switch (type) {
                case UpgradeType.Hp: meta.HpLevel = val; break;
                case UpgradeType.Damage: meta.DamageLevel = val; break;
                case UpgradeType.Heal: meta.HealLevel = val; break;
                case UpgradeType.Qte: meta.QteLevel = val; break;
            }
        }

        void PushLog(string msg) {
            const int maxLines = 6;
            recentLog.Insert(0, msg);
            if (recentLog.Count > maxLines) recentLog.RemoveAt(recentLog.Count - 1);
            LogText.Set(string.Join("\n", recentLog));
        }

        void LoadMeta() {
            if (PlayerPrefs.HasKey(MetaKey)) {
                var json = PlayerPrefs.GetString(MetaKey, "{}");
                meta = JsonUtility.FromJson<MetaSave>(json);
            }
            MetaEssence.Set(meta.Essence);
            QteWindow.Set(Config.TargetWindow(meta.QteLevel));
        }

        void SaveMeta() {
            MetaEssence.Set(meta.Essence);
            PlayerPrefs.SetString(MetaKey, JsonUtility.ToJson(meta));
            PlayerPrefs.Save();
        }
    }
}
