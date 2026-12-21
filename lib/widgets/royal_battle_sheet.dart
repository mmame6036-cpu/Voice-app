import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:audioplayers/audioplayers.dart';

class _RbCard {
  final int rank; // 2..14 (14 = A)
  final String suit; // 'S', 'H', 'D', 'C'

  const _RbCard({required this.rank, required this.suit});

  Map<String, dynamic> toMap() => {'rank': rank, 'suit': suit};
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

  const _RbLandedChip({
    required this.value,
    required this.dx,
    required this.dy,
    required this.angle,
  });
}

class _RbFlyingChip {
  final int id;
  final int value;
  final double startX;
  final double targetX;
  final double targetY;

  const _RbFlyingChip({
    required this.id,
    required this.value,
    required this.startX,
    required this.targetX,
    required this.targetY,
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
  static const Color kGold = Color(0xFFFFD700);
  static const Color kGoldLight = Color(0xFFFEF08A);
  static const Color kBgDark = Color(0xFF0B1328);
  static const Color kBlueBox = Color(0xFF2563EB);
  static const Color kRedBox = Color(0xFFDC2626);

  // 25s total cycle: 0-15s BETTING | 15-20s REVEALING | 20-25s SETTLEMENT
  static const int kBettingMs = 15000;
  static const int kRevealMs = 5000;
  static const int kSettlementMs = 5000;
  static const int kTotalCycleMs = kBettingMs + kRevealMs + kSettlementMs;

  final List<int> _chips = const [10, 100, 1000, 10000, 100000];
  int _selectedChip = 10;
  bool _soundOn = true;
  final Random _rng = Random();

  // Betting keys: 'blue', 'red', 'pair', 'color', 'sequence', 'pure_seq', 'set'
  final Map<String, int> _pots = {
    'blue': 0,
    'red': 0,
    'pair': 0,
    'color': 0,
    'sequence': 0,
    'pure_seq': 0,
    'set': 0,
  };
  final Map<String, int> _myBets = {
    'blue': 0,
    'red': 0,
    'pair': 0,
    'color': 0,
    'sequence': 0,
    'pure_seq': 0,
    'set': 0,
  };
  final Map<String, int> _pendingBets = {
    'blue': 0,
    'red': 0,
    'pair': 0,
    'color': 0,
    'sequence': 0,
    'pure_seq': 0,
    'set': 0,
  };
  final Map<String, List<_RbLandedChip>> _landedChips = {
    'blue': [],
    'red': [],
    'pair': [],
    'color': [],
    'sequence': [],
    'pure_seq': [],
    'set': [],
  };
  final List<_RbFlyingChip> _flyingChips = [];
  int _flightSeq = 0;

  String _resolvedUid = "";
  String _resolvedName = "Player";
  int _myCoins = 0;
  int _pendingCoinsSpend = 0;
  int _serverOffsetMs = 0;

  int _roundNumber = 1;
  String _phase = "BETTING";
  int _remainingSec = 15;
  int _revealedSideCount = 0; // 0 -> 1 (blue) -> 2 (both)

  List<_RbCard> _blueCards = [];
  List<_RbCard> _redCards = [];
  _RbHandEval? _blueEval;
  _RbHandEval? _redEval;
  String _winnerSide = ""; // 'blue' or 'red'
  Set<String> _winningKeys = {};

  List<String> _history = [];
  List<Map<String, dynamic>> _topWinners = [];
  int _lastSettledWin = 0;
  int _lastSettledRound = -1;
  bool _isSettling = false;
  String _tickerText = "Welcome to Royal Battle! Pick BLUE, RED or Bonus Hands!";

  StreamSubscription? _userSub;
  StreamSubscription? _metaSub;
  StreamSubscription? _roundSub;
  StreamSubscription? _myBetSub;
  Timer? _clockTimer;
  Timer? _revealTimer;
  Future<void> _betQueue = Future.value();
  AudioPlayer? _winAudioPlayer;
  late AnimationController _glowCtrl;

  DocumentReference<Map<String, dynamic>> get _globalDoc =>
      FirebaseFirestore.instance.collection('games').doc('royal_battle_global');

  DocumentReference<Map<String, dynamic>> _roundDoc(int roundNum) =>
      _globalDoc.collection('rounds').doc('round_$roundNum');

  int get _syncedNowMs =>
      DateTime.now().millisecondsSinceEpoch + _serverOffsetMs;
  int get _effectiveCoins => max(0, _myCoins - _pendingCoinsSpend);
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

    _initIdentity();
    _syncServerTimeOffset();
    _listenGlobalMeta();
    _syncToCurrentRound();
    _clockTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) _syncToCurrentRound();
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _revealTimer?.cancel();
    _userSub?.cancel();
    _metaSub?.cancel();
    _roundSub?.cancel();
    _myBetSub?.cancel();
    _winAudioPlayer?.dispose();
    _glowCtrl.dispose();
    super.dispose();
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
        setState(() {
          _myCoins = (d['coins'] as num?)?.toInt() ?? 0;
          final n = (d['name'] ?? '').toString().trim();
          if (n.isNotEmpty) _resolvedName = n;
        });
      });
    }
  }

  Future<void> _syncServerTimeOffset() async {
    try {
      final int t0 = DateTime.now().millisecondsSinceEpoch;
      final tag = _resolvedUid.isNotEmpty
          ? _resolvedUid
          : "anon_${_rng.nextInt(999999)}";
      final probe = _globalDoc.collection('clock_probes').doc(tag);
      await probe.set({'ts': FieldValue.serverTimestamp()});
      final snap = await probe.get();
      final int t1 = DateTime.now().millisecondsSinceEpoch;
      final Timestamp? serverTs = snap.data()?['ts'] as Timestamp?;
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
      final List<String> next = [];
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
    final isFlush = sorted[0].suit == sorted[1].suit &&
        sorted[1].suit == sorted[2].suit;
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
          category: 3,
          label: "Color",
          score: 3000000 + r0 * 400 + r1 * 20 + r2);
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

  void _syncToCurrentRound() {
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
      _roundNumber = calcRound;
      for (final k in _pots.keys) {
        _pots[k] = 0;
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

      _subscribeRoundDoc(calcRound);
      _subscribeMyBetDoc(calcRound);
    }

    if (mounted &&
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
  }

  void _triggerSequentialReveal(
      int roundNum, String winner, Set<String> winKeys) {
    _revealTimer?.cancel();
    setState(() => _revealedSideCount = 1);
    _revealTimer = Timer(const Duration(milliseconds: 650), () {
      if (!mounted || _roundNumber != roundNum) return;
      setState(() {
        _revealedSideCount = 2;
        _tickerText =
            "Congratulations to ${winner.toUpperCase()} winners this round!";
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
      for (final k in _pots.keys) {
        final nextVal = (d['pot_$k'] as num?)?.toInt() ?? 0;
        if (_phase == "BETTING" && nextVal > _effectivePot(k)) {
          _launchChipVisual(k, _selectedChip, fromOther: true);
        }
        _pots[k] = nextVal;
      }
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
        for (final k in _myBets.keys) {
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

  Future<void> _settleFromFirestore(
      int roundNum, Set<String> winKeys) async {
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
          if (amt > 0) {
            totalWin += (amt * _multiplierForKey(k)).round();
          }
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
          setState(() => _lastSettledWin = credited);
          if (_soundOn) _playWinSound();
        }
      }
    } catch (_) {
    } finally {
      _isSettling = false;
    }
  }

  void _playWinSound() {
    Future.microtask(() async {
      try {
        _winAudioPlayer ??= AudioPlayer();
        await _winAudioPlayer!.stop();
        await _winAudioPlayer!.play(AssetSource('sounds/Five_win.mp3'));
      } catch (_) {}
    });
  }

  void _launchChipVisual(String key, int chipVal,
      {bool fromOther = false}) {
    if (!mounted) return;
    _flightSeq += 1;
    final id = _flightSeq;

    double targetX = 0.0;
    double targetY = 0.42;
    if (key == 'blue') {
      targetX = -0.45 + (_rng.nextDouble() * 0.28 - 0.14);
      targetY = 0.34;
    } else if (key == 'red') {
      targetX = 0.45 + (_rng.nextDouble() * 0.28 - 0.14);
      targetY = 0.34;
    } else {
      final order = ['pair', 'color', 'sequence', 'pure_seq', 'set'];
      final idx = order.indexOf(key);
      targetX = -0.78 + (idx * 0.39);
      targetY = 0.60;
    }

    final startX = fromOther ? (_rng.nextBool() ? -0.95 : 0.95) : 0.0;
    setState(() {
      if (_flyingChips.length > 18) _flyingChips.removeAt(0);
      _flyingChips.add(_RbFlyingChip(
        id: id,
        value: chipVal,
        startX: startX,
        targetX: targetX,
        targetY: targetY,
      ));
    });

    Future.delayed(const Duration(milliseconds: 240), () {
      if (!mounted) return;
      setState(() {
        _flyingChips.removeWhere((c) => c.id == id);
        final list = _landedChips[key];
        if (list != null) {
          list.add(_RbLandedChip(
            value: chipVal,
            dx: (_rng.nextDouble() * 44) - 22,
            dy: (_rng.nextDouble() * 20) - 10,
            angle: (_rng.nextDouble() * 0.6) - 0.3,
          ));
          if (list.length > 26) list.removeAt(0);
        }
      });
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
    _launchChipVisual(key, betVal);

    setState(() {
      _pendingCoinsSpend += betVal;
      _pendingBets[key] = (_pendingBets[key] ?? 0) + betVal;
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

  Color _chipColor(int val) {
    if (val >= 100000) return const Color(0xFF1D4ED8);
    if (val >= 10000) return const Color(0xFF7C3AED);
    if (val >= 1000) return const Color(0xFFDB2777);
    if (val >= 100) return const Color(0xFF9333EA);
    return const Color(0xFFF59E0B);
  }

  Widget _buildChipBadge(int value,
      {double size = 46, bool selected = false, bool compact = false}) {
    final c = _chipColor(value);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [Colors.white.withOpacity(0.8), c, Color.lerp(c, Colors.black, 0.45)!],
          center: const Alignment(-0.2, -0.25),
        ),
        border: Border.all(
          color: selected ? kGoldLight : Colors.white70,
          width: selected ? 2.6 : 1.4,
        ),
        boxShadow: [
          if (selected)
            BoxShadow(color: kGold.withOpacity(0.85), blurRadius: 10),
        ],
      ),
      child: Center(
        child: compact
            ? const SizedBox.shrink()
            : Text(
                _fmtShort(value),
                style: TextStyle(
                  color: Colors.white,
                  fontSize: size * 0.24,
                  fontWeight: FontWeight.w900,
                  shadows: const [Shadow(color: Colors.black, blurRadius: 2)],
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
                        color: const Color(0xFF1E3A8A),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: Colors.white70, width: 1.1),
                      ),
                      child: const Center(
                        child: Icon(Icons.auto_awesome,
                            color: Color(0xFF60A5FA), size: 14),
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
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                          color: isBlue
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFFF87171),
                          width: 1.2),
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
                      color: const Color(0xFF111827).withOpacity(0.9),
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
    final chips = _landedChips[key] ?? [];
    return Expanded(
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
                  tint.withOpacity(isWin ? 0.95 : 0.78),
                  Color.lerp(tint, Colors.black, 0.35)!,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isWin ? kGoldLight : Colors.white24,
                width: isWin ? 2.6 : 1.0,
              ),
              boxShadow: isWin
                  ? [
                      BoxShadow(
                        color:
                            kGold.withOpacity(0.45 + _glowCtrl.value * 0.4),
                        blurRadius: 12,
                      )
                    ]
                  : [],
            ),
            child: child,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              ...chips.map((c) => Transform.translate(
                    offset: Offset(c.dx, c.dy + 6),
                    child: _buildChipBadge(c.value, size: 18, compact: true),
                  )),
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.32),
                      borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(9)),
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
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      shadows: [Shadow(color: Colors.black87, blurRadius: 4)],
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
    final chips = _landedChips[key] ?? [];
    return Expanded(
      child: GestureDetector(
        onTap: () => _placeBet(key),
        child: Container(
          height: 68,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: isWin
                ? const Color(0xFF1D4ED8)
                : const Color(0xFF1E3A8A).withOpacity(0.85),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isWin ? kGoldLight : const Color(0xFF38BDF8).withOpacity(0.45),
              width: isWin ? 2.2 : 1.0,
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              ...chips.take(10).map((c) => Transform.translate(
                    offset: Offset(c.dx * 0.4, c.dy * 0.4),
                    child: _buildChipBadge(c.value, size: 14, compact: true),
                  )),
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 1.5),
                    color: Colors.black38,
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
      color: Colors.black.withOpacity(0.82),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(_lastSettledWin > 0 ? "🥳" : "😢",
                  style: const TextStyle(fontSize: 44)),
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
              color: const Color(0xFFD97706),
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
                        child:
                            Icon(Icons.person, color: Colors.white, size: 18),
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

  @override
  Widget build(BuildContext context) {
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
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 1. Header Bar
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
                            color: Colors.white70,
                            size: 21,
                          ),
                          onPressed: () =>
                              setState(() => _soundOn = !_soundOn),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded,
                              color: Colors.white, size: 22),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                  ),

                  // 2. Blue vs Red Character & Cards Arena
                  Container(
                    height: 112,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFF1E3A8A), Color(0xFF991B1B)],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ),
                    ),
                    child: Row(
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(left: 8),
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
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.black87,
                                border:
                                    Border.all(color: kGoldLight, width: 2.0),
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
                          padding: EdgeInsets.only(right: 8),
                          child: Text("👸", style: TextStyle(fontSize: 38)),
                        ),
                      ],
                    ),
                  ),

                  // Ticker bar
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

                  // 3. History Strip
                  Container(
                    height: 26,
                    margin: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: Colors.black45,
                      borderRadius: BorderRadius.circular(13),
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

                  // 4. Betting Grid (BLUE/RED + 5 Side Bets)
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

                  // 5. Bottom Coins & 5 Notched Chips
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.monetization_on,
                                color: kGold, size: 18),
                            const SizedBox(width: 5),
                            Text(
                              "$_effectiveCoins",
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(Icons.add_circle,
                                color: kGold, size: 16),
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
                                setState(() => _selectedChip = val);
                              },
                              child: AnimatedScale(
                                scale: sel ? 1.15 : 1.0,
                                duration: const Duration(milliseconds: 120),
                                child: _buildChipBadge(val,
                                    size: 46, selected: sel),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // Flying chips overlay
              ..._flyingChips.map((f) {
                return TweenAnimationBuilder<double>(
                  key: ValueKey("rb_fly_${f.id}"),
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  builder: (ctx, t, child) {
                    final cx = f.startX + (f.targetX - f.startX) * t;
                    final cy = 0.88 + (f.targetY - 0.88) * t;
                    return Positioned.fill(
                      child: IgnorePointer(
                        child: Align(
                          alignment: Alignment(cx, cy),
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: _buildChipBadge(f.value, size: 24, compact: true),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }
}
