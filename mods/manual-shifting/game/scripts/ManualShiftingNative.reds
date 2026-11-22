// The plugin's functions (src/plugin/main.cpp registers them), which CET calls too; change both together. Top level on
// purpose: a class in a module would be named "Module.Class", and the game would look for a native class by that name.
public native class ManualShiftingNative extends IScriptable {
  public static native func Version() -> String;
  public static native func Ready() -> Bool;
  public static native func GetSetting(key: String, fallback: String) -> String;
  public static native func SetSetting(key: String, value: String) -> Void;
  public static native func SetSuspended(suspended: Bool) -> Void;
  public static native func SetOverlayOpen(open: Bool) -> Void;
  // 0 nothing, 1 the engine stalled, turn it off, 2 the starter caught, turn it on. Reading clears it.
  public static native func TakeEngineRequest() -> Int32;
  // The mod drives the player's car: true for half a second after the car's last update.
  public static native func Driving() -> Bool;

  // The HUD's setting, and its values from the car's last update.
  public static native func HudOn() -> Bool;
  // A blinking part of the HUD shows while this is true: 150 ms on, 150 ms off.
  public static native func Blink() -> Bool;
  // -1 N, 0 R, 1 and up forward; in a shift, the gear it goes to.
  public static native func HudGear() -> Int32;
  // -1 the manual gearbox; the automatic's selector: 0 R, 1 N, 2 D.
  public static native func HudSelector() -> Int32;
  // The gear the lever is pushed toward while the revs don't match it, or -100.
  public static native func HudPushing() -> Int32;
  public static native func HudRpm() -> Float;
  public static native func HudMaxRpm() -> Float;
  // The manual gearbox's clutch: 0 in (the car driven) .. 1 pressed.
  public static native func HudClutch() -> Float;
  // 1 stalled, 2 engine off, 4 lugging, 8 shift light, 16 the automatic just refused a selector position.
  public static native func HudFlags() -> Int32;
  // With flag 16: the position it refused, 0 R or 2 D.
  public static native func HudRefused() -> Int32;
}
