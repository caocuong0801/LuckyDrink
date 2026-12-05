use luckydrink_server::server::app;

#[tokio::main]
async fn main() {
    let listener = tokio::net::TcpListener::bind("0.0.0.0:3000")
        .await
        .expect("bind port 3000");
    axum::serve(listener, app())
        .await
        .expect("serve WebSocket API");
}
