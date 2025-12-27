using System;
using System.Collections.Generic;
using UnityEngine;

namespace Game.SlotsAndDaggers {

    public enum SlotSymbol { 
        // 攻击类
        Dagger,         // 匕首 - 基础物理伤害
        Sword,          // 剑 - 较高物理伤害
        Fire,           // 火焰 - 魔法伤害
        Poison,         // 毒素 - 持续伤害
        
        // 防御类
        Shield,         // 盾牌 - 格挡伤害
        Armor,          // 护甲 - 永久减伤
        
        // 资源类
        Coin,           // 金币 - 购买升级
        Heal,           // 治疗 - 恢复生命
        
        // 特殊类
        SkillCheck,     // 技能检定 - QTE
        Respin,         // 重转 - 重新转动部分轮盘
        Multiplier,     // 倍率 - 增加相邻符号效果
        Wild,           // 万能牌 - 可替代任意符号
        
        Blank           // 空白
    }

    [Serializable]
    public struct EnemyData {
        public string Name;
        public int MaxHp;
        public int Damage;
        public int RewardEssence;
        public Color Color;
        public bool IsBoss;
        public float BossRageThreshold2;    // Boss 二阶段阈值
        public float BossRageMultiplier2;   // Boss 二阶段倍率
    }

    [Serializable]
    public class PowerUp {
        public string Id;
        public string Name;
        public string Description;
        public PowerUpType Type;
        public float Value;
        public int Rarity; // 1-3星
    }

    public enum PowerUpType {
        DamageBoost,        // 伤害增加 X%
        HealBoost,          // 治疗增加 X%
        ShieldBoost,        // 护盾效果增加
        CritChance,         // 暴击几率
        CritDamage,         // 暴击伤害
        SymbolWeight,       // 特定符号出现概率
        GoldMultiplier,     // 金币获取倍率
        Thorns,             // 反伤
        Lifesteal,          // 生命偷取
        PoisonOnHit,        // 攻击附带毒伤
        BurnOnHit,          // 攻击附带灼烧
    }

    [Serializable]
    public class Modifier {
        public string Id;
        public string Name;
        public ModifierTarget Target;
        public ModifierEffect Effect;
        public float Value;
        public int Duration; // -1 = 永久
    }

    public enum ModifierTarget { Player, Enemy, Symbol, Global }
    
    public enum ModifierEffect {
        FlatDamage,         // 固定伤害加成
        PercentDamage,      // 百分比伤害加成
        DamageReduction,    // 伤害减免
        DoT,                // 持续伤害 (毒/烧)
        Stun,               // 眩晕
        Weakness,           // 虚弱
        Strengthen,         // 强化
    }

    [Serializable]
    public class DamageScalingConfig {
        public float TurnGrowthRate = 0.03f;        // 每回合增长 3%
        public float RageThreshold = 0.3f;          // 怒气触发阈值 (30%血量)
        public float RageMultiplier = 1.25f;        // 怒气伤害倍率
        public float EnemyIndexScaling = 0.08f;     // 每个敌人阶段 +8%
        public float MaxDamageMultiplier = 3.5f;    // 伤害上限倍率
        public int TurnCapForGrowth = 30;           // 回合增长上限
        public int DifficultyLevelDivisor = 5;      // 难度等级除数
        public float DifficultyScalingRate = 0.02f; // 每难度等级增长率 2%
    }

    [Serializable]
    public class SlotWeights {
        [Serializable]
        public struct Entry {
            public SlotSymbol Symbol;
            public int Weight;
        }

        public List<Entry> Entries = new List<Entry>();

        public SlotSymbol Roll(System.Random rng) {
            var total = 0;
            foreach (var e in Entries) total += Mathf.Max(0, e.Weight);
            var roll = rng.Next(0, Math.Max(1, total));
            var accum = 0;
            foreach (var e in Entries) {
                accum += Mathf.Max(0, e.Weight);
                if (roll < accum) return e.Symbol;
            }
            return SlotSymbol.Blank;
        }

        public static SlotWeights Default() {
            return new SlotWeights {
                Entries = new List<Entry> {
                    // 攻击类
                    new Entry { Symbol = SlotSymbol.Dagger, Weight = 30 },
                    new Entry { Symbol = SlotSymbol.Sword, Weight = 20 },
                    new Entry { Symbol = SlotSymbol.Fire, Weight = 16 },
                    new Entry { Symbol = SlotSymbol.Poison, Weight = 14 },
                    
                    // 防御类
                    new Entry { Symbol = SlotSymbol.Shield, Weight = 22 },
                    new Entry { Symbol = SlotSymbol.Armor, Weight = 12 },
                    
                    // 资源类
                    new Entry { Symbol = SlotSymbol.Coin, Weight = 20 },
                    new Entry { Symbol = SlotSymbol.Heal, Weight = 14 },
                    
                    // 特殊类
                    new Entry { Symbol = SlotSymbol.SkillCheck, Weight = 12 },
                    new Entry { Symbol = SlotSymbol.Respin, Weight = 2 },       // 降低未实现功能的权重
                    new Entry { Symbol = SlotSymbol.Multiplier, Weight = 3 },   // 降低未实现功能的权重
                    new Entry { Symbol = SlotSymbol.Wild, Weight = 2 },         // 降低未实现功能的权重
                    
                    new Entry { Symbol = SlotSymbol.Blank, Weight = 8 },
                }
            };
        }
    }

    [Serializable]
    public class SlotsAndDaggersConfig {
        public int Reels = 3;
        public float SpinCooldown = 0.6f;
        public float QteSpeed = 1.6f;
        public int BasePlayerHp = 24;
        public int BaseDaggerDamage = 2;
        public int BaseHealAmount = 3;
        public int DamageUpgradeBonus = 1;
        public SlotWeights Weights = SlotWeights.Default();
        public List<EnemyData> Chapter1 = new List<EnemyData>();
        public DamageScalingConfig DamageScaling = new DamageScalingConfig();

        public static SlotsAndDaggersConfig CreateDefault() {
            var cfg = new SlotsAndDaggersConfig();
            
            // 初期敌人 (1-3)
            cfg.Chapter1.Add(new EnemyData { Name = "流浪盗匪", MaxHp = 22, Damage = 3, RewardEssence = 5, Color = new Color(0.8f, 0.2f, 0.2f) });
            cfg.Chapter1.Add(new EnemyData { Name = "野猪", MaxHp = 18, Damage = 4, RewardEssence = 4, Color = new Color(0.6f, 0.4f, 0.3f) });
            cfg.Chapter1.Add(new EnemyData { Name = "腐化士兵", MaxHp = 28, Damage = 4, RewardEssence = 6, Color = new Color(0.7f, 0.4f, 0.2f) });
            
            // 中期敌人 (4-6)
            cfg.Chapter1.Add(new EnemyData { Name = "暗影匕首手", MaxHp = 32, Damage = 5, RewardEssence = 7, Color = new Color(0.3f, 0.2f, 0.6f) });
            cfg.Chapter1.Add(new EnemyData { Name = "骷髅弓手", MaxHp = 26, Damage = 6, RewardEssence = 7, Color = new Color(0.9f, 0.9f, 0.8f) });
            cfg.Chapter1.Add(new EnemyData { Name = "锤击哥布林", MaxHp = 35, Damage = 5, RewardEssence = 8, Color = new Color(0.4f, 0.7f, 0.3f) });
            
            // 后期敌人 (7-9)
            cfg.Chapter1.Add(new EnemyData { Name = "诅咒法师", MaxHp = 30, Damage = 7, RewardEssence = 9, Color = new Color(0.5f, 0.2f, 0.8f) });
            cfg.Chapter1.Add(new EnemyData { Name = "铁甲傀儡", MaxHp = 50, Damage = 4, RewardEssence = 10, Color = new Color(0.5f, 0.5f, 0.5f) });
            cfg.Chapter1.Add(new EnemyData { Name = "酷尔骑士", MaxHp = 42, Damage = 6, RewardEssence = 11, Color = new Color(0.3f, 0.3f, 0.8f) });
            
            // Boss
            cfg.Chapter1.Add(new EnemyData { 
                Name = "镀金骑士", 
                MaxHp = 65, 
                Damage = 8, 
                RewardEssence = 25, 
                Color = new Color(0.9f, 0.8f, 0.2f),
                IsBoss = true,
                BossRageThreshold2 = 0.5f,
                BossRageMultiplier2 = 1.25f
            });
            
            return cfg;
        }

        public int UpgradeCost(int level) => 8 + level * 5;

        public float TargetWindow(int qteLevel) => Mathf.Clamp01(0.22f + qteLevel * 0.03f);
    }
}
