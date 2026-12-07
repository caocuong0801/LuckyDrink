/// Online mode (Rust server) is hidden, not removed. Flip this default or build
/// with `--dart-define=LUCKYDRINK_ONLINE=true` to bring "Tạo phòng / Vào phòng"
/// and the "Máy chủ" setting back on the Home screen.
const bool kOnlineModeEnabled = bool.fromEnvironment('LUCKYDRINK_ONLINE');
