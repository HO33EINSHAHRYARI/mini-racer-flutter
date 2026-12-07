import 'dart:async';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SoundService {
  static final _soloud = SoLoud.instance;
  static AudioSource? _engineSrc;
  static AudioSource? _beepSrc;
  static AudioSource? _goSrc;
  static AudioSource? _bumpSrc;
  static AudioSource? _finishSrc;
  static AudioSource? _clickSrc;
  static AudioSource? _musicSrc;
  static Future<void>? _sharedInitFuture;
  static bool _sharedReady = false;

  SoundHandle? _engineHandle;
  SoundHandle? _musicHandle;
  SoundHandle? _screechHandle;

  static bool sfxEnabled = true;
  static bool musicEnabled = true;

  bool get enabled => sfxEnabled;
  bool get _ready => _sharedReady && !_disposed;
  bool _disposed = false;
  bool _engineShouldPlay = false;
  bool _musicShouldPlay = false;

  static Future<void> warmup() => _ensureLoaded();

  static Future<void> _ensureLoaded() {
    if (_sharedReady) return Future.value();
    return _sharedInitFuture ??= () async {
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
        _sharedReady = true;
      } catch (_) {
        _sharedInitFuture = null;
      }
    }();
  }

  Future<void> init() async {
    if (_disposed) return;
    await _ensureLoaded();
    if (_disposed || !_sharedReady) return;
    if (_engineShouldPlay && sfxEnabled) {
      startEngine();
    }
    if (_musicShouldPlay && musicEnabled) {
      startMusic();
    }
  }

  Future<void> startMusic() async {
    if (_disposed) return;
    _musicShouldPlay = true;
    if (!musicEnabled || !_ready || _musicSrc == null) return;
    try {
      if (_musicHandle != null && !_soloud.getIsValidVoiceHandle(_musicHandle!)) {
        _musicHandle = null;
      }
      if (_musicHandle == null) {
        _musicHandle = _soloud.play(_musicSrc!, volume: 0.28, looping: true);
      } else {
        _soloud.setPause(_musicHandle!, false);
      }
    } catch (_) {
      _musicHandle = null;
    }
  }

  Future<void> stopMusic() async {
    _musicShouldPlay = false;
    if (_ready && _musicHandle != null) {
      try {
        _soloud.setPause(_musicHandle!, true);
      } catch (_) {}
    }
  }

  Future<void> startEngine() async {
    if (_disposed) return;
    _engineShouldPlay = true;
    if (!sfxEnabled || !_ready || _engineSrc == null) return;
    try {
      if (_engineHandle != null && !_soloud.getIsValidVoiceHandle(_engineHandle!)) {
        _engineHandle = null;
      }
      if (_engineHandle == null) {
        _engineHandle = _soloud.play(_engineSrc!, volume: 0.22, looping: true);
      } else {
        _soloud.setPause(_engineHandle!, false);
      }
    } catch (_) {
      _engineHandle = null;
    }
  }

  void updateEngine(double speed) {
    if (!sfxEnabled || !_ready || _engineHandle == null) return;
    final ratio = (speed / 600.0).clamp(0.0, 1.0);
    final curved = ratio * ratio * 0.35 + ratio * 0.65;
    try {
      _soloud.setRelativePlaySpeed(_engineHandle!, 0.75 + curved * 0.70);
      _soloud.setVolume(_engineHandle!, 0.20 + curved * 0.32);
    } catch (_) {}
  }

  void updateDrift(double intensity) {
    // Drift tire screech disabled per user request
  }

  Future<void> stopDrift() async {
    if (_ready && _screechHandle != null) {
      try {
        _soloud.setPause(_screechHandle!, true);
      } catch (_) {}
    }
  }

  Future<void> stopEngine() async {
    _engineShouldPlay = false;
    if (_ready && _engineHandle != null) {
      try {
        _soloud.setPause(_engineHandle!, true);
      } catch (_) {}
    }
    await stopDrift();
  }

  void playBeep() {
    if (sfxEnabled && _ready && _beepSrc != null) {
      try {
        _soloud.play(_beepSrc!, volume: 0.65);
      } catch (_) {}
    }
  }

  void playGo() {
    if (sfxEnabled && _ready && _goSrc != null) {
      try {
        _soloud.play(_goSrc!, volume: 0.75);
      } catch (_) {}
    }
  }

  void playBump() {
    if (sfxEnabled && _ready && _bumpSrc != null) {
      try {
        _soloud.play(_bumpSrc!, volume: 0.65);
      } catch (_) {}
    }
  }

  void playFinish() {
    if (sfxEnabled && _ready && _finishSrc != null) {
      try {
        _soloud.play(_finishSrc!, volume: 0.75);
      } catch (_) {}
    }
  }

  void playClick() {
    if (sfxEnabled && _ready && _clickSrc != null) {
      try {
        _soloud.play(_clickSrc!, volume: 0.45);
      } catch (_) {}
    }
  }

  void toggleSfx() {
    sfxEnabled = !sfxEnabled;
    unawaited(SharedPreferences.getInstance().then((p) => p.setBool('mr_sfx', sfxEnabled)));
    if (!sfxEnabled) {
      try {
        if (_ready && _engineHandle != null) _soloud.setPause(_engineHandle!, true);
        if (_ready && _screechHandle != null) _soloud.setPause(_screechHandle!, true);
      } catch (_) {}
    } else if (_engineShouldPlay) {
      startEngine();
    }
  }

  void toggleMusic() {
    musicEnabled = !musicEnabled;
    unawaited(SharedPreferences.getInstance().then((p) => p.setBool('mr_music', musicEnabled)));
    if (!musicEnabled) {
      try {
        if (_ready && _musicHandle != null) _soloud.setPause(_musicHandle!, true);
      } catch (_) {}
    } else if (_musicShouldPlay) {
      startMusic();
    }
  }

  void toggle() => toggleSfx();

  void dispose() {
    _disposed = true;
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
  }
}
