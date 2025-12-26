using System;
using System.Collections.Generic;
using UnityEngine;

namespace Game.SlotsAndDaggers {

    public enum SlotSymbol { Dagger, Shield, Coin, Heal, SkillCheck, Blank }

    [Serializable]
    public struct EnemyData {
        public string Name;
        public int MaxHp;
        public int Damage;
        public int RewardEssence;
        public Color Color;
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
                    new Entry { Symbol = SlotSymbol.Dagger, Weight = 32 },
                    new Entry { Symbol = SlotSymbol.Shield, Weight = 20 },
                    new Entry { Symbol = SlotSymbol.Coin, Weight = 18 },
                    new Entry { Symbol = SlotSymbol.Heal, Weight = 12 },
                    new Entry { Symbol = SlotSymbol.SkillCheck, Weight = 10 },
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
        public SlotWeights Weights = SlotWeights.Default();
        public List<EnemyData> Chapter1 = new List<EnemyData>();

        public static SlotsAndDaggersConfig CreateDefault() {
            var cfg = new SlotsAndDaggersConfig();
            cfg.Chapter1.Add(new EnemyData { Name = "流浪盗匪", MaxHp = 22, Damage = 3, RewardEssence = 5, Color = new Color(0.8f, 0.2f, 0.2f) });
            cfg.Chapter1.Add(new EnemyData { Name = "腐化士兵", MaxHp = 28, Damage = 4, RewardEssence = 6, Color = new Color(0.7f, 0.4f, 0.2f) });
            cfg.Chapter1.Add(new EnemyData { Name = "暗影匕首手", MaxHp = 32, Damage = 5, RewardEssence = 7, Color = new Color(0.3f, 0.2f, 0.6f) });
            cfg.Chapter1.Add(new EnemyData { Name = "镀金骑士", MaxHp = 40, Damage = 6, RewardEssence = 10, Color = new Color(0.8f, 0.7f, 0.2f) });
            return cfg;
        }

        public int UpgradeCost(int level) => 8 + level * 5;

        public float TargetWindow(int qteLevel) => Mathf.Clamp01(0.22f + qteLevel * 0.03f);
    }
}
