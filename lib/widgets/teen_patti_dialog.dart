import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

bool _gt(num a, num b) {
  return a.compareTo(b).sign == 1;
}

bool _lt(num a, num b) {
  return a.compareTo(b).sign == -1;
}

bool _gte(num a, num b) {
  return a.compareTo(b).sign != -1;
}

bool _lte(num a, num b) {
  return a.compareTo(b).sign != 1;
}

dynamic _d(Object? v) {
  return v;
}

class _TpCard {
  final int rank; // 2..14 (14 = A)
  final String suit; // 'S', 'H', 'D', 'C'

  const _TpCard({required this.rank, required this.suit});

  Map<String, dynamic> toMap() => {'rank': rank, 'suit': suit};

  factory _TpCard.fromMap(Map<String, dynamic> map) {
    return _TpCard(
      rank: (map['rank'] as num?)?.toInt() ?? 2,
      suit: (map['suit'] ?? 'S').toString(),
    );
  }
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

  const _SpotCoin({
    required this.value,
    required this.dx,
    required this.dy,
  });
}

class _FlyingGoldCoin {
  final int id;
  final int value;
  final double startX;
  final double targetX;

  const _FlyingGoldCoin({
    required this.id,
    required this.value,
    required this.startX,
    required this.targetX,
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
  State createState() {
    return _TeenPattiDialogState();
  }
}

class _TeenPattiDialogState extends State<TeenPattiDialog>
    with TickerProviderStateMixin {
  TeenPattiDialog get _w => widget;

  final User? _user = FirebaseAuth.instance.currentUser;
  final Random _rng = Random();

  static const String _gameDocPath = 'games/teen_patti_live';
  static const List<int> _coinValues = [10, 100, 500, 1000];
  static const List<String> _spotTitles = ["Kebab", "Coffee", "Cake"];
  static const List<String> _spotEmojis = ["🍢", "☕", "🍰"];
  static const List<int> _spotMultipliers = [3, 3, 3];

  int _selectedCoinIndex = 0;
  late int _coins;
  int _roundNo = 7780;

  // Phases: "ABOUT_TO_START", "GUESSING", "REVEAL"
  String _phase = "GUESSING";
  int _secondsLeft = 15;
  int _revealedColumns = 0; // 0 -> 1 -> 2 -> 3 sequential card flip like video
  bool _soundOn = true;
  bool _isSettlingRound = false;
  int _settledRoundNo = -1;

  final List<int> _pots = [0, 0, 0];
  final List<int> _myBets = [0, 0, 0];
  final List<int> _lastBets = [0, 0, 0];

  final List<List<_SpotCoin>> _spotCoins = [[], [], []];
  final List<_FlyingGoldCoin> _flyingCoins = [];
  int _flySeq = 0;

  List<List<_TpCard>> _spotHands = [[], [], []];
  List<_TpHandEval?> _spotEvals = [null, null, null];
  int _winnerSpot = -1;
  int _lastWinAmount = 0;

  List<int> _recentWinners = [2, 0, 2, 1, 2];
  final List<Map<String, dynamic>> _leaderboard = [
    {"name": "Kedir FAMS", "win": 435000},
    {"name": "Silent👑", "win": 290000},
    {"name": "VIP6_Megan", "win": 145000},
    {"name": "Agent_Joy", "win": 87000},
  ];

  Timer? _clockTimer;
  Timer? _liveTablePulseTimer;
  Timer? _revealStepTimer;
  StreamSubscription<DocumentSnapshot>? _gameSub;
  DateTime? _phaseEndTime;
  late AnimationController _winGlowCtrl;

  @override
  void initState() {
    super.initState();
    _coins = _w.currentCoins;
    _winGlowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    )..repeat(reverse: true);
    _phaseEndTime = DateTime.now().add(const Duration(seconds: 15));
    _syncInitialCoins();
    _initSharedMultiplayerTable();
    _ensureTickerRunning();
    _startLiveTableFeed();
  }

  // ===========================================================================
  // SOUND EFFECTS ENGINE
  // ===========================================================================
  Future<void> _playCoinSelectSound() async {
    if (!_soundOn) return;
    try {
      await SystemSound.play(SystemSoundType.click);
      await HapticFeedback.selectionClick();
    } catch (_) {}
  }

  Future<void> _playCoinBetSound() async {
    if (!_soundOn) return;
    try {
      await SystemSound.play(SystemSoundType.click);
      await HapticFeedback.lightImpact();
    } catch (_) {}
  }

  Future<void> _playCardRevealSound() async {
    if (!_soundOn) return;
    try {
      await SystemSound.play(SystemSoundType.click);
      await HapticFeedback.mediumImpact();
    } catch (_) {}
  }

  Future<void> _playCoinPayoutShowerSound() async {
    if (!_soundOn) return;
    try {
      for (int i = 0; i < 5; i++) {
        Future.delayed(Duration(milliseconds: i * 95), () {
          if (!mounted || !_soundOn) return;
          SystemSound.play(SystemSoundType.click);
          if (i == 0 || i == 2 || i == 4) {
            HapticFeedback.mediumImpact();
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _syncInitialCoins() async {
    final user = _user;
    if (user == null) return;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      if (!snap.exists || !mounted) return;
      final data = snap.data();
      if (data == null) return;
      setState(() {
        _coins = (data['coins'] as num?)?.toInt() ?? _coins;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _liveTablePulseTimer?.cancel();
    _revealStepTimer?.cancel();
    _gameSub?.cancel();
    _winGlowCtrl.dispose();
    super.dispose();
  }

  void _startLiveTableFeed() {
    _liveTablePulseTimer?.cancel();
    _liveTablePulseTimer =
        Timer.periodic(const Duration(milliseconds: 950), (_) {
      if (!mounted || _phase != "GUESSING" || _secondsLeft <= 1) return;
      final int spot = _rng.nextInt(3);
      final int chip = _coinValues[_rng.nextInt(_coinValues.length)];
      setState(() {
        _pots[spot] += chip;
      });
      _spawnCasinoChipVisual(spot, chip, fromOther: true);
    });
  }

  void _triggerSequentialCardReveal(int winnerSpot) {
    _revealStepTimer?.cancel();
    setState(() {
      _revealedColumns = 1;
    });
    _playCardRevealSound();

    _revealStepTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted || _phase != "REVEAL") return;
      setState(() {
        _revealedColumns = 2;
      });
      _playCardRevealSound();

      _revealStepTimer = Timer(const Duration(milliseconds: 450), () {
        if (!mounted || _phase != "REVEAL") return;
        setState(() {
          _revealedColumns = 3;
          _winnerSpot = winnerSpot;
        });
        _playCardRevealSound();
        if (_settledRoundNo != _roundNo) {
          _settledRoundNo = _roundNo;
          _settleLocalWinnings(winnerSpot);
        }
      });
    });
  }

  Future<void> _initSharedMultiplayerTable() async {
    final docRef = FirebaseFirestore.instance.doc(_gameDocPath);
    try {
      final snap = await docRef.get();
      if (!snap.exists) {
        unawaited(
            _writeNewRoundToFirestore(roundNo: 7780, recent: [2, 0, 2, 1, 2]));
      }
    } catch (_) {}

    _gameSub = docRef.snapshots().listen((snap) {
      if (!mounted || !snap.exists) return;
      final data = snap.data() as Map<String, dynamic>?;
      if (data == null) return;

      final int incomingRound = (data['roundNo'] as num?)?.toInt() ?? _roundNo;
      final String incomingPhase =
          (data['phase'] ?? 'GUESSING').toString();
      final Timestamp? endTs = data['phaseEndsAt'] as Timestamp?;
      final List incomingPots = (data['pots'] as List?) ?? [0, 0, 0];
      final List incomingRecent =
          (data['recentWinners'] as List?) ?? [2, 0, 2, 1, 2];
      final int incomingWinner = (data['winnerSpot'] as num?)?.toInt() ?? -1;

      final List<int> nextPots = [
        incomingPots.isNotEmpty ? (incomingPots[0] as num).toInt() : 0,
        incomingPots.length > 1 ? (incomingPots[1] as num).toInt() : 0,
        incomingPots.length > 2 ? (incomingPots[2] as num).toInt() : 0,
      ];

      for (int s = 0; s < 3; s++) {
        if (nextPots[s] > _pots[s] && incomingPhase == "GUESSING") {
          final int diff = nextPots[s] - _pots[s];
          _spawnCasinoChipVisual(
            s,
            diff >= 1000
                ? 1000
                : (diff >= 500 ? 500 : (diff >= 100 ? 100 : 10)),
            fromOther: true,
          );
        }
      }

      List<List<_TpCard>> parsedHands = [[], [], []];
      List<_TpHandEval?> parsedEvals = [null, null, null];

      if (incomingPhase == "REVEAL" && data['hands'] is Map) {
        final Map handsMap = data['hands'] as Map;
        for (int s = 0; s < 3; s++) {
          final rawList = handsMap['$s'];
          if (rawList is List && rawList.length == 3) {
            final cards = rawList
                .map((c) => _TpCard.fromMap(Map<String, dynamic>.from(c as Map)))
                .toList();
            parsedHands[s] = cards;
            parsedEvals[s] = _evaluateHand(cards);
          }
        }
      }

      final bool isNewRound = incomingRound != _roundNo;
      if (isNewRound) {
        final int prevTotal = _myBets[0] + _myBets[1] + _myBets[2];
        if (prevTotal > 0) {
          _lastBets[0] = _myBets[0];
          _lastBets[1] = _myBets[1];
          _lastBets[2] = _myBets[2];
        }
      }

      final bool enteringReveal =
          _phase != "REVEAL" && incomingPhase == "REVEAL";

      final DateTime resolvedEnd = endTs?.toDate() ??
          DateTime.now().add(Duration(
              seconds: incomingPhase == "ABOUT_TO_START"
                  ? 3
                  : (incomingPhase == "GUESSING" ? 15 : 5)));

      setState(() {
        _roundNo = incomingRound;
        _phase = incomingPhase;
        _phaseEndTime = resolvedEnd;
        _secondsLeft =
            max(0, resolvedEnd.difference(DateTime.now()).inSeconds);
        for (int s = 0; s < 3; s++) {
          if (nextPots[s] > _pots[s] || isNewRound) {
            _pots[s] = nextPots[s];
          }
        }
        _recentWinners = incomingRecent.map((e) => (e as num).toInt()).toList();

        if (isNewRound) {
          _myBets[0] = 0;
          _myBets[1] = 0;
          _myBets[2] = 0;
          _lastWinAmount = 0;
          _winnerSpot = -1;
          _revealedColumns = 0;
          _spotCoins[0].clear();
          _spotCoins[1].clear();
          _spotCoins[2].clear();
          _flyingCoins.clear();
          _spotHands = [[], [], []];
          _spotEvals = [null, null, null];
        } else if (incomingPhase == "REVEAL") {
          _spotHands = parsedHands;
          _spotEvals = parsedEvals;
        }
      });

      if (enteringReveal && incomingWinner >= 0) {
        _triggerSequentialCardReveal(incomingWinner);
      }

      _ensureTickerRunning();
    });
  }

  void _ensureTickerRunning() {
    if (_clockTimer != null && _clockTimer!.isActive) return;
    _clockTimer = Timer.periodic(const Duration(milliseconds: 200), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final end = _phaseEndTime;
      if (end == null) return;
      final int remMs = end.difference(DateTime.now()).inMilliseconds;
      if (remMs > 0) {
        final int sec = (remMs / 1000).ceil();
        if (_secondsLeft != sec) {
          setState(() {
            _secondsLeft = sec;
          });
        }
      } else {
        _transitionPhaseImmediately();
      }
    });
  }

  void _transitionPhaseImmediately() {
    if (_isSettlingRound) return;
    _isSettlingRound = true;

    // 1. Instant local state progression so timer NEVER stalls at 0 on slow networks
    if (_phase == "ABOUT_TO_START") {
      setState(() {
        _phase = "GUESSING";
        _secondsLeft = 15;
        _phaseEndTime = DateTime.now().add(const Duration(seconds: 15));
      });
    } else if (_phase == "GUESSING") {
      final generated = _dealThreeHands();
      final List<List<_TpCard>> hands = generated['hands'];
      final List<_TpHandEval> evals = generated['evals'];
      final int bestSpot = generated['bestSpot'];

      final nextRecent = List<int>.of(_recentWinners);
      nextRecent.insert(0, bestSpot);
      if (nextRecent.length > 5) nextRecent.removeLast();

      setState(() {
        _phase = "REVEAL";
        _secondsLeft = 5;
        _phaseEndTime = DateTime.now().add(const Duration(seconds: 5));
        _spotHands = hands;
        _spotEvals = evals;
        _recentWinners = nextRecent;
      });
      _triggerSequentialCardReveal(bestSpot);
    } else {
      final int prevTotal = _myBets[0] + _myBets[1] + _myBets[2];
      if (prevTotal > 0) {
        _lastBets[0] = _myBets[0];
        _lastBets[1] = _myBets[1];
        _lastBets[2] = _myBets[2];
      }
      setState(() {
        _roundNo += 1;
        _phase = "ABOUT_TO_START";
        _secondsLeft = 3;
        _phaseEndTime = DateTime.now().add(const Duration(seconds: 3));
        _pots[0] = 0;
        _pots[1] = 0;
        _pots[2] = 0;
        _myBets[0] = 0;
        _myBets[1] = 0;
        _myBets[2] = 0;
        _winnerSpot = -1;
        _revealedColumns = 0;
        _lastWinAmount = 0;
        _spotCoins[0].clear();
        _spotCoins[1].clear();
        _spotCoins[2].clear();
        _flyingCoins.clear();
        _spotHands = [[], [], []];
        _spotEvals = [null, null, null];
      });
    }

    // 2. Sync shared round state to Firestore asynchronously in background
    unawaited(_syncSharedPhaseToFirestore().whenComplete(() {
      _isSettlingRound = false;
    }));
  }

  Map<String, dynamic> _dealThreeHands() {
    final List<_TpCard> deck = [];
    const suits = ['S', 'H', 'D', 'C'];
    for (final s in suits) {
      for (int r = 2; r <= 14; r++) {
        deck.add(_TpCard(rank: r, suit: s));
      }
    }
    deck.shuffle(_rng);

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

  Future<void> _syncSharedPhaseToFirestore() async {
    final docRef = FirebaseFirestore.instance.doc(_gameDocPath);
    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(docRef);
        if (!snap.exists) return;
        final data = snap.data() as Map<String, dynamic>;
        final Timestamp? endTs = data['phaseEndsAt'] as Timestamp?;
        if (endTs != null && endTs.toDate().isAfter(DateTime.now())) {
          return;
        }

        if (_phase == "GUESSING") {
          tx.update(docRef, {
            'phase': 'GUESSING',
            'phaseEndsAt': Timestamp.fromDate(_phaseEndTime!),
          });
        } else if (_phase == "REVEAL" && _spotHands[0].length == 3) {
          tx.update(docRef, {
            'phase': 'REVEAL',
            'winnerSpot': _winnerSpot >= 0 ? _winnerSpot : 0,
            'recentWinners': _recentWinners,
            'hands': {
              '0': _spotHands[0].map((c) => c.toMap()).toList(),
              '1': _spotHands[1].map((c) => c.toMap()).toList(),
              '2': _spotHands[2].map((c) => c.toMap()).toList(),
            },
            'phaseEndsAt': Timestamp.fromDate(_phaseEndTime!),
          });
        } else if (_phase == "ABOUT_TO_START") {
          tx.set(docRef, {
            'roundNo': _roundNo,
            'phase': 'ABOUT_TO_START',
            'pots': [0, 0, 0],
            'winnerSpot': -1,
            'hands': {},
            'recentWinners': _recentWinners,
            'phaseEndsAt': Timestamp.fromDate(_phaseEndTime!),
          });
        }
      });
    } catch (_) {}
  }

  Future<void> _writeNewRoundToFirestore({
    required int roundNo,
    required List<int> recent,
  }) async {
    await FirebaseFirestore.instance.doc(_gameDocPath).set({
      'roundNo': roundNo,
      'phase': 'GUESSING',
      'pots': [0, 0, 0],
      'winnerSpot': -1,
      'hands': {},
      'recentWinners': recent,
      'phaseEndsAt':
          Timestamp.fromDate(DateTime.now().add(const Duration(seconds: 15))),
    });
  }

  Future<void> _settleLocalWinnings(int bestSpot) async {
    final int myWinningBet = _myBets[bestSpot];
    if (myWinningBet <= 0) return;

    final int multiplier = _spotMultipliers[bestSpot];
    final int wonCoins = myWinningBet * multiplier;

    if (!mounted) return;
    setState(() {
      _lastWinAmount = wonCoins;
      _coins += wonCoins;
    });
    _w.onCoinsUpdated(_coins);
    unawaited(_updateFirestoreCoins(wonCoins));
    _playCoinPayoutShowerSound();
    _showToast("🎉 You won +$wonCoins Coins (x$multiplier)!");
  }

  void _spawnCasinoChipVisual(int spotIndex, int coinVal,
      {bool fromOther = false}) {
    if (!mounted) return;
    _flySeq += 1;
    final int id = _flySeq;

    double targetX = 0.0;
    if (spotIndex == 0) targetX = -0.66;
    if (spotIndex == 2) targetX = 0.66;

    double startX = -0.35 + (_selectedCoinIndex * 0.22);
    if (fromOther) {
      startX = _rng.nextBool() ? -0.92 : 0.92;
    }

    final fly = _FlyingGoldCoin(
      id: id,
      value: coinVal,
      startX: startX,
      targetX: targetX,
    );

    setState(() {
      _flyingCoins.add(fly);
    });

    Future.delayed(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      setState(() {
        _flyingCoins.removeWhere((item) => item.id == id);
        final list = _spotCoins[spotIndex];
        list.add(_SpotCoin(
          value: coinVal,
          dx: (_rng.nextDouble() * 44) - 22,
          dy: (_rng.nextDouble() * 16) - 8,
        ));
        if (list.length > 28) {
          list.removeAt(0);
        }
      });
    });
  }

  void _placeBetOnSpot(int spotIndex, {int? overrideAmount}) {
    if (_phase != "GUESSING") {
      _showToast("Wait for Guessing Stage to place bets.");
      return;
    }

    final int betVal = overrideAmount ?? _coinValues[_selectedCoinIndex];
    if (_lt(_coins, betVal)) {
      _showToast("Insufficient coins! Please recharge.");
      return;
    }

    // 1. Instant 0ms local update for ultra-fast, responsive gameplay
    _playCoinBetSound();
    _spawnCasinoChipVisual(spotIndex, betVal);

    setState(() {
      _coins -= betVal;
      _myBets[spotIndex] += betVal;
      _pots[spotIndex] += betVal;
    });

    _w.onCoinsUpdated(_coins);

    // 2. Non-blocking background sync to Firestore
    unawaited(_updateFirestoreCoins(-betVal));
    unawaited(_syncPotIncrementToFirestore(spotIndex, betVal));
  }

  Future<void> _syncPotIncrementToFirestore(int spotIndex, int betVal) async {
    try {
      final docRef = FirebaseFirestore.instance.doc(_gameDocPath);
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(docRef);
        if (!snap.exists) return;
        final data = snap.data() as Map<String, dynamic>;
        if ((data['phase'] ?? '') != 'GUESSING') return;
        final List curPots = List.of((data['pots'] as List?) ?? [0, 0, 0]);
        while (curPots.length < 3) {
          curPots.add(0);
        }
        curPots[spotIndex] = (curPots[spotIndex] as num).toInt() + betVal;
        tx.update(docRef, {'pots': curPots});
      });
    } catch (_) {}
  }

  void _repeatLastBets() {
    if (_phase != "GUESSING") {
      _showToast("Repeat is available during Guessing Stage.");
      return;
    }
    final int needed = _lastBets[0] + _lastBets[1] + _lastBets[2];
    if (_lte(needed, 0)) {
      _showToast("No previous bets to repeat.");
      return;
    }
    if (_lt(_coins, needed)) {
      _showToast("Insufficient coins to repeat.");
      return;
    }

    for (int i = 0; i < 3; i++) {
      final int b = _lastBets[i];
      if (_gt(b, 0)) {
        _placeBetOnSpot(i, overrideAmount: b);
      }
    }
  }

  Future<void> _updateFirestoreCoins(int delta) async {
    final user = _user;
    if (user == null || delta == 0) return;
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .set({'coins': _d(FieldValue.increment(delta))}, SetOptions(merge: true));
    } catch (_) {}
  }

  _TpHandEval _evaluateHand(List<_TpCard> cards) {
    final List<_TpCard> sorted = List.of(cards);
    sorted.sort((a, b) => b.rank.compareTo(a.rank));

    final int r0 = sorted[0].rank;
    final int r1 = sorted[1].rank;
    final int r2 = sorted[2].rank;

    final String s0 = sorted[0].suit;
    final String s1 = sorted[1].suit;
    final String s2 = sorted[2].suit;

    final bool isFlush = (s0 == s1) && (s1 == s2);

    bool isSeq = false;
    int seqTop = r0;
    if (r0 - 1 == r1 && r1 - 1 == r2) {
      isSeq = true;
    }
    if (r0 == 14 && r1 == 3 && r2 == 2) {
      isSeq = true;
      seqTop = 13;
    }

    if (r0 == r1 && r1 == r2) {
      return _TpHandEval(
        category: 6,
        label: "Trail",
        score: 6000000 + (r0 * 10000),
      );
    }

    if (isFlush && isSeq) {
      return _TpHandEval(
        category: 5,
        label: "Pure Sequence",
        score: 5000000 + (seqTop * 10000),
      );
    }

    if (isSeq) {
      return _TpHandEval(
        category: 4,
        label: "Sequence",
        score: 4000000 + (seqTop * 10000),
      );
    }

    if (isFlush) {
      return _TpHandEval(
        category: 3,
        label: "Color",
        score: 3000000 + (r0 * 400) + (r1 * 20) + r2,
      );
    }

    if (r0 == r1) {
      return _TpHandEval(
        category: 2,
        label: "Pair",
        score: 2000000 + (r0 * 400) + r2,
      );
    }
    if (r1 == r2) {
      return _TpHandEval(
        category: 2,
        label: "Pair",
        score: 2000000 + (r1 * 400) + r0,
      );
    }

    return _TpHandEval(
      category: 1,
      label: "High Card",
      score: 1000000 + (r0 * 400) + (r1 * 20) + r2,
    );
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

  String _formatCoinLabel(int val) {
    if (_gte(val, 1000000)) {
      return "${(val / 1000000).toStringAsFixed(1)}M";
    }
    if (_gte(val, 1000)) {
      return "${val ~/ 1000}K";
    }
    return "$val";
  }

  String _rankStr(int rank) {
    if (rank == 14) return "A";
    if (rank == 13) return "K";
    if (rank == 12) return "Q";
    if (rank == 11) return "J";
    return "$rank";
  }

  String _suitStr(String suit) {
    if (suit == 'H') return "♥";
    if (suit == 'D') return "♦";
    if (suit == 'C') return "♣";
    return "♠";
  }

  /// Renders a realistic notched Casino Chip matching the video:
  /// 10 = Green, 100 = Blue, 500 = Purple, 1000 (1K) = Red
  Widget _buildCasinoChipWidget(
    int value, {
    double size = 40,
    bool isSelected = false,
    bool compact = false,
  }) {
    List<Color> chipColors;
    Color rimColor;
    if (value >= 1000) {
      // 1K -> Crimson Red
      chipColors = const [Color(0xFFF87171), Color(0xFFDC2626), Color(0xFF7F1D1D)];
      rimColor = const Color(0xFFFCA5A5);
    } else if (value >= 500) {
      // 500 -> Royal Purple
      chipColors = const [Color(0xFFC084FC), Color(0xFF7C3AED), Color(0xFF4C1D95)];
      rimColor = const Color(0xFFE9D5FF);
    } else if (value >= 100) {
      // 100 -> Sapphire Blue
      chipColors = const [Color(0xFF60A5FA), Color(0xFF2563EB), Color(0xFF1E3A8A)];
      rimColor = const Color(0xFFBFDBFE);
    } else {
      // 10 -> Emerald Green
      chipColors = const [Color(0xFF4ADE80), Color(0xFF16A34A), Color(0xFF14532D)];
      rimColor = const Color(0xFFBBF7D0);
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: chipColors,
          center: const Alignment(-0.25, -0.25),
        ),
        border: Border.all(
          color: isSelected ? const Color(0xFFFFD700) : Colors.white,
          width: isSelected ? 2.5 : 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: isSelected
                ? const Color(0xFFFFD700).withOpacity(0.9)
                : Colors.black.withOpacity(0.45),
            blurRadius: isSelected ? 10 : 3,
            offset: const Offset(0, 1.5),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _CasinoChipNotchPainter(notchColor: Colors.white),
        child: Center(
          child: Container(
            width: size * 0.68,
            height: size * 0.68,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black.withOpacity(0.28),
              border: Border.all(color: rimColor, width: 1.0),
            ),
            child: Center(
              child: compact
                  ? const SizedBox.shrink()
                  : Text(
                      _formatCoinLabel(value),
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: size * 0.24,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.3,
                        shadows: const [
                          Shadow(color: Colors.black87, blurRadius: 2),
                        ],
                      ),
                    ),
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
          colors: [Color(0xFFFEF9C3), Color(0xFFF59E0B), Color(0xFFB45309)],
          center: Alignment(-0.3, -0.3),
        ),
        border: Border.all(color: const Color(0xFFFEF08A), width: 1.2),
      ),
      child: Center(
        child: Text(
          "\$",
          style: TextStyle(
            color: const Color(0xFF78350F),
            fontSize: size * 0.56,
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
              onPressed: () {
                Navigator.pop(ctx);
              },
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
                "Today's Top Winners",
                style: TextStyle(
                    color: Color(0xFF4A2511),
                    fontSize: 16,
                    fontWeight: FontWeight.w900),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(_leaderboard.length, (i) {
              final row = _leaderboard[i];
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                      "+${row['win']}",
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
              onPressed: () {
                Navigator.pop(ctx);
              },
              child: const Text("Close",
                  style: TextStyle(
                      color: Color(0xFFD97706), fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isCountdownPhase =
        _phase == "ABOUT_TO_START" || _phase == "GUESSING";

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color(0xFF9C5D32),
              Color(0xFF6B3A19),
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: SafeArea(
          top: false,
          child: Stack(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 1. Top Illustrated TeenPatti Banner
                  _buildTopTeenPattiBanner(),

                  // 2. Round Number Strip
                  Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Color(0xFFC07A3E),
                          Color(0xFF8A4E1E),
                        ],
                      ),
                      border: Border(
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
                                color: Color(0xFFFEF08A), size: 15),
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
                          onTap: () {
                            Navigator.pop(context);
                          },
                          child: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: Color(0xFFFFFBEB),
                            size: 24,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 3. Warm Terracotta Wood Table Container (Matching Video Design)
                  Container(
                    margin: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                    padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xFFC68B5E),
                          Color(0xFFB57649),
                          Color(0xFF9C5D32),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color: const Color(0xFF22C55E), width: 2.2),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.45),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        // History Row & Trophy / Sound / Rules Buttons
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
                                              ? const Color(0xFFFACC15)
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
                                setState(() {
                                  _soundOn = !_soundOn;
                                });
                                if (_soundOn) {
                                  _playCoinSelectSound();
                                }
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

                        // 3 Betting Columns + Center Countdown Pill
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
                                padding: const EdgeInsets.fromLTRB(
                                    16, 6, 8, 6),
                                decoration: BoxDecoration(
                                  color: Colors.black.withOpacity(0.76),
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(
                                      color: const Color(0xFFFACC15),
                                      width: 1.6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _phase == "ABOUT_TO_START"
                                          ? "About To Start"
                                          : "Guessing Stage",
                                      style: const TextStyle(
                                        color: Color(0xFFFEF08A),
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

                  // 4. Bottom Wood Control Bar (Coin Balance + 4 Casino Chips [10, 100, 500, 1K] + Repeat)
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Color(0xFFB57649),
                          Color(0xFF7B441E),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      border: Border(
                        top: BorderSide(color: Color(0xFFD99B52), width: 1.2),
                      ),
                    ),
                    child: Row(
                      children: [
                        // Golden Coin Balance Pill
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF3E1C0A),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                                color: const Color(0xFFFACC15), width: 1.3),
                          ),
                          child: Row(
                            children: [
                              _buildGoldCoinIcon(size: 19),
                              const SizedBox(width: 5),
                              Text(
                                "$_coins",
                                style: const TextStyle(
                                  color: Color(0xFFFEF08A),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),

                        // 4 Selectable Colored Casino Chips (10, 100, 500, 1K)
                        Expanded(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: List.generate(_coinValues.length, (i) {
                              final int val = _coinValues[i];
                              final bool selected = _selectedCoinIndex == i;
                              return GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _selectedCoinIndex = i;
                                  });
                                  _playCoinSelectSound();
                                },
                                child: AnimatedScale(
                                  scale: selected ? 1.14 : 1.0,
                                  duration: const Duration(milliseconds: 120),
                                  child: _buildCasinoChipWidget(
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

                        // Repeat Button
                        GestureDetector(
                          onTap: _repeatLastBets,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 9),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [
                                  Color(0xFFFEF3C7),
                                  Color(0xFFF59E0B),
                                ],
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

              // Reveal Winner Banner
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
                        border: Border.all(
                            color: const Color(0xFFFACC15), width: 1.8),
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
                              color: Color(0xFFFEF08A),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          if (_gt(_lastWinAmount, 0)) ...[
                            const SizedBox(height: 2),
                            Text(
                              "Your Prize: +$_lastWinAmount Coins 🎉",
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

              // Flying Casino Chips Overlay
              ..._flyingCoins.map((f) {
                return TweenAnimationBuilder(
                  key: ValueKey("tp_fly_${f.id}"),
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  builder: (context, rawT, child) {
                    final double t = (rawT as num).toDouble();
                    final double curX =
                        f.startX + ((f.targetX - f.startX) * t);
                    final double curY = 0.88 - (0.34 * t);
                    return Positioned.fill(
                      child: IgnorePointer(
                        child: Align(
                          alignment: Alignment(curX, curY),
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: _buildCasinoChipWidget(f.value, size: 24, compact: true),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopTeenPattiBanner() {
    return Container(
      height: 86,
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color(0xFFDCFCE7),
            Color(0xFFFEF3C7),
            Color(0xFFFDE68A),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Left Gold Coins Stack Art
          Positioned(
            left: 14,
            bottom: 8,
            child: Row(
              children: [
                _buildGoldCoinIcon(size: 32),
                const SizedBox(width: 3),
                _buildGoldCoinIcon(size: 25),
              ],
            ),
          ),

          // Right Porcelain Teapot & Flower Art
          const Positioned(
            right: 14,
            bottom: 8,
            child: Row(
              children: [
                Icon(Icons.local_florist_rounded,
                    color: Color(0xFFEC4899), size: 24),
                SizedBox(width: 2),
                Icon(Icons.emoji_food_beverage_rounded,
                    color: Color(0xFF0D9488), size: 36),
              ],
            ),
          ),

          // Center Fanned 3 Aces + Bold TeenPatti Logo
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
                  border:
                      Border.all(color: const Color(0xFFFACC15), width: 1.8),
                ),
                child: const Text(
                  "TeenPatti",
                  style: TextStyle(
                    color: Color(0xFFFEF08A),
                    fontSize: 22,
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
          border: Border.all(color: const Color(0xFFFEF08A), width: 1.2),
        ),
        child: Icon(icon, color: Colors.white, size: 15),
      ),
    );
  }

  Widget _buildSpotColumn(int spotIndex) {
    final int potVal = _pots[spotIndex];
    final int myVal = _myBets[spotIndex];
    final List<_SpotCoin> landed = _spotCoins[spotIndex];
    final bool isWinner =
        _phase == "REVEAL" && _revealedColumns >= 3 && _winnerSpot == spotIndex;

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        _placeBetOnSpot(spotIndex);
      },
      child: Stack(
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
                  color: isWinner
                      ? const Color(0xFF9C5D32)
                      : const Color(0xFF9C5D32).withOpacity(0.92),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isWinner
                        ? const Color(0xFFFEF08A)
                        : const Color(0xFFFACC15).withOpacity(0.85),
                    width: isWinner ? 3.2 : 1.5,
                  ),
                  boxShadow: isWinner
                      ? [
                          BoxShadow(
                            color: const Color(0xFFFACC15)
                                .withOpacity(0.55 + (_winGlowCtrl.value * 0.4)),
                            blurRadius: 16,
                            spreadRadius: 2,
                          ),
                        ]
                      : [],
                ),
                child: child,
              );
            },
            child: Column(
              children: [
                // POT Banner (Matching Video Golden Strip)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 2.5),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFB46936), Color(0xFF7D431D)],
                    ),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                        color: const Color(0xFFFDE68A).withOpacity(0.65),
                        width: 0.8),
                  ),
                  child: Text(
                    "POT: $potVal",
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFFEF08A),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 3),

                // You: X Banner
                Text(
                  "You: $myVal",
                  style: TextStyle(
                    color: _gt(myVal, 0)
                        ? const Color(0xFF4ADE80)
                        : Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),

                // 3 Cards Area (Sequential Flip)
                _buildThreeCardsRow(spotIndex),

                const SizedBox(height: 6),

                // Landed Colorful Casino Chips Tray Area
                SizedBox(
                  height: 40,
                  width: double.infinity,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (isWinner)
                        const Icon(
                          Icons.auto_awesome,
                          color: Color(0xFFFEF08A),
                          size: 26,
                        ),
                      ...landed.map((c) {
                        return Transform.translate(
                          offset: Offset(c.dx, c.dy),
                          child: _buildCasinoChipWidget(
                            c.value,
                            size: 17,
                            compact: true,
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Top Circular Food/Drink Emblem (Kebab, Coffee, Cake)
          Positioned(
            top: 0,
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(
                  colors: [
                    Color(0xFFFFFBEB),
                    Color(0xFFFDE68A),
                  ],
                ),
                border: Border.all(
                  color: isWinner
                      ? const Color(0xFFFEF08A)
                      : const Color(0xFFD97706),
                  width: 2.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.3),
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
              if (!spotRevealed || _lt(cards.length, 3)) {
                return Container(
                  width: 28,
                  height: 48,
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDC2626),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.white, width: 1),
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
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(4),
                  border:
                      Border.all(color: const Color(0xFFD1D5DB), width: 0.9),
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

          // Hand Rank Ribbon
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
                  border:
                      Border.all(color: const Color(0xFFFEF08A), width: 1.0),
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

class _CasinoChipNotchPainter extends CustomPainter {
  final Color notchColor;
  const _CasinoChipNotchPainter({required this.notchColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final paint = Paint()
      ..color = notchColor.withOpacity(0.9)
      ..strokeWidth = size.width * 0.09
      ..strokeCap = StrokeCap.butt;

    for (int i = 0; i < 6; i++) {
      final double angle = (i * pi) / 3;
      final p1 = Offset(
        center.dx + cos(angle) * (radius * 0.72),
        center.dy + sin(angle) * (radius * 0.72),
      );
      final p2 = Offset(
        center.dx + cos(angle) * (radius * 0.96),
        center.dy + sin(angle) * (radius * 0.96),
      );
      canvas.drawLine(p1, p2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
