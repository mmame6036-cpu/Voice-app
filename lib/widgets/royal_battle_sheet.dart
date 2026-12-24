import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:audioplayers/audioplayers.dart';

class _RbCard {
  final int rank; // 2..14 (14 = A)
  final String suit; // 'S', 'H', 'D', 'C'

  const _RbCard({required this.rank, required this.suit});
}

class _RbHandEval {
  final int category; // 6=Set, 5=PureSeq, 4=Seq, 3=Color, 2=Pair, 1=HighCard
  final String label;
  final int score;

  const _RbHandEval({
    required this.category,
    required this.label,
    required this.score,
  });
}

class _RbLandedChip {
  final int value;
  final double dx;
  final double dy;
  final double angle;
  final int landedAtMs;

  const _RbLandedChip({
    required this.value,
    required this.dx,
    required this.dy,
    required this.angle,
    required this.landedAtMs,
  });
}

class _RbFlyingChip {
  final int id;
  final int value;
  final String key;
  final Offset start;
  final Offset control;
  final Offset end;
  final double startSize;
  final double endSize;
  final double startRot;
  final double endRot;
  final int startMs;
  final int durationMs;
  final bool addOnLand;
  final bool fadeOut;
  final bool isCoin;
  final bool triggerBalancePop;
  final double landDx;
  final double landDy;
  final double landAngle;

  const _RbFlyingChip({
    required this.id,
    required this.value,
    required this.key,
    required this.start,
    required this.control,
    required this.end,
    required this.startSize,
    required this.endSize,
    required this.startRot,
    required this.endRot,
    required this.startMs,
    required this.durationMs,
    required this.addOnLand,
    required this.fadeOut,
    required this.isCoin,
    required this.triggerBalancePop,
    this.landDx = 0,
    this.landDy = 0,
    this.landAngle = 0,
  });
}

class RoyalBattleSheet extends StatefulWidget {
  final String roomId;
  final String userName;
  final String? userUid;
  final int? userNumericId;

  const RoyalBattleSheet({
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
      builder: (ctx) => RoyalBattleSheet(
        roomId: roomId,
        userName: userName,
        userUid: userUid,
        userNumericId: userNumericId,
      ),
    );
  }

  @override
  State<RoyalBattleSheet> createState() => _RoyalBattleSheetState();
}

class _RoyalBattleSheetState extends State<RoyalBattleSheet>
    with TickerProviderStateMixin {
  static const String kBgAsset = 'assets/emojis/royal_battle_bg.jpg';
  static const double kBgAspectRatio = 4.0 / 3.0;

  static const Color kGold = Color(0xFFFFD700);
  static const Color kGoldLight = Color(0xFFFEF08A);
  static const Color kBgDark = Color(0xFF0A101E);
  static const Color kBlueBox = Color(0xFF1D4ED8);
  static const Color kRedBox = Color(0xFFB91C1C);

  // 25s total cycle: 0-15s BETTING | 15-20s REVEALING | 20-25s SETTLEMENT
  static const int kBettingMs = 15000;
  static const int kRevealMs = 5000;
  static const int kSettlementMs = 5000;
  static const int kTotalCycleMs = kBettingMs + kRevealMs + kSettlementMs;

  static const List<String> kBetKeys = [
    'blue',
    'red',
    'pair',
    'color',
    'sequence',
    'pure_seq',
    'set',
  ];

  final List<int> _chips = const [10, 100, 1000, 10000, 100000];
  int _selectedChip = 10;
  bool _soundOn = true;
  final Random _rng = Random();

  final GlobalKey _rootKey = GlobalKey();
  final GlobalKey _balanceKey = GlobalKey();
  late final Map<String, GlobalKey> _zoneKeys = {
    for (final k in kBetKeys) k: GlobalKey(),
  };
  late final Map<int, GlobalKey> _chipKeys = {
    for (final v in const [10, 100, 1000, 10000, 100000]) v: GlobalKey(),
  };

  final Map<String, int> _pots = {for (final k in kBetKeys) k: 0};
  final Map<String, int> _prevPots = {for (final k in kBetKeys) k: 0};
  final Map<String, int> _localPotSent = {for (final k in kBetKeys) k: 0};
  bool _hasInitialPotSnap = false;

  final Map<String, int> _myBets = {for (final k in kBetKeys) k: 0};
  final Map<String, int> _pendingBets = {for (final k in kBetKeys) k: 0};
  final Map<String, List<_RbLandedChip>> _landedChips = {
    for (final k in kBetKeys) k: <_RbLandedChip>[],
  };

  final List<_RbFlyingChip> _flyingChips = <_RbFlyingChip>[];
  int _flightSeq = 0;
  final List<Timer> _fxTimers = <Timer>[];
  late final Ticker _flightTicker;
  bool _tickerActive = false;

  String _resolvedUid = "";
  String _resolvedName = "Player";
  int _myCoins = 0;
  int _pendingCoinsSpend = 0;
  int _pendingWinCredit = 0;
  int _pendingWinRound = -1;
  int _serverOffsetMs = 0;

  int _roundNumber = 1;
  String _phase = "BETTING";
  int _remainingSec = 15;
  int _revealedSideCount = 0;
  int _lastTickSec = -1;
  int _lastRemoteChipSoundMs = 0;
  String _closedSoundRound = "";
  String _cardSoundRound = "";
  String _settlementFxRound = "";
  String? _tapFlashKey;
  Timer? _flashTimer;

  List<_RbCard> _blueCards = [];
  List<_RbCard> _redCards = [];
  _RbHandEval? _blueEval;
  _RbHandEval? _redEval;
  String _winnerSide = "";
  Set<String> _winningKeys = {};

  List<String> _history = [];
  List<Map<String, dynamic>> _topWinners = [];
  int _lastSettledWin = 0;
  int _lastSettledRound = -1;
  bool _isSettling = false;
  String _tickerText = "Royal Battle • Tap BLUE, RED or Bonus Hands!";

  StreamSubscription? _userSub;
  StreamSubscription? _metaSub;
  StreamSubscription? _roundSub;
  StreamSubscription? _myBetSub;
  Timer? _clockTimer;
  Timer? _revealTimer;
  Future<void> _betQueue = Future.value();

  final List<AudioPlayer> _sfxPool = <AudioPlayer>[];
  int _sfxCursor = 0;
  AudioPlayer? _winAudioPlayer;

  late final AnimationController _glowCtrl;
  late final AnimationController _balancePopCtrl;
  late final AnimationController _cardFlipCtrl;

  DocumentReference<Map<String, dynamic>> get _globalDoc =>
      FirebaseFirestore.instance.collection('games').doc('royal_battle_global');

  DocumentReference<Map<String, dynamic>> _roundDoc(int roundNum) =>
      _globalDoc.collection('rounds').doc('round_$roundNum');

  int get _syncedNowMs =>
      DateTime.now().millisecondsSinceEpoch + _serverOffsetMs;
  int get _effectiveCoins =>
      max(0, _myCoins - _pendingCoinsSpend + _pendingWinCredit);
  int _effectivePot(String key) =>
      (_pots[key] ?? 0) + (_pendingBets[key] ?? 0);
  int _effectiveMyBet(String key) =>
      (_myBets[key] ?? 0) + (_pendingBets[key] ?? 0);
  int get _totalMyBet =>
      _myBets.values.fold(0, (a, b) => a + b) +
      _pendingBets.values.fold(0, (a, b) => a + b);

  @override
  void initState() {
    super.initState();
    _glowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..repeat(reverse: true);
    _balancePopCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    _cardFlipCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _flightTicker = createTicker(_onFlightTick);

    _initIdentity();
    _syncServerTimeOffset();
    _listenGlobalMeta();
    _syncToCurrentRound(notify: false);
    _clockTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) _syncToCurrentRound();
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _revealTimer?.cancel();
    _flashTimer?.cancel();
    _cancelFxTimers();
    _userSub?.cancel();
    _metaSub?.cancel();
    _roundSub?.cancel();
    _myBetSub?.cancel();
    _flightTicker.dispose();
    _winAudioPlayer?.dispose();
    for (final p in _sfxPool) {
      p.dispose();
    }
    _sfxPool.clear();
    _glowCtrl.dispose();
    _balancePopCtrl.dispose();
    _cardFlipCtrl.dispose();
    super.dispose();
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

  Future<void> _playSfx(
    String assetRelPath, {
    double volume = 0.85,
    bool clickFallback = false,
  }) async {
    if (!_soundOn) return;
    Future.microtask(() async {
      try {
        if (_sfxPool.length < 4) _sfxPool.add(AudioPlayer());
        final player = _sfxPool[_sfxCursor % _sfxPool.length];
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

  void _playChipSfx({bool remote = false}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (remote) {
      if (now - _lastRemoteChipSoundMs < 200) return;
      _lastRemoteChipSoundMs = now;
      _playSfx('sounds/dt_chip.wav', volume: 0.40);
    } else {
      _playSfx('sounds/dt_chip.wav', volume: 0.90, clickFallback: true);
    }
  }

  void _playCardSfx() => _playSfx('sounds/dt_card.wav', volume: 0.88);
  void _playTickSfx() => _playSfx('sounds/dt_tick.wav', volume: 0.68);
  void _playCloseSfx() => _playSfx('sounds/dt_close.wav', volume: 0.78);
  void _playCoinsSfx() => _playSfx('sounds/dt_coins.wav', volume: 0.92);

  void _playWinSound() {
    if (!_soundOn) return;
    Future.microtask(() async {
      try {
        _winAudioPlayer ??= AudioPlayer();
        await _winAudioPlayer!.stop();
        await _winAudioPlayer!.setVolume(1.0);
        await _winAudioPlayer!.play(AssetSource('sounds/Five_win.mp3'));
      } catch (_) {}
    });
  }

  void _ensureFlightTicker() {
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
    final now = DateTime.now().millisecondsSinceEpoch;
    bool changed = false;
    bool popBalance = false;

    for (int i = _flyingChips.length - 1; i >= 0; i--) {
      final f = _flyingChips[i];
      if (now - f.startMs >= f.durationMs) {
        _flyingChips.removeAt(i);
        changed = true;
        if (f.addOnLand && _phase == "BETTING") {
          final bucket = _landedChips[f.key];
          if (bucket != null) {
            bucket.add(_RbLandedChip(
              value: f.value,
              dx: f.landDx,
              dy: f.landDy,
              angle: f.landAngle,
              landedAtMs: now,
            ));
            if (bucket.length > 24) bucket.removeAt(0);
          }
        }
        if (f.triggerBalancePop) popBalance = true;
      }
    }

    if (popBalance && mounted) _balancePopCtrl.forward(from: 0);

    if (_flyingChips.isEmpty) {
      bool bouncing = false;
      for (final list in _landedChips.values) {
        for (final c in list) {
          if (now - c.landedAtMs < 180) {
            bouncing = true;
            break;
          }
        }
        if (bouncing) break;
      }
      if (!bouncing) {
        _flightTicker.stop();
        _tickerActive = false;
      }
    }

    if (changed || _tickerActive) setState(() {});
  }

  Offset? _centerOf(GlobalKey key) {
    final rootCtx = _rootKey.currentContext;
    final targetCtx = key.currentContext;
    if (rootCtx == null || targetCtx == null) return null;
    final rootBox = rootCtx.findRenderObject();
    final targetBox = targetCtx.findRenderObject();
    if (rootBox is! RenderBox || targetBox is! RenderBox) return null;
    if (!rootBox.hasSize || !targetBox.hasSize) return null;
    final globalPt = targetBox.localToGlobal(targetBox.size.center(Offset.zero));
    return rootBox.globalToLocal(globalPt);
  }

  void _launchUserChip(String key, int chipVal) {
    final keyRef = _chipKeys[chipVal];
    final start = keyRef != null ? _centerOf(keyRef) : null;
    final end = _centerOf(_zoneKeys[key] ?? _rootKey);
    if (start == null || end == null) return;

    final isSide = key != 'blue' && key != 'red';
    final jx = (_rng.nextDouble() - 0.5) * (isSide ? 24.0 : 54.0);
    final jy = (_rng.nextDouble() - 0.5) * (isSide ? 12.0 : 28.0);
    final dest = Offset(end.dx + jx, end.dy + jy);
    final mid = Offset((start.dx + dest.dx) * 0.5, min(start.dy, dest.dy) - 48);

    _flightSeq += 1;
    _flyingChips.add(_RbFlyingChip(
      id: _flightSeq,
      value: chipVal,
      key: key,
      start: start,
      control: mid,
      end: dest,
      startSize: 38,
      endSize: isSide ? 15 : 21,
      startRot: 0,
      endRot: (_rng.nextBool() ? 1 : -1) * (pi * 2.0 + _rng.nextDouble()),
      startMs: DateTime.now().millisecondsSinceEpoch,
      durationMs: 320,
      addOnLand: true,
      fadeOut: false,
      isCoin: false,
      triggerBalancePop: false,
      landDx: jx * 0.55,
      landDy: jy * 0.55,
      landAngle: (_rng.nextDouble() - 0.5) * 0.9,
    ));
    _ensureFlightTicker();
    setState(() {});
  }

  void _launchRemoteChip(String key, int delta) {
    if (_phase != "BETTING" || delta <= 0) return;
    final end = _centerOf(_zoneKeys[key] ?? _rootKey);
    final rootBox = _rootKey.currentContext?.findRenderObject();
    if (end == null || rootBox is! RenderBox || !rootBox.hasSize) return;

    final w = rootBox.size.width;
    final h = rootBox.size.height;
    final count = delta >= 10000 ? 3 : (delta >= 500 ? 2 : 1);
    final chipVal = delta >= 100000
        ? 100000
        : (delta >= 10000
            ? 10000
            : (delta >= 1000 ? 1000 : (delta >= 100 ? 100 : 10)));

    for (int i = 0; i < count; i++) {
      _scheduleFx(i * 65, () {
        if (_phase != "BETTING") return;
        final fromLeft = key == 'blue' || (key != 'red' && _rng.nextBool());
        final start = Offset(fromLeft ? -24 : w + 24, h * 0.35);
        final jx = (_rng.nextDouble() - 0.5) * 38;
        final jy = (_rng.nextDouble() - 0.5) * 20;
        final dest = Offset(end.dx + jx, end.dy + jy);
        final mid = Offset((start.dx + dest.dx) * 0.5, min(start.dy, dest.dy) - 36);

        _flightSeq += 1;
        _flyingChips.add(_RbFlyingChip(
          id: _flightSeq,
          value: chipVal,
          key: key,
          start: start,
          control: mid,
          end: dest,
          startSize: 24,
          endSize: 18,
          startRot: 0,
          endRot: (_rng.nextBool() ? 1 : -1) * pi * 1.5,
          startMs: DateTime.now().millisecondsSinceEpoch,
          durationMs: 360,
          addOnLand: true,
          fadeOut: false,
          isCoin: false,
          triggerBalancePop: false,
          landDx: jx * 0.5,
          landDy: jy * 0.5,
          landAngle: (_rng.nextDouble() - 0.5) * 0.8,
        ));
        _ensureFlightTicker();
        _playChipSfx(remote: true);
        setState(() {});
      });
    }
  }

  void _runSettlementCoinSweep(int roundNum) {
    if (_settlementFxRound == "$roundNum") return;
    _settlementFxRound = "$roundNum";

    final now = DateTime.now().millisecondsSinceEpoch;
    final bankCenter = _centerOf(_rootKey);
    final bankPos = bankCenter != null
        ? Offset(bankCenter.dx, bankCenter.dy * 0.42)
        : Offset.zero;

    for (final k in kBetKeys) {
      if (_winningKeys.contains(k)) continue;
      final list = List<_RbLandedChip>.from(_landedChips[k] ?? const []);
      _landedChips[k]?.clear();
      final src = _centerOf(_zoneKeys[k] ?? _rootKey);
      if (src == null) continue;
      for (int i = 0; i < min(list.length, 6); i++) {
        final c = list[i];
        final start = Offset(src.dx + c.dx, src.dy + c.dy);
        _flightSeq += 1;
        _flyingChips.add(_RbFlyingChip(
          id: _flightSeq,
          value: c.value,
          key: k,
          start: start,
          control: Offset((start.dx + bankPos.dx) * 0.5, min(start.dy, bankPos.dy) - 24),
          end: bankPos,
          startSize: 18,
          endSize: 12,
          startRot: c.angle,
          endRot: c.angle + pi,
          startMs: now + i * 25,
          durationMs: 360,
          addOnLand: false,
          fadeOut: true,
          isCoin: false,
          triggerBalancePop: false,
        ));
      }
    }
    _ensureFlightTicker();

    _scheduleFx(380, () {
      if (_roundNumber != roundNum) return;
      final balPos = _centerOf(_balanceKey);
      if (balPos == null) return;
      final userWon = _lastSettledWin > 0 ||
          _winningKeys.any((k) => _effectiveMyBet(k) > 0);
      if (!userWon) return;

      _playCoinsSfx();
      final winKey = _winningKeys.contains(_winnerSide)
          ? _winnerSide
          : (_winningKeys.isNotEmpty ? _winningKeys.first : 'blue');
      final src = _centerOf(_zoneKeys[winKey] ?? _rootKey) ?? balPos;

      final coinsCount = _lastSettledWin >= 10000 ? 16 : 11;
      final t0 = DateTime.now().millisecondsSinceEpoch;
      for (int i = 0; i < coinsCount; i++) {
        final start = Offset(
          src.dx + (_rng.nextDouble() - 0.5) * 60,
          src.dy + (_rng.nextDouble() - 0.5) * 24,
        );
        final mid = Offset(
          (start.dx + balPos.dx) * 0.5 + (_rng.nextDouble() - 0.5) * 55,
          min(start.dy, balPos.dy) - 42,
        );
        _flightSeq += 1;
        _flyingChips.add(_RbFlyingChip(
          id: _flightSeq,
          value: _selectedChip,
          key: winKey,
          start: start,
          control: mid,
          end: balPos,
          startSize: 22,
          endSize: 16,
          startRot: 0,
          endRot: (_rng.nextBool() ? 1 : -1) * pi * 2.2,
          startMs: t0 + i * 32,
          durationMs: 460,
          addOnLand: false,
          fadeOut: false,
          isCoin: true,
          triggerBalancePop: i % 3 == 0 || i == coinsCount - 1,
        ));
      }
      _ensureFlightTicker();
      setState(() {});
    });
  }

  void _initIdentity() {
    final authUser = FirebaseAuth.instance.currentUser;
    if (widget.userUid != null &&
        widget.userUid!.isNotEmpty &&
        widget.userUid != "user_guest_id") {
      _resolvedUid = widget.userUid!;
    } else if (authUser != null) {
      _resolvedUid = authUser.uid;
    }
    _resolvedName = widget.userName.isNotEmpty ? widget.userName : "Player";

    if (_resolvedUid.isNotEmpty) {
      _userSub = FirebaseFirestore.instance
          .collection('users')
          .doc(_resolvedUid)
          .snapshots()
          .listen((snap) {
        if (!mounted || !snap.exists || snap.data() == null) return;
        final d = snap.data()!;
        final nextCoins = (d['coins'] as num?)?.toInt() ?? 0;
        setState(() {
          if (_pendingWinCredit > 0 && nextCoins > _myCoins) {
            _pendingWinCredit = 0;
            _pendingWinRound = -1;
          }
          _myCoins = nextCoins;
          final n = (d['name'] ?? '').toString().trim();
          if (n.isNotEmpty) _resolvedName = n;
        });
      });
    }
  }

  Future<void> _syncServerTimeOffset() async {
    try {
      final t0 = DateTime.now().millisecondsSinceEpoch;
      final tag = _resolvedUid.isNotEmpty
          ? _resolvedUid
          : "anon_${_rng.nextInt(999999)}";
      final probe = _globalDoc.collection('clock_probes').doc(tag);
      await probe.set({'ts': FieldValue.serverTimestamp()});
      final snap = await probe.get();
      final t1 = DateTime.now().millisecondsSinceEpoch;
      final serverTs = snap.data()?['ts'] as Timestamp?;
      if (serverTs != null && mounted) {
        _serverOffsetMs =
            (serverTs.millisecondsSinceEpoch + ((t1 - t0) ~/ 2)) - t1;
        _syncToCurrentRound();
      }
    } catch (_) {}
  }

  void _listenGlobalMeta() {
    _metaSub = _globalDoc.snapshots().listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final raw = snap.data()!['history'];
      final next = <String>[];
      if (raw is Iterable) {
        for (final h in raw) {
          next.add(h.toString());
        }
      }
      setState(() => _history = next);
    });
  }

  _RbHandEval _evaluateHand(List<_RbCard> cards) {
    final sorted = List.of(cards)..sort((a, b) => b.rank.compareTo(a.rank));
    final r0 = sorted[0].rank;
    final r1 = sorted[1].rank;
    final r2 = sorted[2].rank;
    final isFlush =
        sorted[0].suit == sorted[1].suit && sorted[1].suit == sorted[2].suit;
    final isSeq = (r0 - 1 == r1 && r1 - 1 == r2) ||
        (r0 == 14 && r1 == 3 && r2 == 2);
    final seqTop = (r0 == 14 && r1 == 3 && r2 == 2) ? 13 : r0;

    if (r0 == r1 && r1 == r2) {
      return _RbHandEval(category: 6, label: "Set", score: 6000000 + r0 * 10000);
    }
    if (isFlush && isSeq) {
      return _RbHandEval(
          category: 5, label: "Pure Seq", score: 5000000 + seqTop * 10000);
    }
    if (isSeq) {
      return _RbHandEval(
          category: 4, label: "Sequence", score: 4000000 + seqTop * 10000);
    }
    if (isFlush) {
      return _RbHandEval(
          category: 3, label: "Color", score: 3000000 + r0 * 400 + r1 * 20 + r2);
    }
    if (r0 == r1) {
      return _RbHandEval(
          category: 2, label: "Pair", score: 2000000 + r0 * 400 + r2);
    }
    if (r1 == r2) {
      return _RbHandEval(
          category: 2, label: "Pair", score: 2000000 + r1 * 400 + r0);
    }
    return _RbHandEval(
        category: 1,
        label: "High Card",
        score: 1000000 + r0 * 400 + r1 * 20 + r2);
  }

  Map<String, dynamic> _computeDeterministicOutcome(int roundNum) {
    final seedRng = Random(roundNum * 9973 + 4219);
    const suits = ['S', 'H', 'D', 'C'];
    final deck = <_RbCard>[];
    for (final s in suits) {
      for (int r = 2; r <= 14; r++) {
        deck.add(_RbCard(rank: r, suit: s));
      }
    }
    deck.shuffle(seedRng);

    final bCards = [deck[0], deck[1], deck[2]];
    final rCards = [deck[3], deck[4], deck[5]];
    final bEval = _evaluateHand(bCards);
    final rEval = _evaluateHand(rCards);
    final winner = bEval.score >= rEval.score ? 'blue' : 'red';
    final winEval = winner == 'blue' ? bEval : rEval;

    final winKeys = <String>{winner};
    if (winEval.category == 2) winKeys.add('pair');
    if (winEval.category == 3) winKeys.add('color');
    if (winEval.category == 4) winKeys.add('sequence');
    if (winEval.category == 5) winKeys.add('pure_seq');
    if (winEval.category == 6) winKeys.add('set');

    return {
      'blueCards': bCards,
      'redCards': rCards,
      'blueEval': bEval,
      'redEval': rEval,
      'winner': winner,
      'winKeys': winKeys,
    };
  }

  void _syncToCurrentRound({bool notify = true}) {
    final now = _syncedNowMs;
    final calcRound = (now ~/ kTotalCycleMs) + 1;
    final elapsed = now % kTotalCycleMs;

    String calcPhase = "BETTING";
    int remMs = kBettingMs - elapsed;
    if (elapsed >= kBettingMs && elapsed < kBettingMs + kRevealMs) {
      calcPhase = "REVEALING";
      remMs = (kBettingMs + kRevealMs) - elapsed;
    } else if (elapsed >= kBettingMs + kRevealMs) {
      calcPhase = "SETTLEMENT";
      remMs = kTotalCycleMs - elapsed;
    }

    final calcSec = (remMs / 1000).ceil().clamp(0, 15);
    final isNewRound = calcRound != _roundNumber;
    final enteringReveal = _phase != "REVEALING" && calcPhase == "REVEALING";

    if (isNewRound) {
      _revealTimer?.cancel();
      _cancelFxTimers();
      _roundNumber = calcRound;
      _hasInitialPotSnap = false;
      _lastTickSec = -1;
      _cardFlipCtrl.value = 0;
      for (final k in kBetKeys) {
        _pots[k] = 0;
        _prevPots[k] = 0;
        _localPotSent[k] = 0;
        _myBets[k] = 0;
        _pendingBets[k] = 0;
        _landedChips[k]?.clear();
      }
      _flyingChips.clear();
      _blueCards = [];
      _redCards = [];
      _blueEval = null;
      _redEval = null;
      _winnerSide = "";
      _winningKeys = {};
      _revealedSideCount = 0;
      _topWinners = [];
      _lastSettledWin = 0;
      if (_pendingWinRound != calcRound) {
        _pendingWinCredit = 0;
        _pendingWinRound = -1;
      }

      _subscribeRoundDoc(calcRound);
      _subscribeMyBetDoc(calcRound);
    }

    if (notify &&
        calcPhase == "BETTING" &&
        calcSec <= 3 &&
        calcSec >= 1 &&
        calcSec != _lastTickSec) {
      _lastTickSec = calcSec;
      _playTickSfx();
    }

    if (notify &&
        mounted &&
        (isNewRound || calcPhase != _phase || calcSec != _remainingSec)) {
      setState(() {
        _phase = calcPhase;
        _remainingSec = calcSec;
      });
    } else {
      _phase = calcPhase;
      _remainingSec = calcSec;
    }

    if (enteringReveal ||
        ((calcPhase == "REVEALING" || calcPhase == "SETTLEMENT") &&
            _blueCards.isEmpty)) {
      if (notify && enteringReveal && _closedSoundRound != "$calcRound") {
        _closedSoundRound = "$calcRound";
        _playCloseSfx();
      }
      final out = _computeDeterministicOutcome(calcRound);
      setState(() {
        _blueCards = out['blueCards'] as List<_RbCard>;
        _redCards = out['redCards'] as List<_RbCard>;
        _blueEval = out['blueEval'] as _RbHandEval;
        _redEval = out['redEval'] as _RbHandEval;
        _winnerSide = out['winner'] as String;
        _winningKeys = out['winKeys'] as Set<String>;
      });
      _triggerSequentialReveal(calcRound, out['winner'] as String,
          out['winKeys'] as Set<String>);
      _persistHistory(calcRound, out['winner'] as String);
    }

    if (notify && calcPhase == "SETTLEMENT" && _winnerSide.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _roundNumber == calcRound && _phase == "SETTLEMENT") {
          _runSettlementCoinSweep(calcRound);
        }
      });
    }
  }

  void _triggerSequentialReveal(
      int roundNum, String winner, Set<String> winKeys) {
    _revealTimer?.cancel();
    setState(() => _revealedSideCount = 1);
    _cardFlipCtrl.forward(from: 0);
    if (_cardSoundRound != "$roundNum") {
      _cardSoundRound = "$roundNum";
      _playCardSfx();
    }
    _revealTimer = Timer(const Duration(milliseconds: 520), () {
      if (!mounted || _roundNumber != roundNum) return;
      _playCardSfx();
      setState(() {
        _revealedSideCount = 2;
        _tickerText = "Congratulations to ${winner.toUpperCase()} winners!";
      });
      if (_lastSettledRound != roundNum) {
        _lastSettledRound = roundNum;
        _settleFromFirestore(roundNum, winKeys);
      }
    });
  }

  void _subscribeRoundDoc(int roundNum) {
    _roundSub?.cancel();
    _roundSub = _roundDoc(roundNum).snapshots().listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final d = snap.data()!;
      final firstSnap = !_hasInitialPotSnap;

      for (final k in kBetKeys) {
        final nextVal = (d['pot_$k'] as num?)?.toInt() ?? 0;
        final diff = nextVal - (_prevPots[k] ?? 0);
        _pots[k] = nextVal;
        _prevPots[k] = nextVal;

        if (!firstSnap && _phase == "BETTING" && diff > 0) {
          final sent = _localPotSent[k] ?? 0;
          final ext = diff - sent;
          _localPotSent[k] = max(0, sent - diff);
          if (ext > 0) _launchRemoteChip(k, ext);
        }
      }
      _hasInitialPotSnap = true;

      final nextWinners = <Map<String, dynamic>>[];
      if (d['topWinners'] is Iterable) {
        for (final w in (d['topWinners'] as Iterable)) {
          if (w is Map) nextWinners.add(Map<String, dynamic>.from(w));
        }
        nextWinners.sort((a, b) => ((b['win'] as num?)?.toInt() ?? 0)
            .compareTo((a['win'] as num?)?.toInt() ?? 0));
      }
      setState(() {
        if (nextWinners.isNotEmpty) _topWinners = nextWinners;
      });
    });
  }

  void _subscribeMyBetDoc(int roundNum) {
    _myBetSub?.cancel();
    if (_resolvedUid.isEmpty) return;
    _myBetSub = _roundDoc(roundNum)
        .collection('bets')
        .doc(_resolvedUid)
        .snapshots()
        .listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final d = snap.data()!;
      setState(() {
        for (final k in kBetKeys) {
          _myBets[k] = (d[k] as num?)?.toInt() ?? 0;
        }
      });
    });
  }

  Future<void> _persistHistory(int roundNum, String winner) async {
    try {
      final metaSnap = await _globalDoc.get();
      final last = (metaSnap.data()?['lastResolvedRound'] as num?)?.toInt() ?? 0;
      if (roundNum <= last) return;
      final hist = <String>[];
      final raw = metaSnap.data()?['history'];
      if (raw is Iterable) {
        for (final e in raw) {
          hist.add(e.toString());
        }
      }
      hist.insert(0, winner == 'blue' ? 'B' : 'R');
      if (hist.length > 16) hist.removeRange(16, hist.length);
      await _globalDoc.set({
        'lastResolvedRound': roundNum,
        'history': hist,
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  double _multiplierForKey(String key) {
    if (key == 'blue' || key == 'red') return 1.95;
    if (key == 'pair') return 3.5;
    if (key == 'color') return 10.0;
    if (key == 'sequence') return 15.0;
    if (key == 'pure_seq') return 100.0;
    if (key == 'set') return 100.0;
    return 0.0;
  }

  Future<void> _settleFromFirestore(int roundNum, Set<String> winKeys) async {
    if (_isSettling || _resolvedUid.isEmpty) return;
    _isSettling = true;
    try {
      await _betQueue;
      final rRef = _roundDoc(roundNum);
      final bRef = rRef.collection('bets').doc(_resolvedUid);
      final uRef =
          FirebaseFirestore.instance.collection('users').doc(_resolvedUid);

      int credited = 0;
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final bSnap = await tx.get(bRef);
        if (!bSnap.exists || bSnap.data() == null) return;
        final bData = bSnap.data()!;
        if (bData['paid'] == true) {
          credited = (bData['wonAmount'] as num?)?.toInt() ?? 0;
          return;
        }
        int totalWin = 0;
        for (final k in winKeys) {
          final amt = (bData[k] as num?)?.toInt() ?? 0;
          if (amt > 0) totalWin += (amt * _multiplierForKey(k)).round();
        }
        tx.set(
            bRef,
            {
              'paid': true,
              'wonAmount': totalWin,
              'settledAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true));
        if (totalWin > 0) {
          tx.set(uRef, {'coins': FieldValue.increment(totalWin)},
              SetOptions(merge: true));
          credited = totalWin;
        }
      });

      if (credited > 0) {
        rRef.set({
          'topWinners': FieldValue.arrayUnion([
            {'uid': _resolvedUid, 'name': _resolvedName, 'win': credited}
          ]),
        }, SetOptions(merge: true)).catchError((_) {});
        if (mounted) {
          setState(() {
            _lastSettledWin = credited;
            _pendingWinCredit = credited;
            _pendingWinRound = roundNum;
          });
          _playWinSound();
        }
      }
    } catch (_) {
    } finally {
      _isSettling = false;
    }
  }

  void _triggerTapFlash(String key) {
    _flashTimer?.cancel();
    setState(() => _tapFlashKey = key);
    _flashTimer = Timer(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _tapFlashKey = null);
    });
  }

  void _placeBet(String key) {
    if (_phase != "BETTING" || _remainingSec <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text("Betting closed for this round."),
            duration: Duration(seconds: 1)),
      );
      return;
    }
    if (_resolvedUid.isEmpty) return;
    final betVal = _selectedChip;
    if (_effectiveCoins < betVal) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text("Insufficient coins balance!"),
            duration: Duration(seconds: 1)),
      );
      return;
    }

    final targetRound = _roundNumber;
    HapticFeedback.lightImpact();
    _playChipSfx(remote: false);
    _triggerTapFlash(key);
    _launchUserChip(key, betVal);

    setState(() {
      _pendingCoinsSpend += betVal;
      _pendingBets[key] = (_pendingBets[key] ?? 0) + betVal;
      _localPotSent[key] = (_localPotSent[key] ?? 0) + betVal;
    });

    _betQueue = _betQueue.then((_) async {
      try {
        final db = FirebaseFirestore.instance;
        final uRef = db.collection('users').doc(_resolvedUid);
        final rRef = _roundDoc(targetRound);
        final bRef = rRef.collection('bets').doc(_resolvedUid);

        await db.runTransaction((tx) async {
          final uSnap = await tx.get(uRef);
          final live = (uSnap.data()?['coins'] as num?)?.toInt() ?? 0;
          if (live < betVal) throw Exception("Insufficient coins!");
          tx.set(uRef, {'coins': live - betVal}, SetOptions(merge: true));
          tx.set(
            bRef,
            {
              'uid': _resolvedUid,
              'paid': false,
              key: FieldValue.increment(betVal),
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        });

        rRef.set({'pot_$key': FieldValue.increment(betVal)},
            SetOptions(merge: true)).catchError((_) {});

        if (mounted) {
          setState(() {
            _pendingCoinsSpend = max(0, _pendingCoinsSpend - betVal);
            if (targetRound == _roundNumber) {
              _pendingBets[key] = max(0, (_pendingBets[key] ?? 0) - betVal);
            }
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _pendingCoinsSpend = max(0, _pendingCoinsSpend - betVal);
            if (targetRound == _roundNumber) {
              _pendingBets[key] = max(0, (_pendingBets[key] ?? 0) - betVal);
              _localPotSent[key] = max(0, (_localPotSent[key] ?? 0) - betVal);
            }
          });
        }
      }
    });
  }

  String _fmtShort(int n) {
    if (n >= 1000000) return "${(n / 1000000).toStringAsFixed(1)}M";
    if (n >= 1000) {
      if (n % 1000 == 0) return "${n ~/ 1000}K";
      return "${(n / 1000).toStringAsFixed(1)}K";
    }
    return "$n";
  }

  String _rankStr(int r) =>
      r == 14 ? "A" : (r == 13 ? "K" : (r == 12 ? "Q" : (r == 11 ? "J" : "$r")));

  String _suitStr(String s) =>
      s == 'H' ? "♥" : (s == 'D' ? "♦" : (s == 'C' ? "♣" : "♠"));

  List<Color> _chipPalette(int val) {
    if (val >= 100000) {
      return const [Color(0xFF60A5FA), Color(0xFF1D4ED8), Color(0xFF1E3A8A)];
    }
    if (val >= 10000) {
      return const [Color(0xFFC084FC), Color(0xFF7C3AED), Color(0xFF4C1D95)];
    }
    if (val >= 1000) {
      return const [Color(0xFFF472B6), Color(0xFFDB2777), Color(0xFF831843)];
    }
    if (val >= 100) {
      return const [Color(0xFFA855F7), Color(0xFF7E22CE), Color(0xFF3B0764)];
    }
    return const [Color(0xFFFBBF24), Color(0xFFD97706), Color(0xFF78350F)];
  }

  Widget _build3dChip(int value,
      {double size = 46, bool selected = false, bool mini = false}) {
    final pal = _chipPalette(value);
    return Container(
      width: size,
      height: size,
      decoration: selected && !mini
          ? BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: kGold.withOpacity(0.85),
                  blurRadius: 11,
                  spreadRadius: 1,
                ),
              ],
            )
          : null,
      child: CustomPaint(
        painter: _RbChipPainter(palette: pal, selected: selected, mini: mini),
        child: Center(
          child: mini
              ? const SizedBox.shrink()
              : Text(
                  _fmtShort(value),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: size * 0.24,
                    fontWeight: FontWeight.w900,
                    shadows: const [Shadow(color: Colors.black, blurRadius: 2.5)],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _build3dGoldCoin({double size = 18}) {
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
            Color(0xFF78350F),
          ],
        ),
        border: Border.all(color: kGoldLight, width: size * 0.08),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 3, offset: Offset(0, 1)),
        ],
      ),
      child: Center(
        child: Text(
          "\$",
          style: TextStyle(
            color: const Color(0xFF78350F),
            fontSize: (size * 0.50).clamp(7.0, 13.0).toDouble(),
            fontWeight: FontWeight.w900,
            height: 1.0,
          ),
        ),
      ),
    );
  }

  Widget _buildHandArea(
      List<_RbCard> cards, _RbHandEval? eval, bool revealed, bool isBlue) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 68,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(3, (i) {
                  if (!revealed || cards.length < 3) {
                    return Container(
                      width: 34,
                      height: 52,
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: isBlue
                              ? const [Color(0xFF1D4ED8), Color(0xFF0F172A)]
                              : const [Color(0xFF991B1B), Color(0xFF2A0A0A)],
                        ),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: kGoldLight, width: 1.1),
                        boxShadow: const [
                          BoxShadow(color: Colors.black54, blurRadius: 4, offset: Offset(0, 2)),
                        ],
                      ),
                      child: const Center(
                        child: Icon(Icons.auto_awesome,
                            color: kGoldLight, size: 14),
                      ),
                    );
                  }
                  final card = cards[i];
                  final isRed = card.suit == 'H' || card.suit == 'D';
                  final ink =
                      isRed ? const Color(0xFFDC2626) : const Color(0xFF111827);
                  return Container(
                    width: 36,
                    height: 54,
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBF2),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                          color: isBlue
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFFF87171),
                          width: 1.4),
                      boxShadow: const [
                        BoxShadow(color: Colors.black54, blurRadius: 5, offset: Offset(0, 2)),
                      ],
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(_rankStr(card.rank),
                            style: TextStyle(
                                color: ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                height: 1.0)),
                        Text(_suitStr(card.suit),
                            style: TextStyle(
                                color: ink, fontSize: 12, height: 1.0)),
                      ],
                    ),
                  );
                }),
              ),
              if (revealed && eval != null)
                Positioned(
                  bottom: 0,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF111827).withOpacity(0.92),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: kGoldLight, width: 1),
                    ),
                    child: Text(
                      eval.label,
                      style: const TextStyle(
                          color: kGoldLight,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMainBetBox(String key, String label, Color tint) {
    final isWin = (_phase == "REVEALING" || _phase == "SETTLEMENT") &&
        _winningKeys.contains(key);
    final isFlash = _tapFlashKey == key;
    final chips = _landedChips[key] ?? [];
    final now = DateTime.now().millisecondsSinceEpoch;

    return Expanded(
      key: _zoneKeys[key],
      child: GestureDetector(
        onTap: () => _placeBet(key),
        child: AnimatedBuilder(
          animation: _glowCtrl,
          builder: (ctx, child) => Container(
            height: 98,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  tint.withOpacity(isWin ? 0.90 : 0.62),
                  Color.lerp(tint, Colors.black, 0.45)!.withOpacity(0.84),
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: (isWin || isFlash)
                    ? kGoldLight
                    : kGold.withOpacity(0.55),
                width: (isWin || isFlash) ? 2.5 : 1.1,
              ),
              boxShadow: [
                const BoxShadow(
                    color: Colors.black54, blurRadius: 6, offset: Offset(0, 3)),
                if (isWin || isFlash)
                  BoxShadow(
                    color: kGold.withOpacity(0.45 + _glowCtrl.value * 0.35),
                    blurRadius: 12,
                  ),
              ],
            ),
            child: child,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              ...chips.map((c) {
                final age = now - c.landedAtMs;
                final bounce = age >= 0 && age < 170
                    ? 1.0 + sin((age / 170.0) * pi) * 0.22
                    : 1.0;
                return Transform.translate(
                  offset: Offset(c.dx, c.dy + 6),
                  child: Transform.scale(
                    scale: bounce,
                    child: Transform.rotate(
                      angle: c.angle,
                      child: _build3dChip(c.value, size: 19, mini: true),
                    ),
                  ),
                );
              }),
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 2.5),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.42),
                      borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(10)),
                    ),
                    child: Text(
                      "${_fmtShort(_effectiveMyBet(key))}/${_fmtShort(_effectivePot(key))}",
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17.5,
                      fontWeight: FontWeight.w900,
                      shadows: [Shadow(color: Colors.black87, blurRadius: 5)],
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: Text(
                      "1.95X",
                      style: TextStyle(
                        color: kGoldLight,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSideBetBox(String key, String label, String mult) {
    final isWin = (_phase == "REVEALING" || _phase == "SETTLEMENT") &&
        _winningKeys.contains(key);
    final isFlash = _tapFlashKey == key;
    final chips = _landedChips[key] ?? [];
    return Expanded(
      key: _zoneKeys[key],
      child: GestureDetector(
        onTap: () => _placeBet(key),
        child: Container(
          height: 68,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isWin
                  ? const [Color(0xFF2563EB), Color(0xFF1E3A8A)]
                  : [
                      const Color(0xFF1E3A8A).withOpacity(0.84),
                      const Color(0xFF0F172A).withOpacity(0.92),
                    ],
            ),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: (isWin || isFlash)
                  ? kGoldLight
                  : kGold.withOpacity(0.45),
              width: (isWin || isFlash) ? 2.0 : 1.0,
            ),
            boxShadow: const [
              BoxShadow(color: Colors.black45, blurRadius: 4, offset: Offset(0, 2)),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              ...chips.take(8).map((c) => Transform.translate(
                    offset: Offset(c.dx * 0.35, c.dy * 0.35),
                    child: Transform.rotate(
                      angle: c.angle,
                      child: _build3dChip(c.value, size: 15, mini: true),
                    ),
                  )),
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 1.5),
                    color: Colors.black45,
                    child: Text(
                      "${_fmtShort(_effectiveMyBet(key))}/${_fmtShort(_effectivePot(key))}",
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 8.5,
                          fontWeight: FontWeight.bold),
                    ),
                  ),
                  Text(
                    label,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      mult,
                      style: const TextStyle(
                          color: kGoldLight,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSettlementOverlay() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.82),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kGold.withOpacity(0.75), width: 1.5),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(_lastSettledWin > 0 ? "🥳" : "😢",
                  style: const TextStyle(fontSize: 42)),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Your Prize : $_lastSettledWin",
                    style: TextStyle(
                      color: _lastSettledWin > 0 ? kGoldLight : Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    "Your Bet : $_totalMyBet",
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 4),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFF59E0B), Color(0xFFB45309)],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kGoldLight),
            ),
            child: const Text(
              "Top Winner",
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(height: 10),
          if (_topWinners.isNotEmpty)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: _topWinners.take(3).map((w) {
                return Column(
                  children: [
                    const Text("👑", style: TextStyle(fontSize: 18)),
                    const CircleAvatar(
                      radius: 20,
                      backgroundColor: kGold,
                      child: CircleAvatar(
                        radius: 18,
                        backgroundColor: Color(0xFF1E293B),
                        child: Icon(Icons.person, color: Colors.white, size: 18),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      (w['name'] ?? 'Player').toString(),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold),
                    ),
                    Text(
                      "${(w['win'] as num?)?.toInt() ?? 0}",
                      style: const TextStyle(
                          color: kGoldLight,
                          fontSize: 11,
                          fontWeight: FontWeight.w900),
                    ),
                  ],
                );
              }).toList(),
            )
          else
            const Text("Next round starting soon...",
                style: TextStyle(color: Colors.white60, fontSize: 12)),
        ],
      ),
    );
  }

  List<Widget> _buildFlyingChipsOverlay() {
    if (_flyingChips.isEmpty) return const <Widget>[];
    final now = DateTime.now().millisecondsSinceEpoch;
    final out = <Widget>[];

    for (final f in _flyingChips) {
      final elapsed = now - f.startMs;
      if (elapsed < 0) continue;
      final rawT = (elapsed / f.durationMs).clamp(0.0, 1.0).toDouble();
      final t = Curves.easeOutCubic.transform(rawT);
      final inv = 1.0 - t;
      final x =
          inv * inv * f.start.dx + 2 * inv * t * f.control.dx + t * t * f.end.dx;
      final y =
          inv * inv * f.start.dy + 2 * inv * t * f.control.dy + t * t * f.end.dy;
      final size = f.startSize + (f.endSize - f.startSize) * t;
      final rot = f.startRot + (f.endRot - f.startRot) * t;
      final opacity = f.fadeOut ? (1.0 - max(0.0, (rawT - 0.5) / 0.5)) : 1.0;

      out.add(
        Positioned(
          left: x - size * 0.5,
          top: y - size * 0.5,
          child: IgnorePointer(
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0).toDouble(),
              child: Transform.rotate(
                angle: rot,
                child: f.isCoin
                    ? _build3dGoldCoin(size: size)
                    : _build3dChip(f.value,
                        size: size, selected: true, mini: size < 26),
              ),
            ),
          ),
        ),
      );
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.of(context).size.width;
    final arenaW = screenW;
    final arenaH = min(285.0, arenaW / kBgAspectRatio);

    final blueRevealed =
        (_phase == "REVEALING" || _phase == "SETTLEMENT") &&
            _revealedSideCount >= 1;
    final redRevealed =
        (_phase == "REVEALING" || _phase == "SETTLEMENT") &&
            _revealedSideCount >= 2;

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF172554), kBgDark],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          border: Border(top: BorderSide(color: kGold, width: 1.5)),
        ),
        child: SafeArea(
          top: false,
          child: Stack(
            key: _rootKey,
            clipBehavior: Clip.none,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.help_outline,
                              color: Colors.white70, size: 22),
                          onPressed: () {},
                        ),
                        const Spacer(),
                        const Text(
                          "Royal Battle",
                          style: TextStyle(
                            color: kGoldLight,
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: Icon(
                            _soundOn
                                ? Icons.volume_up_rounded
                                : Icons.volume_off_rounded,
                            color: kGoldLight,
                            size: 21,
                          ),
                          onPressed: () => setState(() => _soundOn = !_soundOn),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded,
                              color: Colors.white, size: 22),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: arenaW,
                    height: arenaH,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.asset(
                          kBgAsset,
                          fit: BoxFit.fill,
                          errorBuilder: (_, __, ___) => Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                colors: [Color(0xFF1E3A8A), Color(0xFF991B1B)],
                              ),
                            ),
                          ),
                        ),
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withOpacity(0.14),
                                Colors.black.withOpacity(0.45),
                              ],
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(left: 4),
                                child: Text("🤴", style: TextStyle(fontSize: 38)),
                              ),
                              Expanded(
                                child: _buildHandArea(
                                    _blueCards, _blueEval, blueRevealed, true),
                              ),
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Text(
                                    "VS",
                                    style: TextStyle(
                                      color: kGoldLight,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.black87,
                                      border: Border.all(
                                          color: kGoldLight, width: 2.0),
                                    ),
                                    child: Center(
                                      child: Text(
                                        "${_remainingSec}s",
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Expanded(
                                child: _buildHandArea(
                                    _redCards, _redEval, redRevealed, false),
                              ),
                              const Padding(
                                padding: EdgeInsets.only(right: 4),
                                child: Text("👸", style: TextStyle(fontSize: 38)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    color: Colors.black54,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    child: Text(
                      _tickerText,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: kGoldLight,
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    height: 26,
                    margin: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: Colors.black45,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: kGold.withOpacity(0.35)),
                    ),
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: _history.length,
                      itemBuilder: (ctx, i) {
                        final isBlue = _history[i] == 'B';
                        return Container(
                          width: 18,
                          height: 18,
                          margin: const EdgeInsets.only(right: 5),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isBlue ? kBlueBox : kRedBox,
                            border: Border.all(
                                color: i == 0 ? kGoldLight : Colors.white54,
                                width: 1.0),
                          ),
                          child: Center(
                            child: Text(
                              _history[i],
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w900),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Stack(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                _buildMainBetBox('blue', 'BLUE', kBlueBox),
                                _buildMainBetBox('red', 'RED', kRedBox),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                _buildSideBetBox('pair', 'PAIR', '3.5X'),
                                _buildSideBetBox('color', 'COLOR', '10X'),
                                _buildSideBetBox('sequence', 'SEQUENCE', '15X'),
                                _buildSideBetBox('pure_seq', 'PURE SEQ', '100X'),
                                _buildSideBetBox('set', 'SET', '100X'),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (_phase == "SETTLEMENT")
                        Positioned.fill(child: _buildSettlementOverlay()),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            AnimatedBuilder(
                              animation: _balancePopCtrl,
                              builder: (context, child) {
                                final s =
                                    1.0 + sin(_balancePopCtrl.value * pi) * 0.16;
                                return Transform.scale(scale: s, child: child);
                              },
                              child: Container(
                                key: _balanceKey,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.black54,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                      color: kGold.withOpacity(0.65)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _build3dGoldCoin(size: 18),
                                    const SizedBox(width: 5),
                                    Text(
                                      "$_effectiveCoins",
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: _chips.map((val) {
                            final sel = _selectedChip == val;
                            return GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                _playChipSfx(remote: false);
                                setState(() => _selectedChip = val);
                              },
                              child: AnimatedContainer(
                                key: _chipKeys[val],
                                duration: const Duration(milliseconds: 130),
                                transform: Matrix4.translationValues(
                                    0, sel ? -5.0 : 0.0, 0),
                                child: _build3dChip(val, size: 46, selected: sel),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              ..._buildFlyingChipsOverlay(),
            ],
          ),
        ),
      ),
    );
  }
}

class _RbChipPainter extends CustomPainter {
  final List<Color> palette; // [light, main, dark]
  final bool selected;
  final bool mini;

  const _RbChipPainter({
    required this.palette,
    required this.selected,
    required this.mini,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;

    canvas.drawCircle(
      Offset(c.dx, c.dy + (mini ? 1.2 : 2.2)),
      r * 0.96,
      Paint()..color = Colors.black.withOpacity(0.5),
    );
    canvas.drawCircle(c, r * 0.94, Paint()..color = palette[1]);

    final stripePaint = Paint()
      ..color = Colors.white.withOpacity(0.95)
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.22;
    final rect = Rect.fromCircle(center: c, radius: r * 0.83);
    for (int i = 0; i < 8; i++) {
      canvas.drawArc(rect, i * (pi / 4) - (pi / 16), pi / 8, false, stripePaint);
    }

    canvas.drawCircle(
      c,
      r * 0.71,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.35),
          colors: [palette[0], palette[1], palette[2]],
        ).createShader(Rect.fromCircle(center: c, radius: r * 0.71)),
    );
    canvas.drawCircle(
      c,
      r * 0.94,
      Paint()
        ..color = selected ? const Color(0xFFFFD700) : Colors.white60
        ..style = PaintingStyle.stroke
        ..strokeWidth = selected ? 2.0 : 0.9,
    );
  }

  @override
  bool shouldRepaint(covariant _RbChipPainter old) =>
      old.selected != selected ||
      old.mini != mini ||
      old.palette[1] != palette[1];
}
