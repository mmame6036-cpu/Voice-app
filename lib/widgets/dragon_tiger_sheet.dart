import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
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

class _DragonTigerSheetState extends State<DragonTigerSheet>
    with TickerProviderStateMixin {
  // Classic Dragon vs Tiger casino arena palette (no video player needed)
  static const Color kArenaDark = Color(0xFF0B1914);
  static const Color kArenaEmerald = Color(0xFF123629);
  static const Color kBottomBarBg = Color(0xFF13110E);
  static const Color kGold = Color(0xFFD9A441);
  static const Color kGoldBright = Color(0xFFFFD700);
  static const Color kGoldLight = Color(0xFFFEF08A);
  static const Color kDragonBlue = Color(0xFF1E88E5);
  static const Color kDragonBlueDark = Color(0xFF0D47A1);
  static const Color kTigerAmber = Color(0xFFE9A825);
  static const Color kTigerAmberDark = Color(0xFF9F6308);
  static const Color kTieGreen = Color(0xFF22A958);
  static const Color kTieGreenDark = Color(0xFF0E5A2C);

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
  String? _statusBanner;
  String? _flashSide;
  bool _isSettlingMyBet = false;

  late final AnimationController _cardFlipCtrl;
  late final AnimationController _pulseCtrl;

  StreamSubscription? _roundDocSub;
  StreamSubscription? _userSub;
  StreamSubscription? _myBetSub;
  Timer? _clockTimer;
  Timer? _bannerTimer;
  Timer? _flashTimer;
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

    _initPlayerIdentity();
    _syncToCurrentGlobalRound(notify: false);
    _startMasterClock();
    _syncServerTimeOffset();
  }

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
      _roundNumber = calcRoundNum;
      _roundId = nextRoundId;
      _bettingLockedRoundId = "";
      _potDragon = 0;
      _potTie = 0;
      _potTiger = 0;
      _myBetDragon = 0;
      _myBetTie = 0;
      _myBetTiger = 0;
      _betSnapLoaded = false;
      _pendingDragon = 0;
      _pendingTie = 0;
      _pendingTiger = 0;
      _winner = null;
      _lastSettledWin = 0;
      _cardFlipCtrl.value = 0;
      if (_pendingWinRoundId != nextRoundId) {
        _pendingWinCredit = 0;
        _pendingWinRoundId = "";
      }

      _subscribeToRoundDoc(calcRoundNum);
      _subscribeToMyRoundBet(nextRoundId);
    }

    if (calcPhase == "REVEALING" || calcPhase == "SETTLEMENT") {
      if (_winner == null) {
        final outcome = _computeDeterministicOutcome(calcRoundNum);
        _winner = outcome['winner'].toString();
        _dragonCardRank = outcome['dRank'] as int;
        _tigerCardRank = outcome['tRank'] as int;
        _dragonSuit = outcome['dSuit'].toString();
        _tigerSuit = outcome['tSuit'].toString();
        if (calcPhase == "REVEALING") {
          _cardFlipCtrl.forward(from: 0);
        } else {
          _cardFlipCtrl.value = 1.0;
        }
      } else if (_cardFlipCtrl.value == 0 && !_cardFlipCtrl.isAnimating) {
        _cardFlipCtrl.forward(from: 0);
      }

      if (calcPhase == "SETTLEMENT" &&
          _winner != null &&
          _winner!.isNotEmpty) {
        _settleMyBetIfNeeded(nextRoundId, _winner!);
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
      setState(() {
        _potDragon = (d['potDragon'] as num?)?.toInt() ?? 0;
        _potTie = (d['potTie'] as num?)?.toInt() ?? 0;
        _potTiger = (d['potTiger'] as num?)?.toInt() ?? 0;
      });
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

  void _playWinSound() {
    Future.microtask(() async {
      try {
        _winAudioPlayer ??= AudioPlayer();
        await _winAudioPlayer!.stop();
        await _winAudioPlayer!.play(AssetSource('sounds/Five_win.mp3'));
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

  void _triggerTapFlash(String side) {
    _flashTimer?.cancel();
    setState(() => _flashSide = side);
    _flashTimer = Timer(const Duration(milliseconds: 220), () {
      if (mounted) setState(() => _flashSide = null);
    });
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

    _betSeq += 1;
    final String txKey =
        "${targetRound}_${_resolvedUid}_${_betSeq}_${DateTime.now().microsecondsSinceEpoch}";

    setState(() {
      _pendingCoinsSpend += betAmount;
      if (side == "dragon") _pendingDragon += betAmount;
      if (side == "tie") _pendingTie += betAmount;
      if (side == "tiger") _pendingTiger += betAmount;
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
              }
              if (side == "tie") {
                _pendingTie = max(0, _pendingTie - betAmount);
              }
              if (side == "tiger") {
                _pendingTiger = max(0, _pendingTiger - betAmount);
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
    _roundDocSub?.cancel();
    _userSub?.cancel();
    _myBetSub?.cancel();
    _clockTimer?.cancel();
    _bannerTimer?.cancel();
    _flashTimer?.cancel();
    _cardFlipCtrl.dispose();
    _pulseCtrl.dispose();
    _winAudioPlayer?.dispose();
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

  Color _chipColor(int val) {
    if (val >= 10000) return const Color(0xFF7C3AED); // Purple
    if (val >= 5000) return const Color(0xFF06B6D4); // Cyan
    if (val >= 2000) return const Color(0xFF10B981); // Emerald
    if (val >= 1000) return const Color(0xFF2563EB); // Blue
    if (val >= 500) return const Color(0xFFF59E0B); // Amber
    return const Color(0xFF16A34A); // Green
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
    final double screenH = mq.size.height;
    final double bottomSafe = mq.viewPadding.bottom;

    // Full-width bottom sheet matching the classic arena size on phone & tablet
    final double sheetH = (screenH * 0.58).clamp(425.0, 510.0).toDouble();

    final bool isSettlement = _phase == "SETTLEMENT" && _winner != null;
    final bool isRevealing = _phase == "REVEALING";
    final bool showFrontCards = isRevealing || isSettlement;

    return Container(
      width: double.infinity,
      height: sheetH + bottomSafe,
      decoration: BoxDecoration(
        color: kArenaDark,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
        border: Border(
          top: BorderSide(color: kGoldBright.withOpacity(0.85), width: 1.8),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.80),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(13)),
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomSafe),
          child: Column(
            children: [
              // 1. TOP BATTLE ARENA (Dragon Crest | Cards VS Cards | Tiger Crest + Close X)
              _buildTopArenaHeader(
                showFrontCards: showFrontCards,
                isSettlement: isSettlement,
              ),

              // 2. RECENT ROUND HISTORY BEADS ROW (D / T / Tie dots matching the video)
              _buildHistoryBeadsStrip(),

              // 3. CLASSIC CURVED-TOP 3-ZONE TABLE (Green TIE 1:22 | Blue Dragon 1:2 | Amber Tiger 1:2)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                  child: Stack(
                    children: [
                      _buildArenaTable(
                        isSettlement: isSettlement,
                        isRevealing: isRevealing,
                      ),

                      // Winner Banner Overlay during Settlement
                      if (isSettlement)
                        Center(
                          child: _buildSettlementBanner(),
                        ),

                      // Notice Toast (Insufficient coins / Betting closed)
                      if (_statusBanner != null)
                        Positioned(
                          top: 8,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFB91C1C).withOpacity(0.95),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: kGoldLight.withOpacity(0.6),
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
                    ],
                  ),
                ),
              ),

              // 4. FULL-WIDTH BOTTOM BAR: Live Balance + 6 Chips (100 - 10K)
              _buildBottomChipsBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopArenaHeader({
    required bool showFrontCards,
    required bool isSettlement,
  }) {
    final bool dragonWon = isSettlement && _winner == 'dragon';
    final bool tigerWon = isSettlement && _winner == 'tiger';

    return Container(
      height: 118,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Color(0xFF0A2E2B),
            Color(0xFF15382B),
            Color(0xFF3E2610),
          ],
        ),
        border: Border(
          bottom: BorderSide(color: Color(0x88D9A441), width: 1.2),
        ),
      ),
      child: Stack(
        children: [
          // Soft ambient dragon (left) and tiger (right) glows
          Positioned(
            left: -20,
            top: -20,
            child: Container(
              width: 170,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFF10B981).withOpacity(0.42),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            right: -20,
            top: -20,
            child: Container(
              width: 170,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFFF59E0B).withOpacity(0.42),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          // Main Row: Dragon Fighter | 2 Playing Cards + VS | Tiger Fighter
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 22, 12, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Left Dragon Crest
                Expanded(
                  child: _buildFighterBadge(
                    label: "DRAGON",
                    isDragon: true,
                    isWinner: dragonWon,
                  ),
                ),

                // Center Playing Cards + VS
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildFlipCard(
                      rank: _dragonCardRank,
                      suit: _dragonSuit,
                      isDragonSide: true,
                      showFront: showFrontCards,
                      isWinner: dragonWon,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFFE082), Color(0xFFB45309)],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                          border: Border.all(color: Colors.white, width: 1.4),
                          boxShadow: [
                            BoxShadow(
                              color: kGoldBright.withOpacity(0.5),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                        child: const Center(
                          child: Text(
                            "VS",
                            style: TextStyle(
                              color: Color(0xFF3E1F00),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ),
                    ),
                    _buildFlipCard(
                      rank: _tigerCardRank,
                      suit: _tigerSuit,
                      isDragonSide: false,
                      showFront: showFrontCards,
                      isWinner: tigerWon,
                    ),
                  ],
                ),

                // Right Tiger Crest
                Expanded(
                  child: _buildFighterBadge(
                    label: "TIGER",
                    isDragon: false,
                    isWinner: tigerWon,
                  ),
                ),
              ],
            ),
          ),

          // Top-left Phase Timer Pill
          Positioned(
            top: 6,
            left: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2.5),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.58),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kGold.withOpacity(0.75), width: 0.9),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.timer_outlined,
                      color: kGoldBright, size: 12),
                  const SizedBox(width: 4),
                  Text(
                    "${_phase == 'SETTLEMENT' ? 0 : _remainingSec}s • $_phase",
                    style: const TextStyle(
                      color: kGoldLight,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Top-right Close Button
          Positioned(
            top: 5,
            right: 8,
            child: InkWell(
              onTap: () => Navigator.pop(context),
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black.withOpacity(0.55),
                  border: Border.all(color: Colors.white30, width: 0.8),
                ),
                child: const Icon(Icons.close, color: Colors.white, size: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFighterBadge({
    required String label,
    required bool isDragon,
    required bool isWinner,
  }) {
    final List<Color> ringColors = isDragon
        ? const [Color(0xFF34D399), Color(0xFF0284C7)]
        : const [Color(0xFFFCD34D), Color(0xFFEA580C)];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: ringColors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(
              color: isWinner ? kGoldLight : Colors.white70,
              width: isWinner ? 2.8 : 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: (isDragon
                        ? const Color(0xFF10B981)
                        : const Color(0xFFF59E0B))
                    .withOpacity(isWinner ? 0.85 : 0.45),
                blurRadius: isWinner ? 14 : 8,
              ),
            ],
          ),
          child: ClipOval(
            child: CustomPaint(
              painter: _CrestEmblemPainter(isDragon: isDragon),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            color: isWinner ? kGoldLight : Colors.white,
            fontSize: 10.5,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.8,
            shadows: const [
              Shadow(color: Colors.black87, blurRadius: 3),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFlipCard({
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
            width: 50,
            height: 70,
            decoration: BoxDecoration(
              color: displayFront
                  ? const Color(0xFFFFFBF2)
                  : (isDragonSide
                      ? const Color(0xFF144E6B)
                      : const Color(0xFF7A2E0D)),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color: isWinner ? kGoldBright : kGold,
                width: isWinner ? 2.4 : 1.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: isWinner
                      ? kGoldBright.withOpacity(0.65)
                      : Colors.black.withOpacity(0.45),
                  blurRadius: isWinner ? 12 : 6,
                ),
              ],
            ),
            child: displayFront
                ? Padding(
                    padding: const EdgeInsets.all(4),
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
                              fontSize: 15,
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
                            fontSize: 22,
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
                              fontSize: 11,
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
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: kGoldLight.withOpacity(0.55),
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
                        color: kGoldLight.withOpacity(0.85),
                        size: 20,
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }

  Widget _buildHistoryBeadsStrip() {
    final List<String> history = _recentHistoryResults(12);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      color: const Color(0xFF0B1F18),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.45),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kGold.withOpacity(0.35), width: 0.9),
            ),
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
                  width: 19,
                  height: 19,
                  margin: const EdgeInsets.symmetric(horizontal: 2.2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        Color.lerp(beadColor, Colors.white, 0.25)!,
                        beadColor,
                      ],
                    ),
                    border: Border.all(
                      color: isLatest ? kGoldLight : Colors.white38,
                      width: isLatest ? 1.8 : 0.8,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      ch,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildArenaTable({
    required bool isSettlement,
    required bool isRevealing,
  }) {
    final bool tieWin = isSettlement && _winner == 'tie';
    final bool dragonWin = isSettlement && _winner == 'dragon';
    final bool tigerWin = isSettlement && _winner == 'tiger';

    return LayoutBuilder(
      builder: (context, constraints) {
        final double w = constraints.maxWidth;
        final double h = constraints.maxHeight;
        final double domeH = h * 0.45;

        return AnimatedBuilder(
          animation: _pulseCtrl,
          builder: (context, _) {
            final double p = _pulseCtrl.value;

            return Container(
              width: w,
              height: h,
              decoration: BoxDecoration(
                color: kArenaEmerald,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: kGold, width: 2.0),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.55),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  children: [
                    // LEFT BLUE ZONE: DRAGON 1:2
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: w / 2,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _placeBet("dragon"),
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                dragonWin
                                    ? Color.lerp(kDragonBlue, kGoldLight, 0.2 * p)!
                                    : kDragonBlue,
                                kDragonBlueDark,
                              ],
                            ),
                            border: Border(
                              right: BorderSide(color: kGoldBright, width: 1.5),
                            ),
                          ),
                          child: _buildSideZoneContent(
                            title: "Dragon",
                            odds: "1:2",
                            pot: _potDragon,
                            myBet: _effectiveMyDragon,
                            isDragon: true,
                            isHighlighted: dragonWin || _flashSide == "dragon",
                            bottomAlign: true,
                          ),
                        ),
                      ),
                    ),

                    // RIGHT GOLD/AMBER ZONE: TIGER 1:2
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      width: w / 2,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _placeBet("tiger"),
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topRight,
                              end: Alignment.bottomLeft,
                              colors: [
                                tigerWin
                                    ? Color.lerp(kTigerAmber, kGoldLight, 0.28 * p)!
                                    : kTigerAmber,
                                kTigerAmberDark,
                              ],
                            ),
                            border: Border(
                              left: BorderSide(color: kGoldBright, width: 1.5),
                            ),
                          ),
                          child: _buildSideZoneContent(
                            title: "Tiger",
                            odds: "1:2",
                            pot: _potTiger,
                            myBet: _effectiveMyTiger,
                            isDragon: false,
                            isHighlighted: tigerWin || _flashSide == "tiger",
                            bottomAlign: true,
                          ),
                        ),
                      ),
                    ),

                    // TOP-CENTER GREEN TIE ARCH (1:22) clipped as curved dome matching video!
                    Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        width: w * 0.62,
                        height: domeH,
                        child: ClipPath(
                          clipper: _TieDomeClipper(),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _placeBet("tie"),
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  center: Alignment.topCenter,
                                  radius: 1.15,
                                  colors: [
                                    tieWin
                                        ? Color.lerp(
                                            kTieGreen, kGoldLight, 0.25 * p)!
                                        : const Color(0xFF2ECC71),
                                    kTieGreen,
                                    kTieGreenDark,
                                  ],
                                ),
                              ),
                              child: Stack(
                                children: [
                                  if (tieWin || _flashSide == "tie")
                                    Container(
                                      color: kGoldLight.withOpacity(
                                        tieWin ? 0.22 : 0.14,
                                      ),
                                    ),
                                  Center(
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        12,
                                        2,
                                        12,
                                        10,
                                      ),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Text(
                                              "TIE  1:22",
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontSize: 14.5,
                                                fontWeight: FontWeight.w900,
                                                letterSpacing: 0.6,
                                                shadows: [
                                                  Shadow(
                                                    color: Colors.black54,
                                                    blurRadius: 4,
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            _buildPotPill(
                                              "POT: ${_formatCompact(_potTie)}",
                                            ),
                                            if (_effectiveMyTie > 0) ...[
                                              const SizedBox(height: 2),
                                              _buildMyBetPill(_effectiveMyTie),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Crisp Gold Border along the curved TIE dome
                    IgnorePointer(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: w * 0.62,
                          height: domeH,
                          child: CustomPaint(
                            painter: _TieDomeBorderPainter(
                              color: (tieWin || _flashSide == "tie")
                                  ? kGoldLight
                                  : kGoldBright,
                              strokeWidth: tieWin ? 3.5 : 2.5,
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Circular Countdown Clock Badge (styled like the video's round clock badge)
                    Positioned(
                      right: max(10.0, (w * 0.18) - 20),
                      top: max(6.0, domeH - 36),
                      child: IgnorePointer(
                        child: _buildCountdownRingBadge(
                          isRevealing: isRevealing,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSideZoneContent({
    required String title,
    required String odds,
    required int pot,
    required int myBet,
    required bool isDragon,
    required bool isHighlighted,
    required bool bottomAlign,
  }) {
    return Stack(
      children: [
        // Subtle background watermark emblem matching video artwork feel
        Positioned(
          left: isDragon ? -12 : null,
          right: isDragon ? null : -12,
          bottom: -10,
          child: Opacity(
            opacity: 0.16,
            child: SizedBox(
              width: 112,
              height: 112,
              child: CustomPaint(
                painter: _CrestEmblemPainter(isDragon: isDragon),
              ),
            ),
          ),
        ),

        // Flash / winning highlight overlay
        if (isHighlighted)
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: kGoldLight.withOpacity(0.16),
                border: Border.all(color: kGoldLight, width: 2.5),
              ),
            ),
          ),

        // Content aligned neatly below the TIE curve without overlap
        Align(
          alignment: bottomAlign ? Alignment.bottomCenter : Alignment.center,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 36, 8, 10),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                if (myBet > 0) ...[
                  _buildMyBetPill(myBet),
                  const SizedBox(height: 5),
                ],
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.5,
                    shadows: [
                      Shadow(
                        color: Colors.black54,
                        blurRadius: 5,
                        offset: Offset(0, 1.5),
                      ),
                    ],
                  ),
                ),
                Text(
                  odds,
                  style: const TextStyle(
                    color: kGoldLight,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    shadows: [
                      Shadow(color: Colors.black54, blurRadius: 4),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                _buildPotPill("POT: ${_formatCompact(pot)}"),
                if (pot > 0 || myBet > 0) ...[
                  const SizedBox(height: 6),
                  _buildMiniChipStack(isDragon: isDragon),
                ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMiniChipStack({required bool isDragon}) {
    final List<Color> stackColors = isDragon
        ? const [Color(0xFF60A5FA), Color(0xFF10B981), Color(0xFFF59E0B)]
        : const [Color(0xFFFB923C), Color(0xFF8B5CF6), Color(0xFF22C55E)];

    return SizedBox(
      width: 58,
      height: 18,
      child: Stack(
        alignment: Alignment.center,
        children: List.generate(3, (i) {
          return Positioned(
            left: (i * 15).toDouble(),
            child: Container(
              width: 17,
              height: 17,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: stackColors[i],
                border: Border.all(color: Colors.white, width: 1.1),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.35),
                    blurRadius: 2,
                  ),
                ],
              ),
              child: const Center(
                child: Icon(Icons.star, color: Colors.white, size: 7),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildCountdownRingBadge({required bool isRevealing}) {
    final double progress =
        (_remainingSec / max(1, _phaseMaxSec)).clamp(0.0, 1.0).toDouble();
    final Color ringColor =
        isRevealing ? const Color(0xFFFB923C) : kGoldBright;

    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF16181D),
        border: Border.all(color: const Color(0xFF94A3B8), width: 2.0),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.55),
            blurRadius: 6,
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 36,
            height: 36,
            child: CircularProgressIndicator(
              value: progress,
              strokeWidth: 3.0,
              backgroundColor: Colors.white12,
              valueColor: AlwaysStoppedAnimation<Color>(ringColor),
            ),
          ),
          Text(
            "${_phase == 'SETTLEMENT' ? 0 : _remainingSec}",
            style: TextStyle(
              color: ringColor,
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPotPill(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.45),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white24, width: 0.8),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildMyBetPill(int amount) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF140D0A).withOpacity(0.88),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kGoldLight, width: 1.1),
      ),
      child: Text(
        "ME: ${_formatNumExact(amount)}",
        style: const TextStyle(
          color: kGoldLight,
          fontSize: 10.5,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _buildSettlementBanner() {
    final String side = (_winner ?? '').toUpperCase();
    final Color bg = _winner == 'dragon'
        ? const Color(0xFF1D4ED8)
        : (_winner == 'tiger'
            ? const Color(0xFFD97706)
            : const Color(0xFF15803D));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(
        color: bg.withOpacity(0.95),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kGoldLight, width: 2.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.65),
            blurRadius: 16,
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "$side WINS!",
            style: const TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.0,
            ),
          ),
          if (_lastSettledWin > 0) ...[
            const SizedBox(height: 3),
            Text(
              "+${_formatNumExact(_lastSettledWin)} Coins",
              style: const TextStyle(
                color: kGoldLight,
                fontSize: 14,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBottomChipsBar() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: kBottomBarBg,
        border: Border(
          top: BorderSide(color: kGold.withOpacity(0.45), width: 1.0),
        ),
      ),
      child: Row(
        children: [
          // Balance Pill (never clips or overflows)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.55),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: kGold.withOpacity(0.45), width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.monetization_on,
                  color: kGoldBright,
                  size: 16,
                ),
                const SizedBox(width: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 92),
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
          const SizedBox(width: 8),

          // All 6 Casino Chips evenly spaced (never clipped on phone or tablet!)
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: _chips.map((val) {
                final bool sel = _selectedChip == val;
                final Color base = _chipColor(val);
                return Flexible(
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedChip = val);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      transform: Matrix4.translationValues(
                        0,
                        sel ? -4.0 : 0.0,
                        0,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                Color.lerp(base, Colors.white, 0.22)!,
                                base,
                                Color.lerp(base, Colors.black, 0.28)!,
                              ],
                            ),
                            border: Border.all(
                              color: sel ? kGoldLight : Colors.white70,
                              width: sel ? 2.6 : 1.5,
                            ),
                            boxShadow: sel
                                ? [
                                    BoxShadow(
                                      color: kGoldBright.withOpacity(0.75),
                                      blurRadius: 9,
                                    ),
                                  ]
                                : null,
                          ),
                          child: Container(
                            margin: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withOpacity(0.55),
                                width: 1.0,
                              ),
                            ),
                            child: Center(
                              child: Text(
                                _formatCompact(val),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  shadows: [
                                    Shadow(
                                      color: Colors.black54,
                                      blurRadius: 2,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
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

/// Curved dome shape for the top-center green TIE area (exact video table layout)
class _TieDomeClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final Path path = Path();
    path.moveTo(0, 0);
    path.lineTo(size.width, 0);
    path.lineTo(size.width, size.height * 0.56);
    path.quadraticBezierTo(
      size.width * 0.5,
      size.height * 1.24,
      0,
      size.height * 0.56,
    );
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _TieDomeBorderPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;

  _TieDomeBorderPainter({
    required this.color,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final Path path = Path();
    path.moveTo(0, 0);
    path.lineTo(0, size.height * 0.56);
    path.quadraticBezierTo(
      size.width * 0.5,
      size.height * 1.24,
      size.width,
      size.height * 0.56,
    );
    path.lineTo(size.width, 0);

    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = color;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _TieDomeBorderPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
  }
}

/// Clean stylized vector crest painter for Dragon (left) and Tiger (right)
class _CrestEmblemPainter extends CustomPainter {
  final bool isDragon;

  _CrestEmblemPainter({required this.isDragon});

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    final Paint bg = Paint()
      ..color = isDragon ? const Color(0xFF064E3B) : const Color(0xFF7C2D12);
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), bg);

    final Paint mainPaint = Paint()
      ..color = isDragon ? const Color(0xFF6EE7B7) : const Color(0xFFFDE68A)
      ..style = PaintingStyle.fill;

    final Paint accentPaint = Paint()
      ..color = isDragon ? const Color(0xFF10B981) : const Color(0xFFF97316)
      ..style = PaintingStyle.fill;

    if (isDragon) {
      // Stylized fierce dragon head profile facing right
      final Path p = Path()
        ..moveTo(w * 0.16, h * 0.72)
        ..quadraticBezierTo(w * 0.12, h * 0.34, w * 0.42, h * 0.20)
        ..lineTo(w * 0.30, h * 0.08)
        ..lineTo(w * 0.52, h * 0.18)
        ..lineTo(w * 0.64, h * 0.09)
        ..lineTo(w * 0.64, h * 0.24)
        ..quadraticBezierTo(w * 0.86, h * 0.32, w * 0.88, h * 0.48)
        ..lineTo(w * 0.62, h * 0.50)
        ..lineTo(w * 0.82, h * 0.62)
        ..quadraticBezierTo(w * 0.64, h * 0.82, w * 0.36, h * 0.82)
        ..close();
      canvas.drawPath(p, mainPaint);

      final Path inner = Path()
        ..moveTo(w * 0.28, h * 0.68)
        ..quadraticBezierTo(w * 0.26, h * 0.42, w * 0.50, h * 0.30)
        ..lineTo(w * 0.76, h * 0.42)
        ..lineTo(w * 0.50, h * 0.52)
        ..quadraticBezierTo(w * 0.48, h * 0.66, w * 0.28, h * 0.68)
        ..close();
      canvas.drawPath(inner, accentPaint);

      // Glowing eye
      canvas.drawCircle(
        Offset(w * 0.58, h * 0.37),
        w * 0.055,
        Paint()..color = const Color(0xFFFEF08A),
      );
    } else {
      // Stylized fierce tiger face front-on with ears & stripes
      final Path earsL = Path()
        ..moveTo(w * 0.20, h * 0.38)
        ..lineTo(w * 0.18, h * 0.14)
        ..lineTo(w * 0.40, h * 0.24)
        ..close();
      final Path earsR = Path()
        ..moveTo(w * 0.80, h * 0.38)
        ..lineTo(w * 0.82, h * 0.14)
        ..lineTo(w * 0.60, h * 0.24)
        ..close();
      canvas.drawPath(earsL, accentPaint);
      canvas.drawPath(earsR, accentPaint);

      canvas.drawCircle(Offset(w * 0.50, h * 0.52), w * 0.34, mainPaint);

      // Stripes
      final Paint stripe = Paint()
        ..color = const Color(0xFF451A03)
        ..strokeWidth = w * 0.05
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
          Offset(w * 0.50, h * 0.20), Offset(w * 0.50, h * 0.36), stripe);
      canvas.drawLine(
          Offset(w * 0.36, h * 0.28), Offset(w * 0.42, h * 0.38), stripe);
      canvas.drawLine(
          Offset(w * 0.64, h * 0.28), Offset(w * 0.58, h * 0.38), stripe);

      // Eyes
      final Paint eye = Paint()..color = const Color(0xFF451A03);
      canvas.drawCircle(Offset(w * 0.36, h * 0.48), w * 0.055, eye);
      canvas.drawCircle(Offset(w * 0.64, h * 0.48), w * 0.055, eye);

      // Nose
      final Path nose = Path()
        ..moveTo(w * 0.42, h * 0.60)
        ..lineTo(w * 0.58, h * 0.60)
        ..lineTo(w * 0.50, h * 0.70)
        ..close();
      canvas.drawPath(nose, eye);
    }
  }

  @override
  bool shouldRepaint(covariant _CrestEmblemPainter oldDelegate) =>
      oldDelegate.isDragon != isDragon;
}
