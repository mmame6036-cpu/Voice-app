import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:audioplayers/audioplayers.dart';

class DragonTigerSheet extends StatefulWidget {
  final String roomId;
  final String userName;
  final String? userUid;
  final int? userNumericId;

  const DragonTigerSheet({
    super.key,
    required this.roomId,
    required this.userName,
    this.userUid,
    this.userNumericId,
  });

  static void show(
    BuildContext context, {
    required String roomId,
    required String userName,
    String? userUid,
    int? userNumericId,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: double.infinity),
      builder: (ctx) => DragonTigerSheet(
        roomId: roomId,
        userName: userName,
        userUid: userUid,
        userNumericId: userNumericId,
      ),
    );
  }

  @override
  State<DragonTigerSheet> createState() => _DragonTigerSheetState();
}

class _LandedChip {
  final String side;
  final double nx;
  final double ny;
  final int value;
  final double rotation;
  final int landedAtMs;

  const _LandedChip({
    required this.side,
    required this.nx,
    required this.ny,
    required this.value,
    required this.rotation,
    required this.landedAtMs,
  });
}

class _FlyingChip {
  final int id;
  final int value;
  final String side;
  final Offset start;
  final Offset control;
  final Offset end;
  final double endNx;
  final double endNy;
  final double startSize;
  final double endSize;
  final double startRotation;
  final double endRotation;
  final int startMs;
  final int durationMs;
  final bool addOnLand;
  final bool fadeOut;
  final bool isCoin;
  final bool triggerBalancePop;

  const _FlyingChip({
    required this.id,
    required this.value,
    required this.side,
    required this.start,
    required this.control,
    required this.end,
    required this.endNx,
    required this.endNy,
    required this.startSize,
    required this.endSize,
    required this.startRotation,
    required this.endRotation,
    required this.startMs,
    required this.durationMs,
    required this.addOnLand,
    required this.fadeOut,
    required this.isCoin,
    required this.triggerBalancePop,
  });
}

class _DragonTigerSheetState extends State<DragonTigerSheet>
    with TickerProviderStateMixin {
  // Exact asset location in Voice-app/assets/emojis/Dr.jpg
  static const String kBgAsset = 'assets/emojis/Dr.jpg';
  static const double kBgAspectRatio = 4.0 / 3.0;

  // Pixel-measured normalized geometry from assets/emojis/Dr.jpg (2304 x 1728):
  // - Top battle scene (Dragon | cards | Tiger): y 0.000 -> 0.442
  // - Middle recessed bronze bead groove:        y 0.459 -> 0.502 (center 0.480)
  // - Curved felt table top rail:                y 0.520
  // - Vertical gold divider (Dragon | Tiger):    x 0.498
  // - Green TIE semi-ellipse: cx=0.500, cy=0.522, rx=0.300, ry=0.172 (bottom 0.694)
  // - Outer curved table rail: cx=0.500, cy=0.580, rx=0.538, ry=0.373
  static const double kTableTop = 0.520;
  static const double kTableBottom = 0.955;
  static const double kDividerX = 0.498;
  static const double kTieCenterX = 0.500;
  static const double kTieCenterY = 0.522;
  static const double kTieRadiusX = 0.300;
  static const double kTieRadiusY = 0.172;
  static const double kOuterCenterX = 0.500;
  static const double kOuterCenterY = 0.580;
  static const double kOuterRadiusX = 0.538;
  static const double kOuterRadiusY = 0.373;

  static const double kBeadGrooveTop = 0.459;
  static const double kBeadGrooveHeight = 0.043;

  static const int kMaxLandedPerZone = 24;

  static const Color kFrameBg = Color(0xFF0E0907);
  static const Color kBottomBarBg = Color(0xFF150E0A);
  static const Color kGold = Color(0xFFD9A441);
  static const Color kGoldBright = Color(0xFFFFD700);
  static const Color kGoldLight = Color(0xFFFEF08A);

  // 22s global cycle: 0-15s BETTING | 15-18s REVEALING | 18-22s SETTLEMENT
  static const int kBettingDurationMs = 15000;
  static const int kRevealDurationMs = 3000;
  static const int kSettlementDurationMs = 4000;
  static const int kTotalCycleMs =
      kBettingDurationMs + kRevealDurationMs + kSettlementDurationMs;

  // Chips strictly 100 - 10,000
  final List<int> _chips = const [
    100,
    500,
    1000,
    2000,
    5000,
    10000,
  ];
  int _selectedChip = 100;
  final Random _rng = Random();

  // Keys for exact screen-space start/end coordinates of flying chips & coins
  final GlobalKey _rootStackKey = GlobalKey();
  final GlobalKey _arenaKey = GlobalKey();
  final GlobalKey _balanceKey = GlobalKey();
  late final Map<int, GlobalKey> _chipKeys = {
    for (final v in const [100, 500, 1000, 2000, 5000, 10000]) v: GlobalKey(),
  };

  String _resolvedUid = "";
  String _resolvedName = "Player";
  int _resolvedNumericId = 0;

  int _myCoins = 0;
  int _remainingSec = 15;
  int _serverOffsetMs = 0;

  int _roundNumber = 1;
  String _roundId = "";
  String _phase = "BETTING";

  int _potDragon = 0;
  int _potTie = 0;
  int _potTiger = 0;
  int _prevPotDragon = 0;
  int _prevPotTie = 0;
  int _prevPotTiger = 0;
  bool _hasInitialPotSnap = false;
  int _localBetDragonSent = 0;
  int _localBetTieSent = 0;
  int _localBetTigerSent = 0;

  int _myBetDragon = 0;
  int _myBetTie = 0;
  int _myBetTiger = 0;
  bool _betSnapLoaded = false;

  int _pendingCoinsSpend = 0;
  int _pendingDragon = 0;
  int _pendingTie = 0;
  int _pendingTiger = 0;
  String _bettingLockedRoundId = "";

  Future<void> _betSerialQueue = Future.value();
  int _betSeq = 0;

  String? _winner;
  int _dragonCardRank = 1;
  int _tigerCardRank = 1;
  String _dragonSuit = "♠";
  String _tigerSuit = "♥";

  int _lastSettledWin = 0;
  int _pendingWinCredit = 0;
  String _pendingWinRoundId = "";
  String _lastSettledRound = "";
  String _settlementAnimatedRound = "";
  String _closedSoundRound = "";
  String _cardSoundRound = "";
  int _lastTickSec = -1;
  int _lastRemoteChipSoundMs = 0;
  String? _statusBanner;
  String? _flashSide;
  bool _isSettlingMyBet = false;
  bool _soundEnabled = true;

  // Chip & coin animation state
  final Map<String, List<_LandedChip>> _landedChips = {
    'dragon': <_LandedChip>[],
    'tie': <_LandedChip>[],
    'tiger': <_LandedChip>[],
  };
  final List<_FlyingChip> _flyingChips = <_FlyingChip>[];
  int _flySeq = 0;
  final List<Timer> _fxTimers = <Timer>[];
  late final Ticker _flightTicker;
  bool _tickerActive = false;

  late final AnimationController _cardFlipCtrl;
  late final AnimationController _pulseCtrl;
  late final AnimationController _balancePulseCtrl;

  // Multi-player SFX pool so rapid chip taps overlap smoothly
  final List<AudioPlayer> _sfxPool = <AudioPlayer>[];
  int _sfxCursor = 0;
  AudioPlayer? _winAudioPlayer;

  StreamSubscription? _roundDocSub;
  StreamSubscription? _userSub;
  StreamSubscription? _myBetSub;
  Timer? _clockTimer;
  Timer? _bannerTimer;
  Timer? _flashTimer;

  DocumentReference<Map<String, dynamic>> get _globalGameDoc =>
      FirebaseFirestore.instance.collection('games').doc('dragon_tiger_global');

  DocumentReference<Map<String, dynamic>> _roundDocRef(int roundNum) =>
      _globalGameDoc.collection('rounds').doc('round_$roundNum');

  int get _syncedNowMs =>
      DateTime.now().millisecondsSinceEpoch + _serverOffsetMs;

  int get _effectiveCoins =>
      max(0, _myCoins - _pendingCoinsSpend + _pendingWinCredit);
  int get _effectiveMyDragon => _myBetDragon + _pendingDragon;
  int get _effectiveMyTie => _myBetTie + _pendingTie;
  int get _effectiveMyTiger => _myBetTiger + _pendingTiger;

  int get _phaseMaxSec {
    if (_phase == "REVEALING") return kRevealDurationMs ~/ 1000;
    if (_phase == "SETTLEMENT") return kSettlementDurationMs ~/ 1000;
    return kBettingDurationMs ~/ 1000;
  }

  @override
  void initState() {
    super.initState();
    _cardFlipCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..repeat(reverse: true);
    _balancePulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _flightTicker = createTicker(_onFlightTick);

    _initPlayerIdentity();
    _syncToCurrentGlobalRound(notify: false);
    _startMasterClock();
    _syncServerTimeOffset();
  }

  void _ensureTickerRunning() {
    if (!mounted) return;
    if (!_tickerActive && _flyingChips.isNotEmpty) {
      _tickerActive = true;
      _flightTicker.start();
    }
  }

  void _onFlightTick(Duration elapsed) {
    if (!mounted) {
      _flightTicker.stop();
      _tickerActive = false;
      return;
    }
    final int now = DateTime.now().millisecondsSinceEpoch;
    bool changed = false;
    bool popBalance = false;

    for (int i = _flyingChips.length - 1; i >= 0; i--) {
      final f = _flyingChips[i];
      if (now - f.startMs >= f.durationMs) {
        _flyingChips.removeAt(i);
        changed = true;
        if (f.addOnLand && _phase != "SETTLEMENT") {
          final bucket = _landedChips[f.side];
          if (bucket != null) {
            bucket.add(_LandedChip(
              side: f.side,
              nx: f.endNx,
              ny: f.endNy,
              value: f.value,
              rotation: f.endRotation,
              landedAtMs: now,
            ));
            if (bucket.length > kMaxLandedPerZone) {
              bucket.removeAt(0);
            }
          }
        }
        if (f.triggerBalancePop) {
          popBalance = true;
        }
      }
    }

    if (popBalance && mounted) {
      _balancePulseCtrl.forward(from: 0);
    }

    if (_flyingChips.isEmpty) {
      // Keep running briefly only if any recently-landed chip is still bouncing
      bool anyBouncing = false;
      for (final list in _landedChips.values) {
        for (final c in list) {
          if (now - c.landedAtMs < 200) {
            anyBouncing = true;
            break;
          }
        }
        if (anyBouncing) break;
      }
      if (!anyBouncing) {
        _flightTicker.stop();
        _tickerActive = false;
      }
    }

    if (changed || _tickerActive) {
      setState(() {});
    }
  }

  void _scheduleFx(int delayMs, VoidCallback action) {
    late final Timer t;
    t = Timer(Duration(milliseconds: delayMs), () {
      _fxTimers.remove(t);
      if (!mounted) return;
      action();
    });
    _fxTimers.add(t);
  }

  void _cancelFxTimers() {
    for (final t in _fxTimers) {
      t.cancel();
    }
    _fxTimers.clear();
  }

  // ----- SOUND ENGINE (multi-channel pool + safe fallbacks) -----

  Future<void> _playSfx(String assetRelPath, {double volume = 0.85, bool clickFallback = false}) async {
    if (!_soundEnabled) return;
    Future.microtask(() async {
      try {
        if (_sfxPool.length < 4) {
          _sfxPool.add(AudioPlayer());
        }
        final AudioPlayer player = _sfxPool[_sfxCursor % _sfxPool.length];
        _sfxCursor += 1;
        await player.stop();
        await player.setVolume(volume);
        await player.play(AssetSource(assetRelPath));
      } catch (_) {
        if (clickFallback) {
          try {
            await SystemSound.play(SystemSoundType.click);
          } catch (_) {}
        }
      }
    });
  }

  void _playChipSound({bool remote = false}) {
    final int now = DateTime.now().millisecondsSinceEpoch;
    if (remote) {
      if (now - _lastRemoteChipSoundMs < 210) return;
      _lastRemoteChipSoundMs = now;
      _playSfx('sounds/dt_chip.wav', volume: 0.42);
    } else {
      _playSfx('sounds/dt_chip.wav', volume: 0.90, clickFallback: true);
    }
  }

  void _playCardFlipSound() => _playSfx('sounds/dt_card.wav', volume: 0.90);
  void _playTickSound() => _playSfx('sounds/dt_tick.wav', volume: 0.70);
  void _playBetCloseSound() => _playSfx('sounds/dt_close.wav', volume: 0.78);
  void _playCoinCascadeSound() => _playSfx('sounds/dt_coins.wav', volume: 0.92);

  void _playWinSound() {
    if (!_soundEnabled) return;
    Future.microtask(() async {
      try {
        _winAudioPlayer ??= AudioPlayer();
        await _winAudioPlayer!.stop();
        await _winAudioPlayer!.setVolume(1.0);
        await _winAudioPlayer!.play(AssetSource('sounds/Five_win.mp3'));
      } catch (_) {}
    });
  }

  // ----- COORDINATE & CHIP FLIGHT HELPERS -----

  Offset? _centerOfKey(GlobalKey key) {
    final stackCtx = _rootStackKey.currentContext;
    final targetCtx = key.currentContext;
    if (stackCtx == null || targetCtx == null) return null;
    final stackObj = stackCtx.findRenderObject();
    final targetObj = targetCtx.findRenderObject();
    if (stackObj is! RenderBox || targetObj is! RenderBox) return null;
    if (!stackObj.hasSize || !targetObj.hasSize) return null;
    final Offset globalCenter =
        targetObj.localToGlobal(targetObj.size.center(Offset.zero));
    return stackObj.globalToLocal(globalCenter);
  }

  Offset? _arenaNormToStack(double nx, double ny) {
    final stackCtx = _rootStackKey.currentContext;
    final arenaCtx = _arenaKey.currentContext;
    if (stackCtx == null || arenaCtx == null) return null;
    final stackObj = stackCtx.findRenderObject();
    final arenaObj = arenaCtx.findRenderObject();
    if (stackObj is! RenderBox || arenaObj is! RenderBox) return null;
    if (!stackObj.hasSize || !arenaObj.hasSize) return null;
    final Offset globalPt = arenaObj.localToGlobal(
      Offset(arenaObj.size.width * nx, arenaObj.size.height * ny),
    );
    return stackObj.globalToLocal(globalPt);
  }

  Offset _randomPointInZone(String side) {
    for (int i = 0; i < 45; i++) {
      if (side == 'tie') {
        final double nx = 0.25 + _rng.nextDouble() * 0.50;
        final double ny = 0.545 + _rng.nextDouble() * 0.130;
        final double dx = (nx - kTieCenterX) / 0.255;
        final double dy = (ny - kTieCenterY) / 0.145;
        if (dx * dx + dy * dy <= 1.0) return Offset(nx, ny);
      } else if (side == 'dragon') {
        final double nx = 0.09 + _rng.nextDouble() * 0.385;
        final double ny = 0.555 + _rng.nextDouble() * 0.365;
        final double dtx = (nx - kTieCenterX) / 0.320;
        final double dty = (ny - kTieCenterY) / 0.188;
        final double dox = (nx - kOuterCenterX) / 0.508;
        final double doy = (ny - kOuterCenterY) / 0.346;
        if (dtx * dtx + dty * dty > 1.0 && dox * dox + doy * doy <= 1.0) {
          return Offset(nx, ny);
        }
      } else {
        final double nx = 0.525 + _rng.nextDouble() * 0.385;
        final double ny = 0.555 + _rng.nextDouble() * 0.365;
        final double dtx = (nx - kTieCenterX) / 0.320;
        final double dty = (ny - kTieCenterY) / 0.188;
        final double dox = (nx - kOuterCenterX) / 0.508;
        final double doy = (ny - kOuterCenterY) / 0.346;
        if (dtx * dtx + dty * dty > 1.0 && dox * dox + doy * doy <= 1.0) {
          return Offset(nx, ny);
        }
      }
    }
    if (side == 'tie') return const Offset(0.50, 0.61);
    if (side == 'dragon') return const Offset(0.28, 0.80);
    return const Offset(0.72, 0.80);
  }

  int _chipForDelta(int delta) {
    if (delta >= 10000) return 10000;
    if (delta >= 5000) return 5000;
    if (delta >= 2000) return 2000;
    if (delta >= 1000) return 1000;
    if (delta >= 500) return 500;
    return 100;
  }

  void _launchUserBetChip(String side, int chipValue) {
    if (!mounted) return;
    final chipKey = _chipKeys[chipValue];
    final Offset? start = chipKey != null ? _centerOfKey(chipKey) : null;
    final Offset destNorm = _randomPointInZone(side);
    final Offset? end = _arenaNormToStack(destNorm.dx, destNorm.dy);
    if (start == null || end == null) return;

    final double midX = (start.dx + end.dx) * 0.5 + (_rng.nextDouble() - 0.5) * 44;
    final double arcLift = 48.0 + _rng.nextDouble() * 34.0;
    final double midY = min(start.dy, end.dy) - arcLift;

    final int now = DateTime.now().millisecondsSinceEpoch;
    _flySeq += 1;
    _flyingChips.add(_FlyingChip(
      id: _flySeq,
      value: chipValue,
      side: side,
      start: start,
      control: Offset(midX, midY),
      end: end,
      endNx: destNorm.dx,
      endNy: destNorm.dy,
      startSize: 38.0,
      endSize: 21.0,
      startRotation: 0.0,
      endRotation: (_rng.nextBool() ? 1.0 : -1.0) * (pi * 2.0 + _rng.nextDouble() * 1.4),
      startMs: now,
      durationMs: 390 + _rng.nextInt(90),
      addOnLand: true,
      fadeOut: false,
      isCoin: false,
      triggerBalancePop: false,
    ));
    _ensureTickerRunning();
    setState(() {});
  }

  void _launchRemoteBetChips(String side, int delta) {
    if (!mounted || _phase != "BETTING" || delta <= 0) return;
    final int count = delta >= 10000
        ? 4
        : (delta >= 2000 ? 3 : (delta >= 500 ? 2 : 1));
    final int chipVal = _chipForDelta(delta);

    for (int i = 0; i < count; i++) {
      _scheduleFx(i * 75, () {
        if (_phase != "BETTING") return;
        final double startNx;
        final double startNy;
        if (side == 'dragon') {
          startNx = -0.06;
          startNy = 0.56 + _rng.nextDouble() * 0.30;
        } else if (side == 'tiger') {
          startNx = 1.06;
          startNy = 0.56 + _rng.nextDouble() * 0.30;
        } else {
          startNx = _rng.nextBool() ? -0.05 : 1.05;
          startNy = 0.34 + _rng.nextDouble() * 0.14;
        }
        final Offset? start = _arenaNormToStack(startNx, startNy);
        final Offset destNorm = _randomPointInZone(side);
        final Offset? end = _arenaNormToStack(destNorm.dx, destNorm.dy);
        if (start == null || end == null) return;

        final double midX = (start.dx + end.dx) * 0.5;
        final double midY = min(start.dy, end.dy) - 42.0 - _rng.nextDouble() * 25.0;
        _flySeq += 1;
        _flyingChips.add(_FlyingChip(
          id: _flySeq,
          value: chipVal,
          side: side,
          start: start,
          control: Offset(midX, midY),
          end: end,
          endNx: destNorm.dx,
          endNy: destNorm.dy,
          startSize: 28.0,
          endSize: 20.0,
          startRotation: 0.0,
          endRotation: (_rng.nextBool() ? 1.0 : -1.0) * (pi * 1.8),
          startMs: DateTime.now().millisecondsSinceEpoch,
          durationMs: 420 + _rng.nextInt(90),
          addOnLand: true,
          fadeOut: false,
          isCoin: false,
          triggerBalancePop: false,
        ));
        _ensureTickerRunning();
        _playChipSound(remote: true);
        setState(() {});
      });
    }
  }

  void _seedInitialTableChips() {
    for (final side in const ['dragon', 'tie', 'tiger']) {
      final int pot = side == 'dragon'
          ? _potDragon
          : (side == 'tie' ? _potTie : _potTiger);
      if (pot <= 0) continue;
      final int count = pot >= 20000
          ? 8
          : (pot >= 5000 ? 5 : (pot >= 1000 ? 3 : 2));
      final list = _landedChips[side]!;
      list.clear();
      final int now = DateTime.now().millisecondsSinceEpoch - 500;
      for (int i = 0; i < count; i++) {
        final pt = _randomPointInZone(side);
        final int val = _chips[_rng.nextInt(_chips.length)];
        list.add(_LandedChip(
          side: side,
          nx: pt.dx,
          ny: pt.dy,
          value: pot < 500 ? 100 : val,
          rotation: (_rng.nextDouble() - 0.5) * 1.2,
          landedAtMs: now,
        ));
      }
    }
  }

  void _runSettlementCoinAnimations(String roundId, String winnerSide) {
    if (_settlementAnimatedRound == roundId) return;
    _settlementAnimatedRound = roundId;

    final Offset? dealerBank = _arenaNormToStack(0.50, 0.24);
    final int now0 = DateTime.now().millisecondsSinceEpoch;

    // Step 1: Sweep losing zones' resting chips up into the dealer bank
    final List<String> losingSides = ['dragon', 'tie', 'tiger']
      ..remove(winnerSide);

    int sweepIdx = 0;
    for (final side in losingSides) {
      final chipsToSweep = List<_LandedChip>.from(_landedChips[side] ?? const []);
      _landedChips[side]?.clear();
      if (dealerBank == null) continue;
      for (final c in chipsToSweep) {
        final Offset? start = _arenaNormToStack(c.nx, c.ny);
        if (start == null) continue;
        final double midX = (start.dx + dealerBank.dx) * 0.5 + (_rng.nextDouble() - 0.5) * 32;
        final double midY = min(start.dy, dealerBank.dy) - 24;
        _flySeq += 1;
        _flyingChips.add(_FlyingChip(
          id: _flySeq,
          value: c.value,
          side: side,
          start: start,
          control: Offset(midX, midY),
          end: dealerBank,
          endNx: 0.5,
          endNy: 0.24,
          startSize: 20.0,
          endSize: 14.0,
          startRotation: c.rotation,
          endRotation: c.rotation + pi * 1.5,
          startMs: now0 + min(sweepIdx * 18, 220),
          durationMs: 420,
          addOnLand: false,
          fadeOut: true,
          isCoin: false,
          triggerBalancePop: false,
        ));
        sweepIdx += 1;
      }
    }
    if (sweepIdx > 0) {
      _playChipSound(remote: true);
    }
    _ensureTickerRunning();

    // Step 2: Winning side payout burst -> straight into player's balance pill if user won!
    _scheduleFx(460, () {
      if (_roundId != roundId) return;
      final bool userWon = _lastSettledWin > 0 ||
          (winnerSide == 'dragon' && _effectiveMyDragon > 0) ||
          (winnerSide == 'tie' && _effectiveMyTie > 0) ||
          (winnerSide == 'tiger' && _effectiveMyTiger > 0);

      final List<_LandedChip> winChips =
          List<_LandedChip>.from(_landedChips[winnerSide] ?? const []);
      _landedChips[winnerSide]?.clear();

      final Offset? balTarget = _centerOfKey(_balanceKey);
      if (userWon && balTarget != null) {
        _playCoinCascadeSound();
        final int coinCount = _lastSettledWin >= 10000
            ? 18
            : (_lastSettledWin >= 2000 ? 14 : 11);

        for (int i = 0; i < coinCount; i++) {
          final Offset srcNorm = _randomPointInZone(winnerSide);
          final Offset? start = _arenaNormToStack(srcNorm.dx, srcNorm.dy);
          if (start == null) continue;
          final double midX =
              (start.dx + balTarget.dx) * 0.5 + (_rng.nextDouble() - 0.5) * 70;
          final double midY =
              min(start.dy, balTarget.dy) - 42.0 - _rng.nextDouble() * 48.0;
          _flySeq += 1;
          _flyingChips.add(_FlyingChip(
            id: _flySeq,
            value: _selectedChip,
            side: winnerSide,
            start: start,
            control: Offset(midX, midY),
            end: balTarget,
            endNx: 0.1,
            endNy: 0.95,
            startSize: 22.0,
            endSize: 16.0,
            startRotation: 0.0,
            endRotation: (_rng.nextBool() ? 1.0 : -1.0) * pi * 2.5,
            startMs: DateTime.now().millisecondsSinceEpoch + i * 38,
            durationMs: 520 + _rng.nextInt(90),
            addOnLand: false,
            fadeOut: false,
            isCoin: true,
            triggerBalancePop: i % 3 == 0 || i == coinCount - 1,
          ));
        }
        _ensureTickerRunning();
        setState(() {});
      } else {
        // Other winners collect chips off the left/right edges
        int outIdx = 0;
        for (final c in winChips) {
          final Offset? start = _arenaNormToStack(c.nx, c.ny);
          final bool toLeft = winnerSide == 'dragon'
              ? true
              : (winnerSide == 'tiger' ? false : outIdx.isEven);
          final Offset? dest =
              _arenaNormToStack(toLeft ? -0.08 : 1.08, 0.72 + _rng.nextDouble() * 0.22);
          if (start == null || dest == null) continue;
          final double midX = (start.dx + dest.dx) * 0.5;
          final double midY = min(start.dy, dest.dy) - 24;
          _flySeq += 1;
          _flyingChips.add(_FlyingChip(
            id: _flySeq,
            value: c.value,
            side: winnerSide,
            start: start,
            control: Offset(midX, midY),
            end: dest,
            endNx: 0,
            endNy: 0,
            startSize: 20.0,
            endSize: 15.0,
            startRotation: c.rotation,
            endRotation: c.rotation + pi * 1.4,
            startMs: DateTime.now().millisecondsSinceEpoch + min(outIdx * 24, 240),
            durationMs: 420,
            addOnLand: false,
            fadeOut: true,
            isCoin: false,
            triggerBalancePop: false,
          ));
          outIdx += 1;
        }
        if (outIdx > 0) {
          _playChipSound(remote: true);
          _ensureTickerRunning();
          setState(() {});
        }
      }
    });
  }

  // ----- FIRESTORE & GAME CLOCK -----

  Future<void> _syncServerTimeOffset() async {
    try {
      final int t0 = DateTime.now().millisecondsSinceEpoch;
      final uidTag = _resolvedUid.isNotEmpty
          ? _resolvedUid
          : "anon_${_rng.nextInt(999999)}";
      final probeRef = FirebaseFirestore.instance
          .collection('games')
          .doc('dragon_tiger_global')
          .collection('clock_probes')
          .doc(uidTag);
      await probeRef.set({'ts': FieldValue.serverTimestamp()});
      final snap = await probeRef.get();
      final int t1 = DateTime.now().millisecondsSinceEpoch;
      final Timestamp? serverTs = snap.data()?['ts'] as Timestamp?;
      if (serverTs != null && mounted) {
        final int rttHalf = (t1 - t0) ~/ 2;
        final int estimatedServerMs = serverTs.millisecondsSinceEpoch + rttHalf;
        _serverOffsetMs = estimatedServerMs - t1;
        _syncToCurrentGlobalRound();
      }
    } catch (_) {}
  }

  Future<void> _initPlayerIdentity() async {
    final authUser = FirebaseAuth.instance.currentUser;
    String uid = "";
    final String passedUid = widget.userUid ?? "";
    if (passedUid.isNotEmpty && passedUid != "user_guest_id") {
      uid = passedUid;
    } else if (authUser != null) {
      uid = authUser.uid;
    }

    _resolvedUid = uid;
    _resolvedName = widget.userName.isNotEmpty ? widget.userName : "Player";
    _resolvedNumericId = widget.userNumericId ?? 0;

    if (uid.isNotEmpty) {
      _userSub = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .snapshots()
          .listen((snap) {
        if (!mounted || !snap.exists || snap.data() == null) return;
        final d = snap.data()!;
        final int newCoins = (d['coins'] as num?)?.toInt() ?? 0;
        setState(() {
          if (_pendingWinCredit > 0 && newCoins > _myCoins) {
            _pendingWinCredit = 0;
            _pendingWinRoundId = "";
          }
          _myCoins = newCoins;
          if ((d['name'] ?? '').toString().isNotEmpty) {
            _resolvedName = d['name'].toString();
          }
          if (d['numericId'] != null) {
            _resolvedNumericId = (d['numericId'] as num).toInt();
          }
        });
      });
    }
  }

  Map<String, dynamic> _computeDeterministicOutcome(int roundNum) {
    final int blockIndex = (roundNum - 1) ~/ 13;
    final int slotInBlock = (roundNum - 1) % 13;
    final Random blockRng = Random(blockIndex * 7919 + 104729);
    final int firstTieSlot = blockRng.nextInt(13);
    int secondTieSlot = blockRng.nextInt(12);
    if (secondTieSlot >= firstTieSlot) secondTieSlot += 1;
    final bool forceTie =
        slotInBlock == firstTieSlot || slotInBlock == secondTieSlot;

    final Random outcomeRng = Random(roundNum * 3571 + 9973);
    final String winnerSide =
        forceTie ? 'tie' : (outcomeRng.nextBool() ? 'dragon' : 'tiger');

    const List<String> suits = ['♠', '♥', '♦', '♣'];
    final int dSuitIdx = outcomeRng.nextInt(4);
    int tSuitIdx = outcomeRng.nextInt(4);
    if (tSuitIdx == dSuitIdx) tSuitIdx = (tSuitIdx + 1) % 4;

    int dRank;
    int tRank;
    if (winnerSide == 'tie') {
      final int rank = 1 + outcomeRng.nextInt(13);
      dRank = rank;
      tRank = rank;
    } else if (winnerSide == 'dragon') {
      tRank = 1 + outcomeRng.nextInt(12);
      dRank = tRank + 1 + outcomeRng.nextInt(13 - tRank);
    } else {
      dRank = 1 + outcomeRng.nextInt(12);
      tRank = dRank + 1 + outcomeRng.nextInt(13 - dRank);
    }

    return {
      'winner': winnerSide,
      'dRank': dRank,
      'tRank': tRank,
      'dSuit': suits[dSuitIdx],
      'tSuit': suits[tSuitIdx],
    };
  }

  void _syncToCurrentGlobalRound({bool notify = true}) {
    final int now = _syncedNowMs;
    final int calcRoundNum = (now ~/ kTotalCycleMs) + 1;
    final int elapsedInCycle = now % kTotalCycleMs;

    String calcPhase = "BETTING";
    int remMs = kBettingDurationMs - elapsedInCycle;
    if (elapsedInCycle >= kBettingDurationMs &&
        elapsedInCycle < (kBettingDurationMs + kRevealDurationMs)) {
      calcPhase = "REVEALING";
      remMs = (kBettingDurationMs + kRevealDurationMs) - elapsedInCycle;
    } else if (elapsedInCycle >= (kBettingDurationMs + kRevealDurationMs)) {
      calcPhase = "SETTLEMENT";
      remMs = kTotalCycleMs - elapsedInCycle;
    }

    final int maxSec = calcPhase == "BETTING"
        ? 15
        : (calcPhase == "REVEALING" ? 3 : 4);
    final int calcRemSec = (remMs / 1000).ceil().clamp(0, maxSec);
    final String nextRoundId = "round_$calcRoundNum";
    final bool roundChanged = nextRoundId != _roundId;

    if (roundChanged) {
      _cancelFxTimers();
      _roundNumber = calcRoundNum;
      _roundId = nextRoundId;
      _bettingLockedRoundId = "";
      _potDragon = 0;
      _potTie = 0;
      _potTiger = 0;
      _prevPotDragon = 0;
      _prevPotTie = 0;
      _prevPotTiger = 0;
      _hasInitialPotSnap = false;
      _localBetDragonSent = 0;
      _localBetTieSent = 0;
      _localBetTigerSent = 0;
      _myBetDragon = 0;
      _myBetTie = 0;
      _myBetTiger = 0;
      _betSnapLoaded = false;
      _pendingDragon = 0;
      _pendingTie = 0;
      _pendingTiger = 0;
      _winner = null;
      _lastSettledWin = 0;
      _lastTickSec = -1;
      _cardFlipCtrl.value = 0;
      _landedChips['dragon']?.clear();
      _landedChips['tie']?.clear();
      _landedChips['tiger']?.clear();
      _flyingChips.clear();
      if (_pendingWinRoundId != nextRoundId) {
        _pendingWinCredit = 0;
        _pendingWinRoundId = "";
      }

      _subscribeToRoundDoc(calcRoundNum);
      _subscribeToMyRoundBet(nextRoundId);
    }

    // Countdown ticks during final 3s of betting
    if (notify &&
        calcPhase == "BETTING" &&
        calcRemSec <= 3 &&
        calcRemSec >= 1 &&
        calcRemSec != _lastTickSec) {
      _lastTickSec = calcRemSec;
      _playTickSound();
    }

    if (calcPhase == "REVEALING" || calcPhase == "SETTLEMENT") {
      if (notify && calcPhase == "REVEALING" && _closedSoundRound != nextRoundId) {
        _closedSoundRound = nextRoundId;
        _playBetCloseSound();
      }
      if (_winner == null) {
        final outcome = _computeDeterministicOutcome(calcRoundNum);
        _winner = outcome['winner'].toString();
        _dragonCardRank = outcome['dRank'] as int;
        _tigerCardRank = outcome['tRank'] as int;
        _dragonSuit = outcome['dSuit'].toString();
        _tigerSuit = outcome['tSuit'].toString();
        if (calcPhase == "REVEALING") {
          _cardFlipCtrl.forward(from: 0);
          if (notify && _cardSoundRound != nextRoundId) {
            _cardSoundRound = nextRoundId;
            _playCardFlipSound();
          }
        } else {
          _cardFlipCtrl.value = 1.0;
        }
      } else if (_cardFlipCtrl.value == 0 && !_cardFlipCtrl.isAnimating) {
        _cardFlipCtrl.forward(from: 0);
        if (notify && _cardSoundRound != nextRoundId) {
          _cardSoundRound = nextRoundId;
          _playCardFlipSound();
        }
      }

      if (calcPhase == "SETTLEMENT" &&
          _winner != null &&
          _winner!.isNotEmpty) {
        _settleMyBetIfNeeded(nextRoundId, _winner!);
        if (notify && mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _roundId == nextRoundId && _phase == "SETTLEMENT") {
              _runSettlementCoinAnimations(nextRoundId, _winner!);
            }
          });
        }
      }
    }

    if (notify &&
        mounted &&
        (roundChanged || calcPhase != _phase || calcRemSec != _remainingSec)) {
      setState(() {
        _phase = calcPhase;
        _remainingSec = calcRemSec;
      });
    } else {
      _phase = calcPhase;
      _remainingSec = calcRemSec;
    }
  }

  void _subscribeToRoundDoc(int roundNum) {
    _roundDocSub?.cancel();
    _roundDocSub = _roundDocRef(roundNum).snapshots().listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final d = snap.data()!;
      final int nextD = (d['potDragon'] as num?)?.toInt() ?? 0;
      final int nextTie = (d['potTie'] as num?)?.toInt() ?? 0;
      final int nextT = (d['potTiger'] as num?)?.toInt() ?? 0;

      final bool firstSnap = !_hasInitialPotSnap;
      final int diffD = nextD - _prevPotDragon;
      final int diffTie = nextTie - _prevPotTie;
      final int diffT = nextT - _prevPotTiger;

      setState(() {
        _potDragon = nextD;
        _potTie = nextTie;
        _potTiger = nextT;
        _prevPotDragon = nextD;
        _prevPotTie = nextTie;
        _prevPotTiger = nextT;
        _hasInitialPotSnap = true;
      });

      if (firstSnap) {
        _seedInitialTableChips();
        return;
      }

      // Subtract our own locally-launched bets so we don't double-fly our own chips
      int extD = diffD - _localBetDragonSent;
      if (diffD > 0) _localBetDragonSent = max(0, _localBetDragonSent - diffD);
      int extTie = diffTie - _localBetTieSent;
      if (diffTie > 0) _localBetTieSent = max(0, _localBetTieSent - diffTie);
      int extT = diffT - _localBetTigerSent;
      if (diffT > 0) _localBetTigerSent = max(0, _localBetTigerSent - diffT);

      if (extD > 0) _launchRemoteBetChips('dragon', extD);
      if (extTie > 0) _launchRemoteBetChips('tie', extTie);
      if (extT > 0) _launchRemoteBetChips('tiger', extT);
    });
  }

  void _subscribeToMyRoundBet(String roundId) {
    _myBetSub?.cancel();
    if (_resolvedUid.isEmpty || roundId.isEmpty) {
      _betSnapLoaded = true;
      return;
    }

    _myBetSub = _globalGameDoc
        .collection('rounds')
        .doc(roundId)
        .collection('bets')
        .doc(_resolvedUid)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      _betSnapLoaded = true;
      if (!snap.exists || snap.data() == null) return;
      final d = snap.data()!;
      final int won = (d['wonAmount'] as num?)?.toInt() ?? 0;
      final bool paid = d['paid'] == true;

      setState(() {
        _myBetDragon = (d['dragon'] as num?)?.toInt() ?? 0;
        _myBetTie = (d['tie'] as num?)?.toInt() ?? 0;
        _myBetTiger = (d['tiger'] as num?)?.toInt() ?? 0;

        if (paid && won > 0 && _lastSettledRound != roundId) {
          _lastSettledRound = roundId;
          _lastSettledWin = won;
          _playWinSound();
        }
      });
    });
  }

  void _startMasterClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      _syncToCurrentGlobalRound();
    });
  }

  Future<void> _settleMyBetIfNeeded(String roundId, String winnerSide) async {
    if (_isSettlingMyBet || _resolvedUid.isEmpty || roundId.isEmpty) return;
    if (_lastSettledRound == roundId) return;

    final bool hasPending =
        _pendingDragon > 0 || _pendingTie > 0 || _pendingTiger > 0;
    final bool hasPlacedBet =
        _myBetDragon > 0 || _myBetTie > 0 || _myBetTiger > 0 || hasPending;

    if (!_betSnapLoaded && !hasPending) return;
    if (!hasPlacedBet) {
      _lastSettledRound = roundId;
      return;
    }

    _isSettlingMyBet = true;
    try {
      await _betSerialQueue;

      final roundRef = _globalGameDoc.collection('rounds').doc(roundId);
      final betRef = roundRef.collection('bets').doc(_resolvedUid);
      final userRef =
          FirebaseFirestore.instance.collection('users').doc(_resolvedUid);

      int creditedWin = 0;

      await FirebaseFirestore.instance.runTransaction((tx) async {
        final betSnap = await tx.get(betRef);
        if (!betSnap.exists || betSnap.data() == null) return;
        final betData = betSnap.data()!;
        if (betData['paid'] == true) {
          creditedWin = (betData['wonAmount'] as num?)?.toInt() ?? 0;
          return;
        }

        final int dBet = (betData['dragon'] as num?)?.toInt() ?? 0;
        final int tBet = (betData['tiger'] as num?)?.toInt() ?? 0;
        final int tieBet = (betData['tie'] as num?)?.toInt() ?? 0;

        int winAmount = 0;
        if (winnerSide == 'dragon' && dBet > 0) winAmount = dBet * 2;
        if (winnerSide == 'tiger' && tBet > 0) winAmount = tBet * 2;
        if (winnerSide == 'tie' && tieBet > 0) winAmount = tieBet * 22;

        tx.set(
          betRef,
          {
            'paid': true,
            'wonAmount': winAmount,
            'settledAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );

        if (winAmount > 0) {
          tx.set(
            userRef,
            {'coins': FieldValue.increment(winAmount)},
            SetOptions(merge: true),
          );
          creditedWin = winAmount;
        }
      });

      _lastSettledRound = roundId;
      if (creditedWin > 0 && mounted) {
        setState(() {
          _lastSettledWin = creditedWin;
          _pendingWinCredit = creditedWin;
          _pendingWinRoundId = roundId;
        });
        _playWinSound();
      }
    } catch (_) {
    } finally {
      _isSettlingMyBet = false;
    }
  }

  void _showNotice(String text) {
    if (!mounted) return;
    _bannerTimer?.cancel();
    setState(() => _statusBanner = text);
    _bannerTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _statusBanner = null);
    });
  }

  void _triggerTapFlash(String side) {
    _flashTimer?.cancel();
    setState(() => _flashSide = side);
    _flashTimer = Timer(const Duration(milliseconds: 220), () {
      if (mounted) setState(() => _flashSide = null);
    });
  }

  String? _hitTestTableZone(Offset localPos, double w, double h) {
    if (w <= 0 || h <= 0) return null;
    final double nx = localPos.dx / w;
    final double ny = localPos.dy / h;
    if (ny < kTableTop || ny > kTableBottom) return null;

    // Outside outer curved rail? Ignore
    final double dox = (nx - kOuterCenterX) / kOuterRadiusX;
    final double doy = (ny - kOuterCenterY) / kOuterRadiusY;
    if (dox * dox + doy * doy > 1.03) return null;

    // Exact pixel-fitted green TIE semi-ellipse
    final double dx = (nx - kTieCenterX) / kTieRadiusX;
    final double dy = (ny - kTieCenterY) / kTieRadiusY;
    if ((dx * dx) + (dy * dy) <= 1.0) {
      return 'tie';
    }
    return nx < kDividerX ? 'dragon' : 'tiger';
  }

  void _placeBet(String side) {
    if (_phase != "BETTING" ||
        _remainingSec <= 1 ||
        _bettingLockedRoundId == _roundId) {
      _bettingLockedRoundId = _roundId;
      _showNotice("Betting closed!");
      return;
    }
    if (_resolvedUid.isEmpty) {
      _showNotice("Please sign in.");
      return;
    }

    final int betAmount = _selectedChip;
    if (_effectiveCoins < betAmount) {
      _showNotice("Insufficient coins!");
      return;
    }

    final String targetRound = _roundId;
    HapticFeedback.lightImpact();
    _triggerTapFlash(side);
    _playChipSound(remote: false);
    _launchUserBetChip(side, betAmount);

    _betSeq += 1;
    final String txKey =
        "${targetRound}_${_resolvedUid}_${_betSeq}_${DateTime.now().microsecondsSinceEpoch}";

    setState(() {
      _pendingCoinsSpend += betAmount;
      if (side == "dragon") {
        _pendingDragon += betAmount;
        _localBetDragonSent += betAmount;
      }
      if (side == "tie") {
        _pendingTie += betAmount;
        _localBetTieSent += betAmount;
      }
      if (side == "tiger") {
        _pendingTiger += betAmount;
        _localBetTigerSent += betAmount;
      }
    });

    _betSerialQueue = _betSerialQueue.then((_) async {
      try {
        final db = FirebaseFirestore.instance;
        final userRef = db.collection('users').doc(_resolvedUid);
        final roundRef = _globalGameDoc.collection('rounds').doc(targetRound);
        final betRef = roundRef.collection('bets').doc(_resolvedUid);

        await db.runTransaction((tx) async {
          final userSnap = await tx.get(userRef);
          final liveDbCoins =
              (userSnap.data()?['coins'] as num?)?.toInt() ?? 0;
          if (liveDbCoins < betAmount) {
            throw Exception("Insufficient coins!");
          }

          tx.set(
            userRef,
            {'coins': liveDbCoins - betAmount},
            SetOptions(merge: true),
          );

          final betSnap = await tx.get(betRef);
          final bData = betSnap.data() ?? <String, dynamic>{};
          tx.set(
            betRef,
            {
              'uid': _resolvedUid,
              'name': _resolvedName,
              'numericId': _resolvedNumericId,
              'roomId': widget.roomId,
              'appliedBetKeys': FieldValue.arrayUnion([txKey]),
              'paid': bData['paid'] == true ? true : false,
              side: FieldValue.increment(betAmount),
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        });

        roundRef.set({
          'roundId': targetRound,
          if (side == "dragon") 'potDragon': FieldValue.increment(betAmount),
          if (side == "tie") 'potTie': FieldValue.increment(betAmount),
          if (side == "tiger") 'potTiger': FieldValue.increment(betAmount),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true)).catchError((_) {});

        if (mounted) {
          setState(() {
            _pendingCoinsSpend = max(0, _pendingCoinsSpend - betAmount);
            if (targetRound == _roundId) {
              if (side == "dragon") {
                _pendingDragon = max(0, _pendingDragon - betAmount);
              }
              if (side == "tie") {
                _pendingTie = max(0, _pendingTie - betAmount);
              }
              if (side == "tiger") {
                _pendingTiger = max(0, _pendingTiger - betAmount);
              }
            }
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _pendingCoinsSpend = max(0, _pendingCoinsSpend - betAmount);
            if (targetRound == _roundId) {
              if (side == "dragon") {
                _pendingDragon = max(0, _pendingDragon - betAmount);
                _localBetDragonSent = max(0, _localBetDragonSent - betAmount);
              }
              if (side == "tie") {
                _pendingTie = max(0, _pendingTie - betAmount);
                _localBetTieSent = max(0, _localBetTieSent - betAmount);
              }
              if (side == "tiger") {
                _pendingTiger = max(0, _pendingTiger - betAmount);
                _localBetTigerSent = max(0, _localBetTigerSent - betAmount);
              }
            }
          });
          _showNotice(
            e.toString().contains("Insufficient")
                ? "Insufficient coins!"
                : "Bet failed. Try again.",
          );
        }
      }
    });
  }

  @override
  void dispose() {
    _cancelFxTimers();
    _roundDocSub?.cancel();
    _userSub?.cancel();
    _myBetSub?.cancel();
    _clockTimer?.cancel();
    _bannerTimer?.cancel();
    _flashTimer?.cancel();
    _flightTicker.dispose();
    _cardFlipCtrl.dispose();
    _pulseCtrl.dispose();
    _balancePulseCtrl.dispose();
    _winAudioPlayer?.dispose();
    for (final p in _sfxPool) {
      p.dispose();
    }
    _sfxPool.clear();
    super.dispose();
  }

  String _formatNumExact(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final pos = s.length - i;
      buf.write(s[i]);
      if (pos > 1 && pos % 3 == 1) buf.write(',');
    }
    return buf.toString();
  }

  String _formatCompact(int n) {
    if (n >= 1000000) {
      final m = n / 1000000.0;
      return "${m == m.roundToDouble() ? m.toInt() : m.toStringAsFixed(1)}M";
    }
    if (n >= 1000) {
      final k = n / 1000.0;
      return "${k == k.roundToDouble() ? k.toInt() : k.toStringAsFixed(1)}K";
    }
    return "$n";
  }

  String _rankLabel(int rank) {
    if (rank == 1) return "A";
    if (rank == 11) return "J";
    if (rank == 12) return "Q";
    if (rank == 13) return "K";
    return "$rank";
  }

  List<Color> _chipPalette(int val) {
    if (val >= 10000) {
      return const [Color(0xFFA855F7), Color(0xFF7E22CE), Color(0xFF4C1D95)];
    }
    if (val >= 5000) {
      return const [Color(0xFF22D3EE), Color(0xFF0891B2), Color(0xFF155E75)];
    }
    if (val >= 2000) {
      return const [Color(0xFF34D399), Color(0xFF059669), Color(0xFF065F46)];
    }
    if (val >= 1000) {
      return const [Color(0xFF60A5FA), Color(0xFF2563EB), Color(0xFF1E3A8A)];
    }
    if (val >= 500) {
      return const [Color(0xFF4ADE80), Color(0xFF16A34A), Color(0xFF14532D)];
    }
    // 100 chip: warm casino amber-orange matching the reference video
    return const [Color(0xFFFBBF24), Color(0xFFEA580C), Color(0xFF9A3412)];
  }

  List<String> _recentHistoryResults(int count) {
    final List<String> results = [];
    final int start = max(1, _roundNumber - count);
    for (int r = start; r < _roundNumber; r++) {
      results.add(_computeDeterministicOutcome(r)['winner'].toString());
    }
    return results;
  }

  @override
  Widget build(BuildContext context) {
    final MediaQueryData mq = MediaQuery.of(context);
    final double screenW = mq.size.width;
    final double screenH = mq.size.height;
    final double bottomSafe = mq.viewPadding.bottom;

    // Exact 4:3 framing aligned to assets/emojis/Dr.jpg on phone & tablet
    final double maxArenaH = (screenH * 0.56).clamp(260.0, 520.0).toDouble();
    final double arenaW = min(screenW, maxArenaH * kBgAspectRatio);
    final double arenaH = arenaW / kBgAspectRatio;

    final bool isSettlement = _phase == "SETTLEMENT" && _winner != null;
    final bool isRevealing = _phase == "REVEALING";
    final bool showFrontCards = isRevealing || isSettlement;

    return Container(
      width: double.infinity,
      color: kFrameBg,
      padding: EdgeInsets.only(bottom: bottomSafe),
      child: Stack(
        key: _rootStackKey,
        clipBehavior: Clip.none,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Thin metallic gold top trim
              Container(
                width: double.infinity,
                height: 2,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color(0xFF5C3A12),
                      kGoldBright,
                      Color(0xFF5C3A12),
                    ],
                  ),
                ),
              ),

              // 1. EXACT 4:3 PAINTED ARENA (assets/emojis/Dr.jpg) + ALIGNED LIVE OVERLAYS
              Center(
                child: SizedBox(
                  key: _arenaKey,
                  width: arenaW,
                  height: arenaH,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) {
                      final side = _hitTestTableZone(
                        details.localPosition,
                        arenaW,
                        arenaH,
                      );
                      if (side != null) _placeBet(side);
                    },
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // Painted artwork saved at assets/emojis/Dr.jpg
                        Positioned.fill(
                          child: Image.asset(
                            kBgAsset,
                            fit: BoxFit.fill,
                            errorBuilder: (_, __, ___) => _buildMissingAssetBg(),
                          ),
                        ),

                        // Glowing highlight on tapped or winning curved felt sector
                        Positioned.fill(
                          child: IgnorePointer(
                            child: AnimatedBuilder(
                              animation: _pulseCtrl,
                              builder: (_, __) => CustomPaint(
                                painter: _ZoneGlowPainter(
                                  activeSide: isSettlement ? _winner : _flashSide,
                                  isWinner: isSettlement,
                                  pulse: _pulseCtrl.value,
                                ),
                              ),
                            ),
                          ),
                        ),

                        // Landed scalloped poker chips resting on the felt (BELOW crisp text labels)
                        ..._buildLandedChipsWidgets(arenaW, arenaH),

                        // Top-left Phase Timer Pill
                        Positioned(
                          left: arenaW * 0.025,
                          top: arenaH * 0.028,
                          child: IgnorePointer(
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal:
                                    (arenaW * 0.022).clamp(7.0, 12.0).toDouble(),
                                vertical:
                                    (arenaH * 0.010).clamp(2.5, 5.0).toDouble(),
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.68),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: kGoldBright.withOpacity(0.78),
                                  width: 1.0,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.timer_outlined,
                                    color: kGoldBright,
                                    size: (arenaW * 0.032)
                                        .clamp(11.0, 15.0)
                                        .toDouble(),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    "${_phase == 'SETTLEMENT' ? 0 : _remainingSec}s • $_phase",
                                    style: TextStyle(
                                      color: kGoldLight,
                                      fontSize: (arenaW * 0.026)
                                          .clamp(9.0, 12.0)
                                          .toDouble(),
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),

                        // Top-right Sound Toggle + Close Button
                        Positioned(
                          right: arenaW * 0.022,
                          top: arenaH * 0.025,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _soundEnabled = !_soundEnabled);
                                },
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
                                  width: (arenaW * 0.068)
                                      .clamp(24.0, 32.0)
                                      .toDouble(),
                                  height: (arenaW * 0.068)
                                      .clamp(24.0, 32.0)
                                      .toDouble(),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.black.withOpacity(0.62),
                                    border: Border.all(
                                      color: _soundEnabled
                                          ? kGoldBright.withOpacity(0.75)
                                          : Colors.white38,
                                      width: 1,
                                    ),
                                  ),
                                  child: Icon(
                                    _soundEnabled
                                        ? Icons.volume_up_rounded
                                        : Icons.volume_off_rounded,
                                    color: _soundEnabled
                                        ? kGoldLight
                                        : Colors.white54,
                                    size: (arenaW * 0.040)
                                        .clamp(14.0, 18.0)
                                        .toDouble(),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: (arenaW * 0.015).clamp(5.0, 8.0).toDouble(),
                              ),
                              InkWell(
                                onTap: () => Navigator.pop(context),
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
                                  width: (arenaW * 0.068)
                                      .clamp(24.0, 32.0)
                                      .toDouble(),
                                  height: (arenaW * 0.068)
                                      .clamp(24.0, 32.0)
                                      .toDouble(),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.black.withOpacity(0.62),
                                    border: Border.all(
                                      color: Colors.white38,
                                      width: 1,
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.close,
                                    color: Colors.white,
                                    size: (arenaW * 0.042)
                                        .clamp(15.0, 20.0)
                                        .toDouble(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Center Battle Stage: 2 Flip Cards + Glowing VS Emblem
                        Positioned(
                          left: arenaW * 0.32,
                          right: arenaW * 0.32,
                          top: arenaH * 0.145,
                          child: IgnorePointer(
                            child: Center(
                              child: _buildCenterCardsVs(
                                arenaW: arenaW,
                                showFrontCards: showFrontCards,
                                isSettlement: isSettlement,
                              ),
                            ),
                          ),
                        ),

                        // Exact pixel-aligned Middle Recessed Bronze-Gold Groove (y: 0.459..0.502)
                        Positioned(
                          left: arenaW * 0.06,
                          right: arenaW * 0.06,
                          top: arenaH * kBeadGrooveTop,
                          height: arenaH * kBeadGrooveHeight,
                          child: IgnorePointer(
                            child: Center(
                              child: _buildHistoryBeads(
                                arenaH * kBeadGrooveHeight * 0.88,
                              ),
                            ),
                          ),
                        ),

                        // Top-Center Green Felt: TIE 1:22 (y: 0.525..0.688)
                        Positioned(
                          left: arenaW * 0.32,
                          right: arenaW * 0.32,
                          top: arenaH * 0.530,
                          height: arenaH * 0.150,
                          child: IgnorePointer(
                            child: Center(
                              child: _buildFeltZoneLabel(
                                title: "TIE  1:22",
                                odds: null,
                                pot: _potTie,
                                myBet: _effectiveMyTie,
                                arenaW: arenaW,
                                isTie: true,
                              ),
                            ),
                          ),
                        ),

                        // Round Metallic Countdown Clock Badge (top-right edge of green felt)
                        Positioned(
                          left: arenaW * 0.728,
                          top: arenaH * 0.542,
                          child: IgnorePointer(
                            child: _buildCountdownRingBadge(
                              size: (arenaW * 0.092).clamp(32.0, 46.0).toDouble(),
                              isRevealing: isRevealing,
                            ),
                          ),
                        ),

                        // Left Blue Felt: Dragon 1:2
                        Positioned(
                          left: arenaW * 0.10,
                          right: arenaW * 0.515,
                          top: arenaH * 0.700,
                          bottom: arenaH * 0.075,
                          child: IgnorePointer(
                            child: Center(
                              child: _buildFeltZoneLabel(
                                title: "Dragon",
                                odds: "1:2",
                                pot: _potDragon,
                                myBet: _effectiveMyDragon,
                                arenaW: arenaW,
                                isTie: false,
                              ),
                            ),
                          ),
                        ),

                        // Right Golden-Amber Felt: Tiger 1:2
                        Positioned(
                          left: arenaW * 0.515,
                          right: arenaW * 0.10,
                          top: arenaH * 0.700,
                          bottom: arenaH * 0.075,
                          child: IgnorePointer(
                            child: Center(
                              child: _buildFeltZoneLabel(
                                title: "Tiger",
                                odds: "1:2",
                                pot: _potTiger,
                                myBet: _effectiveMyTiger,
                                arenaW: arenaW,
                                isTie: false,
                              ),
                            ),
                          ),
                        ),

                        // Winner Banner Overlay during Settlement
                        if (isSettlement)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: Align(
                                alignment: const Alignment(0.0, 0.25),
                                child: _buildSettlementBanner(arenaW),
                              ),
                            ),
                          ),

                        // Notice Toast (Insufficient coins / Betting closed)
                        if (_statusBanner != null)
                          Positioned(
                            top: arenaH * 0.11,
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        const Color(0xFFB91C1C).withOpacity(0.95),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: kGoldLight.withOpacity(0.75),
                                      width: 1,
                                    ),
                                  ),
                                  child: Text(
                                    _statusBanner!,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),

              // 2. FULL-WIDTH BOTTOM BAR: Live Balance Pill + 6 Scalloped 3D Casino Chips
              _buildBottomChipsBar(screenW),
            ],
          ),

          // 3. TOP LAYER: CURVED BEZIER FLYING CHIPS & WINNING GOLD COINS
          ..._buildFlyingChipsOverlay(),
        ],
      ),
    );
  }

  List<Widget> _buildLandedChipsWidgets(double arenaW, double arenaH) {
    final List<Widget> widgets = <Widget>[];
    final int now = DateTime.now().millisecondsSinceEpoch;
    final double chipSize = (arenaW * 0.056).clamp(18.0, 26.0).toDouble();

    for (final entry in _landedChips.entries) {
      for (final chip in entry.value) {
        final int age = now - chip.landedAtMs;
        double bounceScale = 1.0;
        if (age >= 0 && age < 180) {
          final double t = age / 180.0;
          bounceScale = 1.0 + sin(t * pi) * 0.24;
        }
        widgets.add(
          Positioned(
            left: chip.nx * arenaW - chipSize * 0.5,
            top: chip.ny * arenaH - chipSize * 0.5,
            child: IgnorePointer(
              child: Transform.scale(
                scale: bounceScale,
                child: Transform.rotate(
                  angle: chip.rotation,
                  child: _CasinoChipWidget(
                    size: chipSize,
                    label: _formatCompact(chip.value),
                    palette: _chipPalette(chip.value),
                    selected: false,
                    mini: true,
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    return widgets;
  }

  List<Widget> _buildFlyingChipsOverlay() {
    if (_flyingChips.isEmpty) return const <Widget>[];
    final int now = DateTime.now().millisecondsSinceEpoch;
    final List<Widget> widgets = <Widget>[];

    for (final f in _flyingChips) {
      final int elapsed = now - f.startMs;
      if (elapsed < 0) continue;
      final double rawT = (elapsed / f.durationMs).clamp(0.0, 1.0).toDouble();
      final double t = Curves.easeOutCubic.transform(rawT);

      // Quadratic Bezier curve: B(t) = (1-t)^2 P0 + 2(1-t)t P1 + t^2 P2
      final double inv = 1.0 - t;
      final double x =
          inv * inv * f.start.dx + 2 * inv * t * f.control.dx + t * t * f.end.dx;
      final double y =
          inv * inv * f.start.dy + 2 * inv * t * f.control.dy + t * t * f.end.dy;

      final double size = f.startSize + (f.endSize - f.startSize) * t;
      final double rot = f.startRotation + (f.endRotation - f.startRotation) * t;
      final double opacity = f.fadeOut ? (1.0 - max(0.0, (rawT - 0.55) / 0.45)) : 1.0;

      widgets.add(
        Positioned(
          left: x - size * 0.5,
          top: y - size * 0.5,
          child: IgnorePointer(
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0).toDouble(),
              child: Transform.rotate(
                angle: rot,
                child: f.isCoin
                    ? _GoldCoinWidget(size: size)
                    : _CasinoChipWidget(
                        size: size,
                        label: _formatCompact(f.value),
                        palette: _chipPalette(f.value),
                        selected: true,
                        mini: size < 26,
                      ),
              ),
            ),
          ),
        ),
      );
    }
    return widgets;
  }

  Widget _buildMissingAssetBg() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF1A0F0A),
            Color(0xFF112C20),
            Color(0xFF0D47A1),
          ],
        ),
      ),
      child: const Center(
        child: Text(
          "Missing asset: assets/emojis/Dr.jpg",
          style: TextStyle(
            color: Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildCenterCardsVs({
    required double arenaW,
    required bool showFrontCards,
    required bool isSettlement,
  }) {
    final double cardW = (arenaW * 0.122).clamp(38.0, 64.0).toDouble();
    final double cardH = cardW * 1.38;
    final double vsSize = (arenaW * 0.084).clamp(26.0, 44.0).toDouble();
    final bool dragonWon = isSettlement && _winner == 'dragon';
    final bool tigerWon = isSettlement && _winner == 'tiger';

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildFlipCard(
            width: cardW,
            height: cardH,
            rank: _dragonCardRank,
            suit: _dragonSuit,
            isDragonSide: true,
            showFront: showFrontCards,
            isWinner: dragonWon,
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: (arenaW * 0.018).clamp(5.0, 12.0).toDouble(),
            ),
            child: Container(
              width: vsSize,
              height: vsSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFFFFF1A8),
                    Color(0xFFD97706),
                    Color(0xFF78350F),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                border: Border.all(color: Colors.white, width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: kGoldBright.withOpacity(0.65),
                    blurRadius: 10,
                  ),
                ],
              ),
              child: Center(
                child: Text(
                  "VS",
                  style: TextStyle(
                    color: const Color(0xFF3E1F00),
                    fontSize: (vsSize * 0.38).clamp(11.0, 17.0).toDouble(),
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ),
          ),
          _buildFlipCard(
            width: cardW,
            height: cardH,
            rank: _tigerCardRank,
            suit: _tigerSuit,
            isDragonSide: false,
            showFront: showFrontCards,
            isWinner: tigerWon,
          ),
        ],
      ),
    );
  }

  Widget _buildFlipCard({
    required double width,
    required double height,
    required int rank,
    required String suit,
    required bool isDragonSide,
    required bool showFront,
    required bool isWinner,
  }) {
    final bool isRedSuit = suit == '♥' || suit == '♦';

    return AnimatedBuilder(
      animation: _cardFlipCtrl,
      builder: (context, _) {
        final double t = showFront ? _cardFlipCtrl.value : 0.0;
        final double angle = t * pi;
        final bool displayFront = angle > (pi / 2);

        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0018)
            ..rotateY(displayFront ? pi - angle : angle),
          child: Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: displayFront
                  ? const Color(0xFFFFFBF2)
                  : (isDragonSide
                      ? const Color(0xFF0E536E)
                      : const Color(0xFF7A2E0D)),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isWinner ? kGoldBright : kGoldLight,
                width: isWinner ? 2.6 : 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: isWinner
                      ? kGoldBright.withOpacity(0.75)
                      : Colors.black.withOpacity(0.55),
                  blurRadius: isWinner ? 14 : 7,
                ),
              ],
            ),
            child: displayFront
                ? Padding(
                    padding: const EdgeInsets.all(3.5),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Align(
                          alignment: Alignment.topLeft,
                          child: Text(
                            _rankLabel(rank),
                            style: TextStyle(
                              color: isRedSuit
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFF111827),
                              fontSize:
                                  (width * 0.30).clamp(11.0, 20.0).toDouble(),
                              height: 1.0,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        Text(
                          suit,
                          style: TextStyle(
                            color: isRedSuit
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF111827),
                            fontSize:
                                (width * 0.44).clamp(16.0, 28.0).toDouble(),
                            height: 1.0,
                          ),
                        ),
                        Align(
                          alignment: Alignment.bottomRight,
                          child: Text(
                            suit,
                            style: TextStyle(
                              color: isRedSuit
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFF111827),
                              fontSize:
                                  (width * 0.22).clamp(9.0, 15.0).toDouble(),
                              height: 1.0,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : Container(
                    margin: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: kGoldLight.withOpacity(0.6),
                        width: 1,
                      ),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: isDragonSide
                            ? const [Color(0xFF1D4ED8), Color(0xFF0E7490)]
                            : const [Color(0xFFB45309), Color(0xFF7F1D1D)],
                      ),
                    ),
                    child: Center(
                      child: Icon(
                        Icons.auto_awesome,
                        color: kGoldLight.withOpacity(0.9),
                        size: (width * 0.38).clamp(14.0, 24.0).toDouble(),
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }

  Widget _buildHistoryBeads(double maxH) {
    final List<String> history = _recentHistoryResults(12);
    final double beadSize = maxH.clamp(11.0, 20.0).toDouble();

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(history.length, (idx) {
          final String res = history[idx];
          final bool isLatest = idx == history.length - 1;
          final Color beadColor = res == 'dragon'
              ? const Color(0xFF2563EB)
              : (res == 'tiger'
                  ? const Color(0xFFF59E0B)
                  : const Color(0xFF16A34A));
          final String ch =
              res == 'dragon' ? 'D' : (res == 'tiger' ? 'T' : '=');

          return Container(
            width: beadSize,
            height: beadSize,
            margin: const EdgeInsets.symmetric(horizontal: 2.8),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                center: const Alignment(-0.3, -0.35),
                colors: [
                  Color.lerp(beadColor, Colors.white, 0.38)!,
                  beadColor,
                  Color.lerp(beadColor, Colors.black, 0.25)!,
                ],
              ),
              border: Border.all(
                color: isLatest ? kGoldLight : Colors.white60,
                width: isLatest ? 1.8 : 0.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.5),
                  blurRadius: 2.5,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Center(
              child: Text(
                ch,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: (beadSize * 0.52).clamp(6.0, 10.5).toDouble(),
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildFeltZoneLabel({
    required String title,
    required String? odds,
    required int pot,
    required int myBet,
    required double arenaW,
    required bool isTie,
  }) {
    final double titleSize = isTie
        ? (arenaW * 0.042).clamp(13.0, 22.0).toDouble()
        : (arenaW * 0.056).clamp(17.0, 28.0).toDouble();
    final double oddsSize = (arenaW * 0.038).clamp(12.0, 19.0).toDouble();

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (myBet > 0) ...[
            _buildMyBetPill(myBet),
            const SizedBox(height: 3),
          ],
          Text(
            title,
            style: TextStyle(
              color: Colors.white,
              fontSize: titleSize,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.6,
              shadows: const [
                Shadow(
                  color: Colors.black87,
                  blurRadius: 6,
                  offset: Offset(0, 1.5),
                ),
              ],
            ),
          ),
          if (odds != null)
            Text(
              odds,
              style: TextStyle(
                color: kGoldLight,
                fontSize: oddsSize,
                fontWeight: FontWeight.w900,
                shadows: const [
                  Shadow(color: Colors.black87, blurRadius: 5),
                ],
              ),
            ),
          const SizedBox(height: 3),
          _buildPotPill("POT: ${_formatCompact(pot)}"),
        ],
      ),
    );
  }

  Widget _buildCountdownRingBadge({
    required double size,
    required bool isRevealing,
  }) {
    final double progress =
        (_remainingSec / max(1, _phaseMaxSec)).clamp(0.0, 1.0).toDouble();
    final Color ringColor =
        isRevealing ? const Color(0xFFFB923C) : kGoldBright;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF16181D),
        border: Border.all(color: const Color(0xFFCBD5E1), width: 2.0),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.6),
            blurRadius: 7,
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: size - 8,
            height: size - 8,
            child: CircularProgressIndicator(
              value: progress,
              strokeWidth: 2.8,
              backgroundColor: Colors.white12,
              valueColor: AlwaysStoppedAnimation<Color>(ringColor),
            ),
          ),
          Text(
            "${_phase == 'SETTLEMENT' ? 0 : _remainingSec}",
            style: TextStyle(
              color: ringColor,
              fontSize: (size * 0.36).clamp(11.0, 17.0).toDouble(),
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPotPill(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1.5),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.62),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white30, width: 0.8),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildMyBetPill(int amount) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1.5),
      decoration: BoxDecoration(
        color: const Color(0xFF140D0A).withOpacity(0.92),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kGoldLight, width: 1.2),
      ),
      child: Text(
        "ME: ${_formatNumExact(amount)}",
        style: const TextStyle(
          color: kGoldLight,
          fontSize: 10,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _buildSettlementBanner(double arenaW) {
    final String side = (_winner ?? '').toUpperCase();
    final Color bg = _winner == 'dragon'
        ? const Color(0xFF1D4ED8)
        : (_winner == 'tiger'
            ? const Color(0xFFD97706)
            : const Color(0xFF15803D));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
      decoration: BoxDecoration(
        color: bg.withOpacity(0.96),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kGoldLight, width: 2.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.70),
            blurRadius: 16,
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "$side WINS!",
            style: TextStyle(
              color: Colors.white,
              fontSize: (arenaW * 0.048).clamp(16.0, 22.0).toDouble(),
              fontWeight: FontWeight.w900,
              letterSpacing: 1.0,
            ),
          ),
          if (_lastSettledWin > 0) ...[
            const SizedBox(height: 2),
            Text(
              "+${_formatNumExact(_lastSettledWin)} Coins",
              style: const TextStyle(
                color: kGoldLight,
                fontSize: 13.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBottomChipsBar(double screenW) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: kBottomBarBg,
        border: Border(
          top: BorderSide(color: kGold.withOpacity(0.60), width: 1.2),
        ),
      ),
      child: Row(
        children: [
          // Live Balance Pill (pops when winning coins land!)
          AnimatedBuilder(
            animation: _balancePulseCtrl,
            builder: (context, child) {
              final double v = _balancePulseCtrl.value;
              final double s = 1.0 + sin(v * pi) * 0.14;
              return Transform.scale(scale: s, child: child);
            },
            child: Container(
              key: _balanceKey,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.62),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: kGold.withOpacity(0.65), width: 1.1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _GoldCoinWidget(size: 18),
                  const SizedBox(width: 4),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: (screenW * 0.23).clamp(64.0, 108.0).toDouble(),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _formatNumExact(_effectiveCoins),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),

          // All 6 Authentic Scalloped 3D Casino Poker Chips evenly spaced
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: _chips.map((val) {
                final bool sel = _selectedChip == val;
                return Flexible(
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _playChipSound(remote: false);
                      setState(() => _selectedChip = val);
                    },
                    child: AnimatedContainer(
                      key: _chipKeys[val],
                      duration: const Duration(milliseconds: 140),
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      transform: Matrix4.translationValues(
                        0,
                        sel ? -5.0 : 0.0,
                        0,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _CasinoChipWidget(
                          size: 44,
                          label: _formatCompact(val),
                          palette: _chipPalette(val),
                          selected: sel,
                          mini: false,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Authentic scalloped 3D casino poker chip with 8 alternating edge stripes,
/// metallic bevel rim, glossy radial face, and optional gold selection halo.
class _CasinoChipWidget extends StatelessWidget {
  final double size;
  final String label;
  final List<Color> palette; // [light, main, dark]
  final bool selected;
  final bool mini;

  const _CasinoChipWidget({
    required this.size,
    required this.label,
    required this.palette,
    required this.selected,
    required this.mini,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: selected && !mini
          ? BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFFFD700).withOpacity(0.85),
                  blurRadius: 11,
                  spreadRadius: 1.2,
                ),
              ],
            )
          : null,
      child: CustomPaint(
        painter: _CasinoChipPainter(
          palette: palette,
          selected: selected,
          mini: mini,
        ),
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(size * 0.22),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: mini ? 9.0 : 12.0,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.2,
                  shadows: const [
                    Shadow(
                      color: Colors.black87,
                      blurRadius: 2.5,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CasinoChipPainter extends CustomPainter {
  final List<Color> palette;
  final bool selected;
  final bool mini;

  const _CasinoChipPainter({
    required this.palette,
    required this.selected,
    required this.mini,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double r = size.width / 2;

    // 3D drop edge beneath chip for physical thickness
    final Paint shadowPaint = Paint()
      ..color = Colors.black.withOpacity(0.50);
    canvas.drawCircle(
      Offset(center.dx, center.dy + (mini ? 1.2 : 2.2)),
      r * 0.96,
      shadowPaint,
    );

    // Thick dark side bevel
    final Paint bevelPaint = Paint()..color = palette[2];
    canvas.drawCircle(
      Offset(center.dx, center.dy + (mini ? 0.6 : 1.0)),
      r * 0.95,
      bevelPaint,
    );

    // Main chip outer band
    final Paint bandPaint = Paint()..color = palette[1];
    canvas.drawCircle(center, r * 0.94, bandPaint);

    // 8 classic alternating crisp white casino edge stripes
    final Paint stripePaint = Paint()
      ..color = Colors.white.withOpacity(0.95)
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.22
      ..strokeCap = StrokeCap.butt;
    final Rect stripeRect = Rect.fromCircle(center: center, radius: r * 0.83);
    const double stripeSweep = (2 * pi) / 16;
    for (int i = 0; i < 8; i++) {
      final double startAngle = i * (2 * pi / 8) - (stripeSweep / 2);
      canvas.drawArc(stripeRect, startAngle, stripeSweep, false, stripePaint);
    }

    // Subtle dark groove separating rim stripes from center coin face
    final Paint groovePaint = Paint()
      ..color = palette[2].withOpacity(0.90)
      ..style = PaintingStyle.stroke
      ..strokeWidth = mini ? 1.0 : 1.6;
    canvas.drawCircle(center, r * 0.72, groovePaint);

    // Glossy radial center face
    final Paint facePaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.32, -0.35),
        radius: 1.05,
        colors: [
          Color.lerp(palette[0], Colors.white, 0.22)!,
          palette[1],
          palette[2],
        ],
      ).createShader(Rect.fromCircle(center: center, radius: r * 0.71));
    canvas.drawCircle(center, r * 0.71, facePaint);

    // Inner dashed/crisp highlight ring
    final Paint innerRing = Paint()
      ..color = selected ? const Color(0xFFFEF08A) : Colors.white.withOpacity(0.68)
      ..style = PaintingStyle.stroke
      ..strokeWidth = selected ? (mini ? 1.0 : 1.7) : (mini ? 0.7 : 1.1);
    canvas.drawCircle(center, r * 0.65, innerRing);

    // Outer metallic rim outline
    final Paint outerOutline = Paint()
      ..color = selected
          ? const Color(0xFFFFD700)
          : Colors.white.withOpacity(0.50)
      ..style = PaintingStyle.stroke
      ..strokeWidth = selected ? (mini ? 1.2 : 2.2) : 0.8;
    canvas.drawCircle(center, r * 0.94, outerOutline);
  }

  @override
  bool shouldRepaint(covariant _CasinoChipPainter oldDelegate) {
    return oldDelegate.selected != selected ||
        oldDelegate.mini != mini ||
        oldDelegate.palette[1] != palette[1];
  }
}

/// Shiny metallic 3D gold coin widget for the balance pill and winning payout stream
class _GoldCoinWidget extends StatelessWidget {
  final double size;
  const _GoldCoinWidget({required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          center: Alignment(-0.3, -0.35),
          colors: [
            Color(0xFFFFF7B2),
            Color(0xFFFFD700),
            Color(0xFFD97706),
            Color(0xFF92400E),
          ],
        ),
        border: Border.all(color: const Color(0xFFFEF08A), width: size * 0.08),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.45),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Center(
        child: Container(
          width: size * 0.64,
          height: size * 0.64,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: const Color(0xFF92400E).withOpacity(0.55),
              width: 0.9,
            ),
          ),
          child: Center(
            child: Text(
              "\$",
              style: TextStyle(
                color: const Color(0xFF78350F),
                fontSize: (size * 0.44).clamp(7.0, 13.0).toDouble(),
                fontWeight: FontWeight.w900,
                height: 1.0,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints a soft golden glow over the exact pixel-fitted curved felt sector
class _ZoneGlowPainter extends CustomPainter {
  final String? activeSide;
  final bool isWinner;
  final double pulse;

  _ZoneGlowPainter({
    required this.activeSide,
    required this.isWinner,
    required this.pulse,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (activeSide == null) return;
    final double w = size.width;
    final double h = size.height;

    final Rect tieRect = Rect.fromCenter(
      center: Offset(w * _DragonTigerSheetState.kTieCenterX,
          h * _DragonTigerSheetState.kTieCenterY),
      width: w * _DragonTigerSheetState.kTieRadiusX * 2,
      height: h * _DragonTigerSheetState.kTieRadiusY * 2,
    );
    final Path tiePath = Path()..addOval(tieRect);

    final Rect outerRect = Rect.fromCenter(
      center: Offset(w * _DragonTigerSheetState.kOuterCenterX,
          h * _DragonTigerSheetState.kOuterCenterY),
      width: w * _DragonTigerSheetState.kOuterRadiusX * 2,
      height: h * _DragonTigerSheetState.kOuterRadiusY * 2,
    );
    final Path outerPath = Path()..addOval(outerRect);

    final Path topClip = Path()
      ..addRect(Rect.fromLTRB(
        0,
        h * _DragonTigerSheetState.kTableTop,
        w,
        h * _DragonTigerSheetState.kTableBottom + 4,
      ));
    final Path tableShape =
        Path.combine(PathOperation.intersect, outerPath, topClip);

    final double alpha = isWinner ? (0.14 + 0.16 * pulse) : 0.22;
    final Paint fill = Paint()
      ..color = const Color(0xFFFEF08A).withOpacity(alpha)
      ..style = PaintingStyle.fill;
    final Paint stroke = Paint()
      ..color = const Color(0xFFFFD700).withOpacity(isWinner ? 0.96 : 0.78)
      ..strokeWidth = isWinner ? 3.2 : 2.0
      ..style = PaintingStyle.stroke;

    canvas.save();
    canvas.clipPath(tableShape);

    if (activeSide == 'tie') {
      canvas.drawPath(tiePath, fill);
      canvas.drawPath(tiePath, stroke);
    } else {
      final double divX = w * _DragonTigerSheetState.kDividerX;
      final Path half = activeSide == 'dragon'
          ? (Path()..addRect(Rect.fromLTRB(0, h * _DragonTigerSheetState.kTableTop, divX, h)))
          : (Path()..addRect(Rect.fromLTRB(divX, h * _DragonTigerSheetState.kTableTop, w, h)));
      final Path region = Path.combine(PathOperation.difference, half, tiePath);
      canvas.drawPath(region, fill);
      canvas.drawPath(region, stroke);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ZoneGlowPainter oldDelegate) {
    return oldDelegate.activeSide != activeSide ||
        oldDelegate.isWinner != isWinner ||
        oldDelegate.pulse != pulse;
  }
}
