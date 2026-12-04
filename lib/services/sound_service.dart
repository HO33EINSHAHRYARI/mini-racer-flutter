import 'package:flutter_soloud/flutter_soloud.dart';

class SoundService {
  final _soloud = SoLoud.instance;
  AudioSource? _engineSrc;
  AudioSource? _beepSrc;
  AudioSource? _goSrc;
  AudioSource? _bumpSrc;
  AudioSource? _finishSrc;
  AudioSource? _clickSrc;
  AudioSource? _musicSrc;
  AudioSource? _screechSrc;
  SoundHandle? _engineHandle;
  SoundHandle? _musicHandle;
  SoundHandle? _screechHandle;

  static bool sfxEnabled = true;
  static bool musicEnabled = true;

  bool get enabled => sfxEnabled;
  bool _ready = false;
  bool _engineShouldPlay = false;
  bool _musicShouldPlay = false;

  Future<void> init() async {
    try {
      if (!_soloud.isInitialized) {
        await _soloud.init();
      }
      _engineSrc ??= await _soloud.loadAsset('assets/audio/engine.wav');
      _beepSrc ??= await _soloud.loadAsset('assets/audio/beep.wav');
      _goSrc ??= await _soloud.loadAsset('assets/audio/go.wav');
      _bumpSrc ??= await _soloud.loadAsset('assets/audio/bump.wav');
      _finishSrc ??= await _soloud.loadAsset('assets/audio/finish.wav');
      _clickSrc ??= await _soloud.loadAsset('assets/audio/click.wav');
      _musicSrc ??= await _soloud.loadAsset('assets/audio/music.wav');
      _screechSrc ??= await _soloud.loadAsset('assets/audio/screech.wav');
      _ready = true;
      if (_engineShouldPlay && sfxEnabled) {
        startEngine();
      }
      if (_musicShouldPlay && musicEnabled) {
        startMusic();
      }
    } catch (_) {}
  }

  Future<void> startMusic() async {
    _musicShouldPlay = true;
    if (!musicEnabled || !_ready || _musicSrc == null) return;
    if (_musicHandle == null) {
      _musicHandle = _soloud.play(_musicSrc!, volume: 0.28, looping: true);
    } else {
      _soloud.setPause(_musicHandle!, false);
    }
  }

  Future<void> stopMusic() async {
    _musicShouldPlay = false;
    if (_ready && _musicHandle != null) {
      _soloud.setPause(_musicHandle!, true);
    }
  }

  Future<void> startEngine() async {
    _engineShouldPlay = true;
    if (!sfxEnabled || !_ready || _engineSrc == null) return;
    if (_engineHandle == null) {
      _engineHandle = _soloud.play(_engineSrc!, volume: 0.22, looping: true);
    } else {
      _soloud.setPause(_engineHandle!, false);
    }
  }

  void updateEngine(double speed) {
    if (!sfxEnabled || !_ready || _engineHandle == null) return;
    final ratio = (speed / 600.0).clamp(0.0, 1.0);
    final curved = ratio * ratio * 0.35 + ratio * 0.65;
    _soloud.setRelativePlaySpeed(_engineHandle!, 0.75 + curved * 0.70);
    _soloud.setVolume(_engineHandle!, 0.20 + curved * 0.32);
  }

  void updateDrift(double intensity) {
    if (!sfxEnabled || !_ready || _screechSrc == null) return;
    final cl = intensity.clamp(0.0, 1.0);
    if (cl <= 0.08) {
      if (_screechHandle != null) {
        _soloud.setPause(_screechHandle!, true);
      }
      return;
    }
    if (_screechHandle == null) {
      _screechHandle = _soloud.play(_screechSrc!, volume: 0.14 + cl * 0.22, looping: true);
    } else {
      _soloud.setPause(_screechHandle!, false);
      _soloud.setVolume(_screechHandle!, 0.14 + cl * 0.22);
    }
  }

  Future<void> stopDrift() async {
    if (_ready && _screechHandle != null) {
      _soloud.setPause(_screechHandle!, true);
    }
  }

  Future<void> stopEngine() async {
    _engineShouldPlay = false;
    if (_ready && _engineHandle != null) {
      _soloud.setPause(_engineHandle!, true);
    }
    await stopDrift();
  }

  void playBeep() {
    if (sfxEnabled && _ready && _beepSrc != null) {
      _soloud.play(_beepSrc!, volume: 0.65);
    }
  }

  void playGo() {
    if (sfxEnabled && _ready && _goSrc != null) {
      _soloud.play(_goSrc!, volume: 0.75);
    }
  }

  void playBump() {
    if (sfxEnabled && _ready && _bumpSrc != null) {
      _soloud.play(_bumpSrc!, volume: 0.65);
    }
  }

  void playFinish() {
    if (sfxEnabled && _ready && _finishSrc != null) {
      _soloud.play(_finishSrc!, volume: 0.75);
    }
  }

  void playClick() {
    if (sfxEnabled && _ready && _clickSrc != null) {
      _soloud.play(_clickSrc!, volume: 0.45);
    }
  }

  void toggleSfx() {
    sfxEnabled = !sfxEnabled;
    if (!sfxEnabled) {
      if (_ready && _engineHandle != null) _soloud.setPause(_engineHandle!, true);
      if (_ready && _screechHandle != null) _soloud.setPause(_screechHandle!, true);
    } else if (_engineShouldPlay) {
      startEngine();
    }
  }

  void toggleMusic() {
    musicEnabled = !musicEnabled;
    if (!musicEnabled) {
      if (_ready && _musicHandle != null) _soloud.setPause(_musicHandle!, true);
    } else if (_musicShouldPlay) {
      startMusic();
    }
  }

  void toggle() => toggleSfx();

  void dispose() {
    _engineShouldPlay = false;
    _musicShouldPlay = false;
    for (final h in [_engineHandle, _musicHandle, _screechHandle]) {
      if (h != null) {
        try {
          _soloud.stop(h);
        } catch (_) {}
      }
    }
    _engineHandle = null;
    _musicHandle = null;
    _screechHandle = null;
    for (final src in [_engineSrc, _beepSrc, _goSrc, _bumpSrc, _finishSrc, _clickSrc, _musicSrc, _screechSrc]) {
      if (src != null) {
        try {
          _soloud.disposeSource(src);
        } catch (_) {}
      }
    }
    _engineSrc = null;
    _beepSrc = null;
    _goSrc = null;
    _bumpSrc = null;
    _finishSrc = null;
    _clickSrc = null;
    _musicSrc = null;
    _screechSrc = null;
  }
}
