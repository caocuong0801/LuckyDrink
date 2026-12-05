use luckydrink_server::{
    protocol::{ClientCommand, ServerMessage},
    room::{Phase, RoomError},
    server::{Registry, RegistryError},
};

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
