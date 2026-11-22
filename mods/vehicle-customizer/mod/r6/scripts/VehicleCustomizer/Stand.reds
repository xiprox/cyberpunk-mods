// Vehicle Customizer: the colour stand, put up from F7's Workshop tab for everyone in a session (record/areas/vehicle-customizer/log.md,
// 2026-11-08). Where it stands is one key of the session's state, so a late joiner reads it like any other, and each
// player's game spawns its own copy: nothing about the stand goes through NightCoop's sync. Out of a session it's only
// V's, until the next load. The clicks that ask for it aren't on the game thread, so the work waits for NightCoop's
// frame (VCCoop.OnFrame; the same rule as the engine's writes).
module VehicleCustomizer

public class VCStand extends ScriptableSystem {
    private let m_id: EntityID;
    // What stands here now ("x:y:z:yaw", "" none), and what's been asked for: both the same once the frame has run.
    private let m_shown: String;
    private let m_goal: String;
    private let m_pending: Bool;
    private let m_publish: Bool;

    public static func Get(game: GameInstance) -> ref<VCStand> {
        return GameInstance.GetScriptableSystemsContainer(game).Get(n"VehicleCustomizer.VCStand") as VCStand;
    }

    // Its key in the session's state.
    public static func Key() -> String {
        return "stand";
    }

    public func IsUp() -> Bool {
        return StrLen(this.m_goal) > 0;
    }

    // In front of V, its front to them: the stand's front is its -Y, so its +Y points the way V looks. A second press
    // moves it. False from inside a car, where it would stand in the bonnet.
    public func PlaceHere() -> Bool {
        let player = GetPlayer(this.GetGameInstance());
        if !IsDefined(player) || IsDefined(player.GetMountedVehicle()) {
            return false;
        }
        let at = player.GetWorldPosition();
        let f = player.GetWorldForward();
        let distance = 2.2;
        this.Ask(FloatToStringPrec(at.X + f.X * distance, 3) + ":" + FloatToStringPrec(at.Y + f.Y * distance, 3) + ":"
            + FloatToStringPrec(at.Z, 3) + ":" + FloatToStringPrec(AtanF(-f.X, f.Y), 4));
        return true;
    }

    public func TakeDown() {
        this.Ask("");
    }

    private func Ask(place: String) {
        this.m_goal = place;
        this.m_pending = true;
        this.m_publish = true;
        VCStandAsked(this);
    }

    // The session's word on where it stands, "" gone (VCCoop's events, and its first frame in a session).
    public func OnState(place: String) {
        this.m_goal = place;
        this.m_pending = true;
    }

    // A session starting on the host: a stand put up before it goes to everyone.
    public func OnHosting() {
        if this.IsUp() {
            this.m_pending = true;
            this.m_publish = true;
        }
    }

    // On the game thread: VCCoop.OnFrame, every frame.
    public func OnFrame() {
        if !this.m_pending || !GameInstance.GetDynamicEntitySystem().IsReady() {
            return;
        }
        this.m_pending = false;
        this.Show(this.m_goal);
        if this.m_publish {
            this.m_publish = false;
            // Dropped out of a session (VCEngine.OnCoopFrame), where it's only V's.
            VCEngine.Get(this.GetGameInstance()).PutState(VCStand.Key(), this.m_goal);
        }
    }

    private func Show(place: String) {
        // Our own change comes back from the host as the same words, and doesn't put it up twice.
        if Equals(place, this.m_shown) {
            return;
        }
        let system = GameInstance.GetDynamicEntitySystem();
        if StrLen(this.m_shown) > 0 {
            system.DeleteEntity(this.m_id);
        }
        this.m_shown = place;
        let parts = StrSplit(place, ":");
        if ArraySize(parts) < 4 {
            return;
        }
        let yaw = StringToFloat(parts[3]);
        let turn: Quaternion;
        turn.k = SinF(yaw / 2.0);
        turn.r = CosF(yaw / 2.0);
        let spec = new DynamicEntitySpec();
        spec.templatePath = r"vehiclecustomizer\\stand\\vc_stand.ent";
        spec.appearanceName = n"default";
        spec.position = new Vector4(StringToFloat(parts[0]), StringToFloat(parts[1]), StringToFloat(parts[2]), 1.0);
        spec.orientation = turn;
        spec.alwaysSpawned = true;
        spec.spawnInView = true;
        spec.persistState = false;
        spec.persistSpawn = false;
        // The paint tool finds the stand by this tag.
        spec.tags = [n"vc_stand"];
        this.m_id = system.CreateEntity(spec);
        VCLiveLog("colour stand at " + place);
    }
}

// With NightCoop its frame does the work; without it there's no frame and no session, and the stand goes up at once.
@if(ModuleExists("NightCoop"))
public func VCStandAsked(stand: ref<VCStand>) {}

@if(!ModuleExists("NightCoop"))
public func VCStandAsked(stand: ref<VCStand>) {
    stand.OnFrame();
}
