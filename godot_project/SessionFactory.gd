extends RefCounted

# Connect acknowledgements before UI observers so every window sees the same state.
static func create(mcu: Node) -> RefCounted:
    var adapter := load("res://SimulationSession.cs") as Script
    if adapter == null or not adapter.can_instantiate():
        return null
    var session: RefCounted = adapter.new()
    session.bind_mcu(mcu)
    mcu.connect(&"firmware_started",Callable(session,"confirm_boot"))
    if session.debug_capabilities().control:
        mcu.connect(&"debug_state",Callable(session,"confirm_debug"))
    mcu.connect(&"simulation_error",Callable(session,"fail_session"))
    return session
