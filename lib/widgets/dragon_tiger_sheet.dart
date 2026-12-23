import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:video_player/video_player.dart';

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

class _DragonTigerSheetState extends State<DragonTigerSheet> {
  static const Color kGold = Color(0xFFD49B42);
  static const Color kGoldBright = Color(0xFFFFD700);
  static const Color kGoldLight = Color(0xFFFEF08A);

  // 22s total cycle: 0-15s BETTING | 15-18s REVEALING | 18-22s SETTLEMENT
  static const int kBettingDurationMs = 15000;
  static const int kRevealDurationMs = 3000;
  static const int kSettlementDurationMs = 4000;
  static const int kTotalCycleMs =
      kBettingDurationMs + kRevealDurationMs + kSettlementDurationMs;

  // Coins restricted strictly to 100 - 10,000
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

  // Game only runs when the user taps
  bool _gameStarted = false;

  String _resolvedUid = "";
  String _resolvedName = "Player";
  int _resolvedNumericId = 0;

  int _myCoins = 0;
  int _remainingSec = 15;
  int _serverOffsetMs = 0;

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
  int _lastSettledWin = 0;
  int _pendingWinCredit = 0;
  String _pendingWinRoundId = "";
  String _lastSettledRound = "";
  String? _statusBanner;
  String? _winToastText;
  String? _flashSide;
  Timer? _flashTimer;
  Timer? _winToastTimer;
  bool _isSettlingMyBet = false;

  VideoPlayerController? _videoCtrl;
  bool _videoReady = false;

  StreamSubscription? _roundDocSub;
  StreamSubscription? _userSub;
  StreamSubscription? _myBetSub;
  Timer? _clockTimer;
  Timer? _bannerTimer;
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

  @override
  void initState() {
    super.initState();
    _initVideoAsset();
    _initPlayerIdentity();
  }

  void _initVideoAsset() {
    _videoCtrl = VideoPlayerController.asset('assets/animation/Deragon.mp4')
      ..setLooping(true)
      ..setVolume(0.0);
    _videoCtrl!.initialize().then((_) {
      if (!mounted) return;
      setState(() => _videoReady = true);
      if (_gameStarted && _videoCtrl!.value.isInitialized) {
        _videoCtrl!.play();
      }
    }).catchError((_) {});
  }

  void _startGameOnTap() {
    if (_gameStarted) return;
    HapticFeedback.mediumImpact();
    setState(() => _gameStarted = true);
    if (_videoReady &&
        _videoCtrl != null &&
        _videoCtrl!.value.isInitialized) {
      _videoCtrl!.play();
    }
    _syncServerTimeOffset();
    _syncToCurrentGlobalRound();
    _startMasterClock();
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
      if (serverTs != null && mounted && _gameStarted) {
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
    return {'winner': winnerSide};
  }

  void _syncToCurrentGlobalRound() {
    if (!_gameStarted) return;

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
      if (_pendingWinRoundId != nextRoundId) {
        _pendingWinCredit = 0;
        _pendingWinRoundId = "";
      }

      _subscribeToRoundDoc(calcRoundNum);
      _subscribeToMyRoundBet(nextRoundId);
    }

    if (mounted &&
        (roundChanged || calcPhase != _phase || calcRemSec != _remainingSec)) {
      setState(() {
        _phase = calcPhase;
        _remainingSec = calcRemSec;
      });
    } else {
      _phase = calcPhase;
      _remainingSec = calcRemSec;
    }

    if (calcPhase == "REVEALING" || calcPhase == "SETTLEMENT") {
      if (_winner == null) {
        final outcome = _computeDeterministicOutcome(calcRoundNum);
        if (mounted) {
          setState(() {
            _winner = outcome['winner'].toString();
          });
        } else {
          _winner = outcome['winner'].toString();
        }
      }
      if (calcPhase == "SETTLEMENT" &&
          _winner != null &&
          _winner!.isNotEmpty) {
        _settleMyBetIfNeeded(nextRoundId, _winner!);
      }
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
          _showWinToast(won);
        }
      });
    });
  }

  void _showWinToast(int won) {
    _winToastText = "+${_formatNumExact(won)}";
    _winToastTimer?.cancel();
    _winToastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _winToastText = null);
    });
    _playWinSound();
  }

  void _startMasterClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted || !_gameStarted) return;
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
          _showWinToast(creditedWin);
        });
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
    if (!_gameStarted) {
      _startGameOnTap();
      return;
    }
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
    _winToastTimer?.cancel();
    _flashTimer?.cancel();
    _winAudioPlayer?.dispose();
    _videoCtrl?.dispose();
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
    if (n >= 1000) {
      if (n % 1000 == 0) return "${n ~/ 1000}K";
      return "${(n / 1000).toStringAsFixed(1)}K";
    }
    return "$n";
  }

  Color _chipColor(int val) {
    if (val >= 10000) return const Color(0xFF7C3AED);
    if (val >= 5000) return const Color(0xFF06B6D4);
    if (val >= 2000) return const Color(0xFF10B981);
    if (val >= 1000) return const Color(0xFF3B82F6);
    if (val >= 500) return const Color(0xFFF59E0B);
    return const Color(0xFF22C55E);
  }

  Widget _buildMyBetBadge(int amount, Color accent) {
    if (amount <= 0) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.72),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: accent, width: 1.0),
      ),
      child: Text(
        "ME: ${_formatNum(amount)}",
        style: const TextStyle(
          color: kGoldLight,
          fontSize: 10,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _buildPotChip(int pot) {
    if (pot <= 0) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.55),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        _formatNum(pot),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final MediaQueryData mq = MediaQuery.of(context);
    final double screenW = mq.size.width;
    final double screenH = mq.size.height;
    final double bottomSafe = mq.viewPadding.bottom;

    // Compact square-ish box kept well above Android navigation buttons
    final double boxMaxW = min(screenW * 0.90, 390.0);
    final double videoAreaMaxH = min(screenH * 0.44, 340.0);
    final double videoAR =
        (_videoReady && _videoCtrl != null && _videoCtrl!.value.size.height > 0)
            ? _videoCtrl!.value.aspectRatio.clamp(0.75, 1.45).toDouble()
            : 1.0;

    // Keep box width tightly matched to the video so nothing crops or stretches
    final double contentW = min(boxMaxW, videoAreaMaxH * videoAR);
    final double videoH = contentW / videoAR;

    final bool isSettlement = _phase == "SETTLEMENT" && _winner != null;
    final bool tieWin = isSettlement && _winner == 'tie';
    final bool dragonWin = isSettlement && _winner == 'dragon';
    final bool tigerWin = isSettlement && _winner == 'tiger';

    return Padding(
      padding: EdgeInsets.fromLTRB(8, 0, 8, bottomSafe + 10),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          width: contentW,
          decoration: BoxDecoration(
            color: const Color(0xFF0E0B08),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: kGold.withOpacity(0.85),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.7),
                blurRadius: 14,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 1. PURE Deragon.mp4 VIDEO + TRANSPARENT HITBOXES
                // (NO fake wheel, NO Yin-Yang, NO dark scrim blocking the video)
                SizedBox(
                  width: contentW,
                  height: videoH,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_videoReady &&
                          _videoCtrl != null &&
                          _videoCtrl!.value.isInitialized)
                        VideoPlayer(_videoCtrl!)
                      else
                        Container(color: Colors.black),

                      // Hitbox Layer aligned strictly to the video's layout:
                      // - 0..24%: Dragon / VS / Tiger video artwork (untouched)
                      // - 24..44%: Green TIE area in video center
                      // - 44..84%: Left Blue DRAGON 1:2 | Right Yellow TIGER 1:2
                      // - 84..100%: Video bottom chip decoration
                      Column(
                        children: [
                          // Top clear zone (24%) — small timer pill (left) + close X (right) only
                          Expanded(
                            flex: 24,
                            child: Stack(
                              children: [
                                Positioned(
                                  top: 5,
                                  left: 5,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.62),
                                      borderRadius: BorderRadius.circular(3),
                                      border: Border.all(
                                        color: kGold.withOpacity(0.7),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Text(
                                      _gameStarted
                                          ? "${_phase == 'SETTLEMENT' ? 0 : _remainingSec}s • $_phase"
                                          : "READY",
                                      style: const TextStyle(
                                        color: kGoldLight,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: GestureDetector(
                                    onTap: () => Navigator.pop(context),
                                    child: Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        color: Colors.black.withOpacity(0.65),
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                      child: const Icon(
                                        Icons.close,
                                        color: Colors.white,
                                        size: 16,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Transparent Hitbox: TIE (Top green wedge in video)
                          Expanded(
                            flex: 20,
                            child: Row(
                              children: [
                                const Spacer(flex: 2),
                                Expanded(
                                  flex: 6,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _placeBet("tie"),
                                    child: Container(
                                      decoration: (tieWin ||
                                              _flashSide == "tie")
                                          ? BoxDecoration(
                                              color: const Color(0xFF22C55E)
                                                  .withOpacity(
                                                      tieWin ? 0.25 : 0.16),
                                              border: Border.all(
                                                color: kGoldLight,
                                                width: tieWin ? 2.0 : 1.2,
                                              ),
                                            )
                                          : null,
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          _buildPotChip(_potTie),
                                          if (_effectiveMyTie > 0) ...[
                                            const SizedBox(height: 2),
                                            _buildMyBetBadge(
                                              _effectiveMyTie,
                                              const Color(0xFF22C55E),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const Spacer(flex: 2),
                              ],
                            ),
                          ),

                          // Transparent Hitboxes: DRAGON (Left blue) & TIGER (Right yellow/orange)
                          Expanded(
                            flex: 40,
                            child: Row(
                              children: [
                                Expanded(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _placeBet("dragon"),
                                    child: Container(
                                      decoration: (dragonWin ||
                                              _flashSide == "dragon")
                                          ? BoxDecoration(
                                              color: const Color(0xFF3B82F6)
                                                  .withOpacity(
                                                      dragonWin ? 0.25 : 0.16),
                                              border: Border.all(
                                                color: kGoldLight,
                                                width: dragonWin ? 2.0 : 1.2,
                                              ),
                                            )
                                          : null,
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          _buildPotChip(_potDragon),
                                          if (_effectiveMyDragon > 0) ...[
                                            const SizedBox(height: 3),
                                            _buildMyBetBadge(
                                              _effectiveMyDragon,
                                              const Color(0xFF60A5FA),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _placeBet("tiger"),
                                    child: Container(
                                      decoration: (tigerWin ||
                                              _flashSide == "tiger")
                                          ? BoxDecoration(
                                              color: const Color(0xFFF59E0B)
                                                  .withOpacity(
                                                      tigerWin ? 0.25 : 0.16),
                                              border: Border.all(
                                                color: kGoldLight,
                                                width: tigerWin ? 2.0 : 1.2,
                                              ),
                                            )
                                          : null,
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          _buildPotChip(_potTiger),
                                          if (_effectiveMyTiger > 0) ...[
                                            const SizedBox(height: 3),
                                            _buildMyBetBadge(
                                              _effectiveMyTiger,
                                              const Color(0xFFFBBF24),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Bottom video padding (16%)
                          const Spacer(flex: 16),
                        ],
                      ),

                      // Compact Winner Result Pill during Settlement
                      if (isSettlement)
                        Positioned(
                          top: 34,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.80),
                                borderRadius: BorderRadius.circular(4),
                                border:
                                    Border.all(color: kGoldBright, width: 1.2),
                              ),
                              child: Text(
                                _lastSettledWin > 0
                                    ? "${_winner!.toUpperCase()} WINS!  +${_formatNumExact(_lastSettledWin)}"
                                    : "${_winner!.toUpperCase()} WINS!",
                                style: const TextStyle(
                                  color: kGoldLight,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ),

                      // Notice Toast (Insufficient coins / Betting closed)
                      if (_statusBanner != null)
                        Positioned(
                          top: 34,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFB91C1C),
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Text(
                                _statusBanner!,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ),

                      // Win Credit Toast
                      if (_winToastText != null && !isSettlement)
                        Positioned(
                          top: 34,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF15803D),
                                borderRadius: BorderRadius.circular(4),
                                border:
                                    Border.all(color: kGoldLight, width: 1.0),
                              ),
                              child: Text(
                                _winToastText!,
                                style: const TextStyle(
                                  color: kGoldLight,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ),

                      // Tap-to-Start button (Only before first tap)
                      if (!_gameStarted)
                        Positioned.fill(
                          child: GestureDetector(
                            onTap: _startGameOnTap,
                            child: Container(
                              color: Colors.black.withOpacity(0.35),
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFD97706),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: kGoldLight,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: const Text(
                                    "▶ START",
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                // 2. COMPACT BOTTOM BAR: Live Balance + 6 Chips (100 - 10K)
                Container(
                  width: double.infinity,
                  color: const Color(0xFF14100D),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.monetization_on,
                        color: kGoldBright,
                        size: 14,
                      ),
                      const SizedBox(width: 3),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 88),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _formatNumExact(_effectiveCoins),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: _chips.map((val) {
                                final bool sel = _selectedChip == val;
                                return GestureDetector(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() => _selectedChip = val);
                                  },
                                  child: Container(
                                    width: sel ? 34 : 30,
                                    height: sel ? 34 : 30,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: _chipColor(val),
                                      border: Border.all(
                                        color:
                                            sel ? kGoldLight : Colors.white54,
                                        width: sel ? 2.0 : 1.0,
                                      ),
                                    ),
                                    child: Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          _formatNum(val),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 8.5,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
