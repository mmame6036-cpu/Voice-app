import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:audioplayers/audioplayers.dart';

class _LandedChip {
  final int value;
  final double dx;
  final double dy;
  final double angle;

  const _LandedChip({
    required this.value,
    required this.dx,
    required this.dy,
    required this.angle,
  });
}

class _FlyingCoin {
  final int id;
  final int value;
  final String targetSide;
  final double startX;
  final double targetX;
  final double targetY;

  const _FlyingCoin({
    required this.id,
    required this.value,
    required this.targetSide,
    required this.startX,
    required this.targetX,
    required this.targetY,
  });
}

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

class _DragonTigerSheetState extends State<DragonTigerSheet>
    with TickerProviderStateMixin {
  static const Color kGold = Color(0xFFFFD700);
  static const Color kGoldLight = Color(0xFFFEF08A);
  static const Color kGoldBorder = Color(0xFFD49B42);
  static const Color kDragonRed = Color(0xFFDC2626);
  static const Color kTigerBlue = Color(0xFF2563EB);
  static const Color kTieGreen = Color(0xFF16A34A);

  // 22s total cycle: 0-15s BETTING | 15-18s REVEALING | 18-22s SETTLEMENT
  static const int kBettingDurationMs = 15000;
  static const int kRevealDurationMs = 3000;
  static const int kSettlementDurationMs = 4000;
  static const int kTotalCycleMs =
      kBettingDurationMs + kRevealDurationMs + kSettlementDurationMs;

  final List<int> _chips = const [
    100,
    500,
    1000,
    2000,
    5000,
    10000,
    50000,
    100000,
    1000000
  ];
  int _selectedChip = 100;
  final Random _rng = Random();

  String _resolvedUid = "";
  String _resolvedName = "Player";
  int _resolvedNumericId = 0;

  int _myCoins = 0;
  int _remainingSec = 15;
  int _pingMs = 128;
  int _serverOffsetMs = 0;

  int _roundNumber = 1;
  String _roundId = "";
  String _phase = "BETTING";

  int _potDragon = 0;
  int _potTie = 0;
  int _potTiger = 0;

  int _myBetDragon = 0;
  int _myBetTie = 0;
  int _myBetTiger = 0;

  // Per-round pending trackers to prevent cross-round bleed
  int _pendingCoinsSpend = 0;
  int _pendingDragon = 0;
  int _pendingTie = 0;
  int _pendingTiger = 0;
  String _bettingLockedRoundId = "";

  Future<void> _betSerialQueue = Future.value();
  int _betSeq = 0;
  String _recordedTaskRoundId = "";

  int _prevBetDragon = 0;
  int _prevBetTie = 0;
  int _prevBetTiger = 0;

  final List<_LandedChip> _dragonChips = [];
  final List<_LandedChip> _tieChips = [];
  final List<_LandedChip> _tigerChips = [];
  final List<_FlyingCoin> _flyingCoins = [];
  int _flightSeq = 0;

  Map<String, dynamic>? _dragonCard;
  Map<String, dynamic>? _tigerCard;
  String? _winner;
  List<Map<String, dynamic>> _topWinners = [];
  List<String> _history = [];

  int _lastSettledWin = 0;
  int _pendingWinCredit = 0;
  String _pendingWinRoundId = "";
  String? _winToastText;
  Timer? _winToastTimer;
  String _lastSettledRound = "";
  String? _statusBanner;
  String _lastResolvedOutcomeRound = "";
  bool _isSettlingMyBet = false;

  StreamSubscription? _roundDocSub;
  StreamSubscription? _metaDocSub;
  StreamSubscription? _userSub;
  StreamSubscription? _myBetSub;
  Timer? _clockTimer;
  Timer? _bannerTimer;

  late AnimationController _pulseCtrl;
  late AnimationController _arenaAnimCtrl;
  AudioPlayer? _winAudioPlayer;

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

  int get _effectivePotDragon => _potDragon + _pendingDragon;
  int get _effectivePotTie => _potTie + _pendingTie;
  int get _effectivePotTiger => _potTiger + _pendingTiger;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..repeat(reverse: true);

    _arenaAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();

    _initPlayerIdentity();
    _syncServerTimeOffset();
    _listenToGlobalMeta();
    _syncToCurrentGlobalRound();
    _startMasterClock();
  }

  Future<void> _syncServerTimeOffset() async {
    try {
      // Read existing server time without creating write contention on a single global doc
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
          // Only clear _pendingWinCredit when the DB coins actually increased
          // (or when we're no longer in the winning round)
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

  void _listenToGlobalMeta() {
    _metaDocSub = _globalGameDoc.snapshots().listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final d = snap.data()!;
      final rawHist = d['history'];
      final List<String> nextHist = [];
      if (rawHist is Iterable) {
        for (final item in rawHist) {
          nextHist.add(item.toString());
        }
      }
      setState(() {
        _history = nextHist;
      });
    });
  }

  // Deterministic outcome for any round so ALL users see the exact same card & winner instantaneously
  // with ZERO delay even if Firestore is slow or contended.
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
    const suits = ['S', 'H', 'D', 'C'];
    final String dSuit = suits[outcomeRng.nextInt(4)];
    final String tSuit = suits[outcomeRng.nextInt(4)];

    int dRank;
    int tRank;
    String winnerSide;
    String historyCode;

    if (forceTie) {
      dRank = outcomeRng.nextInt(13) + 1;
      tRank = dRank;
      winnerSide = 'tie';
      historyCode = 'Tie';
    } else {
      final bool dragonWins = outcomeRng.nextBool();
      if (dragonWins) {
        tRank = outcomeRng.nextInt(12) + 1;
        dRank = tRank + 1 + outcomeRng.nextInt(13 - tRank);
        winnerSide = 'dragon';
        historyCode = 'D';
      } else {
        dRank = outcomeRng.nextInt(12) + 1;
        tRank = dRank + 1 + outcomeRng.nextInt(13 - dRank);
        winnerSide = 'tiger';
        historyCode = 'T';
      }
    }

    return {
      'dragonCard': {'rank': dRank, 'suit': dSuit},
      'tigerCard': {'rank': tRank, 'suit': tSuit},
      'winner': winnerSide,
      'historyCode': historyCode,
    };
  }

  void _syncToCurrentGlobalRound() {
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

    final int calcRemSec = (remMs / 1000).ceil().clamp(0, 15);
    final String nextRoundId = "round_$calcRoundNum";
    final bool roundChanged = nextRoundId != _roundId;

    if (roundChanged) {
      final int prevTotal =
          _effectiveMyDragon + _effectiveMyTie + _effectiveMyTiger;
      if (prevTotal > 0) {
        _prevBetDragon = _effectiveMyDragon;
        _prevBetTie = _effectiveMyTie;
        _prevBetTiger = _effectiveMyTiger;
      }

      _roundNumber = calcRoundNum;
      _roundId = nextRoundId;
      _bettingLockedRoundId = "";
      _potDragon = 0;
      _potTie = 0;
      _potTiger = 0;
      _myBetDragon = 0;
      _myBetTie = 0;
      _myBetTiger = 0;
      _pendingDragon = 0;
      _pendingTie = 0;
      _pendingTiger = 0;
      _dragonCard = null;
      _tigerCard = null;
      _winner = null;
      _topWinners = [];
      _lastSettledWin = 0;
      if (_pendingWinRoundId != nextRoundId) {
        _pendingWinCredit = 0;
        _pendingWinRoundId = "";
      }
      _dragonChips.clear();
      _tieChips.clear();
      _tigerChips.clear();
      _flyingCoins.clear();

      _subscribeToRoundDoc(calcRoundNum);
      _subscribeToMyRoundBet(nextRoundId);
    }

    final bool shouldRebuild =
        roundChanged || calcPhase != _phase || calcRemSec != _remainingSec;

    if (shouldRebuild && mounted) {
      setState(() {
        _phase = calcPhase;
        _remainingSec = calcRemSec;
      });
    } else {
      _phase = calcPhase;
      _remainingSec = calcRemSec;
    }

    // As soon as REVEALING or SETTLEMENT begins, reveal immediately (0ms delay!)
    if (calcPhase == "REVEALING" || calcPhase == "SETTLEMENT") {
      if (_winner == null) {
        final outcome = _computeDeterministicOutcome(calcRoundNum);
        if (mounted) {
          setState(() {
            _dragonCard =
                Map<String, dynamic>.from(outcome['dragonCard'] as Map);
            _tigerCard = Map<String, dynamic>.from(outcome['tigerCard'] as Map);
            _winner = outcome['winner'].toString();
          });
        }
        _persistOutcomeAndHistory(calcRoundNum, outcome);
      }
      if (_winner != null && _winner!.isNotEmpty) {
        _settleMyBetIfNeeded(nextRoundId, _winner!);
      }
    }
  }

  void _subscribeToRoundDoc(int roundNum) {
    _roundDocSub?.cancel();
    _roundDocSub = _roundDocRef(roundNum).snapshots().listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
      final d = snap.data()!;
      final int nextPotD = (d['potDragon'] as num?)?.toInt() ?? 0;
      final int nextPotTie = (d['potTie'] as num?)?.toInt() ?? 0;
      final int nextPotT = (d['potTiger'] as num?)?.toInt() ?? 0;

      if (_phase == "BETTING") {
        if (nextPotD > _potDragon + _pendingDragon) {
          _launchFlyingCoin(
              "dragon", _nearestChipValue(nextPotD - (_potDragon + _pendingDragon)),
              fromOtherPlayer: true);
        }
        if (nextPotTie > _potTie + _pendingTie) {
          _launchFlyingCoin(
              "tie", _nearestChipValue(nextPotTie - (_potTie + _pendingTie)),
              fromOtherPlayer: true);
        }
        if (nextPotT > _potTiger + _pendingTiger) {
          _launchFlyingCoin(
              "tiger", _nearestChipValue(nextPotT - (_potTiger + _pendingTiger)),
              fromOtherPlayer: true);
        }
      }

      final List<Map<String, dynamic>> nextWinners = [];
      if (d['topWinners'] is Iterable) {
        for (final w in (d['topWinners'] as Iterable)) {
          if (w is Map) nextWinners.add(Map<String, dynamic>.from(w));
        }
      }

      setState(() {
        _potDragon = nextPotD;
        _potTie = nextPotTie;
        _potTiger = nextPotT;
        if (d['dragonCard'] is Map) {
          _dragonCard = Map<String, dynamic>.from(d['dragonCard'] as Map);
        }
        if (d['tigerCard'] is Map) {
          _tigerCard = Map<String, dynamic>.from(d['tigerCard'] as Map);
        }
        final String? wSide = d['winner']?.toString();
        if (wSide != null && wSide.isNotEmpty) {
          _winner = wSide;
        }
        if (nextWinners.isNotEmpty) {
          _topWinners = nextWinners;
        }
      });
    });
  }

  int _nearestChipValue(int amount) {
    if (amount >= 1000000) return 1000000;
    if (amount >= 100000) return 100000;
    if (amount >= 50000) return 50000;
    if (amount >= 10000) return 10000;
    if (amount >= 5000) return 5000;
    if (amount >= 2000) return 2000;
    if (amount >= 1000) return 1000;
    if (amount >= 500) return 500;
    return 100;
  }

  void _subscribeToMyRoundBet(String roundId) {
    _myBetSub?.cancel();
    if (_resolvedUid.isEmpty || roundId.isEmpty) return;

    _myBetSub = _globalGameDoc
        .collection('rounds')
        .doc(roundId)
        .collection('bets')
        .doc(_resolvedUid)
        .snapshots()
        .listen((snap) {
      if (!mounted || !snap.exists || snap.data() == null) return;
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
          _showWinToast(won);
        }
      });
    });
  }

  void _showWinToast(int won) {
    _winToastText = "🎉 You Won +${_formatNumExact(won)} Coins!";
    _winToastTimer?.cancel();
    _winToastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _winToastText = null);
    });
    _playWinSound();
  }

  void _startMasterClock() {
    _clockTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      _syncToCurrentGlobalRound();
      if (_syncedNowMs % 2000 < 250) {
        setState(() {
          _pingMs = 110 + _rng.nextInt(28);
        });
      }
    });
  }

  Future<void> _persistOutcomeAndHistory(
      int roundNum, Map<String, dynamic> outcome) async {
    final String rKey = "round_$roundNum";
    if (_lastResolvedOutcomeRound == rKey) return;
    _lastResolvedOutcomeRound = rKey;

    try {
      final roundRef = _roundDocRef(roundNum);
      await roundRef.set({
        'roundNumber': roundNum,
        'dragonCard': outcome['dragonCard'],
        'tigerCard': outcome['tigerCard'],
        'winner': outcome['winner'],
        'resolvedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      final metaSnap = await _globalGameDoc.get();
      final int lastRound =
          (metaSnap.data()?['lastResolvedRound'] as num?)?.toInt() ?? 0;
      if (roundNum > lastRound) {
        final List<String> hist = [];
        final rawHist = metaSnap.data()?['history'];
        if (rawHist is Iterable) {
          for (final h in rawHist) {
            hist.add(h.toString());
          }
        }
        hist.insert(0, outcome['historyCode'].toString());
        if (hist.length > 18) hist.removeRange(18, hist.length);
        await _globalGameDoc.set({
          'lastResolvedRound': roundNum,
          'history': hist,
        }, SetOptions(merge: true));
      }
    } catch (_) {}
  }

  Future<void> _settleMyBetIfNeeded(String roundId, String winnerSide) async {
    if (_isSettlingMyBet || _resolvedUid.isEmpty || roundId.isEmpty) return;
    if (_lastSettledRound == roundId) return;

    _isSettlingMyBet = true;
    try {
      // Wait for queued bets of this round to finish writing to Firestore
      await _betSerialQueue;

      final roundRef = _globalGameDoc.collection('rounds').doc(roundId);
      final betRef = roundRef.collection('bets').doc(_resolvedUid);
      final userRef =
          FirebaseFirestore.instance.collection('users').doc(_resolvedUid);

      int creditedWin = 0;

      await FirebaseFirestore.instance.runTransaction((tx) async {
        final betSnap = await tx.get(betRef);
        if (!betSnap.exists || betSnap.data() == null) {
          return;
        }
        final betData = betSnap.data()!;
        if (betData['paid'] == true) {
          creditedWin = (betData['wonAmount'] as num?)?.toInt() ?? 0;
          return;
        }

        // STRICTLY use Firestore-confirmed bets to prevent double-crediting or ghost payouts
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
      if (creditedWin > 0) {
        // Update topWinners outside the user balance transaction to avoid contention
        roundRef.set({
          'topWinners': FieldValue.arrayUnion([
            {
              'uid': _resolvedUid,
              'name': _resolvedName,
              'wonAmount': creditedWin,
            }
          ]),
        }, SetOptions(merge: true)).catchError((_) {});

        if (mounted) {
          setState(() {
            _lastSettledWin = creditedWin;
            _pendingWinCredit = creditedWin;
            _pendingWinRoundId = roundId;
            _showWinToast(creditedWin);
          });
        }
      }
    } catch (_) {
    } finally {
      _isSettlingMyBet = false;
    }
  }

  void _playWinSound() {
    Future.microtask(() async {
      try {
        _winAudioPlayer ??= AudioPlayer();
        await _winAudioPlayer!.stop();
        await _winAudioPlayer!.setVolume(1.0);
        try {
          await _winAudioPlayer!.play(AssetSource('sounds/Five_win.mp3'));
        } catch (_) {
          await _winAudioPlayer!.play(AssetSource('sounds/five_win.mp3'));
        }
      } catch (_) {}
    });
  }

  void _showNotice(String text) {
    if (!mounted) return;
    _bannerTimer?.cancel();
    setState(() => _statusBanner = text);
    _bannerTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _statusBanner = null);
    });
  }

  void _launchFlyingCoin(String side, int chipValue,
      {bool fromOtherPlayer = false}) {
    if (!mounted) return;
    _flightSeq += 1;
    final int id = _flightSeq;

    double targetX = 0.0;
    if (side == "dragon") {
      targetX = -0.66 + ((_rng.nextDouble() * 0.20) - 0.10);
    } else if (side == "tiger") {
      targetX = 0.66 + ((_rng.nextDouble() * 0.20) - 0.10);
    } else {
      targetX = (_rng.nextDouble() * 0.18) - 0.09;
    }

    double startX = 0.0;
    if (fromOtherPlayer) {
      startX = _rng.nextBool() ? -0.92 : 0.92;
    } else {
      final int idx = _chips.indexOf(chipValue);
      if (idx >= 0) {
        startX = (-0.70 + (idx / (_chips.length - 1)) * 1.40).clamp(-0.85, 0.85);
      }
    }

    final flight = _FlyingCoin(
      id: id,
      value: chipValue,
      targetSide: side,
      startX: startX,
      targetX: targetX,
      targetY: 0.24 + ((_rng.nextDouble() * 0.16) - 0.08),
    );

    setState(() {
      if (_flyingCoins.length > 18) _flyingCoins.removeAt(0);
      _flyingCoins.add(flight);
    });

    Future.delayed(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      setState(() {
        _flyingCoins.removeWhere((item) => item.id == id);
        final landed = _LandedChip(
          value: chipValue,
          dx: (_rng.nextDouble() * 40) - 20,
          dy: (_rng.nextDouble() * 30) - 15,
          angle: (_rng.nextDouble() * 0.5) - 0.25,
        );
        if (side == "dragon") {
          _dragonChips.add(landed);
          if (_dragonChips.length > 28) _dragonChips.removeAt(0);
        } else if (side == "tie") {
          _tieChips.add(landed);
          if (_tieChips.length > 28) _tieChips.removeAt(0);
        } else {
          _tigerChips.add(landed);
          if (_tigerChips.length > 28) _tigerChips.removeAt(0);
        }
      });
    });
  }

  String _getDailyResetCycleKey() {
    final cycleNow = DateTime.now().toUtc().add(const Duration(hours: 6));
    return "${cycleNow.year}-${cycleNow.month.toString().padLeft(2, '0')}-${cycleNow.day.toString().padLeft(2, '0')}";
  }

  void _placeBet(String side, {int? customAmount}) {
    if (_roundId.isEmpty) {
      _syncToCurrentGlobalRound();
      return;
    }
    if (_phase != "BETTING" ||
        _remainingSec <= 1 ||
        _bettingLockedRoundId == _roundId) {
      _bettingLockedRoundId = _roundId;
      _showNotice("Betting closed! Wait for next round.");
      return;
    }
    if (_resolvedUid.isEmpty) {
      _showNotice("Please sign in to play.");
      return;
    }

    final int betAmount = customAmount ?? _selectedChip;
    if (betAmount <= 0) return;

    if (_effectiveCoins < betAmount) {
      _showNotice("Insufficient coins balance!");
      return;
    }

    final String targetRound = _roundId;
    HapticFeedback.lightImpact();
    _launchFlyingCoin(side, _nearestChipValue(betAmount));

    _betSeq += 1;
    final String txKey =
        "${targetRound}_${_resolvedUid}_${_betSeq}_${DateTime.now().microsecondsSinceEpoch}";

    setState(() {
      _pendingCoinsSpend += betAmount;
      if (side == "dragon") _pendingDragon += betAmount;
      if (side == "tie") _pendingTie += betAmount;
      if (side == "tiger") _pendingTiger += betAmount;
    });

    final bool shouldCountRoundForTask = _recordedTaskRoundId != targetRound;
    if (shouldCountRoundForTask) _recordedTaskRoundId = targetRound;

    _betSerialQueue = _betSerialQueue.then((_) async {
      try {
        final db = FirebaseFirestore.instance;
        final userRef = db.collection('users').doc(_resolvedUid);
        final roundRef = _globalGameDoc.collection('rounds').doc(targetRound);
        final betRef = roundRef.collection('bets').doc(_resolvedUid);
        final String cycleKey = _getDailyResetCycleKey();

        await db.runTransaction((tx) async {
          final userSnap = await tx.get(userRef);
          final uData = userSnap.data() ?? <String, dynamic>{};
          final int liveDbCoins = (uData['coins'] as num?)?.toInt() ?? 0;

          if (liveDbCoins < betAmount) {
            throw Exception("Insufficient coins balance!");
          }

          final betSnap = await tx.get(betRef);
          final bData = betSnap.data() ?? <String, dynamic>{};
          final List appliedKeys =
              bData['appliedBetKeys'] is List ? bData['appliedBetKeys'] as List : [];
          if (appliedKeys.contains(txKey)) return;

          final Map<String, dynamic> userUpdates = {
            'coins': liveDbCoins - betAmount,
          };
          if (shouldCountRoundForTask) {
            final String storedDate =
                (uData['playedDragonDate'] ?? '').toString();
            final int prevPlays = storedDate == cycleKey
                ? ((uData['todayDragonPlays'] as num?)?.toInt() ?? 0)
                : 0;
            userUpdates['playedDragonDate'] = cycleKey;
            userUpdates['todayDragonPlays'] = prevPlays + 1;
          }
          tx.set(userRef, userUpdates, SetOptions(merge: true));

          final Map<String, dynamic> betUpdates = {
            'uid': _resolvedUid,
            'name': _resolvedName,
            'numericId': _resolvedNumericId,
            'roomId': widget.roomId,
            'appliedBetKeys': FieldValue.arrayUnion([txKey]),
            'updatedAt': FieldValue.serverTimestamp(),
          };
          if (bData['paid'] != true) betUpdates['paid'] = false;
          betUpdates[side] = FieldValue.increment(betAmount);
          tx.set(betRef, betUpdates, SetOptions(merge: true));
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
              if (side == "tie") _pendingTie = max(0, _pendingTie - betAmount);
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
              }
              if (side == "tie") _pendingTie = max(0, _pendingTie - betAmount);
              if (side == "tiger") {
                _pendingTiger = max(0, _pendingTiger - betAmount);
              }
            }
          });
          final msg = e.toString().replaceFirst('Exception: ', '');
          _showNotice(msg.isNotEmpty ? msg : "Bet failed, please try again.");
        }
      }
    });
  }

  void _repeatPreviousRound() {
    if (_phase != "BETTING" || _remainingSec <= 1) {
      _showNotice("Wait for betting time to repeat.");
      return;
    }
    final int needed = _prevBetDragon + _prevBetTie + _prevBetTiger;
    if (needed <= 0) {
      _showNotice("No previous round bet to repeat.");
      return;
    }
    if (_effectiveCoins < needed) {
      _showNotice("Insufficient coins to repeat!");
      return;
    }
    if (_prevBetDragon > 0) _placeBet("dragon", customAmount: _prevBetDragon);
    if (_prevBetTie > 0) _placeBet("tie", customAmount: _prevBetTie);
    if (_prevBetTiger > 0) _placeBet("tiger", customAmount: _prevBetTiger);
  }

  void _openRulesDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1F120D),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: kGoldBorder, width: 1.5),
        ),
        title: const Row(
          children: [
            Icon(Icons.help_outline, color: kGold),
            SizedBox(width: 8),
            Text(
              "Dragon vs Tiger Rules",
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: const Text(
          "1. Select a diamond chip and tap Dragon, Tie, or Tiger during the 15s countdown.\n\n"
          "2. Two cards are drawn (A=1 up to K=13). Higher card wins!\n"
          "   • Dragon Wins: X2 Payout\n"
          "   • Tiger Wins: X2 Payout\n"
          "   • Tie (Equal Ranks): X22 Payout",
          style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.45),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kGoldBorder),
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Got It",
                style: TextStyle(
                    color: Colors.black, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _roundDocSub?.cancel();
    _metaDocSub?.cancel();
    _userSub?.cancel();
    _myBetSub?.cancel();
    _clockTimer?.cancel();
    _bannerTimer?.cancel();
    _winToastTimer?.cancel();
    _winAudioPlayer?.dispose();
    _pulseCtrl.dispose();
    _arenaAnimCtrl.dispose();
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

  String _formatNum(int n) {
    if (n >= 1000000) return "${(n / 1000000).toStringAsFixed(1)}M";
    if (n >= 1000) {
      if (n % 1000 == 0) return "${n ~/ 1000}K";
      return "${(n / 1000).toStringAsFixed(1)}K";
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

  String _suitSymbol(String suit) {
    if (suit == 'H') return "♥";
    if (suit == 'D') return "♦";
    if (suit == 'C') return "♣";
    return "♠";
  }

  Color _chipColor(int val) {
    if (val >= 1000000) return const Color(0xFFEF4444);
    if (val >= 100000) return const Color(0xFFD97706);
    if (val >= 50000) return const Color(0xFFEC4899);
    if (val >= 10000) return const Color(0xFF8B5CF6);
    if (val >= 5000) return const Color(0xFF06B6D4);
    if (val >= 2000) return const Color(0xFF10B981);
    if (val >= 1000) return const Color(0xFF3B82F6);
    if (val >= 500) return const Color(0xFFF59E0B);
    return const Color(0xFF22C55E);
  }

  Widget _buildCardBack(bool isDragon) {
    return Container(
      width: 68,
      height: 94,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: LinearGradient(
          colors: isDragon
              ? [const Color(0xFFDC2626), const Color(0xFF7F1D1D)]
              : [const Color(0xFF2563EB), const Color(0xFF1E3A8A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
            color: isDragon ? kGold : const Color(0xFF7DD3FC), width: 1.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.55),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Center(
        child: Container(
          width: 46,
          height: 70,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: (isDragon ? kGold : const Color(0xFFBAE6FD))
                  .withOpacity(0.45),
              width: 1.0,
            ),
          ),
          child: Center(
            child: Icon(
              isDragon
                  ? Icons.local_fire_department_rounded
                  : Icons.bolt_rounded,
              color: isDragon ? kGold : const Color(0xFFBAE6FD),
              size: 30,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlayingCard(Map<String, dynamic>? card, bool isDragon) {
    final bool isRevealPhase =
        _phase == "REVEALING" || _phase == "SETTLEMENT";

    if (!isRevealPhase || card == null) {
      return _buildCardBack(isDragon);
    }

    final int rank = (card['rank'] as num?)?.toInt() ?? 1;
    final String suit = (card['suit'] ?? 'S').toString();
    final bool isRed = suit == 'H' || suit == 'D';
    final Color cardColor =
        isRed ? const Color(0xFFDC2626) : const Color(0xFF1E293B);

    return Container(
      width: 68,
      height: 94,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kGold, width: 2.2),
        boxShadow: [
          BoxShadow(
            color: (isDragon ? kDragonRed : kTigerBlue).withOpacity(0.65),
            blurRadius: 14,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            child: Column(
              children: [
                Text(
                  _rankLabel(rank),
                  style: TextStyle(
                    color: cardColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    height: 1.0,
                  ),
                ),
                Text(
                  _suitSymbol(suit),
                  style: TextStyle(
                    color: cardColor,
                    fontSize: 12,
                    height: 1.0,
                  ),
                ),
              ],
            ),
          ),
          Center(
            child: Text(
              _rankLabel(rank),
              style: TextStyle(
                color: cardColor,
                fontSize: 34,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBetBox({
    required String side,
    required String title,
    required String multiplier,
    required int pot,
    required int myBet,
    required List<_LandedChip> landedChips,
    required Color boxTint,
    required Color borderHue,
    required IconData watermarkIcon,
  }) {
    final bool isRevealPhase =
        _phase == "REVEALING" || _phase == "SETTLEMENT";
    final bool isWinner = isRevealPhase && _winner == side;

    return Expanded(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => _placeBet(side),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 158,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                boxTint.withOpacity(isWinner ? 0.85 : 0.52),
                Colors.black.withOpacity(0.62),
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isWinner ? kGoldLight : borderHue,
              width: isWinner ? 2.6 : 1.4,
            ),
            boxShadow: [
              if (isWinner)
                BoxShadow(
                  color: kGold.withOpacity(0.55),
                  blurRadius: 14,
                  spreadRadius: 1,
                ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (side == "tie")
                Text(
                  "Tie",
                  style: TextStyle(
                    color: kGold.withOpacity(0.24),
                    fontSize: 44,
                    fontWeight: FontWeight.w900,
                  ),
                )
              else
                Icon(
                  watermarkIcon,
                  size: 74,
                  color: Colors.white.withOpacity(0.11),
                ),
              ...landedChips.map((c) {
                return Transform.translate(
                  offset: Offset(c.dx, c.dy),
                  child: Transform.rotate(
                    angle: c.angle,
                    child: CustomPaint(
                      size: const Size(20, 20),
                      painter: _DiamondChipPainter(
                        baseColor: _chipColor(c.value),
                        isSelected: false,
                      ),
                    ),
                  ),
                );
              }),
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      shadows: [
                        Shadow(color: Colors.black87, blurRadius: 4),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Text(
                    multiplier,
                    style: const TextStyle(
                      color: kGoldLight,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                      shadows: [
                        Shadow(color: Colors.black87, blurRadius: 4),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    "POT:${_formatNum(pot)}",
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    decoration: BoxDecoration(
                      color:
                          myBet > 0 ? kGold.withOpacity(0.92) : Colors.black38,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      "ME:${_formatNum(myBet)}",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: myBet > 0 ? Colors.black : Colors.white70,
                        fontSize: 11,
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

  Widget _buildSettlementModal() {
    final int totalMyBet =
        _effectiveMyDragon + _effectiveMyTie + _effectiveMyTiger;
    String winTitle = "Drawing Result...";
    IconData emblem = Icons.hourglass_top_rounded;
    if (_winner == "dragon") {
      winTitle = "Dragon Win";
      emblem = Icons.local_fire_department_rounded;
    } else if (_winner == "tiger") {
      winTitle = "Tiger Win";
      emblem = Icons.bolt_rounded;
    } else if (_winner == "tie") {
      winTitle = "Tie Win";
      emblem = Icons.balance_rounded;
    }

    return Container(
      color: Colors.black.withOpacity(0.72),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFF991B1B),
                Color(0xFF450A0A),
              ],
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: kGold, width: 2.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.6),
                blurRadius: 16,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 26, vertical: 4),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: kGoldLight, width: 1),
                ),
                child: const Text(
                  "Settlement",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                "Round:$_roundNumber",
                style: const TextStyle(color: Colors.white70, fontSize: 11),
              ),
              const SizedBox(height: 6),
              Icon(emblem, color: kGold, size: 46),
              Text(
                winTitle,
                style: const TextStyle(
                  color: kGoldLight,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                "The top victors of this round",
                style: TextStyle(color: Colors.white70, fontSize: 11),
              ),
              const SizedBox(height: 8),
              if (_topWinners.isNotEmpty)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: _topWinners.take(3).map((w) {
                    final int wonAmt = (w['wonAmount'] as num?)?.toInt() ?? 0;
                    return Expanded(
                      child: Column(
                        children: [
                          const Icon(Icons.workspace_premium,
                              color: kGold, size: 20),
                          const CircleAvatar(
                            radius: 19,
                            backgroundColor: kGold,
                            child: CircleAvatar(
                              radius: 17,
                              backgroundColor: Color(0xFF1F2937),
                              child: Icon(Icons.person,
                                  color: Colors.white, size: 18),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            (w['name'] ?? 'Player').toString(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            "Win ${_formatNum(wonAmt)}",
                            style: const TextStyle(
                              color: kGold,
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                )
              else
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    "Next round starting soon...",
                    style: TextStyle(color: Colors.white60, fontSize: 11.5),
                  ),
                ),
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.48),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: kGold.withOpacity(0.45)),
                ),
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 16,
                      backgroundColor: Color(0xFFF59E0B),
                      child: Icon(Icons.person, color: Colors.white, size: 18),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _resolvedName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          "Bet   ${_formatNumExact(totalMyBet)}",
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          "Win   ${_formatNumExact(_lastSettledWin)}",
                          style: const TextStyle(
                            color: kGold,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isRevealPhase =
        _phase == "REVEALING" || _phase == "SETTLEMENT";

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      child: Container(
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          border: Border(top: BorderSide(color: kGoldBorder, width: 1.5)),
        ),
        child: CustomPaint(
          painter: _AnimatedDragonFireTigerPainter(animation: _arenaAnimCtrl),
          child: SafeArea(
            top: false,
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 1. Top Controls Bar
                      Row(
                        children: [
                          GestureDetector(
                            onTap: () => Navigator.pop(context),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black45,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.keyboard_arrow_down,
                                      color: Colors.white, size: 18),
                                  const SizedBox(width: 2),
                                  Text(
                                    "Dragon vs Tiger #$_roundNumber",
                                    style: const TextStyle(
                                      color: kGoldLight,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: _openRulesDialog,
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFFF59E0B),
                                border: Border.all(color: kGoldLight, width: 1),
                              ),
                              child: const Icon(Icons.question_mark_rounded,
                                  color: Colors.white, size: 14),
                            ),
                          ),
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: () => Navigator.pop(context),
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.black45,
                                border:
                                    Border.all(color: Colors.white30, width: 1),
                              ),
                              child: const Icon(Icons.close,
                                  color: Colors.white, size: 14),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Row(
                            children: [
                              const Icon(Icons.wifi,
                                  color: Color(0xFF4ADE80), size: 13),
                              const SizedBox(width: 2),
                              Text(
                                "${_pingMs}ms",
                                style: const TextStyle(
                                  color: Color(0xFF4ADE80),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),

                      const SizedBox(height: 8),

                      // 2. Center Cards & Synchronized Timer / VS / Winner Ribbon
                      SizedBox(
                        height: 104,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                _buildPlayingCard(_dragonCard, true),
                                const SizedBox(width: 66),
                                _buildPlayingCard(_tigerCard, false),
                              ],
                            ),
                            if (_phase == "BETTING")
                              AnimatedBuilder(
                                animation: _pulseCtrl,
                                builder: (context, child) {
                                  final double s = _remainingSec <= 5
                                      ? (0.95 + _pulseCtrl.value * 0.14)
                                      : 1.0;
                                  return Transform.scale(
                                      scale: s, child: child);
                                },
                                child: Container(
                                  width: 58,
                                  height: 58,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: const RadialGradient(
                                      colors: [
                                        Color(0xFF78350F),
                                        Color(0xFF451A03),
                                      ],
                                    ),
                                    border: Border.all(
                                        color: kGoldLight, width: 3.0),
                                    boxShadow: [
                                      BoxShadow(
                                        color: kGold.withOpacity(0.55),
                                        blurRadius: 12,
                                      ),
                                    ],
                                  ),
                                  child: Center(
                                    child: Text(
                                      "$_remainingSec",
                                      style: TextStyle(
                                        color: _remainingSec <= 5
                                            ? const Color(0xFFF87171)
                                            : Colors.white,
                                        fontSize: 22,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            else
                              const Text(
                                "VS",
                                style: TextStyle(
                                  color: kGold,
                                  fontSize: 26,
                                  fontWeight: FontWeight.w900,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            if (_winner != null && isRevealPhase)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 26, vertical: 6),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: _winner == "tiger"
                                        ? [
                                            const Color(0xFF1D4ED8),
                                            const Color(0xFF3B82F6),
                                            const Color(0xFF1D4ED8),
                                          ]
                                        : [
                                            const Color(0xFF991B1B),
                                            const Color(0xFFDC2626),
                                            const Color(0xFF991B1B),
                                          ],
                                  ),
                                  borderRadius: BorderRadius.circular(18),
                                  border:
                                      Border.all(color: kGoldLight, width: 2.0),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.6),
                                      blurRadius: 12,
                                    ),
                                  ],
                                ),
                                child: Text(
                                  _winner == "dragon"
                                      ? "Dragon Win"
                                      : (_winner == "tiger"
                                          ? "Tiger Win"
                                          : "Tie Win!"),
                                  style: const TextStyle(
                                    color: kGoldLight,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 8),

                      // 3. Result History Orbs Strip
                      Container(
                        height: 28,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: Colors.black45,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            const Text(
                              "Result:",
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: _history.length,
                                itemBuilder: (ctx, idx) {
                                  final String item = _history[idx];
                                  Color orbColor = kTieGreen;
                                  if (item == "D") orbColor = kDragonRed;
                                  if (item == "T") orbColor = kTigerBlue;
                                  return Container(
                                    width: 20,
                                    height: 20,
                                    margin: const EdgeInsets.only(right: 5),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: orbColor,
                                      border: Border.all(
                                          color: kGoldLight, width: 1.0),
                                    ),
                                    child: Center(
                                      child: Text(
                                        item == "Tie" ? "=" : item,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),

                      if (_statusBanner != null)
                        Container(
                          margin: const EdgeInsets.only(top: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.redAccent.shade700,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _statusBanner!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),

                      const SizedBox(height: 8),

                      // 4. Three Betting Boxes
                      Row(
                        children: [
                          _buildBetBox(
                            side: "dragon",
                            title: "Dragon",
                            multiplier: "X2",
                            pot: _effectivePotDragon,
                            myBet: _effectiveMyDragon,
                            landedChips: _dragonChips,
                            boxTint: const Color(0xFF991B1B),
                            borderHue: const Color(0xFFF97316),
                            watermarkIcon: Icons.local_fire_department_rounded,
                          ),
                          _buildBetBox(
                            side: "tie",
                            title: "Tie",
                            multiplier: "X22",
                            pot: _effectivePotTie,
                            myBet: _effectiveMyTie,
                            landedChips: _tieChips,
                            boxTint: const Color(0xFF78350F),
                            borderHue: kGold,
                            watermarkIcon: Icons.balance_rounded,
                          ),
                          _buildBetBox(
                            side: "tiger",
                            title: "Tiger",
                            multiplier: "X2",
                            pot: _effectivePotTiger,
                            myBet: _effectiveMyTiger,
                            landedChips: _tigerChips,
                            boxTint: const Color(0xFF1E3A8A),
                            borderHue: const Color(0xFF38BDF8),
                            watermarkIcon: Icons.bolt_rounded,
                          ),
                        ],
                      ),

                      const SizedBox(height: 10),

                      // 5. Bottom Coins, Chips & Repeat
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: kGold.withOpacity(0.6), width: 1.0),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.monetization_on,
                                    color: kGold, size: 15),
                                const SizedBox(width: 4),
                                Text(
                                  _formatNumExact(_effectiveCoins),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              physics: const BouncingScrollPhysics(),
                              child: Row(
                                children: _chips.map((chipVal) {
                                  final bool selected =
                                      _selectedChip == chipVal;
                                  return Listener(
                                    behavior: HitTestBehavior.opaque,
                                    onPointerDown: (_) {
                                      HapticFeedback.selectionClick();
                                      setState(() => _selectedChip = chipVal);
                                    },
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 120),
                                      margin: const EdgeInsets.symmetric(
                                          horizontal: 2.5),
                                      width: selected ? 44 : 38,
                                      height: selected ? 44 : 38,
                                      child: Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          CustomPaint(
                                            size: Size(selected ? 44 : 38,
                                                selected ? 44 : 38),
                                            painter: _DiamondChipPainter(
                                              baseColor: _chipColor(chipVal),
                                              isSelected: selected,
                                            ),
                                          ),
                                          Text(
                                            _formatNum(chipVal),
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w900,
                                              shadows: [
                                                Shadow(
                                                    color: Colors.black,
                                                    blurRadius: 3),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerDown: (_) => _repeatPreviousRound(),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 11, vertical: 8),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFFF59E0B),
                                    Color(0xFFD97706),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(16),
                                border:
                                    Border.all(color: kGoldLight, width: 1.2),
                              ),
                              child: const Text(
                                "Repeat",
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 4),
                      const Text(
                        "Steps: Select Amount • Click the Betting Area",
                        style: TextStyle(color: Colors.white70, fontSize: 10),
                      ),
                    ],
                  ),
                ),

                // Flying Coins Overlay
                ..._flyingCoins.map((f) {
                  return TweenAnimationBuilder<double>(
                    key: ValueKey("fly_${f.id}"),
                    tween: Tween<double>(begin: 0.0, end: 1.0),
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    builder: (context, t, child) {
                      final double curX =
                          f.startX + ((f.targetX - f.startX) * t);
                      final double curY = 0.88 + ((f.targetY - 0.88) * t);
                      final double scale = 1.15 - (0.45 * t);
                      return Positioned.fill(
                        child: IgnorePointer(
                          child: Align(
                            alignment: Alignment(curX, curY),
                            child: Transform.scale(scale: scale, child: child),
                          ),
                        ),
                      );
                    },
                    child: CustomPaint(
                      size: const Size(28, 28),
                      painter: _DiamondChipPainter(
                        baseColor: _chipColor(f.value),
                        isSelected: true,
                      ),
                    ),
                  );
                }),

                // Live Win Toast
                if (_winToastText != null ||
                    (_phase == "SETTLEMENT" && _lastSettledWin > 0))
                  Positioned(
                    top: 38,
                    left: 16,
                    right: 16,
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF15803D), Color(0xFF166534)],
                            ),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: kGold, width: 1.5),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.55),
                                blurRadius: 8,
                              ),
                            ],
                          ),
                          child: Text(
                            _winToastText ??
                                "🎉 You Won +${_formatNumExact(_lastSettledWin)} Coins!",
                            style: const TextStyle(
                              color: kGoldLight,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                // Settlement Overlay
                if (_phase == "SETTLEMENT")
                  Positioned.fill(child: _buildSettlementModal()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimatedDragonFireTigerPainter extends CustomPainter {
  final Animation<double> animation;

  _AnimatedDragonFireTigerPainter({required this.animation})
      : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    final double t = animation.value;
    final double pulse = sin(t * pi);
    final Rect fullRect = Offset.zero & size;
    final double midX = size.width * 0.5;

    final Paint basePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Color(0xFF9A3412),
          Color(0xFF7F1D1D),
          Color(0xFF172554),
          Color(0xFF1D4ED8),
        ],
        stops: [0.0, 0.46, 0.54, 1.0],
      ).createShader(fullRect);
    canvas.drawRect(fullRect, basePaint);

    final Paint fireAura = Paint()
      ..shader = RadialGradient(
        center: Alignment(-0.78, -0.25 - (0.12 * pulse)),
        radius: 0.90 + (0.12 * pulse),
        colors: [
          const Color(0xFFFBBF24).withOpacity(0.45 + (0.15 * pulse)),
          const Color(0xFFF97316).withOpacity(0.35),
          const Color(0xFFDC2626).withOpacity(0.15),
          Colors.transparent,
        ],
      ).createShader(fullRect);
    canvas.drawRect(fullRect, fireAura);

    final Paint flamePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [
          Color(0x55EF4444),
          Color(0x55F97316),
          Color(0x44FDE047),
        ],
      ).createShader(Rect.fromLTWH(0, 0, midX, size.height))
      ..style = PaintingStyle.fill;

    for (int i = 0; i < 6; i++) {
      final double phase = (t + (i * 0.17)) % 1.0;
      final double baseX = (midX * 0.10) + (i * (midX * 0.15));
      final double flameH = size.height * (0.34 + 0.20 * sin(phase * pi));
      final double sway = sin((t * 2 * pi) + i) * 14.0;
      final double w = 22.0 + (i % 3) * 8.0;

      final Path flame = Path()
        ..moveTo(baseX - w * 0.5, size.height * 0.78)
        ..quadraticBezierTo(
          baseX - w * 0.6 + sway * 0.5,
          size.height * 0.78 - flameH * 0.55,
          baseX + sway,
          size.height * 0.78 - flameH,
        )
        ..quadraticBezierTo(
          baseX + w * 0.6 + sway * 0.5,
          size.height * 0.78 - flameH * 0.50,
          baseX + w * 0.5,
          size.height * 0.78,
        )
        ..close();

      canvas.drawPath(flame, flamePaint);
    }

    final Paint emberPaint = Paint();
    for (int s = 0; s < 10; s++) {
      final double st = (t + (s * 0.1)) % 1.0;
      final double ex = (midX * 0.08) + ((s * 37) % (midX * 0.85).round());
      final double ey = size.height * (0.85 - (st * 0.78));
      final double radius = (1.0 - st) * 2.8 + 0.8;
      emberPaint.color =
          const Color(0xFFFDE047).withOpacity((1.0 - st) * 0.70);
      canvas.drawCircle(Offset(ex, ey), radius, emberPaint);
    }

    final Paint iceAura = Paint()
      ..shader = RadialGradient(
        center: Alignment(0.75, -0.30 - (0.10 * pulse)),
        radius: 0.95,
        colors: [
          const Color(0xFF38BDF8).withOpacity(0.55 + (0.12 * pulse)),
          const Color(0xFF2563EB).withOpacity(0.28),
          Colors.transparent,
        ],
      ).createShader(fullRect);
    canvas.drawRect(fullRect, iceAura);

    final double leapCycle = sin(t * pi);
    canvas.save();
    canvas.translate(
        size.width * 0.76 - (14.0 * leapCycle), size.height * 0.42 - (18.0 * leapCycle));
    canvas.rotate(-0.07 * leapCycle);
    canvas.scale(1.0 + (0.06 * leapCycle));

    final Paint tigerBodyPaint = Paint()
      ..color = const Color(0xFF7DD3FC).withOpacity(0.32);

    final Path leapingTiger = Path()
      ..moveTo(-58, -26)
      ..lineTo(-50, -40)
      ..lineTo(-42, -30)
      ..lineTo(-32, -38)
      ..lineTo(-26, -24)
      ..quadraticBezierTo(12, -38, 56, -12)
      ..quadraticBezierTo(82, -28, 92, -48)
      ..quadraticBezierTo(86, -24, 62, -4)
      ..lineTo(84, 24)
      ..lineTo(74, 30)
      ..lineTo(48, 8)
      ..quadraticBezierTo(10, 16, -34, 4)
      ..lineTo(-76, 18)
      ..lineTo(-82, 10)
      ..lineTo(-48, -6)
      ..lineTo(-86, -4)
      ..lineTo(-84, -14)
      ..lineTo(-54, -16)
      ..close();

    canvas.drawPath(leapingTiger, tigerBodyPaint);

    final Paint stripePaint = Paint()
      ..color = const Color(0xFFE0F2FE).withOpacity(0.45)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawLine(const Offset(-16, -26), const Offset(-10, -8), stripePaint);
    canvas.drawLine(const Offset(0, -28), const Offset(5, -6), stripePaint);
    canvas.drawLine(const Offset(16, -25), const Offset(20, -4), stripePaint);
    canvas.drawLine(const Offset(32, -20), const Offset(34, -2), stripePaint);

    canvas.restore();

    final Paint clashPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFFFEF08A).withOpacity(0.65),
          const Color(0xFF38BDF8).withOpacity(0.35),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(midX - 2, 0, 4, size.height * 0.5))
      ..strokeWidth = 2.2;
    canvas.drawLine(
        Offset(midX, 0), Offset(midX, size.height * 0.45), clashPaint);
  }

  @override
  bool shouldRepaint(covariant _AnimatedDragonFireTigerPainter oldDelegate) =>
      oldDelegate.animation != animation;
}

class _DiamondChipPainter extends CustomPainter {
  final Color baseColor;
  final bool isSelected;

  const _DiamondChipPainter({
    required this.baseColor,
    required this.isSelected,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Offset center = Offset(w * 0.5, h * 0.5);

    final Path outer = Path()
      ..moveTo(w * 0.5, 1)
      ..lineTo(w - 1, h * 0.38)
      ..lineTo(w * 0.78, h - 1)
      ..lineTo(w * 0.22, h - 1)
      ..lineTo(1, h * 0.38)
      ..close();

    final Paint fillPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.2, -0.3),
        radius: 0.9,
        colors: [
          Colors.white.withOpacity(0.85),
          baseColor,
          Color.lerp(baseColor, Colors.black, 0.45) ?? baseColor,
        ],
      ).createShader(Offset.zero & size);

    canvas.drawPath(outer, fillPaint);

    final Paint facetPaint = Paint()
      ..color = Colors.white.withOpacity(0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;
    canvas.drawLine(Offset(w * 0.5, 1), center, facetPaint);
    canvas.drawLine(Offset(1, h * 0.38), Offset(w - 1, h * 0.38), facetPaint);

    final Paint borderPaint = Paint()
      ..color = isSelected ? const Color(0xFFFEF08A) : Colors.white70
      ..style = PaintingStyle.stroke
      ..strokeWidth = isSelected ? 2.0 : 1.0;
    canvas.drawPath(outer, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _DiamondChipPainter oldDelegate) =>
      oldDelegate.baseColor != baseColor ||
      oldDelegate.isSelected != isSelected;
}
