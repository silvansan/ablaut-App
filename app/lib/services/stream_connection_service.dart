/// Connection lifecycle surfaced in the player UI.
///
/// Listening is WebRTC only: the app exists because WebRTC keeps playing with
/// the screen off, which is the one thing the browser cannot do.
enum StreamConnectionPhase {
  idle,
  connecting,
  connected,
  reconnecting,
  failed,
}
