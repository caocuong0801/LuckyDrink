use serde::Serialize;
use std::fmt;

pub type PlayerId = String;

pub const MAX_PLAYERS: usize = 8;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Phase {
    Lobby,
    WaitingForSpin,
    ResultOpen,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct PlayerSnapshot {
    pub id: PlayerId,
    pub name: String,
    pub connected: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct WheelSegmentSnapshot {
    pub id: String,
    pub challenge: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ResultSnapshot {
    pub spin_id: u64,
    pub spinner_id: PlayerId,
    pub segment_id: String,
    pub challenge: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct GraceSnapshot {
    pub player_id: PlayerId,
    pub ends_at_unix_ms: u64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct RoomSnapshot {
    pub code: String,
    pub host_id: PlayerId,
    pub phase: Phase,
    pub players: Vec<PlayerSnapshot>,
    pub current_player_id: Option<PlayerId>,
    pub result: Option<ResultSnapshot>,
    pub wheel: Vec<WheelSegmentSnapshot>,
    pub grace: Option<GraceSnapshot>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RoomError {
    RoomFull,
    AlreadyStarted,
    NotHost,
    NotEnoughPlayers,
    InvalidPhase,
    NotCurrentPlayer,
    NotSpinner,
    UnknownPlayer,
    InvalidSegment,
}

impl fmt::Display for RoomError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        let message = match self {
            Self::RoomFull => "room is full",
            Self::AlreadyStarted => "game has already started",
            Self::NotHost => "only the host can start the game",
            Self::NotEnoughPlayers => "at least two players are required",
            Self::InvalidPhase => "command is not valid in the current game phase",
            Self::NotCurrentPlayer => "it is not this player's turn",
            Self::NotSpinner => "only the player who spun can dismiss the result",
            Self::UnknownPlayer => "player does not belong to this room",
            Self::InvalidSegment => "selected wheel segment does not exist",
        };
        formatter.write_str(message)
    }
}

impl std::error::Error for RoomError {}

#[derive(Clone)]
struct Player {
    id: PlayerId,
    name: String,
    connected: bool,
}

#[derive(Clone, Copy)]
struct Segment {
    id: &'static str,
    challenge: &'static str,
}

const WHEEL: [Segment; 12] = [
    Segment {
        id: "small_sip",
        challenge: "Uống 1 ngụm nhỏ",
    },
    Segment {
        id: "choose_sip",
        challenge: "Chọn một người uống 1 ngụm nhỏ",
    },
    Segment {
        id: "table_sip",
        challenge: "Cả bàn uống 1 ngụm nhỏ",
    },
    Segment {
        id: "switch_seats",
        challenge: "Đổi chỗ với người bên phải",
    },
    Segment {
        id: "embarrassing_story",
        challenge: "Kể một chuyện xấu hổ trong 15 giây",
    },
    Segment {
        id: "praise_someone",
        challenge: "Nói lời khen thật lòng với một người",
    },
    Segment {
        id: "animal_imitation",
        challenge: "Bắt chước một con vật, cả bàn đoán",
    },
    Segment {
        id: "sing_a_line",
        challenge: "Hát 1 câu của bài bất kỳ",
    },
    Segment {
        id: "group_photo_pose",
        challenge: "Tạo dáng ảnh nhóm trong 5 giây",
    },
    Segment {
        id: "fun_rule",
        challenge: "Đặt một luật vui cho 1 vòng kế tiếp",
    },
    Segment {
        id: "skip_challenge",
        challenge: "Miễn thử thách — lượt vẫn theo thứ tự",
    },
    Segment {
        id: "water_break",
        challenge: "Uống nước / nghỉ 1 lượt",
    },
];

pub struct Room {
    code: String,
    host_id: PlayerId,
    players: Vec<Player>,
    phase: Phase,
    current_player_index: Option<usize>,
    result: Option<ResultSnapshot>,
    grace: Option<GraceSnapshot>,
    next_player_number: u64,
    next_spin_id: u64,
}

impl Room {
    pub fn new(code: impl Into<String>, host_name: impl Into<String>) -> Self {
        let host_id = "player-1".to_owned();
        Self {
            code: code.into(),
            host_id: host_id.clone(),
            players: vec![Player {
                id: host_id,
                name: host_name.into(),
                connected: true,
            }],
            phase: Phase::Lobby,
            current_player_index: None,
            result: None,
            grace: None,
            next_player_number: 2,
            next_spin_id: 1,
        }
    }

    pub fn add_player(&mut self, name: impl Into<String>) -> Result<PlayerId, RoomError> {
        if self.phase != Phase::Lobby {
            return Err(RoomError::AlreadyStarted);
        }
        if self.players.len() == MAX_PLAYERS {
            return Err(RoomError::RoomFull);
        }

        let id = format!("player-{}", self.next_player_number);
        self.next_player_number += 1;
        self.players.push(Player {
            id: id.clone(),
            name: name.into(),
            connected: true,
        });
        Ok(id)
    }

    pub fn start(&mut self, actor_id: &str) -> Result<(), RoomError> {
        if actor_id != self.host_id {
            return Err(RoomError::NotHost);
        }
        if self.players.len() < 2 {
            return Err(RoomError::NotEnoughPlayers);
        }
        if self.phase != Phase::Lobby {
            return Err(RoomError::InvalidPhase);
        }
        self.phase = Phase::WaitingForSpin;
        self.current_player_index = self.players.iter().position(|player| player.connected);
        Ok(())
    }

    pub fn spin(&mut self, actor_id: &str, segment_index: usize) -> Result<(), RoomError> {
        if self.phase != Phase::WaitingForSpin {
            return Err(RoomError::InvalidPhase);
        }
        if self.current_player_id().as_deref() != Some(actor_id) {
            return Err(RoomError::NotCurrentPlayer);
        }
        let segment = WHEEL.get(segment_index).ok_or(RoomError::InvalidSegment)?;
        self.result = Some(ResultSnapshot {
            spin_id: self.next_spin_id,
            spinner_id: actor_id.to_owned(),
            segment_id: segment.id.to_owned(),
            challenge: segment.challenge.to_owned(),
        });
        self.next_spin_id += 1;
        self.phase = Phase::ResultOpen;
        Ok(())
    }

    pub fn dismiss_result(&mut self, actor_id: &str) -> Result<(), RoomError> {
        let result = self.result.as_ref().ok_or(RoomError::InvalidPhase)?;
        if result.spinner_id != actor_id {
            return Err(RoomError::NotSpinner);
        }
        self.result = None;
        self.phase = Phase::WaitingForSpin;
        self.advance_turn();
        Ok(())
    }

    pub fn disconnect(&mut self, player_id: &str) -> Result<(), RoomError> {
        let player = self
            .players
            .iter_mut()
            .find(|player| player.id == player_id)
            .ok_or(RoomError::UnknownPlayer)?;
        player.connected = false;
        if self.host_id == player_id {
            if let Some(next_host) = self.players.iter().find(|candidate| candidate.connected) {
                self.host_id = next_host.id.clone();
            }
        }
        if self.phase == Phase::ResultOpen
            && self
                .result
                .as_ref()
                .is_some_and(|result| result.spinner_id == player_id)
        {
            self.result = None;
            self.phase = Phase::WaitingForSpin;
            self.advance_turn();
        }
        Ok(())
    }

    pub fn reconnect(&mut self, player_id: &str) -> Result<(), RoomError> {
        let player = self
            .players
            .iter_mut()
            .find(|player| player.id == player_id)
            .ok_or(RoomError::UnknownPlayer)?;
        player.connected = true;
        if self
            .grace
            .as_ref()
            .is_some_and(|grace| grace.player_id == player_id)
        {
            self.grace = None;
        }
        if self.phase == Phase::WaitingForSpin && self.current_player_index.is_none() {
            self.current_player_index = self
                .players
                .iter()
                .position(|candidate| candidate.connected);
        }
        Ok(())
    }

    pub fn begin_grace(&mut self, player_id: &str, ends_at_unix_ms: u64) -> Result<(), RoomError> {
        let player = self
            .players
            .iter()
            .find(|player| player.id == player_id)
            .ok_or(RoomError::UnknownPlayer)?;
        if self.phase != Phase::WaitingForSpin
            || self.current_player_id().as_deref() != Some(player_id)
            || player.connected
        {
            return Err(RoomError::InvalidPhase);
        }
        self.grace = Some(GraceSnapshot {
            player_id: player_id.to_owned(),
            ends_at_unix_ms,
        });
        Ok(())
    }

    pub fn expire_current_player(&mut self, player_id: &str) -> Result<(), RoomError> {
        if self.current_player_id().as_deref() != Some(player_id) {
            return Ok(());
        }
        let player = self
            .players
            .iter()
            .find(|player| player.id == player_id)
            .ok_or(RoomError::UnknownPlayer)?;
        if self.phase == Phase::WaitingForSpin && !player.connected {
            self.advance_turn();
        }
        if self
            .grace
            .as_ref()
            .is_some_and(|grace| grace.player_id == player_id)
        {
            self.grace = None;
        }
        Ok(())
    }

    pub fn snapshot(&self) -> RoomSnapshot {
        RoomSnapshot {
            code: self.code.clone(),
            host_id: self.host_id.clone(),
            phase: self.phase.clone(),
            players: self
                .players
                .iter()
                .map(|player| PlayerSnapshot {
                    id: player.id.clone(),
                    name: player.name.clone(),
                    connected: player.connected,
                })
                .collect(),
            current_player_id: self.current_player_id(),
            result: self.result.clone(),
            wheel: WHEEL
                .iter()
                .map(|segment| WheelSegmentSnapshot {
                    id: segment.id.to_owned(),
                    challenge: segment.challenge.to_owned(),
                })
                .collect(),
            grace: self.grace.clone(),
        }
    }

    fn current_player_id(&self) -> Option<PlayerId> {
        self.current_player_index
            .and_then(|index| self.players.get(index))
            .map(|player| player.id.clone())
    }

    fn advance_turn(&mut self) {
        let Some(current_index) = self.current_player_index else {
            return;
        };
        self.current_player_index = (1..=self.players.len())
            .map(|offset| (current_index + offset) % self.players.len())
            .find(|index| self.players[*index].connected);
    }
}
