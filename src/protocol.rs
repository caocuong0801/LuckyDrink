use serde::{Deserialize, Serialize};

use crate::room::RoomSnapshot;

#[derive(Clone, Debug, PartialEq, Eq, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ClientCommand {
    CreateRoom {
        display_name: String,
    },
    JoinRoom {
        room_code: String,
        display_name: String,
    },
    Reconnect {
        room_code: String,
        player_id: String,
        reconnect_token: String,
    },
    StartGame,
    Spin,
    DismissResult,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum ServerMessage {
    Session {
        room_code: String,
        player_id: String,
        reconnect_token: String,
    },
    RoomState {
        state: RoomSnapshot,
    },
    Error {
        code: String,
        message: String,
    },
}
