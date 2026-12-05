use luckydrink_server::{
    protocol::{ClientCommand, ServerMessage},
    room::{Phase, RoomError},
    server::{Registry, RegistryError},
};
use tokio::sync::mpsc;

#[test]
fn client_commands_use_a_tagged_json_envelope() {
    let command: ClientCommand =
        serde_json::from_str(r#"{"type":"join_room","room_code":"ABC123","display_name":"Bình"}"#)
            .unwrap();
    assert_eq!(
        command,
        ClientCommand::JoinRoom {
            room_code: "ABC123".into(),
            display_name: "Bình".into()
        }
    );

    let message = ServerMessage::Error {
        code: "ROOM_FULL".into(),
        message: "Phòng đã đủ 8 người".into(),
    };
    assert_eq!(
        serde_json::to_string(&message).unwrap(),
        r#"{"type":"error","code":"ROOM_FULL","message":"Phòng đã đủ 8 người"}"#
    );
}

#[test]
fn contract_serializes_phases_and_authorization_errors_with_stable_codes() {
    assert_eq!(
        serde_json::to_string(&Phase::WaitingForSpin).unwrap(),
        r#""waiting_for_spin""#
    );
    assert_eq!(
        serde_json::to_string(&ServerMessage::Error {
            code: "NOT_YOUR_TURN".into(),
            message: "not your turn".into(),
        })
        .unwrap(),
        r#"{"type":"error","code":"NOT_YOUR_TURN","message":"not your turn"}"#
    );
    assert_eq!(
        RegistryError::Room(RoomError::NotCurrentPlayer).code(),
        "NOT_YOUR_TURN"
    );
    assert_eq!(
        RegistryError::Room(RoomError::NotSpinner).code(),
        "NOT_RESULT_OWNER"
    );
}

#[tokio::test]
async fn registry_rejects_invalid_actor_and_broadcasts_authoritative_state() {
    let registry = Registry::new();
    let host = registry.create_room("An").await;
    let guest = registry.join_room(&host.room_code, "Bình").await.unwrap();

    let started = registry.start_game(&host).await.unwrap();
    assert_eq!(started.phase, Phase::WaitingForSpin);

    assert_eq!(
        registry.spin(&guest).await,
        Err(RegistryError::Room(RoomError::NotCurrentPlayer))
    );
    let opened = registry.spin(&host).await.unwrap();
    assert_eq!(opened.phase, Phase::ResultOpen);
    assert_eq!(opened.result.as_ref().unwrap().spinner_id, host.player_id);
    assert_eq!(
        registry.dismiss_result(&guest).await,
        Err(RegistryError::Room(RoomError::NotSpinner))
    );
}

#[tokio::test]
async fn reconnect_rotates_token_and_revokes_the_old_session() {
    let registry = Registry::new();
    let host = registry.create_room("An").await;
    registry.join_room(&host.room_code, "Bình").await.unwrap();
    registry.start_game(&host).await.unwrap();
    let (outbound, mut old_peer) = mpsc::unbounded_channel();
    registry.attach(&host, outbound).await.unwrap();

    let resumed = registry
        .reconnect(&host.room_code, &host.player_id, &host.reconnect_token)
        .await
        .unwrap();
    assert_ne!(resumed.reconnect_token, host.reconnect_token);
    assert!(old_peer.recv().await.is_none(), "old peer must be dropped");
    assert_eq!(
        registry.spin(&host).await,
        Err(RegistryError::InvalidReconnect)
    );
    assert_eq!(
        registry.spin(&resumed).await.unwrap().phase,
        Phase::ResultOpen
    );
}

#[tokio::test]
async fn disconnect_snapshot_exposes_grace_and_reconnect_clears_it() {
    let registry = Registry::new();
    let host = registry.create_room("An").await;
    registry.join_room(&host.room_code, "Bình").await.unwrap();
    registry.start_game(&host).await.unwrap();
    let (outbound, _) = mpsc::unbounded_channel();
    let (connection_id, _) = registry.attach(&host, outbound).await.unwrap();

    registry.disconnect(&host, connection_id).await;
    let during_grace = registry.snapshot(&host).await.unwrap();
    assert_eq!(
        during_grace.grace.as_ref().unwrap().player_id,
        host.player_id
    );
    assert!(during_grace.grace.as_ref().unwrap().ends_at_unix_ms > 0);

    let resumed = registry
        .reconnect(&host.room_code, &host.player_id, &host.reconnect_token)
        .await
        .unwrap();
    assert!(registry.snapshot(&resumed).await.unwrap().grace.is_none());
}

#[tokio::test]
async fn stale_connection_disconnect_does_not_drop_the_new_session() {
    let registry = Registry::new();
    let host = registry.create_room("An").await;
    registry.join_room(&host.room_code, "Bình").await.unwrap();
    registry.start_game(&host).await.unwrap();
    let (old_outbound, _old_rx) = mpsc::unbounded_channel();
    let (old_connection, _) = registry.attach(&host, old_outbound).await.unwrap();

    let resumed = registry
        .reconnect(&host.room_code, &host.player_id, &host.reconnect_token)
        .await
        .unwrap();
    let (new_outbound, _new_rx) = mpsc::unbounded_channel();
    registry.attach(&resumed, new_outbound).await.unwrap();

    registry.disconnect(&host, old_connection).await;
    let state = registry.snapshot(&resumed).await.unwrap();
    assert!(state.players.iter().all(|player| player.connected));
    assert!(state.grace.is_none());
}
