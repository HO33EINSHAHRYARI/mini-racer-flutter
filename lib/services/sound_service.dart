import 'package:audioplayers/audioplayers.dart';

class SoundService {
  final AudioPlayer _enginePlayer = AudioPlayer();
  final AudioPlayer _sfxPlayer = AudioPlayer();
  bool enabled = true;
  bool _engineStarted = false;
  DateTime _lastEngineUpdate = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> init() async {
    await _enginePlayer.setReleaseMode(ReleaseMode.loop);
    await _sfxPlayer.setReleaseMode(ReleaseMode.release);
  }

  Future<void> startEngine() async {
    if (!enabled) return;
    if (!_engineStarted) {
      _engineStarted = true;
      await _enginePlayer.setVolume(0.18);
      await _enginePlayer.play(AssetSource('audio/engine.wav'));
    } else {
      await _enginePlayer.resume();
    }
  }

  void updateEngine(double speed) {
    if (!enabled || !_engineStarted) return;
    final now = DateTime.now();
    if (now.difference(_lastEngineUpdate).inMilliseconds < 65) return;
    _lastEngineUpdate = now;

    final ratio = (speed / 600.0).clamp(0.0, 1.0);
    final rate = 0.65 + ratio * 1.15;
    final vol = 0.14 + ratio * 0.36;
    _enginePlayer.setPlaybackRate(rate);
    _enginePlayer.setVolume(vol);
  }

  Future<void> stopEngine() async {
    if (_engineStarted) {
      await _enginePlayer.pause();
    }
  }

  void playBeep() {
    if (!enabled) return;
    _sfxPlayer.play(AssetSource('audio/beep.wav'), volume: 0.45);
  }

  void playGo() {
    if (!enabled) return;
    _sfxPlayer.play(AssetSource('audio/go.wav'), volume: 0.55);
  }

  void playBump() {
    if (!enabled) return;
    _sfxPlayer.play(AssetSource('audio/bump.wav'), volume: 0.45);
  }

  void playFinish() {
    if (!enabled) return;
    _sfxPlayer.play(AssetSource('audio/finish.wav'), volume: 0.55);
  }

  void toggle() {
    enabled = !enabled;
    if (!enabled) {
      stopEngine();
    } else if (_engineStarted) {
      _enginePlayer.resume();
    }
  }

  void dispose() {
    _enginePlayer.dispose();
    _sfxPlayer.dispose();
  }
}
