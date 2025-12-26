using UnityEngine;
using UnityEngine.UI;

namespace Game.SlotsAndDaggers {

    /// <summary>Builds and exposes references to the runtime HUD.</summary>
    public class SlotsAndDaggersHUD {
        public Canvas Canvas;
        public Text PlayerText, EnemyText, GoldText, EssenceText, InfoText, LogTextBox;
        public Text[] ReelLabels;
        public Image[] ReelImages;
        public Button SpinButton, RestartButton, QteButton;
        public Text SpinButtonLabel, RestartButtonLabel, QteButtonLabel;
        public Slider QteSlider;
        public Image QteTarget;
        public Button HpUpgradeBtn, DmgUpgradeBtn, HealUpgradeBtn, QteUpgradeBtn;
        public Text HpUpgradeLabel, DmgUpgradeLabel, HealUpgradeLabel, QteUpgradeLabel;

        public static SlotsAndDaggersHUD Build(int reels) {
            var hud = new SlotsAndDaggersHUD();

            var canvasGo = new GameObject("Canvas", typeof(Canvas), typeof(CanvasScaler), typeof(GraphicRaycaster));
            hud.Canvas = canvasGo.GetComponent<Canvas>();
            hud.Canvas.renderMode = RenderMode.ScreenSpaceOverlay;
            var scaler = canvasGo.GetComponent<CanvasScaler>();
            scaler.uiScaleMode = CanvasScaler.ScaleMode.ScaleWithScreenSize;
            scaler.referenceResolution = new Vector2(1280, 720);
            scaler.matchWidthOrHeight = 0.5f;

            var root = new GameObject("HUD");
            var rootRect = root.AddComponent<RectTransform>();
            rootRect.SetParent(hud.Canvas.transform, false);
            rootRect.anchorMin = Vector2.zero;
            rootRect.anchorMax = Vector2.one;
            rootRect.offsetMin = Vector2.zero;
            rootRect.offsetMax = Vector2.zero;
            var rootLayout = root.AddComponent<VerticalLayoutGroup>();
            rootLayout.spacing = 8;
            rootLayout.padding = new RectOffset(12, 12, 12, 12);

            // Top line
            var top = CreateHorizontal(rootRect, 4);
            hud.PlayerText = CreateLabel(top, "玩家", 18, FontStyle.Bold);
            hud.EnemyText = CreateLabel(top, "敌人", 18, FontStyle.Bold);
            hud.GoldText = CreateLabel(top, "金币", 16);
            hud.EssenceText = CreateLabel(top, "精华", 16);

            // Slot visuals
            var slotRow = CreateHorizontal(rootRect, 8);
            hud.ReelLabels = new Text[reels];
            hud.ReelImages = new Image[reels];
            for (int i = 0; i < reels; i++) {
                var slotCard = CreatePanel(slotRow, new Color(0.1f, 0.1f, 0.1f, 0.4f));
                var img = slotCard.GetComponent<Image>();
                img.color = new Color(0.2f, 0.2f, 0.2f, 0.8f);
                hud.ReelImages[i] = img;

                var txt = CreateLabel(slotCard.GetComponent<RectTransform>(), $"R{i + 1}", 22, FontStyle.Bold);
                txt.alignment = TextAnchor.MiddleCenter;
                var rt = txt.rectTransform;
                rt.anchorMin = Vector2.zero;
                rt.anchorMax = Vector2.one;
                rt.offsetMin = Vector2.zero;
                rt.offsetMax = Vector2.zero;
                hud.ReelLabels[i] = txt;
            }

            // Status + log
            var status = CreatePanel(rootRect, new Color(0.05f, 0.1f, 0.1f, 0.4f));
            hud.InfoText = CreateLabel(status.GetComponent<RectTransform>(), "就绪", 16);
            hud.InfoText.alignment = TextAnchor.MiddleLeft;
            hud.LogTextBox = CreateLabel(status.GetComponent<RectTransform>(), string.Empty, 14);
            hud.LogTextBox.alignment = TextAnchor.UpperLeft;
            var logRect = hud.LogTextBox.rectTransform;
            logRect.anchorMin = new Vector2(0, 0);
            logRect.anchorMax = new Vector2(1, 0.6f);
            logRect.offsetMin = new Vector2(6, 6);
            logRect.offsetMax = new Vector2(-6, -6);

            // Actions
            var actionRow = CreateHorizontal(rootRect, 8);
            hud.SpinButton = CreateButton(actionRow, "旋转 (Enter)", out hud.SpinButtonLabel);
            hud.RestartButton = CreateButton(actionRow, "重开", out hud.RestartButtonLabel);
            hud.RestartButtonLabel.text = "重开 (结束后可用)";
            hud.QteButton = CreateButton(actionRow, "锁定 (空格)", out hud.QteButtonLabel);

            // QTE
            var qtePanel = CreatePanel(rootRect, new Color(0.1f, 0.1f, 0.2f, 0.4f));
            var qteRect = qtePanel.GetComponent<RectTransform>();
            hud.QteSlider = new GameObject("QTE Slider", typeof(Slider), typeof(Image)).GetComponent<Slider>();
            hud.QteSlider.transform.SetParent(qteRect, false);
            var sliderRect = hud.QteSlider.GetComponent<RectTransform>();
            sliderRect.anchorMin = new Vector2(0.05f, 0.2f);
            sliderRect.anchorMax = new Vector2(0.95f, 0.6f);
            sliderRect.offsetMin = Vector2.zero;
            sliderRect.offsetMax = Vector2.zero;
            hud.QteSlider.minValue = 0;
            hud.QteSlider.maxValue = 1;
            hud.QteSlider.value = 0;
            hud.QteSlider.interactable = false;
            var sliderFill = new GameObject("Fill", typeof(Image)).GetComponent<Image>();
            sliderFill.color = new Color(0.3f, 0.9f, 0.3f, 0.8f);
            sliderFill.rectTransform.SetParent(hud.QteSlider.transform, false);
            hud.QteSlider.fillRect = sliderFill.rectTransform;
            hud.QteTarget = new GameObject("Target", typeof(Image)).GetComponent<Image>();
            hud.QteTarget.transform.SetParent(qteRect, false);
            hud.QteTarget.color = new Color(1f, 0.8f, 0.2f, 0.4f);
            hud.QteTarget.raycastTarget = false;
            hud.QteTarget.gameObject.SetActive(false);

            // Upgrades
            var upgrades = CreateHorizontal(rootRect, 8);
            hud.HpUpgradeBtn = CreateButton(upgrades, "升级生命", out hud.HpUpgradeLabel);
            hud.DmgUpgradeBtn = CreateButton(upgrades, "升级攻击", out hud.DmgUpgradeLabel);
            hud.HealUpgradeBtn = CreateButton(upgrades, "升级治疗", out hud.HealUpgradeLabel);
            hud.QteUpgradeBtn = CreateButton(upgrades, "升级QTE", out hud.QteUpgradeLabel);

            EnsureEventSystem(hud.Canvas.transform);
            return hud;
        }

        public void UpdateQteTarget(float window) {
            if (QteTarget == null) return;
            QteTarget.gameObject.SetActive(true);
            var rect = QteTarget.rectTransform;
            rect.anchorMin = new Vector2(0.5f - window * 0.5f, 0.2f);
            rect.anchorMax = new Vector2(0.5f + window * 0.5f, 0.8f);
            rect.offsetMin = Vector2.zero;
            rect.offsetMax = Vector2.zero;
        }

        static RectTransform CreateHorizontal(RectTransform parent, float spacing) {
            var go = new GameObject("Row", typeof(RectTransform), typeof(HorizontalLayoutGroup));
            var rect = go.GetComponent<RectTransform>();
            rect.SetParent(parent, false);
            rect.anchorMin = new Vector2(0, 0);
            rect.anchorMax = new Vector2(1, 0);
            rect.offsetMin = Vector2.zero;
            rect.offsetMax = Vector2.zero;
            var layout = go.GetComponent<HorizontalLayoutGroup>();
            layout.spacing = spacing;
            layout.childForceExpandHeight = false;
            layout.childForceExpandWidth = true;
            layout.childControlWidth = true;
            layout.childControlHeight = true;
            layout.childAlignment = TextAnchor.MiddleLeft;
            return rect;
        }

        static RectTransform CreatePanel(RectTransform parent, Color color) {
            var go = new GameObject("Panel", typeof(RectTransform), typeof(Image));
            var rect = go.GetComponent<RectTransform>();
            rect.SetParent(parent, false);
            rect.sizeDelta = new Vector2(0, 120);
            var img = go.GetComponent<Image>();
            img.color = color;
            var layout = go.AddComponent<LayoutElement>();
            layout.flexibleWidth = 1f;
            layout.preferredHeight = 120f;
            return rect;
        }

        static Text CreateLabel(RectTransform parent, string text, int size, FontStyle style = FontStyle.Normal) {
            var go = new GameObject("Text", typeof(RectTransform), typeof(Text));
            var rect = go.GetComponent<RectTransform>();
            rect.SetParent(parent, false);
            rect.sizeDelta = new Vector2(0, 28);
            var label = go.GetComponent<Text>();
            label.text = text;
            label.font = Resources.GetBuiltinResource<Font>("LegacyRuntime.ttf");
            label.color = Color.white;
            label.fontSize = size;
            label.fontStyle = style;
            label.alignment = TextAnchor.MiddleLeft;
            return label;
        }

        static Button CreateButton(RectTransform parent, string label, out Text labelRef) {
            var go = new GameObject("Button", typeof(RectTransform), typeof(Image), typeof(Button));
            var rect = go.GetComponent<RectTransform>();
            rect.SetParent(parent, false);
            rect.sizeDelta = new Vector2(160, 50);
            var img = go.GetComponent<Image>();
            img.color = new Color(0.2f, 0.2f, 0.25f, 0.9f);
            var btn = go.GetComponent<Button>();
            var le = go.AddComponent<LayoutElement>();
            le.preferredWidth = 160f;
            le.preferredHeight = 50f;
            le.flexibleWidth = 1f;
            labelRef = CreateLabel(rect, label, 16, FontStyle.Bold);
            var lrt = labelRef.rectTransform;
            lrt.anchorMin = Vector2.zero;
            lrt.anchorMax = Vector2.one;
            lrt.offsetMin = Vector2.zero;
            lrt.offsetMax = Vector2.zero;
            labelRef.alignment = TextAnchor.MiddleCenter;
            return btn;
        }

        static void EnsureEventSystem(Transform parent) {
            if (UnityEngine.Object.FindObjectOfType<UnityEngine.EventSystems.EventSystem>() != null) return;
            var es = new GameObject("EventSystem", typeof(UnityEngine.EventSystems.EventSystem), typeof(UnityEngine.EventSystems.StandaloneInputModule));
            es.transform.SetParent(parent, false);
        }
    }
}
