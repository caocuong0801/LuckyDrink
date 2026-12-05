//! Regression tests for half-open / silent peers (QA L1, N3).
//!
//! A peer that keeps the TCP connection open but stops answering must be treated as
//! disconnected so the existing 20 s grace path can skip its turn.

use std::time::{Duration, Instant};

use futures_util::{SinkExt, StreamExt};
use luckydrink_server::server::{app_with_config, ConnectionConfig};
use serde_json::{json, Value};
use tokio::{net::TcpStream, task::JoinHandle};
use tokio_tungstenite::{connect_async, tungstenite::Message, MaybeTlsStream, WebSocketStream};

type Client = WebSocketStream<MaybeTlsStream<TcpStream>>;

const FAST: ConnectionConfig = ConnectionConfig {
    ping_interval: Duration::from_millis(100),
    idle_timeout: Duration::from_millis(400),
    handshake_timeout: Duration::from_millis(400),
};

async fn start_server(config: ConnectionConfig) -> (String, JoinHandle<()>) {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let url = format!("ws://{}/ws", listener.local_addr().unwrap());
    let handle = tokio::spawn(async move {
        axum::serve(listener, app_with_config(config))
            .await
            .unwrap();
    });
    (url, handle)
}

async fn send(client: &mut Client, frame: Value) {
    client
        .send(Message::Text(frame.to_string().into()))
        .await
        .unwrap();
}

/// Next JSON text frame; reading also lets tungstenite answer server pings.
async fn next_json(client: &mut Client) -> Value {
    loop {
        match client.next().await.expect("socket open").expect("frame") {
            Message::Text(text) => return serde_json::from_str(&text).unwrap(),
            Message::Close(_) => panic!("server closed the socket"),
            _ => {}
        }
    }
}

async fn next_state(client: &mut Client) -> Value {
    loop {
        let frame = next_json(client).await;
        if frame["type"] == "room_state" {
            return frame["state"].clone();
        }
    }
}

/// Host creates a room, a viewer joins, host starts: the host is the current player.
async fn started_room(url: &str) -> (Client, Client, String) {
    let (mut host, _) = connect_async(url).await.unwrap();
    send(&mut host, json!({"type":"create_room","display_name":"An"})).await;
    let session = next_json(&mut host).await;
    let room_code = session["room_code"].as_str().unwrap().to_owned();
    next_state(&mut host).await;

    let (mut viewer, _) = connect_async(url).await.unwrap();
    send(
        &mut viewer,
        json!({"type":"join_room","room_code":room_code,"display_name":"Bình"}),
    )
    .await;
    next_json(&mut viewer).await;
    next_state(&mut viewer).await;

    send(&mut host, json!({"type":"start_game"})).await;
    // The host first sees the lobby update for the viewer's join, then the started game.
    loop {
        let state = next_state(&mut host).await;
        if state["phase"] == "waiting_for_spin" {
            break;
        }
    }
    (host, viewer, room_code)
}

/// Returns how long after `silent_since` the viewer first saw a grace window for the host.
async fn detection_time(viewer: &mut Client, silent_since: Instant, limit: Duration) -> Duration {
    tokio::time::timeout(limit, async {
        loop {
            let state = next_state(viewer).await;
            if state["grace"]["player_id"] == state["current_player_id"]
                && !state["grace"].is_null()
            {
                return silent_since.elapsed();
            }
        }
    })
    .await
    .expect("silent peer must be detected and put into grace")
}

#[tokio::test]
async fn silent_current_player_enters_grace_without_a_close_frame() {
    let (url, server) = start_server(FAST).await;
    let (host, mut viewer, _) = started_room(&url).await;

    // `host` stays open but is never polled again: no pong, no close, like a half-open peer.
    let silent_since = Instant::now();
    let detected = detection_time(&mut viewer, silent_since, Duration::from_secs(3)).await;
    assert!(
        detected >= FAST.idle_timeout - FAST.ping_interval,
        "detected too early: {detected:?}"
    );
    drop(host);
    server.abort();
}

#[tokio::test]
async fn responsive_peer_survives_longer_than_the_idle_timeout() {
    let (url, server) = start_server(FAST).await;
    let (mut host, mut viewer, _) = started_room(&url).await;

    // Keep both sockets polled (so pongs flow) for 3x the idle timeout.
    let deadline = tokio::time::Instant::now() + FAST.idle_timeout * 3;
    loop {
        tokio::select! {
            _ = tokio::time::sleep_until(deadline) => break,
            frame = host.next() => assert!(frame.is_some(), "host socket must stay open"),
            frame = viewer.next() => assert!(frame.is_some(), "viewer socket must stay open"),
        }
    }
    send(&mut host, json!({"type":"spin"})).await;
    let state = next_state(&mut host).await;
    assert_eq!(state["phase"], "result_open");
    assert!(state["grace"].is_null());
    server.abort();
}

#[tokio::test]
async fn socket_that_never_sends_a_first_frame_is_closed() {
    let (url, server) = start_server(FAST).await;
    let (mut idle_socket, _) = connect_async(&url).await.unwrap();

    let outcome = tokio::time::timeout(Duration::from_secs(3), async {
        loop {
            match idle_socket.next().await {
                None | Some(Err(_)) | Some(Ok(Message::Close(_))) => return,
                Some(Ok(_)) => {}
            }
        }
    })
    .await;
    assert!(
        outcome.is_ok(),
        "server must drop a socket with no first frame"
    );
    server.abort();
}

/// Real-clock measurement with the production timings (about 15 s). Run explicitly:
/// `cargo test --test heartbeat -- --ignored --nocapture`
#[tokio::test]
#[ignore = "takes ~15 s; measures detection time with the default ConnectionConfig"]
async fn measure_detection_time_with_default_config() {
    let config = ConnectionConfig::default();
    let (url, server) = start_server(config).await;
    let (host, mut viewer, _) = started_room(&url).await;

    let silent_since = Instant::now();
    let detected = detection_time(&mut viewer, silent_since, Duration::from_secs(40)).await;
    println!("silent peer detected after {detected:?}; grace then runs 20 s");
    assert!(detected <= config.idle_timeout + config.ping_interval);
    drop(host);
    server.abort();
}
