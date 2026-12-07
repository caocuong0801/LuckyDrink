use std::{
    collections::HashMap,
    sync::Arc,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

use axum::{
    extract::{
        ws::{Message, WebSocket, WebSocketUpgrade},
        State,
    },
    response::IntoResponse,
    routing::get,
    Router,
};
use futures_util::{SinkExt, StreamExt};
use rand::Rng;
use tokio::sync::{mpsc, Mutex};
use uuid::Uuid;

use crate::{
    protocol::{ClientCommand, ServerMessage},
    room::{Phase, Room, RoomError, RoomSnapshot, WHEEL_SIZE},
};

const RECONNECT_GRACE: Duration = Duration::from_secs(20);

/// Liveness timing for one WebSocket connection.
///
/// A peer that stops sending anything (Wi-Fi dropped, app suspended, half-open
/// TCP) never produces a `Close` or read error, so the server pings it and treats
/// prolonged silence as a disconnect, which then enters the normal grace path.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ConnectionConfig {
    /// How often the server sends a WebSocket `Ping`.
    pub ping_interval: Duration,
    /// Drop the connection when no frame at all (including `Pong`) arrived this long.
    pub idle_timeout: Duration,
    /// How long a new socket may take to send its first command frame.
    pub handshake_timeout: Duration,
}

impl Default for ConnectionConfig {
    fn default() -> Self {
        Self {
            ping_interval: Duration::from_secs(5),
            idle_timeout: Duration::from_secs(15),
            handshake_timeout: Duration::from_secs(10),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Session {
    pub room_code: String,
    pub player_id: String,
    pub reconnect_token: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RegistryError {
    RoomNotFound,
    InvalidReconnect,
    Room(RoomError),
}

impl From<RoomError> for RegistryError {
    fn from(value: RoomError) -> Self {
        Self::Room(value)
    }
}

impl RegistryError {
    pub fn code(&self) -> &'static str {
        match self {
            Self::RoomNotFound => "ROOM_NOT_FOUND",
            Self::InvalidReconnect => "INVALID_RECONNECT",
            Self::Room(RoomError::RoomFull) => "ROOM_FULL",
            Self::Room(RoomError::AlreadyStarted) => "GAME_ALREADY_STARTED",
            Self::Room(RoomError::NotHost) => "NOT_HOST",
            Self::Room(RoomError::NotEnoughPlayers) => "NOT_ENOUGH_PLAYERS",
            Self::Room(RoomError::NotCurrentPlayer) => "NOT_YOUR_TURN",
            Self::Room(RoomError::NotSpinner) => "NOT_RESULT_OWNER",
            Self::Room(RoomError::InvalidPhase) => "INVALID_PHASE",
            Self::Room(_) => "INVALID_ACTION",
        }
    }
}

struct Peer {
    connection_id: Uuid,
    sender: mpsc::UnboundedSender<ServerMessage>,
}

struct ManagedRoom {
    room: Room,
    tokens: HashMap<String, String>,
    peers: HashMap<String, Peer>,
}

#[derive(Clone, Default)]
pub struct Registry {
    rooms: Arc<Mutex<HashMap<String, ManagedRoom>>>,
}

impl Registry {
    pub fn new() -> Self {
        Self::default()
    }

    pub async fn create_room(&self, display_name: impl Into<String>) -> Session {
        let mut rooms = self.rooms.lock().await;
        let room_code = next_room_code(&rooms);
        let room = Room::new(&room_code, display_name);
        let player_id = room.snapshot().host_id;
        let reconnect_token = Uuid::new_v4().to_string();
        let mut tokens = HashMap::new();
        tokens.insert(player_id.clone(), reconnect_token.clone());
        rooms.insert(
            room_code.clone(),
            ManagedRoom {
                room,
                tokens,
                peers: HashMap::new(),
            },
        );
        Session {
            room_code,
            player_id,
            reconnect_token,
        }
    }

    pub async fn join_room(
        &self,
        room_code: &str,
        display_name: impl Into<String>,
    ) -> Result<Session, RegistryError> {
        let session = {
            let mut rooms = self.rooms.lock().await;
            let managed = rooms
                .get_mut(room_code)
                .ok_or(RegistryError::RoomNotFound)?;
            let player_id = managed.room.add_player(display_name)?;
            let reconnect_token = Uuid::new_v4().to_string();
            managed
                .tokens
                .insert(player_id.clone(), reconnect_token.clone());
            Session {
                room_code: room_code.to_owned(),
                player_id,
                reconnect_token,
            }
        };
        self.publish(room_code).await;
        Ok(session)
    }

    pub async fn reconnect(
        &self,
        room_code: &str,
        player_id: &str,
        reconnect_token: &str,
    ) -> Result<Session, RegistryError> {
        let session = {
            let mut rooms = self.rooms.lock().await;
            let managed = rooms
                .get_mut(room_code)
                .ok_or(RegistryError::RoomNotFound)?;
            if managed.tokens.get(player_id).map(String::as_str) != Some(reconnect_token) {
                return Err(RegistryError::InvalidReconnect);
            }
            managed.room.reconnect(player_id)?;
            let next_token = Uuid::new_v4().to_string();
            managed
                .tokens
                .insert(player_id.to_owned(), next_token.clone());
            managed.peers.remove(player_id);
            Session {
                room_code: room_code.to_owned(),
                player_id: player_id.to_owned(),
                reconnect_token: next_token,
            }
        };
        self.publish(room_code).await;
        Ok(session)
    }

    pub async fn start_game(&self, session: &Session) -> Result<RoomSnapshot, RegistryError> {
        self.mutate(session, |room, player_id| room.start(player_id))
            .await
    }

    pub async fn spin(&self, session: &Session) -> Result<RoomSnapshot, RegistryError> {
        self.mutate(session, |room, player_id| {
            room.spin(player_id, rand::thread_rng().gen_range(0..WHEEL_SIZE))
        })
        .await
    }

    pub async fn dismiss_result(&self, session: &Session) -> Result<RoomSnapshot, RegistryError> {
        self.mutate(session, |room, player_id| room.dismiss_result(player_id))
            .await
    }

    pub async fn attach(
        &self,
        session: &Session,
        sender: mpsc::UnboundedSender<ServerMessage>,
    ) -> Result<(Uuid, RoomSnapshot), RegistryError> {
        let connection_id = Uuid::new_v4();
        let mut rooms = self.rooms.lock().await;
        let managed = authenticated_room(&mut rooms, session)?;
        managed.peers.insert(
            session.player_id.clone(),
            Peer {
                connection_id,
                sender,
            },
        );
        Ok((connection_id, managed.room.snapshot()))
    }

    pub async fn snapshot(&self, session: &Session) -> Result<RoomSnapshot, RegistryError> {
        let mut rooms = self.rooms.lock().await;
        Ok(authenticated_room(&mut rooms, session)?.room.snapshot())
    }

    pub async fn disconnect(&self, session: &Session, connection_id: Uuid) {
        let should_expire = {
            let mut rooms = self.rooms.lock().await;
            let Some(managed) = rooms.get_mut(&session.room_code) else {
                return;
            };
            let Some(peer) = managed.peers.get(&session.player_id) else {
                return;
            };
            if peer.connection_id != connection_id {
                return;
            }
            managed.peers.remove(&session.player_id);
            let before = managed.room.snapshot();
            if managed.room.disconnect(&session.player_id).is_err() {
                return;
            }
            let should_expire = before.phase == Phase::WaitingForSpin
                && before.current_player_id.as_deref() == Some(session.player_id.as_str())
                && managed
                    .room
                    .begin_grace(&session.player_id, reconnect_deadline_unix_ms())
                    .is_ok();
            should_expire
        };
        self.publish(&session.room_code).await;
        if should_expire {
            let registry = self.clone();
            let session = session.clone();
            tokio::spawn(async move {
                tokio::time::sleep(RECONNECT_GRACE).await;
                registry.expire_current_player(&session).await;
            });
        }
    }

    async fn expire_current_player(&self, session: &Session) {
        let changed = {
            let mut rooms = self.rooms.lock().await;
            let Some(managed) = rooms.get_mut(&session.room_code) else {
                return;
            };
            if managed.tokens.get(&session.player_id) != Some(&session.reconnect_token) {
                return;
            }
            let before = managed.room.snapshot();
            if managed
                .room
                .expire_current_player(&session.player_id)
                .is_err()
            {
                return;
            }
            before != managed.room.snapshot()
        };
        if changed {
            self.publish(&session.room_code).await;
        }
    }

    async fn mutate<F>(&self, session: &Session, action: F) -> Result<RoomSnapshot, RegistryError>
    where
        F: FnOnce(&mut Room, &str) -> Result<(), RoomError>,
    {
        let snapshot = {
            let mut rooms = self.rooms.lock().await;
            let managed = authenticated_room(&mut rooms, session)?;
            action(&mut managed.room, &session.player_id)?;
            managed.room.snapshot()
        };
        self.publish(&session.room_code).await;
        Ok(snapshot)
    }

    async fn publish(&self, room_code: &str) {
        let (state, peers) = {
            let rooms = self.rooms.lock().await;
            let Some(managed) = rooms.get(room_code) else {
                return;
            };
            (
                managed.room.snapshot(),
                managed
                    .peers
                    .values()
                    .map(|peer| peer.sender.clone())
                    .collect::<Vec<_>>(),
            )
        };
        for peer in peers {
            let _ = peer.send(ServerMessage::RoomState {
                state: state.clone(),
            });
        }
    }
}

fn authenticated_room<'a>(
    rooms: &'a mut HashMap<String, ManagedRoom>,
    session: &Session,
) -> Result<&'a mut ManagedRoom, RegistryError> {
    let managed = rooms
        .get_mut(&session.room_code)
        .ok_or(RegistryError::RoomNotFound)?;
    if managed.tokens.get(&session.player_id) != Some(&session.reconnect_token) {
        return Err(RegistryError::InvalidReconnect);
    }
    Ok(managed)
}

fn next_room_code(rooms: &HashMap<String, ManagedRoom>) -> String {
    loop {
        let code = Uuid::new_v4().simple().to_string()[..6].to_ascii_uppercase();
        if !rooms.contains_key(&code) {
            return code;
        }
    }
}

pub fn app() -> Router {
    app_with_config(ConnectionConfig::default())
}

pub fn app_with_config(config: ConnectionConfig) -> Router {
    Router::new()
        .route("/ws", get(upgrade_websocket))
        .with_state((Registry::new(), config))
}

async fn upgrade_websocket(
    State((registry, config)): State<(Registry, ConnectionConfig)>,
    websocket: WebSocketUpgrade,
) -> impl IntoResponse {
    websocket.on_upgrade(move |socket| socket_loop(socket, registry, config))
}

async fn socket_loop(socket: WebSocket, registry: Registry, config: ConnectionConfig) {
    let (mut sender, mut receiver) = socket.split();
    let Ok(Some(Ok(Message::Text(first_frame)))) =
        tokio::time::timeout(config.handshake_timeout, receiver.next()).await
    else {
        return;
    };
    let Ok(first_command) = serde_json::from_str::<ClientCommand>(&first_frame) else {
        let _ = send_message(
            &mut sender,
            ServerMessage::Error {
                code: "INVALID_MESSAGE".into(),
                message: "JSON message không hợp lệ".into(),
            },
        )
        .await;
        return;
    };
    let session = match first_command {
        ClientCommand::CreateRoom { display_name } => registry.create_room(display_name).await,
        ClientCommand::JoinRoom {
            room_code,
            display_name,
        } => match registry.join_room(&room_code, display_name).await {
            Ok(session) => session,
            Err(error) => {
                send_error(&mut sender, error).await;
                return;
            }
        },
        ClientCommand::Reconnect {
            room_code,
            player_id,
            reconnect_token,
        } => match registry
            .reconnect(&room_code, &player_id, &reconnect_token)
            .await
        {
            Ok(session) => session,
            Err(error) => {
                send_error(&mut sender, error).await;
                return;
            }
        },
        _ => {
            let _ = send_message(
                &mut sender,
                ServerMessage::Error {
                    code: "SESSION_REQUIRED".into(),
                    message: "Hãy tạo phòng, vào phòng hoặc kết nối lại trước".into(),
                },
            )
            .await;
            return;
        }
    };
    let (outbound, mut outbound_rx) = mpsc::unbounded_channel();
    let Ok((connection_id, state)) = registry.attach(&session, outbound).await else {
        return;
    };
    if send_message(
        &mut sender,
        ServerMessage::Session {
            room_code: session.room_code.clone(),
            player_id: session.player_id.clone(),
            reconnect_token: session.reconnect_token.clone(),
        },
    )
    .await
    .is_err()
    {
        return;
    }
    if send_message(&mut sender, ServerMessage::RoomState { state })
        .await
        .is_err()
    {
        return;
    }

    let mut ping = tokio::time::interval(config.ping_interval);
    ping.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
    let idle = tokio::time::sleep(config.idle_timeout);
    tokio::pin!(idle);

    loop {
        tokio::select! {
            // No frame of any kind (including Pong) within `idle_timeout`: the peer is
            // gone. Leave the loop so `disconnect` below starts the normal grace window.
            _ = &mut idle => break,
            _ = ping.tick() => if send_frame(&mut sender, Message::Ping(Vec::new().into())).await.is_err() { break; },
            outgoing = outbound_rx.recv() => match outgoing {
                Some(message) => if send_message(&mut sender, message).await.is_err() { break; },
                // The registry dropped our peer: a newer connection replaced this one.
                None => break,
            },
            incoming = receiver.next() => {
                if matches!(incoming, Some(Ok(_))) {
                    idle.as_mut().reset(tokio::time::Instant::now() + config.idle_timeout);
                }
                match incoming {
                Some(Ok(Message::Text(frame))) => match serde_json::from_str::<ClientCommand>(&frame) {
                    Ok(ClientCommand::StartGame) => if let Err(error) = registry.start_game(&session).await { send_error(&mut sender, error).await; },
                    Ok(ClientCommand::Spin) => if let Err(error) = registry.spin(&session).await { send_error(&mut sender, error).await; },
                    Ok(ClientCommand::DismissResult) => if let Err(error) = registry.dismiss_result(&session).await { send_error(&mut sender, error).await; },
                    Ok(_) => { let _ = send_message(&mut sender, ServerMessage::Error { code: "ALREADY_AUTHENTICATED".into(), message: "Phiên này đã gắn với một người chơi".into() }).await; },
                    Err(_) => { let _ = send_message(&mut sender, ServerMessage::Error { code: "INVALID_MESSAGE".into(), message: "JSON message không hợp lệ".into() }).await; },
                },
                Some(Ok(Message::Close(_))) | None | Some(Err(_)) => break,
                _ => {}
                }
            }
        }
    }
    registry.disconnect(&session, connection_id).await;
}

/// Writes are bounded: to a half-open peer the TCP send buffer eventually fills and an
/// unbounded `send` would block the loop, so the idle timeout could never fire.
const SEND_TIMEOUT: Duration = Duration::from_secs(5);

async fn send_frame(
    sender: &mut futures_util::stream::SplitSink<WebSocket, Message>,
    frame: Message,
) -> Result<(), ()> {
    match tokio::time::timeout(SEND_TIMEOUT, sender.send(frame)).await {
        Ok(Ok(())) => Ok(()),
        _ => Err(()),
    }
}

async fn send_message(
    sender: &mut futures_util::stream::SplitSink<WebSocket, Message>,
    message: ServerMessage,
) -> Result<(), ()> {
    send_frame(
        sender,
        Message::Text(
            serde_json::to_string(&message)
                .expect("server messages serialize")
                .into(),
        ),
    )
    .await
}

async fn send_error(
    sender: &mut futures_util::stream::SplitSink<WebSocket, Message>,
    error: RegistryError,
) {
    let message = match &error {
        RegistryError::RoomNotFound => "Không tìm thấy phòng".to_owned(),
        RegistryError::InvalidReconnect => "Phiên kết nối lại không hợp lệ".to_owned(),
        RegistryError::Room(RoomError::RoomFull) => "Phòng đã đủ 8 người".to_owned(),
        RegistryError::Room(RoomError::AlreadyStarted) => "Trò chơi đã bắt đầu".to_owned(),
        RegistryError::Room(other) => other.to_string(),
    };
    let _ = send_message(
        sender,
        ServerMessage::Error {
            code: error.code().to_owned(),
            message,
        },
    )
    .await;
}

fn reconnect_deadline_unix_ms() -> u64 {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .expect("system clock is after Unix epoch")
        .as_millis();
    now.saturating_add(RECONNECT_GRACE.as_millis()) as u64
}
