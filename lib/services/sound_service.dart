import 'package:flutter_soloud/flutter_soloud.dart';

class SoundService {
  final _soloud = SoLoud.instance;
  AudioSource? _engineSrc;
  AudioSource? _beepSrc;
  AudioSource? _goSrc;
  AudioSource? _bumpSrc;
  AudioSource? _finishSrc;
  AudioSource? _driftSrc;
  SoundHandle? _engineHandle;
  SoundHandle? _driftHandle;
  bool _driftPlaying = false;

  bool enabled = true;
  bool _ready = false;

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
      _driftSrc = await _soloud.loadAsset('assets/audio/drift.wav');
      _ready = true;
    } catch (_) {}
  }

  Future<void> startEngine() async {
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
    if (_ready && _engineHandle != null) {
      _soloud.setPause(_engineHandle!, true);
    }
    updateDrift(false);
  }

  void updateDrift(bool isDrifting) {
    if (!enabled || !_ready || _driftSrc == null) {
      if (_driftPlaying && _driftHandle != null) {
        _soloud.setPause(_driftHandle!, true);
        _driftPlaying = false;
      }
      return;
    }
    if (isDrifting && !_driftPlaying) {
      if (_driftHandle == null) {
        _driftHandle = _soloud.play(_driftSrc!, volume: 0.22, looping: true);
      } else {
        _soloud.setPause(_driftHandle!, false);
      }
      _driftPlaying = true;
    } else if (!isDrifting && _driftPlaying) {
      if (_driftHandle != null) {
        _soloud.setPause(_driftHandle!, true);
      }
      _driftPlaying = false;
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

  void toggle() {
    enabled = !enabled;
    if (!enabled) {
      stopEngine();
    } else if (_engineHandle != null) {
      _soloud.setPause(_engineHandle!, false);
    }
  }

  void dispose() {
    if (_engineHandle != null) {
      _soloud.stop(_engineHandle!);
      _engineHandle = null;
    }
    if (_driftHandle != null) {
      _soloud.stop(_driftHandle!);
      _driftHandle = null;
      _driftPlaying = false;
    }
  }
}
