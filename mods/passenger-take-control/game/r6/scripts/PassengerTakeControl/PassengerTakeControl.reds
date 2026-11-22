// Passenger Take Control: the cyberdeck's takeover hack on cars, offered and used from a passenger seat.
// What the game does without it, and why each change is this way, is in record/areas/passenger-take-control/log.md (2026-11-15).
module PassengerTakeControl

public abstract class PTC {
    // Log lines go to CET's gamelog.log, as Simple Vehicle Controls' do.
    public static func Log(text: String) {
        FTLog("[PassengerTakeControl] " + text);
    }

    // The car V sits in when V isn't its driver, else null.
    public static func PassengerOf(player: ref<GameObject>) -> wref<VehicleObject> {
        let car: wref<VehicleObject>;
        if !IsDefined(player) {
            return null;
        }
        let game = player.GetGame();
        if !VehicleComponent.GetVehicle(game, player, car) || VehicleComponent.IsDriver(game, player) {
            return null;
        }
        return car;
    }

    // The car V remote-drives, from the player state machine's blackboard. The game's native takeover writes it; the
    // scripts only read it (TakeOverControlSystem.ReleaseControlOfRemoteControlledVehicle).
    public static func RemoteCar(player: ref<GameObject>) -> wref<VehicleObject> {
        let car: wref<VehicleObject>;
        if !IsDefined(player) {
            return null;
        }
        let game = player.GetGame();
        let defs = GetAllBlackboardDefs();
        let board = GameInstance.GetBlackboardSystem(game).GetLocalInstanced(player.GetEntityID(), defs.PlayerStateMachine);
        if !IsDefined(board) {
            return null;
        }
        let id = board.GetEntityID(defs.PlayerStateMachine.EntityIDVehicleRemoteControlled);
        if !EntityID.IsDefined(id) || !VehicleComponent.GetVehicleFromID(game, id, car) {
            return null;
        }
        return car;
    }

    // True while V sits in one car and remote-drives another. The game's quests remote-drive the car V sits in
    // (inputContexts.xml, the comment on VehiclePassengerRemoteControlDrive), and there this is false, so the mod
    // leaves those scenes as the game plays them.
    public static func DrivesAnotherCar(player: ref<GameObject>) -> Bool {
        let seat: wref<VehicleObject>;
        let car = PTC.RemoteCar(player);
        if !IsDefined(car) || !car.IsVehicleRemoteControlled() {
            return false;
        }
        if !VehicleComponent.GetVehicle(player.GetGame(), player, seat) {
            return false;
        }
        return NotEquals(seat.GetEntityID(), car.GetEntityID());
    }

    public static func Name(car: wref<VehicleObject>) -> String {
        return IsDefined(car) ? TDBID.ToStringDEBUG(car.GetRecordID()) : "no car";
    }
}

// Set as the exit key ends remote driving from a seat, and cleared once the key is up. The car's own way out reads the
// same key, and while the key is still down it would take V out of the seat (IsExitVehicleBlocked below).
@addField(PlayerPuppet)
public let ptcHoldExit: Bool;

// True on the input context's events while V drives another car from a seat, from its OnEnter to its OnExit.
@addField(VehiclePassengerContextEvents)
public let ptcRemote: Bool;

// The takeover in a car's quickhack list for a passenger. The game builds the list here and leaves the takeover out
// whenever V sits in any vehicle, driver or passenger; the other three car hacks it offers there too. So for a
// passenger, the takeover is built as the game builds it on foot, with the same reasons to gray it out, and goes
// through the same finishing step: the cyberdeck and perk checks, and whether it's a crime. It goes to the top of the
// list, where the game puts it on foot. Not for the car V sits in, and not for a driver: the user asked for passengers.
// The rules below repeat the game's own function (vehicleComponentPS.script), so after a game patch compare the two.
@wrapMethod(VehicleComponentPS)
protected func GetQuickHackActions(out outActions: array<ref<DeviceAction>>, const context: script_ref<GetActionsContext>) {
    wrappedMethod(outActions, context);
    let game = this.GetGameInstance();
    let player = GetPlayer(game);
    let seat = PTC.PassengerOf(player);
    let car = this.GetOwnerEntity();
    if !IsDefined(seat) || !IsDefined(car) || this.GetIsDestroyed() {
        return;
    }
    if Equals(seat.GetEntityID(), car.GetEntityID()) {
        return;
    }
    if !PlayerDevelopmentSystem.GetData(player).IsNewPerkBoughtAnyLevel(gamedataNewPerkType.Intelligence_Right_Milestone_1) {
        return;
    }
    let range = TDB.GetFloat(t"player.vehicleQuickHacks.maxRange", 0.0);
    let inRange = car.GetDistanceToPlayerSquared() < range * range;
    let bikeUnderfoot = Equals(car.GetVehicleType(), gamedataVehicleType.Bike)
        && player.CheckIsStandingOnVehicle(car.GetEntityID());
    let action = this.ActionToggleTakeOverControl();
    action.SetObjectActionID(t"DeviceAction.TakeControlVehicleClassHack");
    action.SetExecutor(player);
    action.SetDurationValue(action.GetDurationTime());
    if !inRange || car.IsVehicleRemoteControlled() || bikeUnderfoot {
        action.SetInactiveWithReason(false, "LocKey#7003");
    }
    let state = this.GetVehicleControllerPS().GetState();
    if !car.IsHackable() || Equals(state, vehicleEState.Destroyed) || Equals(state, vehicleEState.Disabled)
        || car.IsVehicleInsideInnerAreaOfAreaSpeedLimiter() {
        action.SetInactiveWithReason(false, "LocKey#27694");
    }
    let extra: array<ref<DeviceAction>>;
    ArrayPush(extra, action);
    this.FinalizeGetQuickHackActions(extra, context);
    // The finishing step empties the list when the car's quickhacks are off, as it does the game's own list. It can
    // also add a car's network actions, which the game's own list has already, so only the takeover is kept.
    for done in extra {
        if IsDefined(done as ToggleTakeOverControl) {
            ArrayInsert(outActions, 0, done);
        }
    }
}

// The takeover's upload is done. Logged only for a passenger, the case this mod adds.
@wrapMethod(VehicleComponentPS)
protected func OnToggleTakeOverControl(evt: ref<ToggleTakeOverControl>) -> EntityNotificationType {
    let player = GetPlayer(this.GetGameInstance());
    let seat = PTC.PassengerOf(player);
    if IsDefined(seat) {
        PTC.Log("takeover of " + PTC.Name(this.GetOwnerEntity()) + " from a seat in " + PTC.Name(seat));
    }
    return wrappedMethod(evt);
}

// The input context while V drives another car from a seat. The game enters VehiclePassengerRemoteControlDrive
// whenever V is a passenger and a car is remote-driven, and its events class adds nothing to a passenger's: its
// passenger hints say the exit key gets V out, and nothing ends remote driving. So, as on foot, the exit key's hint
// says it ends remote driving, and the key does (VehicleRemoteControlDriverContextEvents, the on-foot context).
@wrapMethod(VehiclePassengerContextEvents)
protected func OnEnter(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) {
    wrappedMethod(stateContext, scriptInterface);
    let player = scriptInterface.executionOwner as PlayerPuppet;
    this.ptcRemote = IsDefined(this as VehiclePassengerRemoteControlDriverContextEvents) && PTC.DrivesAnotherCar(player);
    if !this.ptcRemote {
        return;
    }
    player.ptcHoldExit = false;
    if this.m_isGameplayInputHintManagerInitialized {
        this.RemoveVehiclePassengerInputHints(stateContext, scriptInterface);
        let label = "LocKey#36196";
        this.ShowInputHint(scriptInterface, n"Exit", n"PassengerTakeControl", label,
            inkInputHintHoldIndicationType.FromInputConfig, true);
    }
    PTC.Log("driving " + PTC.Name(PTC.RemoteCar(player)) + " from a seat");
}

// While driving from a seat the passenger's own update is left out: it would put the passenger hints back.
@wrapMethod(VehiclePassengerContextEvents)
protected func OnUpdate(timeDelta: Float, stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) {
    if !this.ptcRemote {
        wrappedMethod(timeDelta, stateContext, scriptInterface);
        return;
    }
    this.UpdateGyroAimingContexts(stateContext, scriptInterface);
    if !scriptInterface.IsActionJustPressed(n"Exit") {
        return;
    }
    let player = scriptInterface.executionOwner as PlayerPuppet;
    let car = PTC.RemoteCar(player);
    if IsDefined(car) {
        player.ptcHoldExit = true;
        car.SetVehicleRemoteControlled(false, false, true);
        PTC.Log("the exit key ended driving " + PTC.Name(car));
    }
}

@wrapMethod(VehiclePassengerContextEvents)
protected func OnExit(stateContext: ref<StateContext>, scriptInterface: ref<StateGameScriptInterface>) {
    if this.ptcRemote {
        this.ptcRemote = false;
        if this.m_isGameplayInputHintManagerInitialized {
            this.RemoveInputHintsBySource(scriptInterface, n"PassengerTakeControl");
        }
        PTC.Log("back in the seat");
    }
    wrappedMethod(stateContext, scriptInterface);
}

// The seat's own way out. The car V sits in reads the exit key every frame (VehicleTransition.HandleExitRequest), and
// a press held 0.3 s gets V out, so while V drives another car the way out is shut, and it stays shut after the exit
// key ended remote driving until the key is up.
@wrapMethod(DefaultTransition)
protected const func IsExitVehicleBlocked(const scriptInterface: ref<StateGameScriptInterface>) -> Bool {
    if wrappedMethod(scriptInterface) {
        return true;
    }
    let player = scriptInterface.executionOwner as PlayerPuppet;
    if !IsDefined(player) {
        return false;
    }
    if PTC.DrivesAnotherCar(player) {
        return true;
    }
    if player.ptcHoldExit {
        if scriptInterface.GetActionValue(n"Exit") > 0.0 {
            return true;
        }
        player.ptcHoldExit = false;
    }
    return false;
}
