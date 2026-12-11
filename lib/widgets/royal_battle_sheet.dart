import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class _PlayingCard {
  final int rank; // 2..14 (11=J, 12=Q, 13=K, 14=A)
  final String suit; // '♠', '♥', '♦', '♣'

  const _PlayingCard({required this.rank, required this.suit});

  bool get isRed => suit == '♥' || suit == '♦';

  String get rankLabel {
    switch (rank) {
      case 14:
        return 'A';
      case 13:
        return 'K';
      case 12:
        return 'Q';
      case 11:
        return 'J';
      default:
        return '$rank';
    }
  }
}

class _HandEval {
  final int category; // 6=Set, 5=PureSeq, 4=Seq, 3=Color, 2=Pair, 1=HighCard
  final String label;
  final List<int> tieBreakers;

  const _HandEval({
    required this.category,
    required this.label,
    required this.tieBreakers,
  });
}

class _LandedChip {
  final int value;
  final double dx;
  final double dy;

  const _LandedChip({
    required this.value,
    required this.dx,
    required this.dy,
  });
}

class _FlyingChip {
  final int id;
  final int value;
  final double startX;
  final double startY;
  final double targetX;
  final double targetY;

  const _FlyingChip({
    required this.id,
    required this.value,
    required this.startX,
    required this.startY,
    required this.targetX,
    required this.targetY,
  });
}

class RoyalBattleSheet extends StatefulWidget {
  final String roomId;
  final String userName;
  final String userUid;
  final int userNumericId;

  const RoyalBattleSheet({
    super.key,
    required this.roomId,
    required this.userName,
    required this.userUid,
    required this.userNumericId,
  });

  static Future<void> show(
    BuildContext context, {
    required String roomId,
    required String userName,
    required String userUid,
    required int userNumericId,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black26, // የላይኛው የሩም መቀመጫዎች በግልጽ እንዲታዩ
      builder: (_) => RoyalBattleSheet(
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
  static const Color kGoldBright = Color(0xFFFFD700);
  static const Color kGoldLight = Color(0xFFFEF08A);
  static const Color kGoldDeep = Color(0xFFB45309);
  static const Color kBlueRoyal = Color(0xFF1D4ED8);
  static const Color kBlueLight = Color(0xFF38BDF8);
  static const Color kRedRoyal = Color(0xFFB91C1C);
  static const Color kRedLight = Color(0xFFF87171);
  static const Color kDarkNavy = Color(0xFF0A1128);

  static const List<int> _chips = [10, 100, 1000, 10000, 100000];

  static const Map<String, double> _multipliers = {
    'blue': 1.95,
    'red': 1.95,
    'pair': 3.5,
    'color': 10.0,
    'sequence': 15.0,
    'pure_seq': 100.0,
    'set': 100.0,
  };

  final Random _random = Random();
  StreamSubscription? _walletSub;
  Timer? _roundTimer;
  Timer? _botBetTimer;
  late AnimationController _winPulseCtrl;

  int _userCoins = 0;
  int _selectedChipIndex = 0;
  int _secondsLeft = 15;
  bool _soundOn = true;
  bool _isStartingBanner = true; // 'Start' ባነር ለ1.5 ሰከንድ
  bool _isRevealing = false;
  int _revealedCardCount = 0; // 0, 1, 2, 3 (ካርዶች አንድ በአንድ እንዲገለጡ)
  bool _showResultSummary = false; // 'Your Prize' & 'Top Winner' ሰሌዳ
  bool _isPlacingBet = false;

  final Map<String, int> _myBets = {
    'blue': 0,
    'red': 0,
    'pair': 0,
    'color': 0,
    'sequence': 0,
    'pure_seq': 0,
    'set': 0,
  };

  final Map<String, int> _totalPoolBets = {
    'blue': 0,
    'red': 0,
    'pair': 0,
    'color': 0,
    'sequence': 0,
    'pure_seq': 0,
    'set': 0,
  };

  final Map<String, List<_LandedChip>> _zoneChips = {
    'blue': [],
    'red': [],
    'pair': [],
    'color': [],
    'sequence': [],
    'pure_seq': [],
    'set': [],
  };

  final List<_FlyingChip> _flyingChips = [];
  int _flySeq = 0;

  List<_PlayingCard> _blueCards = [];
  List<_PlayingCard> _redCards = [];
  _HandEval? _blueEval;
  _HandEval? _redEval;
  String _winnerSide = ''; // 'BLUE' or 'RED'
  List<String> _winningZones = [];
  int _lastRoundWinCoins = 0;
  int _lastRoundTotalBet = 0;

  // History of winners: 'B' or 'R' (newest at index 0)
  final List<String> _history = ['B', 'R', 'B', 'B', 'R', 'B', 'R', 'R', 'B', 'R'];

  List<Map<String, dynamic>> _topWinners = [
    {"name": "👑King_Abebe", "win": 385000},
    {"name": "✨Queen_Sara", "win": 210000},
    {"name": "💎VIP_Kedir", "win": 125000},
  ];

  @override
  void initState() {
    super.initState();
    _winPulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..repeat(reverse: true);
    _listenToWallet();
    _startNewRound();
  }

  @override
  void dispose() {
    _walletSub?.cancel();
    _roundTimer?.cancel();
    _botBetTimer?.cancel();
    _winPulseCtrl.dispose();
    super.dispose();
  }

  Future<void> _playSound({bool heavy = false}) async {
    if (!_soundOn) return;
    try {
      await SystemSound.play(SystemSoundType.click);
      if (heavy) {
        await HapticFeedback.mediumImpact();
      } else {
        await HapticFeedback.selectionClick();
      }
    } catch (_) {}
  }

  void _listenToWallet() {
    if (widget.userUid.isEmpty || widget.userUid.startsWith('guest_')) return;
    _walletSub = FirebaseFirestore.instance
        .collection('users')
        .doc(widget.userUid)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      if (snap.exists && snap.data() != null) {
        setState(() {
          _userCoins = (snap.data()!['coins'] as num?)?.toInt() ?? _userCoins;
        });
      }
    });
  }

  void _startNewRound() {
    _roundTimer?.cancel();
    _botBetTimer?.cancel();

    setState(() {
      _secondsLeft = 15;
      _isStartingBanner = true;
      _isRevealing = false;
      _revealedCardCount = 0;
      _showResultSummary = false;
      _winnerSide = '';
      _winningZones = [];
      _lastRoundWinCoins = 0;
      _lastRoundTotalBet = 0;
      _blueCards = [];
      _redCards = [];
      _blueEval = null;
      _redEval = null;
      _flyingChips.clear();

      for (final k in _myBets.keys) {
        _myBets[k] = 0;
        _totalPoolBets[k] = (2 + _random.nextInt(8)) * 100;
        _zoneChips[k]!.clear();
      }
    });

    // '⚔️ Start ⚔️' ምልክት ከ1.4 ሰከንድ በኋላ ይጠፋል
    Future.delayed(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _isStartingBanner = false);
      }
    });

    // የሌሎች ተጫዋቾች የውርርድ ቺፕ እንቅስቃሴ
    _botBetTimer = Timer.periodic(const Duration(milliseconds: 1100), (_) {
      if (!mounted || _isRevealing) return;
      final keys = _totalPoolBets.keys.toList();
      final pick = keys[_random.nextInt(keys.length)];
      final addAmt = [100, 1000, 1000, 10000][_random.nextInt(4)];
      setState(() {
        _totalPoolBets[pick] = (_totalPoolBets[pick] ?? 0) + addAmt;
      });
      _spawnChipFly(pick, addAmt, fromBot: true);
    });

    _roundTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_secondsLeft > 1) {
        setState(() {
          _secondsLeft -= 1;
        });
      } else {
        timer.cancel();
        _botBetTimer?.cancel();
        _revealRoundOutcome();
      }
    });
  }

  void _spawnChipFly(String zone, int value, {bool fromBot = false}) {
    if (!mounted) return;
    _flySeq++;
    final int id = _flySeq;

    double targetX = 0.0;
    double targetY = 0.14;
    if (zone == 'blue') {
      targetX = -0.45;
      targetY = 0.14;
    } else if (zone == 'red') {
      targetX = 0.45;
      targetY = 0.14;
    } else {
      const order = ['pair', 'color', 'sequence', 'pure_seq', 'set'];
      final idx = order.indexOf(zone);
      targetX = -0.72 + (idx * 0.36);
      targetY = 0.48;
    }

    double startX = -0.25 + (_selectedChipIndex * 0.22);
    double startY = 0.88;
    if (fromBot) {
      startX = _random.nextBool() ? -0.92 : 0.92;
      startY = -0.2;
    }

    setState(() {
      _flyingChips.add(_FlyingChip(
        id: id,
        value: value,
        startX: startX,
        startY: startY,
        targetX: targetX,
        targetY: targetY,
      ));
    });

    Future.delayed(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      setState(() {
        _flyingChips.removeWhere((c) => c.id == id);
        final list = _zoneChips[zone]!;
        list.add(_LandedChip(
          value: value,
          dx: (_random.nextDouble() * 34) - 17,
          dy: (_random.nextDouble() * 14) - 7,
        ));
        if (list.length > 18) {
          list.removeAt(0);
        }
      });
    });
  }

  Future<void> _placeBet(String zone) async {
    if (_isRevealing) {
      _showToast("Round is revealing cards. Wait for next round!");
      return;
    }
    if (_isPlacingBet) return;

    final int chipAmount = _chips[_selectedChipIndex];
    if (_userCoins < chipAmount) {
      _showToast("Insufficient coins! Recharge in Wallet.");
      return;
    }

    _isPlacingBet = true;
    _playSound();
    _spawnChipFly(zone, chipAmount, fromBot: false);

    try {
      if (!widget.userUid.startsWith('guest_')) {
        final userRef =
            FirebaseFirestore.instance.collection('users').doc(widget.userUid);
        await FirebaseFirestore.instance.runTransaction((tx) async {
          final snap = await tx.get(userRef);
          final cur = (snap.data()?['coins'] as num?)?.toInt() ?? 0;
          if (cur < chipAmount) {
            throw Exception("Insufficient coins");
          }
          tx.update(userRef, {
            'coins': FieldValue.increment(-chipAmount),
          });
        });
      } else {
        setState(() {
          _userCoins -= chipAmount;
        });
      }

      if (mounted) {
        setState(() {
          _myBets[zone] = (_myBets[zone] ?? 0) + chipAmount;
          _totalPoolBets[zone] = (_totalPoolBets[zone] ?? 0) + chipAmount;
        });
      }
    } catch (_) {
      _showToast("Bet could not be placed.");
    } finally {
      _isPlacingBet = false;
    }
  }

  List<_PlayingCard> _buildShuffledDeck() {
    const suits = ['♠', '♥', '♦', '♣'];
    final List<_PlayingCard> deck = [];
    for (final s in suits) {
      for (int r = 2; r <= 14; r++) {
        deck.add(_PlayingCard(rank: r, suit: s));
      }
    }
    deck.shuffle(_random);
    return deck;
  }

  _HandEval _evaluateThreeCardHand(List<_PlayingCard> cards) {
    final sorted = List<_PlayingCard>.from(cards)
      ..sort((a, b) => b.rank.compareTo(a.rank));
    final r0 = sorted[0].rank;
    final r1 = sorted[1].rank;
    final r2 = sorted[2].rank;

    final bool isFlush =
        sorted[0].suit == sorted[1].suit && sorted[1].suit == sorted[2].suit;
    final bool isStraightNormal = (r0 - 1 == r1) && (r1 - 1 == r2);
    final bool isAceLowStraight = (r0 == 14 && r1 == 3 && r2 == 2);
    final bool isStraight = isStraightNormal || isAceLowStraight;

    final List<int> straightTie = isAceLowStraight ? [3, 2, 1] : [r0, r1, r2];

    if (r0 == r1 && r1 == r2) {
      return _HandEval(category: 6, label: "SET", tieBreakers: [r0]);
    }
    if (isFlush && isStraight) {
      return _HandEval(category: 5, label: "PURE SEQ", tieBreakers: straightTie);
    }
    if (isStraight) {
      return _HandEval(category: 4, label: "SEQUENCE", tieBreakers: straightTie);
    }
    if (isFlush) {
      return _HandEval(category: 3, label: "COLOR", tieBreakers: [r0, r1, r2]);
    }
    if (r0 == r1 || r1 == r2) {
      final int pairRank = r1;
      final int kicker = (r0 == r1) ? r2 : r0;
      return _HandEval(
          category: 2, label: "PAIR", tieBreakers: [pairRank, kicker]);
    }
    return _HandEval(
        category: 1, label: "HIGH CARD", tieBreakers: [r0, r1, r2]);
  }

  int _compareHands(_HandEval a, _HandEval b) {
    if (a.category != b.category) {
      return a.category.compareTo(b.category);
    }
    final int len = min(a.tieBreakers.length, b.tieBreakers.length);
    for (int i = 0; i < len; i++) {
      if (a.tieBreakers[i] != b.tieBreakers[i]) {
        return a.tieBreakers[i].compareTo(b.tieBreakers[i]);
      }
    }
    return 0;
  }

  Future<void> _revealRoundOutcome() async {
    final deck = _buildShuffledDeck();
    final blue = [deck[0], deck[1], deck[2]];
    final red = [deck[3], deck[4], deck[5]];

    final bEval = _evaluateThreeCardHand(blue);
    final rEval = _evaluateThreeCardHand(red);
    final int cmp = _compareHands(bEval, rEval);
    final String winSide = cmp >= 0 ? 'BLUE' : 'RED';
    final _HandEval winningHandEval = winSide == 'BLUE' ? bEval : rEval;

    final List<String> winZones = [winSide.toLowerCase()];
    if (winningHandEval.category == 2) winZones.add('pair');
    if (winningHandEval.category == 3) winZones.add('color');
    if (winningHandEval.category == 4) winZones.add('sequence');
    if (winningHandEval.category == 5) winZones.add('pure_seq');
    if (winningHandEval.category == 6) winZones.add('set');

    int totalBet = _myBets.values.fold<int>(0, (s, v) => s + v);
    int payout = 0;
    for (final z in winZones) {
      final int bet = _myBets[z] ?? 0;
      if (bet > 0) {
        payout += (bet * (_multipliers[z] ?? 0)).round();
      }
    }

    if (mounted) {
      setState(() {
        _isRevealing = true;
        _revealedCardCount = 1;
        _blueCards = blue;
        _redCards = red;
        _blueEval = bEval;
        _redEval = rEval;
        _winnerSide = winSide;
        _winningZones = winZones;
        _lastRoundWinCoins = payout;
        _lastRoundTotalBet = totalBet;
      });
      _playSound(heavy: true);
    }

    // 2ኛ ካርድ መገለጥ
    await Future.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    setState(() => _revealedCardCount = 2);
    _playSound(heavy: true);

    // 3ኛ ካርድ መገለጥ እና የሳንቲሞች መብረር
    await Future.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    setState(() {
      _revealedCardCount = 3;
      _history.insert(0, winSide == 'BLUE' ? 'B' : 'R');
      if (_history.length > 14) {
        _history.removeLast();
      }
    });
    _playSound(heavy: true);

    // የተሸናፊው ጎን ሳንቲሞች ወደ አሸናፊው ጎን ሲበሩ
    _flyLosingChipsToWinner(winSide);

    if (payout > 0) {
      if (!widget.userUid.startsWith('guest_')) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(widget.userUid)
            .set({
          'coins': FieldValue.increment(payout),
        }, SetOptions(merge: true)).catchError((_) {});
      } else if (mounted) {
        setState(() {
          _userCoins += payout;
        });
      }

      if (payout >= 5000 && widget.roomId.isNotEmpty) {
        FirebaseFirestore.instance
            .collection('rooms')
            .doc(widget.roomId)
            .collection('messages')
            .add({
          'sender': 'System',
          'senderUid': widget.userUid,
          'message':
              "👑 ${widget.userName} won $payout Coins in Royal Battle ($winSide - ${winningHandEval.label})!",
          'isSystem': true,
          'ts': DateTime.now().millisecondsSinceEpoch,
        }).catchError((_) {});
      }
    }

    // ከ1.1 ሰከንድ በኋላ የ'Your Prize' & 'Top Winner' ሰሌዳን ማሳየት
    await Future.delayed(const Duration(milliseconds: 1100));
    if (!mounted) return;
    setState(() {
      _topWinners = [
        {
          "name": payout > 0 ? "👑${widget.userName}" : "👑King_Abebe",
          "win": payout > 0 ? payout : 385000 + _random.nextInt(90000),
        },
        {"name": "✨Queen_Sara", "win": 210000 + _random.nextInt(50000)},
        {"name": "💎VIP_Kedir", "win": 125000 + _random.nextInt(40000)},
      ];
      _showResultSummary = true;
    });

    await Future.delayed(const Duration(seconds: 4));
    if (mounted) {
      _startNewRound();
    }
  }

  void _flyLosingChipsToWinner(String winSide) {
    final double fromX = winSide == 'BLUE' ? 0.45 : -0.45;
    final double toX = winSide == 'BLUE' ? -0.45 : 0.45;
    for (int i = 0; i < 6; i++) {
      Future.delayed(Duration(milliseconds: i * 65), () {
        if (!mounted || !_isRevealing) return;
        _flySeq++;
        final int id = _flySeq;
        setState(() {
          _flyingChips.add(_FlyingChip(
            id: id,
            value: 1000,
            startX: fromX + (_random.nextDouble() * 0.2 - 0.1),
            startY: 0.14,
            targetX: toX + (_random.nextDouble() * 0.2 - 0.1),
            targetY: 0.14,
          ));
        });
        Future.delayed(const Duration(milliseconds: 300), () {
          if (mounted) {
            setState(() => _flyingChips.removeWhere((c) => c.id == id));
          }
        });
      });
    }
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF1E3A8A),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  String _formatCompact(int val) {
    if (val >= 1000000) return "${(val / 1000000).toStringAsFixed(1)}M";
    if (val >= 1000) {
      return "${(val / 1000).toStringAsFixed(val % 1000 == 0 ? 0 : 1)}K";
    }
    return "$val";
  }

  Widget _buildCasinoChip(int value,
      {double size = 38, bool selected = false, bool mini = false}) {
    List<Color> colors;
    if (value >= 100000) {
      colors = const [Color(0xFFFDE047), Color(0xFFD97706)];
    } else if (value >= 10000) {
      colors = const [Color(0xFFC084FC), Color(0xFF7E22CE)];
    } else if (value >= 1000) {
      colors = const [Color(0xFFF87171), Color(0xFFB91C1C)];
    } else if (value >= 100) {
      colors = const [Color(0xFF4ADE80), Color(0xFF15803D)];
    } else {
      colors = const [Color(0xFF38BDF8), Color(0xFF0369A1)];
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: selected ? kGoldBright : Colors.white70,
          width: selected ? 2.5 : 1.3,
        ),
        boxShadow: selected
            ? [
                BoxShadow(
                  color: kGoldBright.withOpacity(0.9),
                  blurRadius: 10,
                )
              ]
            : null,
      ),
      child: Center(
        child: Container(
          width: size * 0.74,
          height: size * 0.74,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.black26,
            border: Border.all(color: Colors.white38, width: 0.8),
          ),
          child: Center(
            child: mini
                ? const SizedBox.shrink()
                : Text(
                    _formatCompact(value),
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: size * 0.24,
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildCardWidget(_PlayingCard? card, int cardIndex, bool isBlueSide) {
    final bool showFace =
        _isRevealing && cardIndex < _revealedCardCount && card != null;

    if (!showFace) {
      return Container(
        width: 28,
        height: 44,
        margin: const EdgeInsets.symmetric(horizontal: 1.5),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isBlueSide
                ? [const Color(0xFF1D4ED8), const Color(0xFF1E3A8A)]
                : [const Color(0xFFDC2626), const Color(0xFF7F1D1D)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: kGoldBright, width: 1.1),
        ),
        child: const Center(
          child: Text("👑", style: TextStyle(fontSize: 12)),
        ),
      );
    }

    return Container(
      width: 28,
      height: 44,
      margin: const EdgeInsets.symmetric(horizontal: 1.5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: kGoldBright, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.35),
            blurRadius: 4,
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            card.rankLabel,
            style: TextStyle(
              color: card.isRed ? Colors.red.shade700 : Colors.black87,
              fontWeight: FontWeight.w900,
              fontSize: 11.5,
              height: 1.0,
            ),
          ),
          Text(
            card.suit,
            style: TextStyle(
              color: card.isRed ? Colors.red.shade700 : Colors.black87,
              fontSize: 11.5,
              height: 1.05,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainSideBetBox({
    required String zone,
    required String title,
    required String multLabel,
    required List<Color> gradientColors,
    required Color borderColor,
  }) {
    final int myBet = _myBets[zone] ?? 0;
    final int poolBet = _totalPoolBets[zone] ?? 0;
    final bool isWin =
        _isRevealing && _revealedCardCount >= 3 && _winningZones.contains(zone);
    final List<_LandedChip> chipsOnZone = _zoneChips[zone] ?? [];

    return Expanded(
      child: GestureDetector(
        onTap: () => _placeBet(zone),
        child: AnimatedBuilder(
          animation: _winPulseCtrl,
          builder: (context, child) {
            return Container(
              height: 76,
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: gradientColors,
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isWin ? kGoldBright : borderColor,
                  width: isWin ? 2.6 : 1.4,
                ),
                boxShadow: isWin
                    ? [
                        BoxShadow(
                          color: kGoldBright
                              .withOpacity(0.4 + (_winPulseCtrl.value * 0.45)),
                          blurRadius: 14,
                        ),
                      ]
                    : [],
              ),
              child: child,
            );
          },
          child: Stack(
            alignment: Alignment.center,
            children: [
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: Colors.black38,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          multLabel,
                          style: const TextStyle(
                            color: kGoldBright,
                            fontWeight: FontWeight.w900,
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.black38,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      "${_formatCompact(myBet)} / ${_formatCompact(poolBet)}",
                      style: TextStyle(
                        color: myBet > 0 ? kGoldLight : Colors.white70,
                        fontWeight: FontWeight.w800,
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                ],
              ),
              ...chipsOnZone.map((c) => Transform.translate(
                    offset: Offset(c.dx, c.dy),
                    child: _buildCasinoChip(c.value, size: 15, mini: true),
                  )),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSpecialBetTile({
    required String zone,
    required String label,
    required String multText,
  }) {
    final int myBet = _myBets[zone] ?? 0;
    final int poolBet = _totalPoolBets[zone] ?? 0;
    final bool isWin =
        _isRevealing && _revealedCardCount >= 3 && _winningZones.contains(zone);

    return Expanded(
      child: GestureDetector(
        onTap: () => _placeBet(zone),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isWin
                  ? kGoldBright
                  : (myBet > 0 ? kGoldLight : kGoldDeep.withOpacity(0.75)),
              width: isWin ? 2.2 : (myBet > 0 ? 1.5 : 1.0),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 8.5,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                multText,
                style: const TextStyle(
                  color: kGoldBright,
                  fontWeight: FontWeight.w900,
                  fontSize: 10.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                "${_formatCompact(myBet)}/${_formatCompact(poolBet)}",
                style: TextStyle(
                  color: myBet > 0 ? const Color(0xFF4ADE80) : Colors.white60,
                  fontSize: 8.5,
                  fontWeight: FontWeight.bold,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openRulesDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E1B3D),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: kGoldBright, width: 1.6),
        ),
        title: const Text(
          "Royal Battle Rules",
          style: TextStyle(color: kGoldBright, fontWeight: FontWeight.w900),
        ),
        content: const Text(
          "1. Select a chip (10, 100, 1K, 10K, 100K) and place your bet.

"
          "2. Main Sides:
"
          "   • BLUE King: 1.95X
"
          "   • RED Queen: 1.95X

"
          "3. Special Winning Hand Bonuses:
"
          "   • PAIR: 3.5X
"
          "   • COLOR: 10X
"
          "   • SEQUENCE: 15X
"
          "   • PURE SEQ: 100X
"
          "   • SET: 100X",
          style: TextStyle(color: Colors.white, fontSize: 12.5, height: 1.45),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: kGoldDeep),
            onPressed: () => Navigator.pop(ctx),
            child: const Text("OK",
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _openHistoryDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E1B3D),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: kGoldBright, width: 1.6),
        ),
        title: const Text(
          "Recent Battle Records",
          style: TextStyle(
              color: kGoldBright, fontSize: 16, fontWeight: FontWeight.w900),
        ),
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _history.map((h) {
            final bool isB = h == 'B';
            return Chip(
              backgroundColor: isB ? kBlueRoyal : kRedRoyal,
              label: Text(
                isB ? "BLUE" : "RED",
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 11),
              ),
            );
          }).toList(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Close",
                style: TextStyle(
                    color: kGoldBright, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final int totalMyBet =
        _myBets.values.fold<int>(0, (sum, item) => sum + item);

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF1A2E66), Color(0xFF0D1736), kDarkNavy],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          border: Border(
            top: BorderSide(color: kGoldBright, width: 2.0),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Stack(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 1. Royal Battle Header Bar
                  Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFF233D82), Color(0xFF13224D)],
                      ),
                      border: Border(
                        bottom: BorderSide(color: kGoldDeep, width: 1.2),
                      ),
                    ),
                    child: Row(
                      children: [
                        _headerBtn(
                            Icons.receipt_long_rounded, _openHistoryDialog),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 3),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF78350F), Color(0xFF451A03)],
                            ),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: kGoldBright, width: 1.3),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text("👑 ", style: TextStyle(fontSize: 13)),
                              Text(
                                "Royal Battle",
                                style: TextStyle(
                                  color: kGoldLight,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13.5,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        _headerBtn(
                          _soundOn
                              ? Icons.volume_up_rounded
                              : Icons.volume_off_rounded,
                          () {
                            setState(() => _soundOn = !_soundOn);
                            if (_soundOn) _playSound();
                          },
                        ),
                        const SizedBox(width: 6),
                        _headerBtn(
                            Icons.question_mark_rounded, _openRulesDialog),
                        const SizedBox(width: 6),
                        _headerBtn(Icons.close_rounded,
                            () => Navigator.pop(context)),
                      ],
                    ),
                  ),

                  // 2. BLUE King vs RED Queen Card Battle Arena
                  Container(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Color(0xFF1D4ED8),
                          Color(0xFF1E1B4B),
                          Color(0xFFB91C1C),
                        ],
                        stops: [0.0, 0.5, 1.0],
                      ),
                    ),
                    child: Row(
                      children: [
                        // BLUE King Side
                        Expanded(
                          child: Row(
                            children: [
                              Column(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.black38,
                                      border: Border.all(
                                        color: (_isRevealing &&
                                                _revealedCardCount >= 3 &&
                                                _winnerSide == 'BLUE')
                                            ? kGoldBright
                                            : kBlueLight,
                                        width: 2.0,
                                      ),
                                    ),
                                    child: const Center(
                                      child: Text("🤴",
                                          style: TextStyle(fontSize: 21)),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  const Text(
                                    "BLUE",
                                    style: TextStyle(
                                      color: kBlueLight,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: List.generate(
                                        3,
                                        (i) => _buildCardWidget(
                                          i < _blueCards.length
                                              ? _blueCards[i]
                                              : null,
                                          i,
                                          true,
                                        ),
                                      ),
                                    ),
                                    if (_isRevealing &&
                                        _revealedCardCount >= 3 &&
                                        _blueEval != null)
                                      Positioned(
                                        bottom: 0,
                                        child: _handRankTag(
                                            _blueEval!.label,
                                            _winnerSide == 'BLUE'),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Center VS & Circular Timer
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFFFDE047),
                                      Color(0xFFD97706)
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: Colors.white, width: 1.1),
                                ),
                                child: const Text(
                                  "VS",
                                  style: TextStyle(
                                    color: Color(0xFF451A03),
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.black87,
                                  border: Border.all(
                                    color: _secondsLeft <= 3
                                        ? Colors.redAccent
                                        : kGoldBright,
                                    width: 1.8,
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    _isRevealing ? "0s" : "${_secondsLeft}s",
                                    style: TextStyle(
                                      color: _secondsLeft <= 3
                                          ? kRedLight
                                          : kGoldLight,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // RED Queen Side
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: List.generate(
                                        3,
                                        (i) => _buildCardWidget(
                                          i < _redCards.length
                                              ? _redCards[i]
                                              : null,
                                          i,
                                          false,
                                        ),
                                      ),
                                    ),
                                    if (_isRevealing &&
                                        _revealedCardCount >= 3 &&
                                        _redEval != null)
                                      Positioned(
                                        bottom: 0,
                                        child: _handRankTag(
                                            _redEval!.label,
                                            _winnerSide == 'RED'),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 4),
                              Column(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.black38,
                                      border: Border.all(
                                        color: (_isRevealing &&
                                                _revealedCardCount >= 3 &&
                                                _winnerSide == 'RED')
                                            ? kGoldBright
                                            : kRedLight,
                                        width: 2.0,
                                      ),
                                    ),
                                    child: const Center(
                                      child: Text("👸",
                                          style: TextStyle(fontSize: 21)),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  const Text(
                                    "RED",
                                    style: TextStyle(
                                      color: kRedLight,
                                      fontSize: 9.5,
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

                  // 3. History Strip (Blue/Red Dots + NEW badge)
                  Container(
                    height: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    color: const Color(0xFF09122B),
                    child: Row(
                      children: [
                        const Text(
                          "History:",
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: ListView.builder(
                            scrollDirection: Axis.horizontal,
                            itemCount: _history.length,
                            itemBuilder: (_, idx) {
                              final bool isB = _history[idx] == 'B';
                              return Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 14,
                                    height: 14,
                                    margin: const EdgeInsets.only(right: 4),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isB ? kBlueRoyal : kRedRoyal,
                                      border: Border.all(
                                          color: Colors.white70, width: 1),
                                    ),
                                  ),
                                  if (idx == 0)
                                    Container(
                                      margin: const EdgeInsets.only(right: 6),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 4, vertical: 0.5),
                                      decoration: BoxDecoration(
                                        color: kGoldBright,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        "NEW",
                                        style: TextStyle(
                                          color: Color(0xFF451A03),
                                          fontSize: 8,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 4. Betting Board (BLUE 1.95X | RED 1.95X + 5 Special Boxes)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            _buildMainSideBetBox(
                              zone: 'blue',
                              title: 'BLUE',
                              multLabel: '1.95X',
                              gradientColors: const [
                                Color(0xFF1D4ED8),
                                Color(0xFF1E3A8A)
                              ],
                              borderColor: kBlueLight,
                            ),
                            const SizedBox(width: 8),
                            _buildMainSideBetBox(
                              zone: 'red',
                              title: 'RED',
                              multLabel: '1.95X',
                              gradientColors: const [
                                Color(0xFFDC2626),
                                Color(0xFF7F1D1D)
                              ],
                              borderColor: kRedLight,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            _buildSpecialBetTile(
                              zone: 'pair',
                              label: 'PAIR',
                              multText: '3.5X',
                            ),
                            _buildSpecialBetTile(
                              zone: 'color',
                              label: 'COLOR',
                              multText: '10X',
                            ),
                            _buildSpecialBetTile(
                              zone: 'sequence',
                              label: 'SEQUENCE',
                              multText: '15X',
                            ),
                            _buildSpecialBetTile(
                              zone: 'pure_seq',
                              label: 'PURE SEQ',
                              multText: '100X',
                            ),
                            _buildSpecialBetTile(
                              zone: 'set',
                              label: 'SET',
                              multText: '100X',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // 5. Bottom Wallet + 5 Casino Chips Bar (10, 100, 1000, 10K, 100K)
                  Container(
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
                    decoration: const BoxDecoration(
                      color: Color(0xFF0B132B),
                      border: Border(
                        top: BorderSide(color: Colors.white12, width: 1),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: kGoldBright, width: 1.2),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.monetization_on,
                                      color: kGoldBright, size: 15),
                                  const SizedBox(width: 4),
                                  Text(
                                    "$_userCoins",
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                "Bet: $totalMyBet",
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 9,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: List.generate(_chips.length, (i) {
                              final int val = _chips[i];
                              final bool sel = _selectedChipIndex == i;
                              return GestureDetector(
                                onTap: () {
                                  setState(() => _selectedChipIndex = i);
                                  _playSound();
                                },
                                child: AnimatedScale(
                                  scale: sel ? 1.15 : 1.0,
                                  duration: const Duration(milliseconds: 140),
                                  child: _buildCasinoChip(val,
                                      size: 36, selected: sel),
                                ),
                              );
                            }),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // 6. '⚔️ Start ⚔️' Banner at round start
              if (_isStartingBanner)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 26, vertical: 9),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFDE047), Color(0xFFB45309)],
                          ),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: Colors.white, width: 2),
                          boxShadow: const [
                            BoxShadow(color: Colors.black87, blurRadius: 16),
                          ],
                        ),
                        child: const Text(
                          "⚔️ Start ⚔️",
                          style: TextStyle(
                            color: Color(0xFF451A03),
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.0,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // 7. Result Overlay ('Your Prize' / 'Your Bet' & 'Top Winner')
              if (_showResultSummary)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      color: Colors.black.withOpacity(0.72),
                      child: Center(
                        child: Container(
                          width: 268,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF1E3A8A), Color(0xFF0F172A)],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: kGoldBright, width: 2.0),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 3),
                                decoration: BoxDecoration(
                                  color: _winnerSide == 'BLUE'
                                      ? kBlueRoyal
                                      : kRedRoyal,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  "👑 $_winnerSide WINS!",
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceAround,
                                children: [
                                  Column(
                                    children: [
                                      const Text("Your Prize",
                                          style: TextStyle(
                                              color: Colors.white70,
                                              fontSize: 10.5)),
                                      Text(
                                        "+$_lastRoundWinCoins",
                                        style: TextStyle(
                                          color: _lastRoundWinCoins > 0
                                              ? const Color(0xFF4ADE80)
                                              : Colors.white,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Container(
                                      width: 1,
                                      height: 24,
                                      color: Colors.white24),
                                  Column(
                                    children: [
                                      const Text("Your Bet",
                                          style: TextStyle(
                                              color: Colors.white70,
                                              fontSize: 10.5)),
                                      Text(
                                        "$_lastRoundTotalBet",
                                        style: const TextStyle(
                                          color: kGoldBright,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const Divider(color: Colors.white24, height: 14),
                              const Text(
                                "🏆 Top Winner 🏆",
                                style: TextStyle(
                                  color: kGoldLight,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 6),
                              ...List.generate(_topWinners.length, (i) {
                                final w = _topWinners[i];
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        "${i + 1}. ${w['name']}",
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold),
                                      ),
                                      Text(
                                        "+${_formatCompact(w['win'] as int)}",
                                        style: const TextStyle(
                                          color: kGoldBright,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // 8. Flying Chips Overlay
              ..._flyingChips.map((f) {
                return TweenAnimationBuilder(
                  key: ValueKey("rb_chip_${f.id}"),
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  builder: (context, rawT, child) {
                    final double t = (rawT as num).toDouble();
                    final double curX =
                        f.startX + ((f.targetX - f.startX) * t);
                    final double curY =
                        f.startY + ((f.targetY - f.startY) * t);
                    return Positioned.fill(
                      child: IgnorePointer(
                        child: Align(
                          alignment: Alignment(curX, curY),
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: _buildCasinoChip(f.value, size: 22),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _headerBtn(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black54,
          border: Border.all(color: kGoldBright, width: 1.0),
        ),
        child: Icon(icon, color: kGoldLight, size: 15),
      ),
    );
  }

  Widget _handRankTag(String label, bool isWinner) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isWinner
              ? [kGoldBright, kGoldDeep]
              : [const Color(0xFF334155), const Color(0xFF0F172A)],
        ),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white70, width: 0.8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: isWinner ? const Color(0xFF451A03) : Colors.white,
          fontSize: 8.5,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}
