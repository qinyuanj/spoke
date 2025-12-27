using UnityEngine;
using UnityEngine.UI;
using Spoke;

namespace Game.SlotsAndDaggers {

    /// <summary>Spoke bootstrap that wires config, model and HUD together.</summary>
    public class SlotsAndDaggersController : SpokeBehaviour {

        [Header("Config Overrides")]
        [SerializeField] int reels = 3;
        [SerializeField] float spinCooldown = 0.6f;
        [SerializeField] float qteSpeed = 1.6f;
        [SerializeField] int basePlayerHp = 24;
        [SerializeField] int baseDaggerDamage = 2;
        [SerializeField] int baseHealAmount = 3;

        SlotsAndDaggersConfig config;
        SlotsAndDaggersModel model;
        SlotsAndDaggersHUD hud;

        protected override void Init(EffectBuilder s) {
            config = BuildConfigFromInspector();
            model = new SlotsAndDaggersModel(config);
            hud = SlotsAndDaggersHUD.Build(config.Reels);

            BindUi(s);
            BindReactions(s);
            BindButtons();

            model.StartRun();
            UpdateUpgradeLabels();
        }

        void Update() {
            model.Tick(Time.deltaTime, Input.GetKeyDown(KeyCode.Space), Input.GetKeyDown(KeyCode.Return));
        }

        SlotsAndDaggersConfig BuildConfigFromInspector() {
            var cfg = SlotsAndDaggersConfig.CreateDefault();
            cfg.Reels = reels;
            cfg.SpinCooldown = spinCooldown;
            cfg.QteSpeed = qteSpeed;
            cfg.BasePlayerHp = basePlayerHp;
            cfg.BaseDaggerDamage = baseDaggerDamage;
            cfg.BaseHealAmount = baseHealAmount;
            return cfg;
        }

        void BindUi(EffectBuilder s) {
            s.Effect(s => {
                hud.PlayerText.text = $"玩家 HP {s.D(model.PlayerHp)}/{s.D(model.PlayerMaxHp)}  盾牌 {s.D(model.ShieldStacks)}";
                hud.EnemyText.text = $"敌人 {s.D(model.EnemyName)}  HP {s.D(model.EnemyHp)}/{s.D(model.EnemyMaxHp)}";
                hud.GoldText.text = $"本局金币: {s.D(model.RunGold)}  回合: {s.D(model.TurnCount)}";
                hud.EssenceText.text = $"精华: {s.D(model.MetaEssence)}";
                hud.InfoText.text = s.D(model.StatusText);
                hud.SpinButton.interactable = !s.D(model.Spinning) && !s.D(model.QteActive) && !s.D(model.RunEnded);
                hud.RestartButton.interactable = s.D(model.RunEnded);
                hud.QteButton.interactable = s.D(model.QteActive);
                hud.QteSlider.gameObject.SetActive(s.D(model.QteActive));
                hud.QteSlider.value = s.D(model.QteProgress);
                hud.QteButtonLabel.text = s.D(model.QteActive) ? "锁定 (空格)" : "等待技能检定";
                hud.LogTextBox.text = s.D(model.LogText);
            });

            s.Effect(s => UpdateReelsVisuals(s.D(model.SlotLabel)));
            s.Effect(s => hud.UpdateQteTarget(s.D(model.QteWindow)));
        }

        void BindReactions(EffectBuilder s) {
            s.Reaction(_ => model.DoSpin(), model.SpinTrigger);
            s.Reaction(_ => model.HandleRestartIfEnded(), model.RestartTrigger);
        }

        void BindButtons() {
            hud.SpinButton.onClick.AddListener(() => model.SpinTrigger.Invoke());
            hud.RestartButton.onClick.AddListener(() => model.RestartTrigger.Invoke());
            hud.QteButton.onClick.AddListener(model.HandleQteInput);

            hud.HpUpgradeBtn.onClick.AddListener(() => HandleUpgrade(UpgradeType.Hp));
            hud.DmgUpgradeBtn.onClick.AddListener(() => HandleUpgrade(UpgradeType.Damage));
            hud.HealUpgradeBtn.onClick.AddListener(() => HandleUpgrade(UpgradeType.Heal));
            hud.QteUpgradeBtn.onClick.AddListener(() => HandleUpgrade(UpgradeType.Qte));
        }

        void HandleUpgrade(UpgradeType type) {
            if (model.TryBuyUpgrade(type, out var feedback)) {
                UpdateUpgradeLabels();
            }
            model.StatusText.Set(feedback);
        }

        void UpdateUpgradeLabels() {
            hud.HpUpgradeLabel.text = $"升级生命 +5 (Lv {model.Meta.HpLevel})  消耗 {config.UpgradeCost(model.Meta.HpLevel)}";
            hud.DmgUpgradeLabel.text = $"升级匕首伤害 +1 (Lv {model.Meta.DamageLevel})  消耗 {config.UpgradeCost(model.Meta.DamageLevel)}";
            hud.HealUpgradeLabel.text = $"升级治疗 +1 (Lv {model.Meta.HealLevel})  消耗 {config.UpgradeCost(model.Meta.HealLevel)}";
            hud.QteUpgradeLabel.text = $"扩展QTE窗口 +3% (Lv {model.Meta.QteLevel})  消耗 {config.UpgradeCost(model.Meta.QteLevel)}";
            hud.EssenceText.text = $"精华: {model.MetaEssence.Now}";
        }

        void UpdateReelsVisuals(string label) {
            var parts = label.Split(new[] { " | " }, System.StringSplitOptions.None);
            for (int i = 0; i < hud.ReelLabels.Length; i++) {
                var sym = i < parts.Length ? parts[i] : SlotSymbol.Blank.ToString();
                hud.ReelLabels[i].text = sym;
                hud.ReelImages[i].color = SymbolColor(ParseSymbol(sym));
            }
        }

        SlotSymbol ParseSymbol(string text) {
            return System.Enum.TryParse<SlotSymbol>(text, out var sym) ? sym : SlotSymbol.Blank;
        }

        Color SymbolColor(SlotSymbol sym) {
            switch (sym) {
                // 攻击类
                case SlotSymbol.Dagger: return new Color(0.9f, 0.2f, 0.2f, 0.85f);
                case SlotSymbol.Sword: return new Color(0.8f, 0.1f, 0.1f, 0.85f);
                case SlotSymbol.Fire: return new Color(1f, 0.5f, 0f, 0.85f);
                case SlotSymbol.Poison: return new Color(0.4f, 0.8f, 0.2f, 0.85f);
                
                // 防御类
                case SlotSymbol.Shield: return new Color(0.2f, 0.6f, 1f, 0.85f);
                case SlotSymbol.Armor: return new Color(0.5f, 0.5f, 0.7f, 0.85f);
                
                // 资源类
                case SlotSymbol.Coin: return new Color(0.9f, 0.8f, 0.2f, 0.85f);
                case SlotSymbol.Heal: return new Color(0.3f, 0.9f, 0.3f, 0.85f);
                
                // 特殊类
                case SlotSymbol.SkillCheck: return new Color(0.9f, 0.4f, 0.9f, 0.85f);
                case SlotSymbol.Respin: return new Color(0.6f, 0.8f, 0.9f, 0.85f);
                case SlotSymbol.Multiplier: return new Color(1f, 0.9f, 0.4f, 0.85f);
                case SlotSymbol.Wild: return new Color(0.8f, 0.4f, 1f, 0.85f);
                
                default: return new Color(0.2f, 0.2f, 0.2f, 0.6f);
            }
        }
    }
}
