use luckydrink_server::room::{Phase, Room, RoomError};

fn room_with_three_players() -> (Room, String, String, String) {
    let mut room = Room::new("ABC123", "An");
    let an = room.snapshot().host_id;
    let binh = room.add_player("Binh").unwrap();
    let chi = room.add_player("Chi").unwrap();
    (room, an, binh, chi)
}

#[test]
fn only_host_can_start_with_at_least_two_players() {
    let mut room = Room::new("ABC123", "An");
    let an = room.snapshot().host_id;
    let binh = room.add_player("Binh").unwrap();

    assert_eq!(room.start(&binh), Err(RoomError::NotHost));
    room.start(&an).unwrap();

    let state = room.snapshot();
    assert_eq!(state.phase, Phase::WaitingForSpin);
    assert_eq!(state.current_player_id.as_deref(), Some(an.as_str()));
}

#[test]
fn non_current_player_cannot_spin_and_current_player_opens_authoritative_result() {
    let (mut room, an, binh, _) = room_with_three_players();
    room.start(&an).unwrap();

    assert_eq!(room.spin(&binh, 4), Err(RoomError::NotCurrentPlayer));
    room.spin(&an, 4).unwrap();

    let state = room.snapshot();
    assert_eq!(state.phase, Phase::ResultOpen);
    assert_eq!(state.result.unwrap().segment_id, "right_drinks");
}

#[test]
fn only_spinner_can_dismiss_and_advance_turn() {
    let (mut room, an, binh, _) = room_with_three_players();
    room.start(&an).unwrap();
    room.spin(&an, 0).unwrap();

    assert_eq!(room.dismiss_result(&binh), Err(RoomError::NotSpinner));
    room.dismiss_result(&an).unwrap();

    let state = room.snapshot();
    assert_eq!(state.phase, Phase::WaitingForSpin);
    assert_eq!(state.current_player_id.as_deref(), Some(binh.as_str()));
    assert!(state.result.is_none());
}

#[test]
fn reconnect_keeps_slot_while_current_player_is_within_grace_period() {
    let (mut room, an, binh, chi) = room_with_three_players();
    room.start(&an).unwrap();
    room.disconnect(&an).unwrap();
    room.reconnect(&an).unwrap();

    let state = room.snapshot();
    assert_eq!(state.current_player_id.as_deref(), Some(an.as_str()));
    assert_eq!(state.players[0].id, an);
    assert_eq!(state.players[1].id, binh);
    assert_eq!(state.players[2].id, chi);
    assert!(state.players[0].connected);
}

#[test]
fn expired_current_player_is_skipped_but_disconnect_during_result_advances_immediately() {
    let (mut room, an, binh, chi) = room_with_three_players();
    room.start(&an).unwrap();
    room.disconnect(&an).unwrap();
    room.expire_current_player(&an).unwrap();
    assert_eq!(
        room.snapshot().current_player_id.as_deref(),
        Some(binh.as_str())
    );

    room.spin(&binh, 1).unwrap();
    room.disconnect(&binh).unwrap();
    let state = room.snapshot();
    assert_eq!(state.phase, Phase::WaitingForSpin);
    assert_eq!(state.current_player_id.as_deref(), Some(chi.as_str()));
    assert!(state.result.is_none());
}

#[test]
fn reconnect_after_all_players_were_offline_restores_a_current_player() {
    let (mut room, an, binh, chi) = room_with_three_players();
    room.start(&an).unwrap();
    room.disconnect(&an).unwrap();
    room.disconnect(&binh).unwrap();
    room.disconnect(&chi).unwrap();
    room.expire_current_player(&an).unwrap();
    assert!(room.snapshot().current_player_id.is_none());

    room.reconnect(&binh).unwrap();
    assert_eq!(
        room.snapshot().current_player_id.as_deref(),
        Some(binh.as_str())
    );
    room.spin(&binh, 0).unwrap();
}

#[test]
fn grace_is_visible_then_cleared_by_reconnect_or_expiry() {
    let (mut room, an, binh, _) = room_with_three_players();
    room.start(&an).unwrap();
    room.disconnect(&an).unwrap();
    room.begin_grace(&an, 123_456).unwrap();
    assert_eq!(room.snapshot().grace.unwrap().ends_at_unix_ms, 123_456);

    room.reconnect(&an).unwrap();
    assert!(room.snapshot().grace.is_none());

    room.disconnect(&an).unwrap();
    room.begin_grace(&an, 123_457).unwrap();
    room.expire_current_player(&an).unwrap();
    let state = room.snapshot();
    assert!(state.grace.is_none());
    assert_eq!(state.current_player_id.as_deref(), Some(binh.as_str()));
}

#[test]
fn wheel_has_the_eight_drink_segments_in_order() {
    let (mut room, an, _, _) = room_with_three_players();
    room.start(&an).unwrap();

    let wheel = room.snapshot().wheel;
    let got: Vec<(&str, &str)> = wheel
        .iter()
        .map(|s| (s.id.as_str(), s.challenge.as_str()))
        .collect();
    assert_eq!(
        got,
        [
            ("drink_1", "Nhận thưởng"),
            ("drink_half", "Thưởng một nửa"),
            ("drink_2", "Thưởng gấp đôi"),
            ("left_drinks", "Bên trái nhận thưởng"),
            ("right_drinks", "Bên phải nhận thưởng"),
            ("choose_drinker", "Chỉ định người nhận"),
            ("all_drink", "Cả bàn cùng thưởng"),
            ("skip_turn", "Qua lượt"),
        ]
    );
    assert_eq!(wheel.len(), luckydrink_server::room::WHEEL_SIZE);
    assert_eq!(room.spin(&an, wheel.len()), Err(RoomError::InvalidSegment));
}
