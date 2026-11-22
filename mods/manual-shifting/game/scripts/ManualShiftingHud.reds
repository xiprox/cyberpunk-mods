// The gearbox's HUD while the mod drives the player's car, in both cameras: the gear (or the automatic's R N D, with
// the gear D is in), the speed, the RPM to the redline, and with the manual gearbox the clutch. It sits at the bottom
// right, where the game's third-person speedometer is, and that one is hidden while this shows, so third person doesn't
// get two RPM gauges. In the HUD layer, so it fades with the rest of the HUD in menus. CET calls Tick every frame
// (game/cet/init.lua); top level, as ManualShiftingNative is, so CET finds it by the plain name.
public class ManualShiftingHud extends ScriptableService {
    private let m_root: wref<inkCanvas>;
    // The texts, in the order of m_looks: the manual's gear, the automatic's R, N and D, the gear D is in, and the
    // message under the RPM (stalled, engine off).
    private let m_texts: array<wref<inkText>>;
    private let m_looks: array<Int32>; // each text's look (Paint), so a frame only touches what changed
    private let m_speed: wref<inkText>;
    private let m_units: wref<inkText>;
    private let m_segments: array<wref<inkRectangle>>;
    private let m_segmentLooks: array<Int32>;
    private let m_clutchLine: wref<inkCanvas>;
    private let m_clutchFill: wref<inkRectangle>;
    private let m_clutchWidth: Float;
    private let m_speedShown: Int32;
    private let m_miles: Bool;
    private let m_frames: Int32;

    // The game's third-person speedometer (hudCarController's root), and whether this HUD has it hidden.
    private let m_gameSpeedometer: wref<inkWidget>;
    private let m_hidingGame: Bool;

    public static func Tick() -> Void {
        let hud = ManualShiftingHud.Get();
        if IsDefined(hud) {
            hud.Update();
        }
    }

    public static func Adopt(speedometer: wref<inkWidget>) -> Void {
        let hud = ManualShiftingHud.Get();
        if IsDefined(hud) {
            hud.m_gameSpeedometer = speedometer;
            hud.m_hidingGame = false;
        }
    }

    private static func Get() -> ref<ManualShiftingHud> {
        return GameInstance.GetScriptableServiceContainer().GetService(n"ManualShiftingHud") as ManualShiftingHud;
    }

    private func Update() {
        let on = ManualShiftingNative.HudOn() && ManualShiftingNative.Driving();
        this.HideGameSpeedometer(on);
        if !on {
            if IsDefined(this.m_root) {
                this.m_root.SetVisible(false);
            }
            return;
        }
        // A load takes the HUD and our widgets with it, so they're built again.
        if !IsDefined(this.m_root) && !this.Build() {
            return;
        }
        this.m_root.SetVisible(true);

        let flags = ManualShiftingNative.HudFlags();
        let blink = ManualShiftingNative.Blink();
        let selector = ManualShiftingNative.HudSelector();
        let dead = (flags & 3) != 0; // stalled, or the engine off
        this.ShowGear(selector, flags, blink, dead);
        this.ShowSpeed();
        this.ShowRpm(flags, blink, dead);
        this.ShowBelow(selector, flags, dead);
    }

    // While this HUD shows, the game's speedometer is see-through; the game shows and hides it on its own (camera
    // changes, getting in), which leaves its opacity alone, so it's set again every frame.
    private func HideGameSpeedometer(hide: Bool) {
        if !IsDefined(this.m_gameSpeedometer) {
            return;
        }
        if hide {
            if this.m_gameSpeedometer.GetOpacity() != 0.0 {
                this.m_gameSpeedometer.SetOpacity(0.0);
            }
            this.m_hidingGame = true;
        } else if this.m_hidingGame {
            this.m_gameSpeedometer.SetOpacity(1.0);
            this.m_hidingGame = false;
        }
    }

    private func ShowGear(selector: Int32, flags: Int32, blink: Bool, dead: Bool) {
        let gear = ManualShiftingNative.HudGear();
        if selector < 0 {
            // The manual's gear dims while the engine is dead; the automatic's selector stays where it is.
            let pushing = ManualShiftingNative.HudPushing();
            if pushing != -100 {
                this.Text(0, "N > " + ManualShiftingHud.GearName(pushing), 2);
            } else {
                this.Text(0, ManualShiftingHud.GearName(gear), dead ? 4 : 1);
            }
            this.Text(1, "", 0);
            this.Text(2, "", 0);
            this.Text(3, "", 0);
            this.Text(4, "", 0);
            return;
        }
        this.Text(0, "", 0);
        let refused = (flags & 16) != 0 ? ManualShiftingNative.HudRefused() : -1;
        let letters: array<String> = ["R", "N", "D"];
        let i = 0;
        while i < 3 {
            let look = i == selector ? 1 : 4;
            if i == refused {
                look = blink ? 2 : 4;
            }
            this.Text(i + 1, letters[i], look);
            i += 1;
        }
        if selector == 2 && gear >= 1 {
            this.Text(4, IntToString(gear), 1);
        } else {
            this.Text(4, "", 0);
        }
    }

    // As the game's speedometer works it out (car_hud.script): the vehicle's speed through the game's own curve, in
    // the units the game's settings choose.
    private func ShowSpeed() {
        let game = GetGameInstance();
        let player = GetPlayer(game);
        if !IsDefined(player) {
            return;
        }
        let vehicle = player.GetMountedVehicle();
        if !IsDefined(vehicle) {
            return;
        }
        let blackboard = vehicle.GetBlackboard();
        if !IsDefined(blackboard) {
            return;
        }
        let speed = AbsF(blackboard.GetFloat(GetAllBlackboardDefs().Vehicle.SpeedValue));
        let multiplier = GameInstance.GetStatsDataSystem(game).GetValueFromCurve(n"vehicle_ui", speed, n"speed_to_multiplier");
        let mph = speed * multiplier;

        // The units setting only changes in the menu, so it's read twice a second or so.
        if this.m_frames % 30 == 0 {
            let units = GameInstance.GetSettingsSystem(game).GetVar(n"/interface", n"SpeedometerUnits") as ConfigVarListString;
            let miles = IsDefined(units) && units.GetIndex() == 1;
            if !Equals(miles, this.m_miles) || this.m_frames == 0 {
                this.m_miles = miles;
                this.m_units.SetLocalizedTextString(miles ? "LocKey#95281" : "LocKey#95356");
                this.m_speedShown = -1;
            }
        }
        this.m_frames += 1;

        let shown = this.m_miles ? RoundMath(mph) : RoundMath(mph * 1.60933995);
        if shown != this.m_speedShown {
            this.m_speedShown = shown;
            this.m_speed.SetText(IntToString(shown));
        }
    }

    // 16 segments from 0 to the engine's max RPM, the last two its redline. Lugging lights them yellow; the shift light
    // blinks them cyan.
    private func ShowRpm(flags: Int32, blink: Bool, dead: Bool) {
        let max = ManualShiftingNative.HudMaxRpm();
        let rpm = ManualShiftingNative.HudRpm();
        let count = ArraySize(this.m_segments);
        let lit = 0;
        if !dead && max > 0.0 {
            lit = Cast<Int32>(rpm / max * Cast<Float>(count) + 0.5);
            if rpm > 300.0 && lit < 1 {
                lit = 1;
            }
        }
        let litLook = 1;
        if (flags & 8) != 0 {
            litLook = blink ? 3 : -1;
        } else if (flags & 4) != 0 {
            litLook = 2;
        }
        let i = 0;
        while i < count {
            let look = i >= count - 2 ? 6 : 5;
            if i < lit && litLook > 0 {
                look = litLook;
            }
            if this.m_segmentLooks[i] != look {
                this.m_segmentLooks[i] = look;
                ManualShiftingHud.Paint(this.m_segments[i], look);
            }
            i += 1;
        }
    }

    // Under the RPM: the manual gearbox's clutch, or how to start the engine again.
    private func ShowBelow(selector: Int32, flags: Int32, dead: Bool) {
        if dead {
            this.m_clutchLine.SetVisible(false);
            if selector >= 0 {
                this.Text(5, "Engine off · N + starter", 2);
            } else if (flags & 1) != 0 {
                this.Text(5, "Stalled · clutch + starter", 2);
            } else {
                this.Text(5, "Engine off · clutch + starter", 2);
            }
            return;
        }
        this.Text(5, "", 0);
        this.m_clutchLine.SetVisible(selector < 0);
        if selector < 0 {
            let width = 284.0 * ClampF(ManualShiftingNative.HudClutch(), 0.0, 1.0);
            if AbsF(width - this.m_clutchWidth) > 0.5 {
                this.m_clutchWidth = width;
                this.m_clutchFill.SetSize(Vector2(width, 4.0));
            }
        }
    }

    private func Text(slot: Int32, text: String, look: Int32) {
        let widget = this.m_texts[slot];
        let current = widget.GetText();
        if !Equals(current, text) {
            widget.SetText(text);
        }
        if this.m_looks[slot] != look {
            this.m_looks[slot] = look;
            ManualShiftingHud.Paint(widget, look);
        }
    }

    // 0 hidden, 1 red, 2 yellow, 3 cyan, 4 dim red, 5 an unlit segment, 6 an unlit redline segment.
    private static func Paint(widget: wref<inkWidget>, look: Int32) {
        widget.SetVisible(look != 0);
        if look == 0 {
            return;
        }
        let color = HDRColor(1.1761, 0.3809, 0.3476, 1.0); // the game's red
        let opacity = 1.0;
        if look == 2 {
            color = HDRColor(1.1192, 0.8441, 0.2565, 1.0); // yellow
        } else if look == 3 {
            color = HDRColor(0.368627, 0.964706, 1.0, 1.0); // cyan, the game's blue
        } else if look == 4 {
            opacity = 0.35;
        } else if look == 5 {
            color = HDRColor(0.411765, 0.086275, 0.090196, 1.0); // dark red
            opacity = 0.6;
        } else if look == 6 {
            opacity = 0.3;
        }
        widget.SetTintColor(color);
        widget.SetOpacity(opacity);
    }

    private static func GearName(gear: Int32) -> String {
        if gear == -1 {
            return "N";
        }
        if gear == 0 {
            return "R";
        }
        return IntToString(gear);
    }

    private func Build() -> Bool {
        let layer = GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer");
        if !IsDefined(layer) {
            return false;
        }
        let window = layer.GetVirtualWindow();
        if !IsDefined(window) {
            return false;
        }

        // The HUD layer is about one unit to a screen pixel (Headset's HUD), so the cluster is 284 by 130.
        let root = new inkCanvas();
        root.SetName(n"ManualShiftingHud");
        root.SetAnchor(inkEAnchor.BottomRight);
        root.SetAnchorPoint(Vector2(1.0, 1.0));
        root.SetMargin(inkMargin(0.0, 0.0, 110.0, 90.0));
        root.SetSize(Vector2(284.0, 130.0));
        root.Reparent(window);
        this.m_root = root;

        let row = new inkHorizontalPanel();
        row.SetAnchor(inkEAnchor.TopLeft);
        row.SetSize(Vector2(190.0, 64.0));
        row.Reparent(root);
        ArrayClear(this.m_texts);
        ArrayClear(this.m_looks);
        this.AddText(row, 64, n"Semi-Bold", 0.0); // the manual's gear
        this.AddText(row, 44, n"Semi-Bold", 10.0); // R
        this.AddText(row, 44, n"Semi-Bold", 10.0); // N
        this.AddText(row, 44, n"Semi-Bold", 2.0); // D
        this.AddText(row, 30, n"Medium", 0.0); // the gear D is in

        this.m_speed = ManualShiftingHud.FixedText(root, 118.0, 0.0, 120.0, 64.0, 48, textHorizontalAlignment.Right);
        this.m_units = ManualShiftingHud.FixedText(root, 242.0, 0.0, 42.0, 60.0, 22, textHorizontalAlignment.Left);
        ManualShiftingHud.Paint(this.m_speed, 1);
        ManualShiftingHud.Paint(this.m_units, 1);
        this.m_speedShown = -1;
        this.m_frames = 0;

        ArrayClear(this.m_segments);
        ArrayClear(this.m_segmentLooks);
        let i = 0;
        while i < 16 {
            let segment = new inkRectangle();
            segment.SetAnchor(inkEAnchor.TopLeft);
            segment.SetMargin(inkMargin(Cast<Float>(i) * 18.0, 74.0, 0.0, 0.0));
            segment.SetSize(Vector2(14.0, 22.0));
            segment.Reparent(root);
            ArrayPush(this.m_segments, segment);
            ArrayPush(this.m_segmentLooks, -1);
            i += 1;
        }

        let line = new inkCanvas();
        line.SetAnchor(inkEAnchor.TopLeft);
        line.SetMargin(inkMargin(0.0, 106.0, 0.0, 0.0));
        line.SetSize(Vector2(284.0, 4.0));
        line.Reparent(root);
        this.m_clutchLine = line;
        let track = new inkRectangle();
        track.SetAnchor(inkEAnchor.TopLeft);
        track.SetSize(Vector2(284.0, 4.0));
        track.Reparent(line);
        ManualShiftingHud.Paint(track, 5);
        let fill = new inkRectangle();
        fill.SetAnchor(inkEAnchor.TopLeft);
        fill.SetSize(Vector2(0.0, 4.0));
        fill.Reparent(line);
        ManualShiftingHud.Paint(fill, 3);
        this.m_clutchFill = fill;
        this.m_clutchWidth = 0.0;

        let message = ManualShiftingHud.FixedText(root, 0.0, 100.0, 284.0, 28.0, 24, textHorizontalAlignment.Left);
        ArrayPush(this.m_texts, message);
        ArrayPush(this.m_looks, -1);
        return true;
    }

    private func AddText(row: ref<inkHorizontalPanel>, size: Int32, style: CName, gap: Float) {
        let text = new inkText();
        text.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
        text.SetFontStyle(style);
        text.SetFontSize(size);
        text.SetFitToContent(true);
        text.SetVAlign(inkEVerticalAlign.Bottom);
        text.SetMargin(inkMargin(0.0, 0.0, gap, 0.0));
        text.Reparent(row);
        ArrayPush(this.m_texts, text);
        ArrayPush(this.m_looks, -1);
    }

    private static func FixedText(parent: ref<inkCompoundWidget>, x: Float, y: Float, w: Float, h: Float, size: Int32,
                                  align: textHorizontalAlignment) -> ref<inkText> {
        let text = new inkText();
        text.SetFontFamily("base\\gameplay\\gui\\fonts\\raj\\raj.inkfontfamily");
        text.SetFontStyle(n"Medium");
        text.SetFontSize(size);
        text.SetAnchor(inkEAnchor.TopLeft);
        text.SetMargin(inkMargin(x, y, 0.0, 0.0));
        text.SetSize(Vector2(w, h));
        text.SetHorizontalAlignment(align);
        text.SetVerticalAlignment(textVerticalAlignment.Bottom);
        text.Reparent(parent);
        return text;
    }
}

// The game's third-person speedometer hands its root to the HUD above, which hides it while it shows.
@wrapMethod(hudCarController)
protected cb func OnInitialize() -> Bool {
    let result = wrappedMethod();
    ManualShiftingHud.Adopt(this.GetRootWidget());
    return result;
}
