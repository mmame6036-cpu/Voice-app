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

class _DragonTigerSheetState extends State<DragonTigerSheet>
    with TickerProviderStateMixin {
  // Espresso & Gold NILE Live palette matching the design mockup
  static const Color kBgDark = Color(0xFF140D0A);
  static const Color kHeaderBg = Color(0xFF1C130F);
  static const Color kBottomBarBg = Color(0xFF130D0A);
  static const Color kGold = Color(0xFFD49B42);
  static const Color kGoldBright = Color(0xFFFFD700);
  static const Color kGoldLight = Color(0xFFFEF08A);
  static const Color kDragonRed = Color(0xFFDC2626);
  static const Color kTigerBlue = Color(0xFF2563EB);
  static const Color kTieGreen = Color(0xFF16A34A);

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

  // Game clock and video start once the user taps PLAY or a wheel section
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
  bool _isSettlingMyBet = false;

  VideoPlayerController? _videoCtrl;
  bool _videoReady = false;

  late final AnimationController _spinCtrl;
  late final AnimationController _pulseCtrl;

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
  int get _totalMyBetThisRound =>
      _effectiveMyDragon + _effectiveMyTie + _effectiveMyTiger;

  @override
  void initState() {
    super.initState();
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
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

    if (calcPhase == "REVEALING") {
      if (!_spinCtrl.isAnimating) {
        _spinCtrl.repeat();
      }
    } else if (_spinCtrl.isAnimating) {
      _spinCtrl.stop();
      _spinCtrl.value = 0;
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
          _playWinSound();
        }
      });
    });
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

    // Wait for first bet snapshot before deciding round has no bet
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

  /// Exact 120-degree sector hit-testing matching the 3-section wheel:
  /// - Top green arc  (TIE):    -150 deg .. -30 deg
  /// - Right blue arc (TIGER):   -30 deg ..  90 deg
  /// - Left red arc   (DRAGON):   90 deg .. 180 deg & -180 deg .. -150 deg
  void _handleWheelTap(TapUpDetails details, double wheelSize) {
    final Offset center = Offset(wheelSize / 2, wheelSize / 2);
    final Offset delta = details.localPosition - center;
    final double dist = delta.distance;
    final double outerR = wheelSize / 2;

    if (dist > outerR) return;
    if (!_gameStarted) {
      _startGameOnTap();
      return;
    }
    if (dist < outerR * 0.24) return;

    final double angleDeg = atan2(delta.dy, delta.dx) * (180.0 / pi);
    if (angleDeg >= -150.0 && angleDeg < -30.0) {
      _placeBet("tie");
    } else if (angleDeg >= -30.0 && angleDeg < 90.0) {
      _placeBet("tiger");
    } else {
      _placeBet("dragon");
    }
  }

  @override
  void dispose() {
    _roundDocSub?.cancel();
    _userSub?.cancel();
    _myBetSub?.cancel();
    _clockTimer?.cancel();
    _bannerTimer?.cancel();
    _spinCtrl.dispose();
    _pulseCtrl.dispose();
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

  String _formatPot(int n) {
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

  String _formatChipLabel(int val) {
    if (val >= 1000) {
      if (val % 1000 == 0) return "${val ~/ 1000}K";
      return "${(val / 1000).toStringAsFixed(1)}K";
    }
    return "$val";
  }

  Color _chipColor(int val) {
    if (val >= 10000) return const Color(0xFF7C3AED);
    if (val >= 5000) return const Color(0xFF0891B2);
    if (val >= 2000) return const Color(0xFF059669);
    if (val >= 1000) return const Color(0xFF2563EB);
    if (val >= 500) return const Color(0xFFD97706);
    return const Color(0xFF16A34A);
  }

  Color _winnerAccentColor(String? side) {
    if (side == 'dragon') return kDragonRed;
    if (side == 'tiger') return kTigerBlue;
    if (side == 'tie') return kTieGreen;
    return kGoldBright;
  }

  String _winnerTitle(String? side) {
    if (side == 'dragon') return "DRAGON";
    if (side == 'tiger') return "TIGER";
    if (side == 'tie') return "TIE";
    return "-";
  }

  @override
  Widget build(BuildContext context) {
    final Size screenSize = MediaQuery.of(context).size;
    final double sheetH = (screenSize.height * 0.56)
        .clamp(390.0, max(410.0, screenSize.width * 1.18));

    final bool isSettlement = _phase == "SETTLEMENT" && _winner != null;
    final bool isRevealing = _phase == "REVEALING";

    return SafeArea(
      top: false,
      child: Container(
        width: double.infinity,
        height: sheetH,
        decoration: BoxDecoration(
          color: kBgDark,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          border: Border(
            top: BorderSide(color: kGold.withOpacity(0.55), width: 1.4),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.75),
              blurRadius: 24,
              offset: const Offset(0, -6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          child: Column(
            children: [
              // 1. HEADER BAR ("Dragon vs Tiger" + Close X)
              _buildHeader(),

              // 2. PHASE & TIMER STRIP ("14s • BETTING" / "0s • SETTLEMENT")
              _buildPhaseBar(),

              // 3. MAIN ARENA (Red vs Blue Glow + Deragon.mp4 + 3-Section Golden Wheel)
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildSplitArenaBackground(),

                    if (_videoReady &&
                        _videoCtrl != null &&
                        _videoCtrl!.value.isInitialized &&
                        _videoCtrl!.value.size.width > 0 &&
                        _videoCtrl!.value.size.height > 0)
                      IgnorePointer(
                        child: Opacity(
                          opacity: isSettlement ? 0.25 : 0.42,
                          child: FittedBox(
                            fit: BoxFit.cover,
                            child: SizedBox(
                              width: _videoCtrl!.value.size.width,
                              height: _videoCtrl!.value.size.height,
                              child: VideoPlayer(_videoCtrl!),
                            ),
                          ),
                        ),
                      ),

                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: Alignment.center,
                            radius: 0.92,
                            colors: [
                              Colors.black
                                  .withOpacity(isSettlement ? 0.58 : 0.20),
                              Colors.black.withOpacity(0.55),
                            ],
                          ),
                        ),
                      ),
                    ),

                    LayoutBuilder(
                      builder: (context, constraints) {
                        final double maxWheelByH = constraints.maxHeight - 52;
                        final double maxWheelByW = constraints.maxWidth * 0.62;
                        final double wheelSize =
                            min(maxWheelByW, maxWheelByH).clamp(150.0, 255.0);

                        return Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Spacer(),
                            Stack(
                              alignment: Alignment.center,
                              children: [
                                Opacity(
                                  opacity: isSettlement ? 0.22 : 1.0,
                                  child: _buildBettingWheel(
                                    wheelSize,
                                    isRevealing: isRevealing,
                                    isSettlement: isSettlement,
                                  ),
                                ),

                                if (!_gameStarted)
                                  GestureDetector(
                                    onTap: _startGameOnTap,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 22,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          colors: [
                                            Color(0xFFF59E0B),
                                            Color(0xFFB45309),
                                          ],
                                        ),
                                        borderRadius: BorderRadius.circular(28),
                                        border: Border.all(
                                          color: kGoldLight,
                                          width: 1.8,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withOpacity(0.6),
                                            blurRadius: 12,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.play_arrow_rounded,
                                            color: Colors.white,
                                            size: 20,
                                          ),
                                          SizedBox(width: 4),
                                          Text(
                                            "PLAY",
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w900,
                                              letterSpacing: 0.8,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),

                                if (isSettlement)
                                  _buildSettlementCard(constraints.maxWidth),
                              ],
                            ),
                            const Spacer(),

                            if (isSettlement && _lastSettledWin > 0)
                              _buildCreditedToast(_lastSettledWin)
                            else
                              _buildInstructionPill(),
                            const SizedBox(height: 8),
                          ],
                        );
                      },
                    ),

                    if (_statusBanner != null)
                      Positioned(
                        top: 8,
                        left: 16,
                        right: 16,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFB91C1C).withOpacity(0.95),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: kGoldLight.withOpacity(0.5),
                                width: 1,
                              ),
                            ),
                            child: Text(
                              _statusBanner!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // 4. BOTTOM BAR: Balance + 6 Chips (100 - 10K) / Next Round Countdown
              _buildBottomBar(isSettlement: isSettlement),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: kHeaderBg,
        border: Border(
          bottom: BorderSide(color: Colors.white.withOpacity(0.08), width: 1),
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          const Text(
            "Dragon vs Tiger",
            style: TextStyle(
              color: Colors.white,
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.3,
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: InkWell(
              onTap: () => Navigator.pop(context),
              borderRadius: BorderRadius.circular(20),
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(Icons.close, color: Colors.white70, size: 20),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhaseBar() {
    final bool isBetting = _phase == "BETTING";
    final bool isRevealing = _phase == "REVEALING";
    final Color labelColor = isBetting
        ? kGoldBright
        : (isRevealing ? const Color(0xFFFB923C) : kGoldLight);
    final String displaySec =
        _phase == "SETTLEMENT" ? "0s" : "${_remainingSec}s";

    return Container(
      width: double.infinity,
      color: kBgDark,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.timer_outlined, color: labelColor, size: 15),
          const SizedBox(width: 5),
          Text(
            "$displaySec • $_phase",
            style: TextStyle(
              color: labelColor,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSplitArenaBackground() {
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                Color(0xFF4A100D),
                Color(0xFF280D0B),
                Color(0xFF0E1B30),
                Color(0xFF0D2E5E),
              ],
              stops: [0.0, 0.44, 0.56, 1.0],
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 150,
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(-0.85, 0.0),
                radius: 1.05,
                colors: [
                  const Color(0xFFEA580C).withOpacity(0.50),
                  const Color(0xFFDC2626).withOpacity(0.25),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            width: 150,
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0.85, 0.0),
                radius: 1.05,
                colors: [
                  const Color(0xFF38BDF8).withOpacity(0.42),
                  const Color(0xFF2563EB).withOpacity(0.28),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBettingWheel(
    double size, {
    required bool isRevealing,
    required bool isSettlement,
  }) {
    final double labelW = size * 0.36;
    final double labelH = size * 0.22;

    return GestureDetector(
      onTapUp: (details) => _handleWheelTap(details, size),
      child: AnimatedBuilder(
        animation: Listenable.merge([_spinCtrl, _pulseCtrl]),
        builder: (context, _) {
          final double spinAngle =
              isRevealing ? _spinCtrl.value * 2.0 * pi : 0.0;
          final double pulseValue = _pulseCtrl.value;

          return SizedBox(
            width: size,
            height: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: Size(size, size),
                  painter: _DragonTigerWheelPainter(
                    highlightSide:
                        (isRevealing || isSettlement) ? _winner : null,
                    pulse: pulseValue,
                    spinAngle: spinAngle,
                    isRevealing: isRevealing,
                  ),
                ),

                // TOP SLICE LABEL: TIE (22x) centered at (0.50, 0.20)
                Positioned(
                  left: (size * 0.50) - (labelW / 2),
                  top: (size * 0.20) - (labelH / 2),
                  width: labelW,
                  height: labelH,
                  child: IgnorePointer(
                    child: Center(
                      child: _WheelSliceLabel(
                        title: "TIE (22x)",
                        pot: "POT: ${_formatPot(_potTie)}",
                        me: "ME: ${_formatNumExact(_effectiveMyTie)}",
                      ),
                    ),
                  ),
                ),

                // BOTTOM-LEFT SLICE LABEL: DRAGON (2x) centered at (0.24, 0.64)
                Positioned(
                  left: (size * 0.24) - (labelW / 2),
                  top: (size * 0.64) - (labelH / 2),
                  width: labelW,
                  height: labelH,
                  child: IgnorePointer(
                    child: Center(
                      child: _WheelSliceLabel(
                        title: "DRAGON (2x)",
                        pot: "POT: ${_formatPot(_potDragon)}",
                        me: "ME: ${_formatNumExact(_effectiveMyDragon)}",
                      ),
                    ),
                  ),
                ),

                // BOTTOM-RIGHT SLICE LABEL: TIGER (2x) centered at (0.76, 0.64)
                Positioned(
                  left: (size * 0.76) - (labelW / 2),
                  top: (size * 0.64) - (labelH / 2),
                  width: labelW,
                  height: labelH,
                  child: IgnorePointer(
                    child: Center(
                      child: _WheelSliceLabel(
                        title: "TIGER (2x)",
                        pot: "POT: ${_formatPot(_potTiger)}",
                        me: "ME: ${_formatNumExact(_effectiveMyTiger)}",
                      ),
                    ),
                  ),
                ),

                // Center ornate golden medallion
                IgnorePointer(
                  child: Container(
                    width: size * 0.27,
                    height: size * 0.27,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const RadialGradient(
                        colors: [
                          Color(0xFF4A2E14),
                          Color(0xFF26160B),
                        ],
                      ),
                      border: Border.all(
                        color: kGoldBright,
                        width: 3.0,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.75),
                          blurRadius: 10,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: CustomPaint(
                      painter: _CenterEmblemPainter(),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSettlementCard(double maxWidth) {
    final String sideText = _winnerTitle(_winner);
    final Color accent = _winnerAccentColor(_winner);
    final int myBet = _totalMyBetThisRound;
    final int wonAmt = _lastSettledWin;
    final double cardW = min(maxWidth * 0.80, 290.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: cardW,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                const Color(0xFFB45309).withOpacity(0.95),
                accent.withOpacity(0.92),
                const Color(0xFFB45309).withOpacity(0.95),
              ],
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kGoldLight, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: accent.withOpacity(0.55),
                blurRadius: 16,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.auto_awesome, color: kGoldLight, size: 17),
              const SizedBox(width: 6),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    "$sideText WINS!",
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.0,
                      shadows: [
                        Shadow(
                          color: Colors.black54,
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.auto_awesome, color: kGoldLight, size: 17),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: cardW * 0.90,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF1F1610).withOpacity(0.92),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kGold.withOpacity(0.85), width: 1.3),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.65),
                blurRadius: 14,
              ),
            ],
          ),
          child: Column(
            children: [
              Text(
                "Winning Side: $sideText",
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                "Your Bet: ${_formatNumExact(myBet)}",
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 5),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    wonAmt > 0
                        ? "Won: +${_formatNumExact(wonAmt)} Coins"
                        : (myBet > 0 ? "Won: 0 Coins" : "Round Finished"),
                    style: TextStyle(
                      color: wonAmt > 0 ? kGoldLight : Colors.white70,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (wonAmt > 0) ...[
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.monetization_on,
                      color: kGoldBright,
                      size: 15,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCreditedToast(int wonAmt) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF14532D).withOpacity(0.92),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kGoldBright, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: kTieGreen.withOpacity(0.45),
            blurRadius: 10,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.auto_awesome, color: kGoldLight, size: 13),
          const SizedBox(width: 5),
          Text(
            "+${_formatNumExact(wonAmt)} Coins credited!",
            style: const TextStyle(
              color: kGoldLight,
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(width: 5),
          const Icon(Icons.auto_awesome, color: kGoldLight, size: 13),
        ],
      ),
    );
  }

  Widget _buildInstructionPill() {
    final String text;
    if (!_gameStarted) {
      text = "Tap PLAY to join the live round";
    } else if (_phase == "REVEALING") {
      text = "Revealing winner...";
    } else {
      text =
          "Tap a section to place bet • ${_formatChipLabel(_selectedChip)} Chip Selected";
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.68),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kGold.withOpacity(0.45), width: 1),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Color(0xFFF3E8DC),
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildBottomBar({required bool isSettlement}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: kBottomBarBg,
        border: Border(
          top: BorderSide(color: Colors.white.withOpacity(0.08), width: 1),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.45),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: kGold.withOpacity(0.35), width: 1),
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
                Text(
                  _formatNumExact(_effectiveCoins),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isSettlement)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                "Next round in ${_remainingSec}s...",
                style: const TextStyle(
                  color: Color(0xFFD6C7B9),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: _chips.map((val) {
                    final bool sel = _selectedChip == val;
                    final Color baseColor = _chipColor(val);
                    return GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _selectedChip = val);
                      },
                      child: Opacity(
                        opacity: isSettlement ? 0.35 : 1.0,
                        child: AnimatedScale(
                          scale: sel && !isSettlement ? 1.08 : 1.0,
                          duration: const Duration(milliseconds: 140),
                          child: Container(
                            width: 38,
                            height: 38,
                            margin: const EdgeInsets.symmetric(horizontal: 2.5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  Color.lerp(baseColor, Colors.white, 0.20)!,
                                  baseColor,
                                  Color.lerp(baseColor, Colors.black, 0.28)!,
                                ],
                              ),
                              border: Border.all(
                                color: sel ? kGoldLight : Colors.white70,
                                width: sel ? 2.5 : 1.4,
                              ),
                              boxShadow: sel && !isSettlement
                                  ? [
                                      BoxShadow(
                                        color: kGoldBright.withOpacity(0.55),
                                        blurRadius: 8,
                                        spreadRadius: 0.5,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Container(
                              margin: const EdgeInsets.all(2.5),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withOpacity(0.5),
                                  width: 0.9,
                                ),
                              ),
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    _formatChipLabel(val),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9.5,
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
            ),
          ),
        ],
      ),
    );
  }
}

class _WheelSliceLabel extends StatelessWidget {
  final String title;
  final String pot;
  final String me;

  const _WheelSliceLabel({
    required this.title,
    required this.pot,
    required this.me,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12.0,
              fontWeight: FontWeight.w900,
              shadows: [
                Shadow(
                  color: Colors.black87,
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 1),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            pot,
            style: const TextStyle(
              color: Color(0xFFE5E7EB),
              fontSize: 9.2,
              fontWeight: FontWeight.w700,
              shadows: [
                Shadow(color: Colors.black87, blurRadius: 3),
              ],
            ),
          ),
        ),
        const SizedBox(height: 1),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            me,
            style: const TextStyle(
              color: Color(0xFFFEF08A),
              fontSize: 9.6,
              fontWeight: FontWeight.w900,
              shadows: [
                Shadow(color: Colors.black87, blurRadius: 3),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DragonTigerWheelPainter extends CustomPainter {
  final String? highlightSide;
  final double pulse;
  final double spinAngle;
  final bool isRevealing;

  _DragonTigerWheelPainter({
    required this.highlightSide,
    required this.pulse,
    required this.spinAngle,
    required this.isRevealing,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double outerRadius = size.width / 2;
    final double wheelRadius = outerRadius - 6.0;
    final Rect wheelRect = Rect.fromCircle(center: center, radius: wheelRadius);

    // Outer metallic gold bevel ring
    final Paint bezelPaint = Paint()
      ..shader = const SweepGradient(
        colors: [
          Color(0xFF92400E),
          Color(0xFFFFD700),
          Color(0xFFB45309),
          Color(0xFFFEF08A),
          Color(0xFFD49B42),
          Color(0xFF92400E),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: outerRadius));
    canvas.drawCircle(center, outerRadius, bezelPaint);

    // 3 equal 120-degree sectors matching the mockup
    const double degToRad = pi / 180.0;
    const double tieStart = -150.0 * degToRad;
    const double tigerStart = -30.0 * degToRad;
    const double dragonStart = 90.0 * degToRad;
    const double sweep = 120.0 * degToRad;

    _drawSlice(
      canvas,
      wheelRect,
      tieStart,
      sweep,
      const Color(0xFF22C55E),
      const Color(0xFF15803D),
      const Color(0xFF14532D),
      isHighlighted: highlightSide == 'tie',
    );
    _drawSlice(
      canvas,
      wheelRect,
      dragonStart,
      sweep,
      const Color(0xFFEF4444),
      const Color(0xFFB91C1C),
      const Color(0xFF7F1D1D),
      isHighlighted: highlightSide == 'dragon',
    );
    _drawSlice(
      canvas,
      wheelRect,
      tigerStart,
      sweep,
      const Color(0xFF3B82F6),
      const Color(0xFF1D4ED8),
      const Color(0xFF1E3A8A),
      isHighlighted: highlightSide == 'tiger',
    );

    // Gold divider spokes between slices
    final Paint spokePaint = Paint()
      ..color = const Color(0xFFFFD700)
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;

    for (final deg in [-150.0, -30.0, 90.0]) {
      final rad = deg * degToRad;
      final Offset p = Offset(
        center.dx + cos(rad) * wheelRadius,
        center.dy + sin(rad) * wheelRadius,
      );
      canvas.drawLine(center, p, spokePaint);
    }

    // Inner gold rim stroke
    final Paint rimStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..color = const Color(0xFFFEF08A);
    canvas.drawCircle(center, wheelRadius, rimStroke);

    // Animated reveal arc sweeping around the outer rim
    if (isRevealing) {
      final Paint arcPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.0
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withOpacity(0.85);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outerRadius - 2.5),
        spinAngle,
        pi * 0.55,
        false,
        arcPaint,
      );
    }
  }

  void _drawSlice(
    Canvas canvas,
    Rect rect,
    double startAngle,
    double sweepAngle,
    Color light,
    Color mid,
    Color dark, {
    required bool isHighlighted,
  }) {
    final Paint fill = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 1.0,
        colors: isHighlighted
            ? [
                Color.lerp(light, Colors.white, 0.25 + 0.2 * pulse)!,
                light,
                mid,
              ]
            : [light, mid, dark],
      ).createShader(rect);

    canvas.drawArc(rect, startAngle, sweepAngle, true, fill);

    if (isHighlighted) {
      final Paint glow = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.0 + (pulse * 2.0)
        ..color = const Color(0xFFFEF08A);
      canvas.drawArc(rect, startAngle, sweepAngle, true, glow);
    }
  }

  @override
  bool shouldRepaint(covariant _DragonTigerWheelPainter oldDelegate) {
    return oldDelegate.highlightSide != highlightSide ||
        oldDelegate.pulse != pulse ||
        oldDelegate.spinAngle != spinAngle ||
        oldDelegate.isRevealing != isRevealing;
  }
}

class _CenterEmblemPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = Offset(size.width / 2, size.height / 2);
    final double r = size.width * 0.36;

    // Stylized Yin-Yang emblem representing Dragon (Red) vs Tiger (Blue)
    final Rect oval = Rect.fromCircle(center: c, radius: r);
    final Paint redHalf = Paint()..color = const Color(0xFFDC2626);
    final Paint blueHalf = Paint()..color = const Color(0xFF2563EB);
    canvas.drawArc(oval, pi / 2, pi, true, redHalf);
    canvas.drawArc(oval, -pi / 2, pi, true, blueHalf);

    final double smallR = r / 2;
    canvas.drawCircle(Offset(c.dx, c.dy - smallR), smallR, redHalf);
    canvas.drawCircle(Offset(c.dx, c.dy + smallR), smallR, blueHalf);

    final Paint goldDot = Paint()..color = const Color(0xFFFEF08A);
    canvas.drawCircle(Offset(c.dx, c.dy - smallR), smallR * 0.28, goldDot);
    canvas.drawCircle(Offset(c.dx, c.dy + smallR), smallR * 0.28, goldDot);

    final Paint ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = const Color(0xFFFFD700);
    canvas.drawCircle(c, r, ring);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
