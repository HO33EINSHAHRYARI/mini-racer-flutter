import 'package:flutter_soloud/flutter_soloud.dart';

class SoundService {
  final _soloud = SoLoud.instance;
  AudioSource? _engineSrc;
  AudioSource? _beepSrc;
  AudioSource? _goSrc;
  AudioSource? _bumpSrc;
  AudioSource? _finishSrc;
  AudioSource? _clickSrc;
  SoundHandle? _engineHandle;

  bool enabled = true;
  bool _ready = false;
  bool _engineShouldPlay = false;

  Future<void> init() async {
    try {
      if (!_soloud.isInitialized) {
        await _soloud.init();
      }
      _engineSrc = await _soloud.loadAsset('assets/audio/engine.wav');
      _beepSrc = await _soloud.loadAsset('assets/audio/beep.wav');
      _goSrc = await _soloud.loadAsset('assets/audio/go.wav');
      _bumpSrc = await _soloud.loadAsset('assets/audio/bump.wav');
      _finishSrc = await _soloud.loadAsset('assets/audio/finish.wav');
      _clickSrc = await _soloud.loadAsset('assets/audio/click.wav');
      _ready = true;
      if (_engineShouldPlay && enabled) {
        startEngine();
      }
    } catch (_) {}
  }

  Future<void> startEngine() async {
    _engineShouldPlay = true;
    if (!enabled || !_ready || _engineSrc == null) return;
    if (_engineHandle == null) {
      _engineHandle = _soloud.play(_engineSrc!, volume: 0.22, looping: true);
    } else {
      _soloud.setPause(_engineHandle!, false);
    }
  }

  void updateEngine(double speed) {
    if (!enabled || !_ready || _engineHandle == null) return;
    final ratio = (speed / 600.0).clamp(0.0, 1.0);
    final curved = ratio * ratio * 0.35 + ratio * 0.65;
    _soloud.setRelativePlaySpeed(_engineHandle!, 0.75 + curved * 0.70);
    _soloud.setVolume(_engineHandle!, 0.20 + curved * 0.32);
  }

  Future<void> stopEngine() async {
    _engineShouldPlay = false;
    if (_ready && _engineHandle != null) {
      _soloud.setPause(_engineHandle!, true);
    }
  }

  void playBeep() {
    if (enabled && _ready && _beepSrc != null) {
      _soloud.play(_beepSrc!, volume: 0.65);
    }
  }

  void playGo() {
    if (enabled && _ready && _goSrc != null) {
      _soloud.play(_goSrc!, volume: 0.75);
    }
  }

  void playBump() {
    if (enabled && _ready && _bumpSrc != null) {
      _soloud.play(_bumpSrc!, volume: 0.65);
    }
  }

  void playFinish() {
    if (enabled && _ready && _finishSrc != null) {
      _soloud.play(_finishSrc!, volume: 0.75);
    }
  }

  void playClick() {
    if (enabled && _ready && _clickSrc != null) {
      _soloud.play(_clickSrc!, volume: 0.45);
    }
  }

  void toggle() {
    enabled = !enabled;
    if (!enabled) {
      if (_ready && _engineHandle != null) {
        _soloud.setPause(_engineHandle!, true);
      }
    } else if (_engineShouldPlay) {
      startEngine();
    }
  }

  void dispose() {
    _engineShouldPlay = false;
    if (_engineHandle != null) {
      try {
        _soloud.stop(_engineHandle!);
      } catch (_) {}
      _engineHandle = null;
    }
    for (final src in [_engineSrc, _beepSrc, _goSrc, _bumpSrc, _finishSrc, _clickSrc]) {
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
  }
}
