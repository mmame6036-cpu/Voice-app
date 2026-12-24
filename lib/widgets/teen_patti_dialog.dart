import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:audioplayers/audioplayers.dart';

class _TpCard {
  final int rank; // 2..14 (14 = A)
  final String suit; // 'S', 'H', 'D', 'C'

  const _TpCard({required this.rank, required this.suit});
}

class _TpHandEval {
  final int category; // 6=Trail, 5=PureSeq, 4=Seq, 3=Color, 2=Pair, 1=HighCard
  final String label;
  final int score;

  const _TpHandEval({
    required this.category,
    required this.label,
    required this.score,
  });
}

class _SpotCoin {
  final int value;
  final double dx;
  final double dy;
  final double angle;
  final int landedAtMs;

  const _SpotCoin({
    required this.value,
    required this.dx,
    required this.dy,
    required this.angle,
    required this.landedAtMs,
  });
}

class _TpFlyingItem {
  final int id;
  final int value;
  final int spotIndex;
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

  const _TpFlyingItem({
    required this.id,
    required this.value,
    required this.spotIndex,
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

class TeenPattiSheet {
  static Future show(
    BuildContext context, {
    int currentCoins = 0,
    Function(int)? onCoinsUpdated,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: double.infinity),
      builder: (_) {
        return TeenPattiDialog(
          currentCoins: currentCoins,
          onCoinsUpdated: onCoinsUpdated ?? (_) {},
        );
      },
    );
  }
}

class TeenPattiDialog extends StatefulWidget {
  final int currentCoins;
  final Function(int) onCoinsUpdated;

  const TeenPattiDialog({
    super.key,
    required this.currentCoins,
    required this.onCoinsUpdated,
  });

  @override
  State createState() => _TeenPattiDialogState();
}

class _TeenPattiDialogState extends State<TeenPattiDialog>
    with TickerProviderStateMixin {
  final User? _user = FirebaseAuth.instance.currentUser;
  final Random _rng = Random();

  static const String kBgAsset = 'assets/emojis/teen_patti_bg.jpg';
  static const String _gameDocPath = 'games/teen_patti_live';

  static const Color kGold = Color(0xFFFFD700);
  static const Color kGoldLight = Color(0xFFFEF08A);

  static const List<int> _coinValues = [10, 100, 500, 1000];
  static const List<String> _spotTitles = ["Kebab", "Coffee", "Cake"];
  static const List<String> _spotEmojis = ["🍢", "☕", "🍰"];
  static const List<int> _spotMultipliers = [3, 3, 3];

  // Global synchronized clock cycle (23 seconds total per round):
  // 0..3s = ABOUT_TO_START | 3..18s = GUESSING (15s) | 18..23s = REVEAL (5s)
  static const int kAboutToStartMs = 3000;
  static const int kGuessingMs = 15000;
  static const int kRevealMs = 5000;
  static const int kTotalCycleMs = kAboutToStartMs + kGuessingMs + kRevealMs;

  final GlobalKey _rootKey = GlobalKey();
  final GlobalKey _balanceKey = GlobalKey();
  late final List<GlobalKey> _spotKeys = List.generate(3, (_) => GlobalKey());
  late final List<GlobalKey> _chipKeys = List.generate(4, (_) => GlobalKey());

  int _selectedCoinIndex = 0;
  late int _coins;
  int _serverOffsetMs = 0;
  int _roundNo = 1;

  String _phase = "GUESSING";
  int _secondsLeft = 15;
  int _revealedColumns = 0;
  bool _soundOn = true;
  int _settledRoundNo = -1;
  bool _isSettlingRound = false;
  int _lastTickSec = -1;
  int _lastRemoteChipSoundMs = 0;
  String _closedSoundRound = "";
  String _settlementFxRound = "";
  int? _tapFlashSpot;
  Timer? _flashTimer;

  // Real Firestore pots & player bets ONLY
  final List<int> _pots = [0, 0, 0];
  final List<int> _prevPots = [0, 0, 0];
  final List<int> _localPotSent = [0, 0, 0];
  bool _hasInitialPotSnap = false;

  final List<int> _myBets = [0, 0, 0];
  final List<int> _pendingBets = [0, 0, 0];
  final List<int> _lastBets = [0, 0, 0];
  int _pendingCoinsSpend = 0;
  int _pendingWinCredit = 0;
  int _pendingWinRound = -1;

  final List<List<_SpotCoin>> _spotCoins = [[], [], []];
  final List<_TpFlyingItem> _flyingItems = [];
  int _flySeq = 0;
  final List<Timer> _fxTimers = [];
  late final Ticker _flightTicker;
  bool _tickerActive = false;

  List<List<_TpCard>> _spotHands = [[], [], []];
  List<_TpHandEval?> _spotEvals = [null, null, null];
  int _winnerSpot = -1;
  int _lastWinAmount = 0;

  List<int> _recentWinners = [];
  List<Map<String, dynamic>> _leaderboard = [];

  Timer? _clockTimer;
  Timer? _revealStepTimer;
  StreamSubscription<DocumentSnapshot>? _userSub;
  StreamSubscription<DocumentSnapshot>? _roundSub;
  StreamSubscription<DocumentSnapshot>? _metaSub;
  StreamSubscription<DocumentSnapshot>? _myBetSub;

  final List<AudioPlayer> _sfxPool = [];
  int _sfxCursor = 0;
  AudioPlayer? _winAudioPlayer;

  late final AnimationController _winGlowCtrl;
  late final AnimationController _balancePopCtrl;
  Future<void> _betQueue = Future.value();

  int get _syncedNowMs =>
      DateTime.now().millisecondsSinceEpoch + _serverOffsetMs;

  int get _effectiveCoins => max(0, _coins - _pendingCoinsSpend + _pendingWinCredit);
  int _effectiveMyBet(int i) => _myBets[i] + _pendingBets[i];
  int _effectivePot(int i) => _pots[i] + _pendingBets[i];

  DocumentReference<Map<String, dynamic>> get _metaDocRef =>
      FirebaseFirestore.instance.doc(_gameDocPath);

  DocumentReference<Map<String, dynamic>> _roundDocRef(int roundNo) =>
      _metaDocRef.collection('rounds').doc('round_$roundNo');

  @override
  void initState() {
    super.initState();
    _coins = widget.currentCoins;
    _winGlowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    )..repeat(reverse: true);
    _balancePopCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    _flightTicker = createTicker(_onFlightTick);

    _listenToUserCoins();
    _listenToGlobalMeta();
    _syncServerTimeOffset();
    _syncToGlobalRound();
    _startMasterClock();
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _revealStepTimer?.cancel();
    _flashTimer?.cancel();
    _cancelFxTimers();
    _userSub?.cancel();
    _roundSub?.cancel();
    _metaSub?.cancel();
    _myBetSub?.cancel();
    _flightTicker.dispose();
    _winAudioPlayer?.dispose();
    for (final p in _sfxPool) {
      p.dispose();
    }
    _sfxPool.clear();
    _winGlowCtrl.dispose();
    _balancePopCtrl.dispose();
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

  // ----- 4-CHANNEL AUDIO POOL (ZERO LAG) -----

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

  // ----- 3D BEZIER CHIP & COIN FLIGHT ENGINE -----

  void _ensureFlightTicker() {
    if (!mounted) return;
    if (!_tickerActive && _flyingItems.isNotEmpty) {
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

    for (int i = _flyingItems.length - 1; i >= 0; i--) {
      final f = _flyingItems[i];
      if (now - f.startMs >= f.durationMs) {
        _flyingItems.removeAt(i);
        changed = true;
        if (f.addOnLand && _phase == "GUESSING") {
          final list = _spotCoins[f.spotIndex];
          list.add(_SpotCoin(
            value: f.value,
            dx: f.landDx,
            dy: f.landDy,
            angle: f.landAngle,
            landedAtMs: now,
          ));
          if (list.length > 24) list.removeAt(0);
        }
        if (f.triggerBalancePop) popBalance = true;
      }
    }

    if (popBalance && mounted) _balancePopCtrl.forward(from: 0);

    if (_flyingItems.isEmpty) {
      bool bouncing = false;
      for (final list in _spotCoins) {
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

  void _launchUserChip(int spotIndex, int chipVal) {
    final start = _centerOf(_chipKeys[_selectedCoinIndex]);
    final end = _centerOf(_spotKeys[spotIndex]);
    if (start == null || end == null) return;

    final jx = (_rng.nextDouble() - 0.5) * 44.0;
    final jy = (_rng.nextDouble() - 0.5) * 18.0;
    final dest = Offset(end.dx + jx, end.dy + 34 + jy);
    final mid = Offset((start.dx + dest.dx) * 0.5, min(start.dy, dest.dy) - 46);

    _flySeq += 1;
    _flyingItems.add(_TpFlyingItem(
      id: _flySeq,
      value: chipVal,
      spotIndex: spotIndex,
      start: start,
      control: mid,
      end: dest,
      startSize: 38,
      endSize: 19,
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
      landAngle: (_rng.nextDouble() - 0.5) * 0.85,
    ));
    _ensureFlightTicker();
    setState(() {});
  }

  void _launchRemoteChip(int spotIndex, int delta) {
    if (_phase != "GUESSING" || delta <= 0) return;
    final end = _centerOf(_spotKeys[spotIndex]);
    final rootBox = _rootKey.currentContext?.findRenderObject();
    if (end == null || rootBox is! RenderBox || !rootBox.hasSize) return;

    final w = rootBox.size.width;
    final h = rootBox.size.height;
    final chipVal = delta >= 1000 ? 1000 : (delta >= 500 ? 500 : (delta >= 100 ? 100 : 10));
    final fromLeft = spotIndex == 0 || (spotIndex == 1 && _rng.nextBool());
    final start = Offset(fromLeft ? -22 : w + 22, h * 0.45);
    final jx = (_rng.nextDouble() - 0.5) * 34;
    final jy = (_rng.nextDouble() - 0.5) * 14;
    final dest = Offset(end.dx + jx, end.dy + 34 + jy);
    final mid = Offset((start.dx + dest.dx) * 0.5, min(start.dy, dest.dy) - 34);

    _flySeq += 1;
    _flyingItems.add(_TpFlyingItem(
      id: _flySeq,
      value: chipVal,
      spotIndex: spotIndex,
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
  }

  void _runSettlementCoinCascade(int roundNo, int winnerSpot) {
    if (_settlementFxRound == "$roundNo") return;
    _settlementFxRound = "$roundNo";

    final now = DateTime.now().millisecondsSinceEpoch;
    final bankCenter = _centerOf(_rootKey);
    final bankPos = bankCenter != null
        ? Offset(bankCenter.dx, bankCenter.dy * 0.30)
        : Offset.zero;

    for (int s = 0; s < 3; s++) {
      if (s == winnerSpot) continue;
      final list = List<_SpotCoin>.from(_spotCoins[s]);
      _spotCoins[s].clear();
      final src = _centerOf(_spotKeys[s]);
      if (src == null) continue;
      for (int i = 0; i < min(list.length, 6); i++) {
        final c = list[i];
        final start = Offset(src.dx + c.dx, src.dy + 34 + c.dy);
        _flySeq += 1;
        _flyingItems.add(_TpFlyingItem(
          id: _flySeq,
          value: c.value,
          spotIndex: s,
          start: start,
          control: Offset((start.dx + bankPos.dx) * 0.5, min(start.dy, bankPos.dy) - 24),
          end: bankPos,
          startSize: 18,
          endSize: 11,
          startRot: c.angle,
          endRot: c.angle + pi,
          startMs: now + i * 25,
          durationMs: 350,
          addOnLand: false,
          fadeOut: true,
          isCoin: false,
          triggerBalancePop: false,
        ));
      }
    }
    _ensureFlightTicker();

    _scheduleFx(360, () {
      if (_roundNo != roundNo) return;
      final balPos = _centerOf(_balanceKey);
      final src = _centerOf(_spotKeys[winnerSpot]);
      if (balPos == null || src == null) return;
      final userWon = _lastWinAmount > 0 || _effectiveMyBet(winnerSpot) > 0;
      if (!userWon) return;

      _playCoinsSfx();
      final coinsCount = _lastWinAmount >= 3000 ? 16 : 10;
      final t0 = DateTime.now().millisecondsSinceEpoch;
      for (int i = 0; i < coinsCount; i++) {
        final start = Offset(
          src.dx + (_rng.nextDouble() - 0.5) * 48,
          src.dy + 30 + (_rng.nextDouble() - 0.5) * 18,
        );
        final mid = Offset(
          (start.dx + balPos.dx) * 0.5 + (_rng.nextDouble() - 0.5) * 50,
          min(start.dy, balPos.dy) - 42,
        );
        _flySeq += 1;
        _flyingItems.add(_TpFlyingItem(
          id: _flySeq,
          value: 100,
          spotIndex: winnerSpot,
          start: start,
          control: mid,
          end: balPos,
          startSize: 21,
          endSize: 16,
          startRot: 0,
          endRot: (_rng.nextBool() ? 1 : -1) * pi * 2.2,
          startMs: t0 + i * 32,
          durationMs: 450,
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

  // ----- FIRESTORE & GAME CLOCK -----

  Future<void> _syncServerTimeOffset() async {
    try {
      final int t0 = DateTime.now().millisecondsSinceEpoch;
      final uidTag = _user?.uid ?? "anon_${_rng.nextInt(999999)}";
      final probeRef = _metaDocRef.collection('clock_probes').doc(uidTag);
      await probeRef.set({'ts': FieldValue.serverTimestamp()});
      final snap = await probeRef.get();
      final int t1 = DateTime.now().millisecondsSinceEpoch;
      final Timestamp? serverTs = snap.data()?['ts'] as Timestamp?;
      if (serverTs != null && mounted) {
        final int rttHalf = (t1 - t0) ~/ 2;
        _serverOffsetMs = (serverTs.millisecondsSinceEpoch + rttHalf) - t1;
        _syncToGlobalRound();
      }
    } catch (_) {}
  }

  void _listenToUserCoins() {
    final user = _user;
    if (user == null) return;
    _userSub = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .snapshots()
        .listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final data = snap.data()!;
      final int liveCoins = (data['coins'] as num?)?.toInt() ?? 0;
      setState(() {
        if (_pendingWinCredit > 0 && liveCoins > _coins) {
          _pendingWinCredit = 0;
          _pendingWinRound = -1;
        }
        _coins = liveCoins;
      });
      widget.onCoinsUpdated(_effectiveCoins);
    });
  }

  void _listenToGlobalMeta() {
    _metaSub = _metaDocRef.snapshots().listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final data = snap.data()!;
      final rawRecent = data['recentWinners'];
      final List<int> nextRecent = [];
      if (rawRecent is Iterable) {
        for (final e in rawRecent) {
          nextRecent.add((e as num).toInt());
        }
      }
      setState(() => _recentWinners = nextRecent);
    });
  }

  void _startMasterClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) _syncToGlobalRound();
    });
  }

  Map<String, dynamic> _dealDeterministicHands(int roundNo) {
    final Random seedRng = Random(roundNo * 7919 + 3571);
    final List<_TpCard> deck = [];
    const suits = ['S', 'H', 'D', 'C'];
    for (final s in suits) {
      for (int r = 2; r <= 14; r++) {
        deck.add(_TpCard(rank: r, suit: s));
      }
    }
    deck.shuffle(seedRng);

    final h0 = [deck[0], deck[1], deck[2]];
    final h1 = [deck[3], deck[4], deck[5]];
    final h2 = [deck[6], deck[7], deck[8]];

    final e0 = _evaluateHand(h0);
    final e1 = _evaluateHand(h1);
    final e2 = _evaluateHand(h2);

    int bestSpot = 0;
    int bestScore = e0.score;
    if (e1.score > bestScore) {
      bestSpot = 1;
      bestScore = e1.score;
    }
    if (e2.score > bestScore) {
      bestSpot = 2;
      bestScore = e2.score;
    }
    return {
      'hands': [h0, h1, h2],
      'evals': [e0, e1, e2],
      'bestSpot': bestSpot,
    };
  }

  void _syncToGlobalRound() {
    final int now = _syncedNowMs;
    final int calcRoundNo = (now ~/ kTotalCycleMs) + 1;
    final int elapsed = now % kTotalCycleMs;

    String calcPhase = "ABOUT_TO_START";
    int remMs = kAboutToStartMs - elapsed;
    if (elapsed >= kAboutToStartMs && elapsed < kAboutToStartMs + kGuessingMs) {
      calcPhase = "GUESSING";
      remMs = (kAboutToStartMs + kGuessingMs) - elapsed;
    } else if (elapsed >= kAboutToStartMs + kGuessingMs) {
      calcPhase = "REVEAL";
      remMs = kTotalCycleMs - elapsed;
    }

    final int calcSec = (remMs / 1000).ceil().clamp(0, 15);
    final bool isNewRound = calcRoundNo != _roundNo;
    final bool enteringReveal = _phase != "REVEAL" && calcPhase == "REVEAL";

    if (isNewRound) {
      final int prevTotal =
          _effectiveMyBet(0) + _effectiveMyBet(1) + _effectiveMyBet(2);
      if (prevTotal > 0) {
        _lastBets[0] = _effectiveMyBet(0);
        _lastBets[1] = _effectiveMyBet(1);
        _lastBets[2] = _effectiveMyBet(2);
      }
      _revealStepTimer?.cancel();
      _cancelFxTimers();
      _roundNo = calcRoundNo;
      _hasInitialPotSnap = false;
      _lastTickSec = -1;
      for (int s = 0; s < 3; s++) {
        _pots[s] = 0;
        _prevPots[s] = 0;
        _localPotSent[s] = 0;
        _myBets[s] = 0;
        _pendingBets[s] = 0;
        _spotCoins[s].clear();
      }
      _flyingItems.clear();
      _winnerSpot = -1;
      _revealedColumns = 0;
      _lastWinAmount = 0;
      if (_pendingWinRound != calcRoundNo) {
        _pendingWinCredit = 0;
        _pendingWinRound = -1;
      }
      _spotHands = [[], [], []];
      _spotEvals = [null, null, null];
      _leaderboard = [];

      _subscribeToRoundDoc(calcRoundNo);
      _subscribeToMyRoundBet(calcRoundNo);
    }

    if (calcPhase == "GUESSING" &&
        calcSec <= 3 &&
        calcSec >= 1 &&
        calcSec != _lastTickSec) {
      _lastTickSec = calcSec;
      _playTickSfx();
    }

    final bool shouldRebuild =
        isNewRound || calcPhase != _phase || calcSec != _secondsLeft;

    if (shouldRebuild && mounted) {
      setState(() {
        _phase = calcPhase;
        _secondsLeft = calcSec;
      });
    } else {
      _phase = calcPhase;
      _secondsLeft = calcSec;
    }

    if (enteringReveal || (calcPhase == "REVEAL" && _spotHands[0].isEmpty)) {
      if (enteringReveal && _closedSoundRound != "$calcRoundNo") {
        _closedSoundRound = "$calcRoundNo";
        _playCloseSfx();
      }
      final generated = _dealDeterministicHands(calcRoundNo);
      final List<List<_TpCard>> hands = generated['hands'];
      final List<_TpHandEval> evals = generated['evals'];
      final int bestSpot = generated['bestSpot'];

      setState(() {
        _spotHands = hands;
        _spotEvals = evals;
      });
      _triggerSequentialCardReveal(calcRoundNo, bestSpot);
      _persistRoundHistory(calcRoundNo, bestSpot);
    }
  }

  void _subscribeToRoundDoc(int roundNo) {
    _roundSub?.cancel();
    _roundSub = _roundDocRef(roundNo).snapshots().listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final data = snap.data()!;
      final firstSnap = !_hasInitialPotSnap;

      for (int s = 0; s < 3; s++) {
        final nextPot = (data['pot$s'] as num?)?.toInt() ?? 0;
        final diff = nextPot - _prevPots[s];
        _pots[s] = nextPot;
        _prevPots[s] = nextPot;

        if (!firstSnap && _phase == "GUESSING" && diff > 0) {
          final ext = diff - _localPotSent[s];
          _localPotSent[s] = max(0, _localPotSent[s] - diff);
          if (ext > 0) _launchRemoteChip(s, ext);
        }
      }
      _hasInitialPotSnap = true;

      final List<Map<String, dynamic>> nextWinners = [];
      if (data['topWinners'] is Iterable) {
        for (final w in (data['topWinners'] as Iterable)) {
          if (w is Map) nextWinners.add(Map<String, dynamic>.from(w));
        }
        nextWinners.sort((a, b) => ((b['win'] as num?)?.toInt() ?? 0)
            .compareTo((a['win'] as num?)?.toInt() ?? 0));
      }

      setState(() {
        if (nextWinners.isNotEmpty) _leaderboard = nextWinners;
      });
    });
  }

  void _subscribeToMyRoundBet(int roundNo) {
    _myBetSub?.cancel();
    final user = _user;
    if (user == null) return;
    _myBetSub = _roundDocRef(roundNo)
        .collection('bets')
        .doc(user.uid)
        .snapshots()
        .listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final d = snap.data()!;
      setState(() {
        _myBets[0] = (d['spot0'] as num?)?.toInt() ?? 0;
        _myBets[1] = (d['spot1'] as num?)?.toInt() ?? 0;
        _myBets[2] = (d['spot2'] as num?)?.toInt() ?? 0;
      });
    });
  }

  Future<void> _persistRoundHistory(int roundNo, int bestSpot) async {
    try {
      final metaSnap = await _metaDocRef.get();
      final int lastRound =
          (metaSnap.data()?['lastResolvedRound'] as num?)?.toInt() ?? 0;
      if (roundNo <= lastRound) return;

      final List<int> hist = [];
      final raw = metaSnap.data()?['recentWinners'];
      if (raw is Iterable) {
        for (final e in raw) {
          hist.add((e as num).toInt());
        }
      }
      hist.insert(0, bestSpot);
      if (hist.length > 5) hist.removeRange(5, hist.length);

      await _metaDocRef.set({
        'lastResolvedRound': roundNo,
        'recentWinners': hist,
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  void _triggerSequentialCardReveal(int roundNo, int winnerSpot) {
    _revealStepTimer?.cancel();
    setState(() => _revealedColumns = 1);
    _playCardSfx();

    _revealStepTimer = Timer(const Duration(milliseconds: 420), () {
      if (!mounted || _phase != "REVEAL" || _roundNo != roundNo) return;
      setState(() => _revealedColumns = 2);
      _playCardSfx();

      _revealStepTimer = Timer(const Duration(milliseconds: 420), () {
        if (!mounted || _phase != "REVEAL" || _roundNo != roundNo) return;
        setState(() {
          _revealedColumns = 3;
          _winnerSpot = winnerSpot;
        });
        _playCardSfx();
        if (_settledRoundNo != roundNo) {
          _settledRoundNo = roundNo;
          _settleWinningsFromFirestore(roundNo, winnerSpot);
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _roundNo == roundNo && _phase == "REVEAL") {
            _runSettlementCoinCascade(roundNo, winnerSpot);
          }
        });
      });
    });
  }

  Future<void> _settleWinningsFromFirestore(int roundNo, int winnerSpot) async {
    final user = _user;
    if (user == null || _isSettlingRound) return;
    _isSettlingRound = true;

    try {
      await _betQueue;
      final roundRef = _roundDocRef(roundNo);
      final betRef = roundRef.collection('bets').doc(user.uid);
      final userRef =
          FirebaseFirestore.instance.collection('users').doc(user.uid);

      int creditedWin = 0;

      await FirebaseFirestore.instance.runTransaction((tx) async {
        final betSnap = await tx.get(betRef);
        if (!betSnap.exists || betSnap.data() == null) return;
        final bData = betSnap.data()!;
        if (bData['paid'] == true) {
          creditedWin = (bData['wonAmount'] as num?)?.toInt() ?? 0;
          return;
        }

        final int winningBet =
            (bData['spot$winnerSpot'] as num?)?.toInt() ?? 0;
        final int wonCoins = winningBet * _spotMultipliers[winnerSpot];

        tx.set(
          betRef,
          {
            'paid': true,
            'wonAmount': wonCoins,
            'settledAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );

        if (wonCoins > 0) {
          tx.set(
            userRef,
            {'coins': FieldValue.increment(wonCoins)},
            SetOptions(merge: true),
          );
          creditedWin = wonCoins;
        }
      });

      if (creditedWin > 0) {
        roundRef.set({
          'topWinners': FieldValue.arrayUnion([
            {
              'uid': user.uid,
              'name': user.displayName ?? 'Player',
              'win': creditedWin,
            }
          ]),
        }, SetOptions(merge: true)).catchError((_) {});

        if (mounted) {
          setState(() {
            _lastWinAmount = creditedWin;
            _pendingWinCredit = creditedWin;
            _pendingWinRound = roundNo;
          });
          _playWinSound();
          _showToast(
              "🎉 You won +${_formatExact(creditedWin)} Coins (x${_spotMultipliers[winnerSpot]})!");
        }
      }
    } catch (_) {
    } finally {
      _isSettlingRound = false;
    }
  }

  void _triggerTapFlash(int spotIndex) {
    _flashTimer?.cancel();
    setState(() => _tapFlashSpot = spotIndex);
    _flashTimer = Timer(const Duration(milliseconds: 190), () {
      if (mounted) setState(() => _tapFlashSpot = null);
    });
  }

  void _placeBetOnSpot(int spotIndex, {int? overrideAmount}) {
    if (_phase != "GUESSING" || _secondsLeft <= 1) {
      _showToast("Wait for Guessing Stage to place bets.");
      return;
    }
    final user = _user;
    if (user == null) {
      _showToast("Please sign in to play.");
      return;
    }

    final int betVal = overrideAmount ?? _coinValues[_selectedCoinIndex];
    if (betVal <= 0) return;

    if (_effectiveCoins < betVal) {
      _showToast("Insufficient coins! Please recharge.");
      return;
    }

    final int targetRound = _roundNo;
    HapticFeedback.lightImpact();
    _playChipSfx(remote: false);
    _triggerTapFlash(spotIndex);
    _launchUserChip(spotIndex, betVal);

    setState(() {
      _pendingCoinsSpend += betVal;
      _pendingBets[spotIndex] += betVal;
      _localPotSent[spotIndex] += betVal;
    });

    _betQueue = _betQueue.then((_) async {
      try {
        final db = FirebaseFirestore.instance;
        final userRef = db.collection('users').doc(user.uid);
        final roundRef = _roundDocRef(targetRound);
        final betRef = roundRef.collection('bets').doc(user.uid);

        await db.runTransaction((tx) async {
          final userSnap = await tx.get(userRef);
          final int liveCoins =
              (userSnap.data()?['coins'] as num?)?.toInt() ?? 0;
          if (liveCoins < betVal) {
            throw Exception("Insufficient coins!");
          }

          tx.set(
              userRef, {'coins': liveCoins - betVal}, SetOptions(merge: true));
          tx.set(
            betRef,
            {
              'uid': user.uid,
              'paid': false,
              'spot$spotIndex': FieldValue.increment(betVal),
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        });

        roundRef.set({
          'pot$spotIndex': FieldValue.increment(betVal),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true)).catchError((_) {});

        if (mounted) {
          setState(() {
            _pendingCoinsSpend = max(0, _pendingCoinsSpend - betVal);
            if (targetRound == _roundNo) {
              _pendingBets[spotIndex] = max(0, _pendingBets[spotIndex] - betVal);
            }
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _pendingCoinsSpend = max(0, _pendingCoinsSpend - betVal);
            if (targetRound == _roundNo) {
              _pendingBets[spotIndex] = max(0, _pendingBets[spotIndex] - betVal);
              _localPotSent[spotIndex] =
                  max(0, _localPotSent[spotIndex] - betVal);
            }
          });
          _showToast(e.toString().replaceFirst('Exception: ', ''));
        }
      }
    });
  }

  void _repeatLastBets() {
    if (_phase != "GUESSING" || _secondsLeft <= 1) {
      _showToast("Repeat is available during Guessing Stage.");
      return;
    }
    final int needed = _lastBets[0] + _lastBets[1] + _lastBets[2];
    if (needed <= 0) {
      _showToast("No previous bets to repeat.");
      return;
    }
    if (_effectiveCoins < needed) {
      _showToast("Insufficient coins to repeat.");
      return;
    }
    for (int i = 0; i < 3; i++) {
      if (_lastBets[i] > 0) {
        _placeBetOnSpot(i, overrideAmount: _lastBets[i]);
      }
    }
  }

  _TpHandEval _evaluateHand(List<_TpCard> cards) {
    final List<_TpCard> sorted = List.of(cards)
      ..sort((a, b) => b.rank.compareTo(a.rank));
    final int r0 = sorted[0].rank;
    final int r1 = sorted[1].rank;
    final int r2 = sorted[2].rank;
    final bool isFlush =
        sorted[0].suit == sorted[1].suit && sorted[1].suit == sorted[2].suit;
    bool isSeq = r0 - 1 == r1 && r1 - 1 == r2;
    int seqTop = r0;
    if (r0 == 14 && r1 == 3 && r2 == 2) {
      isSeq = true;
      seqTop = 13;
    }

    if (r0 == r1 && r1 == r2) {
      return _TpHandEval(
          category: 6, label: "Trail", score: 6000000 + (r0 * 10000));
    }
    if (isFlush && isSeq) {
      return _TpHandEval(
          category: 5,
          label: "Pure Sequence",
          score: 5000000 + (seqTop * 10000));
    }
    if (isSeq) {
      return _TpHandEval(
          category: 4, label: "Sequence", score: 4000000 + (seqTop * 10000));
    }
    if (isFlush) {
      return _TpHandEval(
          category: 3,
          label: "Color",
          score: 3000000 + (r0 * 400) + (r1 * 20) + r2);
    }
    if (r0 == r1) {
      return _TpHandEval(
          category: 2, label: "Pair", score: 2000000 + (r0 * 400) + r2);
    }
    if (r1 == r2) {
      return _TpHandEval(
          category: 2, label: "Pair", score: 2000000 + (r1 * 400) + r0);
    }
    return _TpHandEval(
        category: 1,
        label: "High Card",
        score: 1000000 + (r0 * 400) + (r1 * 20) + r2);
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF4A2511),
        duration: const Duration(milliseconds: 1400),
      ),
    );
  }

  String _formatExact(int val) {
    final s = val.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final pos = s.length - i;
      buf.write(s[i]);
      if (pos > 1 && pos % 3 == 1) buf.write(',');
    }
    return buf.toString();
  }

  String _formatCoinLabel(int val) {
    if (val >= 1000000) return "${(val / 1000000).toStringAsFixed(1)}M";
    if (val >= 1000) {
      if (val % 1000 == 0) return "${val ~/ 1000}K";
      return "${(val / 1000).toStringAsFixed(1)}K";
    }
    return "$val";
  }

  String _rankStr(int rank) => rank == 14
      ? "A"
      : (rank == 13 ? "K" : (rank == 12 ? "Q" : (rank == 11 ? "J" : "$rank")));

  String _suitStr(String suit) =>
      suit == 'H' ? "♥" : (suit == 'D' ? "♦" : (suit == 'C' ? "♣" : "♠"));

  List<Color> _chipPalette(int value) {
    if (value >= 1000) {
      return const [Color(0xFFF87171), Color(0xFFDC2626), Color(0xFF7F1D1D)];
    }
    if (value >= 500) {
      return const [Color(0xFFC084FC), Color(0xFF7C3AED), Color(0xFF4C1D95)];
    }
    if (value >= 100) {
      return const [Color(0xFF60A5FA), Color(0xFF2563EB), Color(0xFF1E3A8A)];
    }
    return const [Color(0xFF4ADE80), Color(0xFF16A34A), Color(0xFF14532D)];
  }

  Widget _build3dChip(
    int value, {
    double size = 40,
    bool isSelected = false,
    bool mini = false,
  }) {
    final pal = _chipPalette(value);
    return Container(
      width: size,
      height: size,
      decoration: isSelected && !mini
          ? BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: kGold.withOpacity(0.9),
                  blurRadius: 11,
                  spreadRadius: 1,
                ),
              ],
            )
          : null,
      child: CustomPaint(
        painter: _Tp3dChipPainter(palette: pal, selected: isSelected, mini: mini),
        child: Center(
          child: mini
              ? const SizedBox.shrink()
              : Text(
                  _formatCoinLabel(value),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: size * 0.25,
                    fontWeight: FontWeight.w900,
                    shadows: const [
                      Shadow(color: Colors.black87, blurRadius: 2.5),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildGoldCoinIcon({double size = 20}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          colors: [
            Color(0xFFFFF7B2),
            Color(0xFFFFD700),
            Color(0xFFD97706),
            Color(0xFF78350F),
          ],
          center: Alignment(-0.3, -0.35),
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

  void _openRulesSheet() {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFFFFF8EE),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFFD97706), width: 2),
          ),
          title: const Text(
            "TeenPatti Rules & Multipliers",
            style: TextStyle(
                color: Color(0xFF4A2511), fontWeight: FontWeight.w900),
          ),
          content: const Text(
            "1. Select a Chip (10, 100, 500, 1K) and tap any of the 3 spots during the 15s Guessing Stage.\n\n"
            "2. Payout Multiplier:\n"
            "   • Winning Spot pays x3 your bet!\n\n"
            "3. Each spot gets 3 cards. Highest TeenPatti hand wins:\n"
            "   • Trail (Three of a Kind)\n"
            "   • Pure Sequence (Straight Flush)\n"
            "   • Sequence (Straight)\n"
            "   • Color (Flush)\n"
            "   • Pair\n"
            "   • High Card",
            style: TextStyle(
                color: Color(0xFF3E2723), fontSize: 12.5, height: 1.45),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
              ),
              onPressed: () => Navigator.pop(ctx),
              child: const Text("OK",
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  void _openLeaderboardSheet() {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFFFFF8EE),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFFD97706), width: 2),
          ),
          title: const Row(
            children: [
              Icon(Icons.emoji_events, color: Color(0xFFF59E0B)),
              SizedBox(width: 8),
              Text(
                "Round Top Winners",
                style: TextStyle(
                    color: Color(0xFF4A2511),
                    fontSize: 16,
                    fontWeight: FontWeight.w900),
              ),
            ],
          ),
          content: _leaderboard.isEmpty
              ? const Text(
                  "No winners recorded yet in this round.",
                  style: TextStyle(color: Color(0xFF3E2723), fontSize: 12.5),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(_leaderboard.length, (i) {
                    final row = _leaderboard[i];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            "#${i + 1}  ${row['name']}",
                            style: const TextStyle(
                                color: Color(0xFF1F2937),
                                fontWeight: FontWeight.bold,
                                fontSize: 12.5),
                          ),
                          Text(
                            "+${_formatExact((row['win'] as num?)?.toInt() ?? 0)}",
                            style: const TextStyle(
                                color: Color(0xFFD97706),
                                fontWeight: FontWeight.w900,
                                fontSize: 12.5),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("Close",
                  style: TextStyle(
                      color: Color(0xFFD97706), fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _buildFlyingOverlay() {
    if (_flyingItems.isEmpty) return const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    final out = <Widget>[];

    for (final f in _flyingItems) {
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
                    ? _buildGoldCoinIcon(size: size)
                    : _build3dChip(f.value,
                        size: size, isSelected: true, mini: size < 24),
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
    final bool isCountdownPhase =
        _phase == "ABOUT_TO_START" || _phase == "GUESSING";

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF4A2511),
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          border: Border(top: BorderSide(color: kGold, width: 1.5)),
        ),
        child: SafeArea(
          top: false,
          child: Stack(
            key: _rootKey,
            clipBehavior: Clip.none,
            children: [
              // Full 3D painted table background (assets/emojis/teen_patti_bg.jpg)
              Positioned.fill(
                child: Image.asset(
                  kBgAsset,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFF9C5D32), Color(0xFF5C2D0C)],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: Container(color: Colors.black.withOpacity(0.18)),
              ),

              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildTopTeenPattiBanner(),

                  Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3E1C0A).withOpacity(0.88),
                      border: const Border(
                        top: BorderSide(color: Color(0xFFFDE68A), width: 1),
                        bottom: BorderSide(color: Color(0xFF451A03), width: 1),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.casino_rounded,
                                color: kGoldLight, size: 15),
                            const SizedBox(width: 6),
                            Text(
                              "NO.$_roundNo",
                              style: const TextStyle(
                                color: Color(0xFFFFFBEB),
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ],
                        ),
                        GestureDetector(
                          onTap: () => Navigator.pop(context),
                          child: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: Color(0xFFFFFBEB),
                            size: 24,
                          ),
                        ),
                      ],
                    ),
                  ),

                  Container(
                    margin: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                    padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3E1C0A).withOpacity(0.42),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: kGold.withOpacity(0.75), width: 1.8),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFFFACC15),
                                    Color(0xFFD97706),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                "NEW",
                                style: TextStyle(
                                  color: Color(0xFF451A03),
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: SizedBox(
                                height: 28,
                                child: ListView.builder(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: _recentWinners.length,
                                  itemBuilder: (_, idx) {
                                    final int spotIdx =
                                        _recentWinners[idx].clamp(0, 2);
                                    return Container(
                                      width: 26,
                                      height: 26,
                                      margin: const EdgeInsets.only(right: 5),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: const Color(0xFFFFF7ED),
                                        border: Border.all(
                                          color: idx == 0
                                              ? kGoldLight
                                              : const Color(0xFFD97706),
                                          width: idx == 0 ? 1.8 : 1.0,
                                        ),
                                      ),
                                      child: Center(
                                        child: Text(
                                          _spotEmojis[spotIdx],
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                            _redCircleBtn(
                              Icons.emoji_events_rounded,
                              _openLeaderboardSheet,
                            ),
                            const SizedBox(width: 6),
                            _redCircleBtn(
                              _soundOn
                                  ? Icons.volume_up_rounded
                                  : Icons.volume_off_rounded,
                              () {
                                setState(() => _soundOn = !_soundOn);
                                if (_soundOn) _playChipSfx(remote: false);
                              },
                            ),
                            const SizedBox(width: 6),
                            _redCircleBtn(
                              Icons.question_mark_rounded,
                              _openRulesSheet,
                            ),
                          ],
                        ),

                        const SizedBox(height: 10),

                        Stack(
                          alignment: Alignment.center,
                          children: [
                            Row(
                              children: List.generate(3, (spotIndex) {
                                return Expanded(
                                  child: _buildSpotColumn(spotIndex),
                                );
                              }),
                            ),
                            if (isCountdownPhase)
                              Container(
                                padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                                decoration: BoxDecoration(
                                  color: Colors.black.withOpacity(0.78),
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(
                                      color: kGoldLight, width: 1.6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _phase == "ABOUT_TO_START"
                                          ? "About To Start"
                                          : "Guessing Stage",
                                      style: const TextStyle(
                                        color: kGoldLight,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Container(
                                      width: 30,
                                      height: 30,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: const RadialGradient(
                                          colors: [
                                            Color(0xFFFEF08A),
                                            Color(0xFFD97706),
                                          ],
                                        ),
                                        border: Border.all(
                                            color: Colors.white, width: 1.4),
                                      ),
                                      child: Center(
                                        child: Text(
                                          "$_secondsLeft",
                                          style: const TextStyle(
                                            color: Color(0xFF451A03),
                                            fontSize: 14,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2B1404).withOpacity(0.92),
                      border: const Border(
                        top: BorderSide(color: Color(0xFFD99B52), width: 1.2),
                      ),
                    ),
                    child: Row(
                      children: [
                        AnimatedBuilder(
                          animation: _balancePopCtrl,
                          builder: (context, child) {
                            final s = 1.0 + sin(_balancePopCtrl.value * pi) * 0.16;
                            return Transform.scale(scale: s, child: child);
                          },
                          child: Container(
                            key: _balanceKey,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF3E1C0A),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: kGold, width: 1.3),
                            ),
                            child: Row(
                              children: [
                                _buildGoldCoinIcon(size: 19),
                                const SizedBox(width: 5),
                                Text(
                                  _formatExact(_effectiveCoins),
                                  style: const TextStyle(
                                    color: kGoldLight,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: List.generate(_coinValues.length, (i) {
                              final int val = _coinValues[i];
                              final bool selected = _selectedCoinIndex == i;
                              return GestureDetector(
                                onTap: () {
                                  setState(() => _selectedCoinIndex = i);
                                  _playChipSfx(remote: false);
                                },
                                child: AnimatedContainer(
                                  key: _chipKeys[i],
                                  duration: const Duration(milliseconds: 120),
                                  transform: Matrix4.translationValues(
                                      0, selected ? -4.5 : 0.0, 0),
                                  child: _build3dChip(
                                    val,
                                    size: 40,
                                    isSelected: selected,
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: _repeatLastBets,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 9),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFFEF3C7), Color(0xFFF59E0B)],
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                              ),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                  color: const Color(0xFFFFFBEB), width: 1.4),
                            ),
                            child: const Text(
                              "Repeat",
                              style: TextStyle(
                                color: Color(0xFF5C2D0C),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              if (_phase == "REVEAL" && _winnerSpot >= 0 && _revealedColumns >= 3)
                Positioned(
                  top: 118,
                  left: 24,
                  right: 24,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF5C2D0C), Color(0xFF2B1404)],
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: kGoldLight, width: 1.8),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.55),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            "🏆 ${_spotTitles[_winnerSpot]} Wins (${_spotEvals[_winnerSpot]?.label ?? ''})!",
                            style: const TextStyle(
                              color: kGoldLight,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          if (_lastWinAmount > 0) ...[
                            const SizedBox(height: 2),
                            Text(
                              "Your Prize: +${_formatExact(_lastWinAmount)} Coins 🎉",
                              style: const TextStyle(
                                color: Color(0xFF4ADE80),
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),

              ..._buildFlyingOverlay(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopTeenPattiBanner() {
    return Container(
      height: 82,
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF3E1C0A).withOpacity(0.75),
            const Color(0xFF78350F).withOpacity(0.55),
            const Color(0xFF3E1C0A).withOpacity(0.75),
          ],
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            left: 14,
            bottom: 8,
            child: Row(
              children: [
                _buildGoldCoinIcon(size: 30),
                const SizedBox(width: 3),
                _buildGoldCoinIcon(size: 23),
              ],
            ),
          ),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _miniAceBadge("A♣", Colors.black87, -0.18),
                  _miniAceBadge("A♠", Colors.black, 0.0),
                  _miniAceBadge("A♥", const Color(0xFFDC2626), 0.18),
                ],
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF78350F), Color(0xFF451A03)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: kGoldLight, width: 1.8),
                ),
                child: const Text(
                  "TeenPatti",
                  style: TextStyle(
                    color: kGoldLight,
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniAceBadge(String text, Color color, double angle) {
    return Transform.rotate(
      angle: angle,
      child: Container(
        width: 24,
        height: 28,
        margin: const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: const Color(0xFFD97706), width: 1),
        ),
        child: Center(
          child: Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 9.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
    );
  }

  Widget _redCircleBtn(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            colors: [Color(0xFFF87171), Color(0xFFDC2626)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          border: Border.all(color: kGoldLight, width: 1.2),
        ),
        child: Icon(icon, color: Colors.white, size: 15),
      ),
    );
  }

  Widget _buildSpotColumn(int spotIndex) {
    final int potVal = _effectivePot(spotIndex);
    final int myVal = _effectiveMyBet(spotIndex);
    final List<_SpotCoin> landed = _spotCoins[spotIndex];
    final bool isWinner =
        _phase == "REVEAL" && _revealedColumns >= 3 && _winnerSpot == spotIndex;
    final bool isFlash = _tapFlashSpot == spotIndex;
    final int now = DateTime.now().millisecondsSinceEpoch;

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _placeBetOnSpot(spotIndex),
      child: Stack(
        key: _spotKeys[spotIndex],
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          AnimatedBuilder(
            animation: _winGlowCtrl,
            builder: (context, child) {
              return Container(
                margin: const EdgeInsets.fromLTRB(3, 18, 3, 0),
                padding: const EdgeInsets.fromLTRB(4, 22, 4, 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF5C2D0C).withOpacity(isWinner ? 0.78 : 0.62),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: (isWinner || isFlash)
                        ? kGoldLight
                        : kGold.withOpacity(0.75),
                    width: (isWinner || isFlash) ? 2.8 : 1.4,
                  ),
                  boxShadow: (isWinner || isFlash)
                      ? [
                          BoxShadow(
                            color: kGold.withOpacity(0.5 + (_winGlowCtrl.value * 0.38)),
                            blurRadius: 14,
                            spreadRadius: 1.5,
                          ),
                        ]
                      : [],
                ),
                child: child,
              );
            },
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 2.5),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.45),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                        color: kGoldLight.withOpacity(0.60), width: 0.8),
                  ),
                  child: Text(
                    "POT: ${_formatExact(potVal)}",
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: kGoldLight,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  "You: ${_formatExact(myVal)}",
                  style: TextStyle(
                    color: myVal > 0 ? const Color(0xFF4ADE80) : Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                _buildThreeCardsRow(spotIndex),
                const SizedBox(height: 6),
                SizedBox(
                  height: 40,
                  width: double.infinity,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (isWinner)
                        const Icon(
                          Icons.auto_awesome,
                          color: kGoldLight,
                          size: 26,
                        ),
                      ...landed.map((c) {
                        final age = now - c.landedAtMs;
                        final bounce = age >= 0 && age < 170
                            ? 1.0 + sin((age / 170.0) * pi) * 0.22
                            : 1.0;
                        return Transform.translate(
                          offset: Offset(c.dx, c.dy),
                          child: Transform.scale(
                            scale: bounce,
                            child: Transform.rotate(
                              angle: c.angle,
                              child: _build3dChip(c.value, size: 17, mini: true),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: 0,
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(
                  colors: [Color(0xFFFFFBEB), Color(0xFFFDE68A)],
                ),
                border: Border.all(
                  color: isWinner ? kGoldLight : const Color(0xFFD97706),
                  width: 2.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.35),
                    blurRadius: 4,
                  ),
                ],
              ),
              child: Center(
                child: Text(
                  _spotEmojis[spotIndex],
                  style: const TextStyle(fontSize: 19),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildThreeCardsRow(int spotIndex) {
    final bool spotRevealed =
        _phase == "REVEAL" && _revealedColumns > spotIndex;
    final List<_TpCard> cards = _spotHands[spotIndex];
    final _TpHandEval? eval = _spotEvals[spotIndex];

    return SizedBox(
      height: 64,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(3, (cIdx) {
              if (!spotRevealed || cards.length < 3) {
                return Container(
                  width: 28,
                  height: 48,
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFDC2626), Color(0xFF7F1D1D)],
                    ),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: kGoldLight, width: 1),
                    boxShadow: const [
                      BoxShadow(
                          color: Colors.black45,
                          blurRadius: 3,
                          offset: Offset(0, 1.5)),
                    ],
                  ),
                  child: Center(
                    child: Container(
                      width: 20,
                      height: 38,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        border: Border.all(
                            color: const Color(0xFFFCA5A5), width: 0.7),
                      ),
                    ),
                  ),
                );
              }

              final card = cards[cIdx];
              final bool isRed = card.suit == 'H' || card.suit == 'D';
              final Color ink =
                  isRed ? const Color(0xFFDC2626) : const Color(0xFF111827);

              return Container(
                width: 30,
                height: 50,
                margin: const EdgeInsets.symmetric(horizontal: 1),
                padding: const EdgeInsets.only(top: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBF2),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: kGold, width: 1.0),
                  boxShadow: const [
                    BoxShadow(
                        color: Colors.black45,
                        blurRadius: 4,
                        offset: Offset(0, 2)),
                  ],
                ),
                child: Column(
                  children: [
                    Text(
                      _rankStr(card.rank),
                      style: TextStyle(
                        color: ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        height: 1.0,
                      ),
                    ),
                    Text(
                      _suitStr(card.suit),
                      style: TextStyle(
                        color: ink,
                        fontSize: 11,
                        height: 1.0,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
          if (spotRevealed && eval != null)
            Positioned(
              bottom: 0,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: (_revealedColumns >= 3 && _winnerSpot == spotIndex)
                        ? [const Color(0xFFF59E0B), const Color(0xFFB45309)]
                        : [const Color(0xFF991B1B), const Color(0xFF7F1D1D)],
                  ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: kGoldLight, width: 1.0),
                ),
                child: Text(
                  eval.label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Tp3dChipPainter extends CustomPainter {
  final List<Color> palette; // [light, main, dark]
  final bool selected;
  final bool mini;

  const _Tp3dChipPainter({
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
  bool shouldRepaint(covariant _Tp3dChipPainter old) =>
      old.selected != selected ||
      old.mini != mini ||
      old.palette[1] != palette[1];
}
