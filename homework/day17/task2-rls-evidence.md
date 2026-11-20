# Row-level security evidence (no second sign-in)

## FMH Technician
- prvReadfmh_WorkOrder     depth = Local
- prvWritefmh_WorkOrder    depth = Basic
- prvAppendTofmh_WorkOrder depth = Local

## FMH Dispatcher
- prvDeletefmh_WorkOrder   depth = Local
- prvCreatefmh_WorkOrder   depth = Local
- prvReadfmh_WorkOrder     depth = Local
- prvWritefmh_WorkOrder    depth = Basic
- prvAppendfmh_WorkOrder   depth = Local
- prvAppendTofmh_WorkOrder depth = Local
- prvAssignfmh_WorkOrder   depth = Local

## MCP session identity
- Delegated token for the signed-in user; my roles: System Administrator, Basic User
- Active work orders visible to me through the Web API: 29 (same security model MCP uses)
