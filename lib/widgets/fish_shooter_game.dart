import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// በድምጽ ሩም ውስጥ (ከታች 52% ስክሪን ሆኖ) የሚከፈት 3D Fish Shooter ጌም
/// አጠቃቀም በVoice Room ውስጥ:
/// FishShooterBottomSheet.show(context);
class FishShooterBottomSheet {
  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      enableDrag: false, // ወደ ታች ሲጎተት እንዳይዘጋና ስክሪኑ ወዲያ ወዲህ ሲደረግ እንዳይረብሽ
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black26,
      builder: (_) => const _HalfScreenFishShooterModal(),
    );
  }
}

class _HalfScreenFishShooterModal extends StatelessWidget {
  const _HalfScreenFishShooterModal();

  @override
  Widget build(BuildContext context) {
    final double sheetHeight = MediaQuery.of(context).size.height * 0.54;
    return Container(
      height: sheetHeight,
      decoration: const BoxDecoration(
        color: Color(0xFF06284C),
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        border: Border(
          top: BorderSide(color: Color(0xFFFACC15), width: 2.0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black87,
            blurRadius: 18,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        child: const FishShooterGamePage(isEmbeddedInRoom: true),
      ),
    );
  }
}

class FishShooterGamePage extends StatefulWidget {
  final bool isEmbeddedInRoom;
  const FishShooterGamePage({super.key, this.isEmbeddedInRoom = false});

  @override
  State<FishShooterGamePage> createState() => _FishShooterGamePageState();
}

enum _CreatureShape {
  koi,
  shark,
  turtle,
  octopus,
  jellyfish,
  ray,
  dolphin,
  reefFish,
}

class _FishSpecies {
  final String id;
  final String name;
  final int maxHp;
  final int bountyCoins; // የተተመነለት ቋሚ ሽልማት (100 .. 10000)
  final double size;
  final double speed;
  final Color primaryColor;
  final Color secondaryColor;
  final _CreatureShape shape;
  final bool hasBubbleShield;

  const _FishSpecies({
    required this.id,
    required this.name,
    required this.maxHp,
    required this.bountyCoins,
    required this.size,
    required this.speed,
    required this.primaryColor,
    required this.secondaryColor,
    this.shape = _CreatureShape.reefFish,
    this.hasBubbleShield = false,
  });
}

enum _SwimPattern {
  leftToRight,
  rightToLeft,
  topDiagonal,
  bottomDiagonal,
  zigzagChaos,
}

class _ActiveFish {
  final String uid;
  final _FishSpecies species;
  double x;
  double y;
  double vx;
  double vy;
  int hp;
  final _SwimPattern pattern;
  final double waveOffset;
  final double waveFreq;
  final double waveAmp;
  int hitFlashFrames = 0;
  int turnCooldown = 0;

  _ActiveFish({
    required this.uid,
    required this.species,
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.pattern,
    required this.waveOffset,
    required this.waveFreq,
    required this.waveAmp,
  }) : hp = species.maxHp;

  bool get facingRight => vx >= 0;
}

class _Projectile {
  double x;
  double y;
  final double vx;
  final double vy;
  final int powerLevel;
  final int betCost;

  _Projectile({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.powerLevel,
    required this.betCost,
  });
}

class _BurstEffect {
  final double x;
  final double y;
  final int reward;
  final String fishName;
  int life;

  _BurstEffect({
    required this.x,
    required this.y,
    required this.reward,
    required this.fishName,
    this.life = 32,
  });
}

class _FishShooterGamePageState extends State<FishShooterGamePage> {
  final User? _user = FirebaseAuth.instance.currentUser;
  final Random _rng = Random();

  // 33 የባህር ፍጥረታት በደረጃቸው ከ 100 እስከ 10,000 የተተመነ ሽልማት ያላቸው
  static const List<_FishSpecies> _speciesList = [
    // Tier 1: Fast Reef Creatures (100 - 300)
    _FishSpecies(id: 'A', name: 'Coral Reef Guppy', maxHp: 2, bountyCoins: 100, size: 54, speed: 1.8, primaryColor: Color(0xFF38BDF8), secondaryColor: Color(0xFFFDE047), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'B', name: 'Clown Triggerfish', maxHp: 2, bountyCoins: 120, size: 58, speed: 1.6, primaryColor: Color(0xFFF97316), secondaryColor: Color(0xFFFFFFFF), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'C', name: 'Neon Blue Tang', maxHp: 3, bountyCoins: 150, size: 60, speed: 2.2, primaryColor: Color(0xFF0284C7), secondaryColor: Color(0xFFFACC15), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'D', name: 'Azure Minnow', maxHp: 3, bountyCoins: 180, size: 62, speed: 2.1, primaryColor: Color(0xFF2563EB), secondaryColor: Color(0xFF93C5FD), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'E', name: 'Emerald Angelfish', maxHp: 4, bountyCoins: 200, size: 64, speed: 2.0, primaryColor: Color(0xFF10B981), secondaryColor: Color(0xFFA7F3D0), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'F', name: 'Crystal Jellyfish', maxHp: 4, bountyCoins: 250, size: 68, speed: 1.5, primaryColor: Color(0xFF60A5FA), secondaryColor: Color(0xFFDBEAFE), shape: _CreatureShape.jellyfish),
    _FishSpecies(id: 'G', name: 'Sunburst Goldfish', maxHp: 5, bountyCoins: 300, size: 70, speed: 1.8, primaryColor: Color(0xFFEA580C), secondaryColor: Color(0xFFFDE047), shape: _CreatureShape.koi),

    // Tier 2: Koi & Betta Swimmers (400 - 1,500)
    _FishSpecies(id: 'H', name: 'Electric Cichlid', maxHp: 6, bountyCoins: 400, size: 72, speed: 1.9, primaryColor: Color(0xFF1E40AF), secondaryColor: Color(0xFF38BDF8), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'I', name: 'Silver Koi Carp', maxHp: 7, bountyCoins: 500, size: 76, speed: 1.75, primaryColor: Color(0xFFE2E8F0), secondaryColor: Color(0xFFEF4444), shape: _CreatureShape.koi),
    _FishSpecies(id: 'J', name: 'Crimson Crown Koi', maxHp: 8, bountyCoins: 600, size: 78, speed: 1.7, primaryColor: Color(0xFFDC2626), secondaryColor: Color(0xFFFCA5A5), shape: _CreatureShape.koi),
    _FishSpecies(id: 'K', name: 'Sakura Pink Koi', maxHp: 9, bountyCoins: 750, size: 80, speed: 1.65, primaryColor: Color(0xFFEC4899), secondaryColor: Color(0xFFFBCFE8), shape: _CreatureShape.koi),
    _FishSpecies(id: 'L', name: 'Violet Silk Koi', maxHp: 10, bountyCoins: 900, size: 82, speed: 1.7, primaryColor: Color(0xFF9333EA), secondaryColor: Color(0xFFD8B4FE), shape: _CreatureShape.koi),
    _FishSpecies(id: 'M', name: 'Rainbow Butterflyfish', maxHp: 11, bountyCoins: 1100, size: 82, speed: 1.8, primaryColor: Color(0xFFF59E0B), secondaryColor: Color(0xFFEC4899), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'N', name: 'Jade Fin Koi', maxHp: 12, bountyCoins: 1300, size: 84, speed: 1.6, primaryColor: Color(0xFF059669), secondaryColor: Color(0xFFA7F3D0), shape: _CreatureShape.koi),
    _FishSpecies(id: 'O', name: 'Galaxy Neon Koi', maxHp: 14, bountyCoins: 1500, size: 86, speed: 1.55, primaryColor: Color(0xFF4F46E5), secondaryColor: Color(0xFF38BDF8), shape: _CreatureShape.koi),

    // Tier 3: Glowing Jellyfish, Koi & Reef Octopus (1,800 - 4,000)
    _FishSpecies(id: 'P', name: 'Twin Flame Koi', maxHp: 15, bountyCoins: 1800, size: 88, speed: 1.5, primaryColor: Color(0xFFE11D48), secondaryColor: Color(0xFFFACC15), shape: _CreatureShape.koi),
    _FishSpecies(id: 'Q', name: 'Pearl Coral Koi', maxHp: 16, bountyCoins: 2000, size: 88, speed: 1.5, primaryColor: Color(0xFFF8FAFC), secondaryColor: Color(0xFFFB7185), shape: _CreatureShape.koi),
    _FishSpecies(id: 'S', name: 'Cyan Glow Jellyfish', maxHp: 18, bountyCoins: 2300, size: 90, speed: 1.35, primaryColor: Color(0xFF06B6D4), secondaryColor: Color(0xFFCFFAFE), shape: _CreatureShape.jellyfish),
    _FishSpecies(id: 'T', name: 'Aurora Jellyfish', maxHp: 20, bountyCoins: 2600, size: 92, speed: 1.3, primaryColor: Color(0xFFA855F7), secondaryColor: Color(0xFFF472B6), shape: _CreatureShape.jellyfish),
    _FishSpecies(id: 'U', name: 'Imperial Golden Koi', maxHp: 22, bountyCoins: 3000, size: 96, speed: 1.45, primaryColor: Color(0xFFF59E0B), secondaryColor: Color(0xFFFFFFFF), shape: _CreatureShape.koi, hasBubbleShield: true),
    _FishSpecies(id: 'V', name: 'Lotus Tricolor Koi', maxHp: 24, bountyCoins: 3500, size: 100, speed: 1.45, primaryColor: Color(0xFFFAFAFA), secondaryColor: Color(0xFFFF3D00), shape: _CreatureShape.koi, hasBubbleShield: true),
    _FishSpecies(id: 'W', name: 'Ruby Reef Octopus', maxHp: 26, bountyCoins: 4000, size: 98, speed: 1.4, primaryColor: Color(0xFFF43F5E), secondaryColor: Color(0xFFFDA4AF), shape: _CreatureShape.octopus),

    // Tier 4: Paddling Sea Turtles, Flapping Stingrays & Dolphins (4,500 - 7,500)
    _FishSpecies(id: 'X', name: 'Amethyst Manta Ray', maxHp: 28, bountyCoins: 4500, size: 108, speed: 1.5, primaryColor: Color(0xFF7C3AED), secondaryColor: Color(0xFF38BDF8), shape: _CreatureShape.ray),
    _FishSpecies(id: 'Y', name: 'Emerald Spot Stingray', maxHp: 30, bountyCoins: 5000, size: 104, speed: 1.45, primaryColor: Color(0xFF0D9488), secondaryColor: Color(0xFF5EEAD4), shape: _CreatureShape.ray),
    _FishSpecies(id: 'Z', name: 'Starlight Eagle Ray', maxHp: 33, bountyCoins: 5500, size: 106, speed: 1.55, primaryColor: Color(0xFF1D4ED8), secondaryColor: Color(0xFFBAE6FD), shape: _CreatureShape.ray),
    _FishSpecies(id: 'AB', name: 'Golden Sea Turtle', maxHp: 36, bountyCoins: 6000, size: 108, speed: 1.25, primaryColor: Color(0xFFD97706), secondaryColor: Color(0xFFFDE047), shape: _CreatureShape.turtle, hasBubbleShield: true),
    _FishSpecies(id: 'Ac', name: 'Emerald Sea Turtle', maxHp: 40, bountyCoins: 6800, size: 108, speed: 1.25, primaryColor: Color(0xFF16A34A), secondaryColor: Color(0xFF86EFAC), shape: _CreatureShape.turtle),
    _FishSpecies(id: 'Ad', name: 'Azure Bottlenose Dolphin', maxHp: 44, bountyCoins: 7500, size: 112, speed: 1.85, primaryColor: Color(0xFF2563EB), secondaryColor: Color(0xFFE0F2FE), shape: _CreatureShape.dolphin),

    // Tier 5: Mega Bosses (8,000 - 10,000)
    _FishSpecies(id: 'Ae', name: 'Coral Tentacle Octopus', maxHp: 48, bountyCoins: 8000, size: 116, speed: 1.2, primaryColor: Color(0xFFEA580C), secondaryColor: Color(0xFFFED7AA), shape: _CreatureShape.octopus, hasBubbleShield: true),
    _FishSpecies(id: 'Af', name: 'Abyssal Cosmic Octopus', maxHp: 52, bountyCoins: 8500, size: 118, speed: 1.15, primaryColor: Color(0xFF6D28D9), secondaryColor: Color(0xFF38BDF8), shape: _CreatureShape.octopus, hasBubbleShield: true),
    _FishSpecies(id: 'Ag', name: 'Colossal Golden Kraken', maxHp: 56, bountyCoins: 9000, size: 122, speed: 1.1, primaryColor: Color(0xFFD97706), secondaryColor: Color(0xFFFEF08A), shape: _CreatureShape.octopus, hasBubbleShield: true),
    _FishSpecies(id: 'Ah', name: 'Great Blue Shark', maxHp: 62, bountyCoins: 9500, size: 128, speed: 1.35, primaryColor: Color(0xFF1E3A8A), secondaryColor: Color(0xFFE2E8F0), shape: _CreatureShape.shark, hasBubbleShield: true),
    _FishSpecies(id: 'Am', name: 'Titan Whale Shark', maxHp: 70, bountyCoins: 10000, size: 138, speed: 1.0, primaryColor: Color(0xFF0F766E), secondaryColor: Color(0xFFCCFBF1), shape: _CreatureShape.shark, hasBubbleShield: true),
  ];

  // የመተኮሻ ዋጋ ከ 10 እስከ 2000
  static const List<int> _cannonLevels = [10, 50, 100, 500, 1000, 2000];
  int _cannonLevelIdx = 0;

  final List<_ActiveFish> _fishes = [];
  final List<_Projectile> _projectiles = [];
  final List<_BurstEffect> _bursts = [];

  Timer? _loopTimer;
  Timer? _spawnTimer;
  double _cannonAngle = 0.0;
  Size _arenaSize = Size.zero;
  int _tickCount = 0;

  int _localCoins = 5000;
  String _playerName = "Player";
  bool _aimLock = false; // ዒላማ መቆለፊያ (Aim)
  bool _fastFire = false; // ፈጣን ተኩስ (Fast 2x)
  bool _autoFire = false; // ራስ-ሰር ተኩስ (Auto)
  String? _lockedFishUid;
  Offset? _lastAimTarget;
  int _pendingCoinDelta = 0;
  Timer? _syncTimer;

  int get _currentBet => _cannonLevels[_cannonLevelIdx];

  // የመተኮሻው ደረጃ ሲጨምር (10..2000) በተመጣጣኝ ጉዳት እንዲመታ፣ ነገር ግን አሳው ሲፈነዳ የተተመነለትን ኮይን (100..10000) እንዲሰጥ
  int get _cannonDamage {
    switch (_currentBet) {
      case 10:
        return 1;
      case 50:
        return 2;
      case 100:
        return 3;
      case 500:
        return 6;
      case 1000:
        return 11; // 1100 ኮይን ያለውን (HP 11) በ1 ጥይት ከፈነዳ +100 ትርፍ እንዲሰጥ
      case 2000:
        return 18;
      default:
        return 1;
    }
  }

  @override
  void initState() {
    super.initState();
    _loadInitialCoins();
    _loopTimer = Timer.periodic(const Duration(milliseconds: 26), (_) {
      _updateGameTick();
    });
    _spawnTimer = Timer.periodic(const Duration(milliseconds: 650), (_) {
      _spawnFish();
    });
    _syncTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _flushCoinsToFirestore();
    });
  }

  @override
  void dispose() {
    _loopTimer?.cancel();
    _spawnTimer?.cancel();
    _syncTimer?.cancel();
    _flushCoinsToFirestore();
    super.dispose();
  }

  Future<void> _loadInitialCoins() async {
    final uid = _user?.uid;
    if (uid == null) return;
    try {
      final doc =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      final data = doc.data();
      if (data != null && mounted) {
        final raw = data['coins'] ?? data['balance'] ?? 5000;
        final name =
            data['name'] ?? data['username'] ?? _user?.displayName ?? 'Player';
        setState(() {
          _localCoins = (raw is num) ? raw.toInt() : 5000;
          _playerName = name.toString();
        });
      }
    } catch (_) {}
  }

  Future<void> _flushCoinsToFirestore() async {
    final uid = _user?.uid;
    if (uid == null || _pendingCoinDelta == 0) return;
    final delta = _pendingCoinDelta;
    _pendingCoinDelta = 0;
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'coins': FieldValue.increment(delta),
      }, SetOptions(merge: true));
    } catch (_) {
      _pendingCoinDelta += delta;
    }
  }

  void _spawnFish() {
    if (_arenaSize == Size.zero || _fishes.length >= 18) return;

    final roll = _rng.nextInt(100);
    int idx;
    if (roll < 32) {
      idx = _rng.nextInt(7);
    } else if (roll < 62) {
      idx = 7 + _rng.nextInt(8);
    } else if (roll < 82) {
      idx = 15 + _rng.nextInt(7);
    } else if (roll < 94) {
      idx = 22 + _rng.nextInt(6);
    } else {
      idx = 28 + _rng.nextInt(5);
    }

    final species = _speciesList[idx];
    final patterns = _SwimPattern.values;
    final pattern = patterns[_rng.nextInt(patterns.length)];

    final double minY = 52;
    final double maxY = max(110, _arenaSize.height - 96);
    double startX = 0;
    double startY = minY + _rng.nextDouble() * (maxY - minY);
    double vx = species.speed;
    double vy = 0;

    switch (pattern) {
      case _SwimPattern.leftToRight:
        startX = -species.size * 0.7;
        vx = species.speed * (0.9 + _rng.nextDouble() * 0.35);
        vy = (_rng.nextDouble() - 0.5) * 0.6;
        break;
      case _SwimPattern.rightToLeft:
        startX = _arenaSize.width + species.size * 0.7;
        vx = -species.speed * (0.9 + _rng.nextDouble() * 0.35);
        vy = (_rng.nextDouble() - 0.5) * 0.6;
        break;
      case _SwimPattern.topDiagonal:
        final goRight = _rng.nextBool();
        startX = goRight
            ? _rng.nextDouble() * (_arenaSize.width * 0.45)
            : _arenaSize.width * (0.55 + _rng.nextDouble() * 0.45);
        startY = 48;
        vx = (goRight ? 1 : -1) * species.speed * 0.85;
        vy = species.speed * (0.50 + _rng.nextDouble() * 0.40);
        break;
      case _SwimPattern.bottomDiagonal:
        final goRight = _rng.nextBool();
        startX = goRight
            ? _rng.nextDouble() * (_arenaSize.width * 0.45)
            : _arenaSize.width * (0.55 + _rng.nextDouble() * 0.45);
        startY = maxY;
        vx = (goRight ? 1 : -1) * species.speed * 0.85;
        vy = -species.speed * (0.50 + _rng.nextDouble() * 0.40);
        break;
      case _SwimPattern.zigzagChaos:
        final goRight = _rng.nextBool();
        startX =
            goRight ? -species.size * 0.6 : _arenaSize.width + species.size * 0.6;
        vx = (goRight ? 1 : -1) * species.speed * 1.05;
        vy = (_rng.nextBool() ? 1 : -1) * species.speed * 0.7;
        break;
    }

    _fishes.add(
      _ActiveFish(
        uid: "${DateTime.now().microsecondsSinceEpoch}_${_rng.nextInt(9999)}",
        species: species,
        x: startX,
        y: startY,
        vx: vx,
        vy: vy,
        pattern: pattern,
        waveOffset: _rng.nextDouble() * pi * 2,
        waveFreq: 0.05 + _rng.nextDouble() * 0.05,
        waveAmp: 0.5 + _rng.nextDouble() * 0.9,
      ),
    );
  }

  _ActiveFish? _getLockedOrHighestFish() {
    if (_fishes.isEmpty) return null;
    if (_lockedFishUid != null) {
      for (final f in _fishes) {
        if (f.uid == _lockedFishUid &&
            f.x > 15 &&
            f.x < _arenaSize.width - 15) {
          return f;
        }
      }
    }
    final visible = _fishes
        .where((f) => f.x > 20 && f.x < _arenaSize.width - 20)
        .toList();
    if (visible.isEmpty) return _fishes.first;
    final best = visible.reduce(
        (a, b) => a.species.bountyCoins > b.species.bountyCoins ? a : b);
    _lockedFishUid = best.uid;
    return best;
  }

  /// ተጠቃሚው ባዶ ቦታ ላይ ሲነካ ወይም ስክሪኑን ወዲያ ወዲህ ሲያንሸራትት አይተኩስም፤
  /// አሳው ላይ ራሱ ሲነካ (ወይም Aim / Auto ሲበራ) ብቻ ወደ ዒላማው ይተኩሳል።
  void _aimAndShoot(Offset target) {
    if (_arenaSize == Size.zero) return;
    _lastAimTarget = target;
    final cannonOrigin = Offset(_arenaSize.width / 2, _arenaSize.height - 34);
    final dx = target.dx - cannonOrigin.dx;
    final dy = target.dy - cannonOrigin.dy;
    double angle = atan2(dx, -dy);
    angle = angle.clamp(-1.35, 1.35);

    if (_localCoins < _currentBet) {
      setState(() {
        _autoFire = false;
        _aimLock = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Not enough Coins to fire!"),
          duration: Duration(seconds: 1),
        ),
      );
      return;
    }

    HapticFeedback.selectionClick();
    final double speed = _fastFire ? 23.0 : 17.0;
    final vx = sin(angle) * speed;
    final vy = -cos(angle) * speed;

    setState(() {
      _cannonAngle = angle;
      _localCoins -= _currentBet;
      _pendingCoinDelta -= _currentBet;
      _projectiles.add(
        _Projectile(
          x: cannonOrigin.dx + sin(angle) * 28,
          y: cannonOrigin.dy - cos(angle) * 28,
          vx: vx,
          vy: vy,
          powerLevel: _cannonDamage,
          betCost: _currentBet,
        ),
      );
    });
  }

  /// አሳው ላይ በቀጥታ ሲነካ ብቻ የሚጠራ (ባዶ ስክሪን ወይም መደመር/መቀነስ ሲነካ አይተኩስም)
  void _onFishTapped(_ActiveFish fish) {
    if (_aimLock) {
      setState(() => _lockedFishUid = fish.uid);
    }
    _aimAndShoot(Offset(fish.x, fish.y));
  }

  void _updateGameTick() {
    if (!mounted || _arenaSize == Size.zero) return;
    _tickCount++;

    if (_fishes.length < 10 && _tickCount % 6 == 0) {
      _spawnFish();
    }

    final int fireInterval = _fastFire ? 3 : 6;
    if ((_autoFire || _aimLock) && _tickCount % fireInterval == 0) {
      if (_aimLock) {
        final targetFish = _getLockedOrHighestFish();
        if (targetFish != null) {
          _aimAndShoot(Offset(targetFish.x, targetFish.y));
        }
      } else if (_autoFire) {
        final targetFish = _getLockedOrHighestFish();
        final target = targetFish != null
            ? Offset(targetFish.x, targetFish.y)
            : (_lastAimTarget ??
                Offset(_arenaSize.width / 2, _arenaSize.height * 0.35));
        _aimAndShoot(target);
      }
    }

    final double minY = 50;
    final double maxY = max(110, _arenaSize.height - 94);

    setState(() {
      for (final fish in _fishes) {
        fish.x += fish.vx;
        fish.y += fish.vy +
            sin((_tickCount * fish.waveFreq) + fish.waveOffset) * fish.waveAmp;

        if (fish.y < minY) {
          fish.y = minY;
          fish.vy = fish.vy.abs();
        } else if (fish.y > maxY) {
          fish.y = maxY;
          fish.vy = -fish.vy.abs();
        }

        if (fish.pattern == _SwimPattern.zigzagChaos) {
          if (fish.turnCooldown > 0) {
            fish.turnCooldown--;
          } else if (_rng.nextInt(100) < 2 &&
              fish.x > 50 &&
              fish.x < _arenaSize.width - 50) {
            fish.vy = (_rng.nextDouble() - 0.5) * fish.species.speed * 1.6;
            if (_rng.nextInt(100) < 35) {
              fish.vx = -fish.vx;
            }
            fish.turnCooldown = 45;
          }
        }

        if (fish.hitFlashFrames > 0) fish.hitFlashFrames--;
      }

      _fishes.removeWhere((f) =>
          (f.vx > 0 && f.x > _arenaSize.width + f.species.size + 30) ||
          (f.vx < 0 && f.x < -f.species.size - 30));

      final List<_Projectile> usedProjectiles = [];
      final List<_ActiveFish> explodedFish = [];

      for (final p in _projectiles) {
        p.x += p.vx;
        p.y += p.vy;

        if (p.x < -20 ||
            p.x > _arenaSize.width + 20 ||
            p.y < -20 ||
            p.y > _arenaSize.height + 20) {
          usedProjectiles.add(p);
          continue;
        }

        for (final fish in _fishes) {
          if (explodedFish.contains(fish)) continue;
          final hitRadius = fish.species.size * 0.45;
          final dist = Offset(p.x - fish.x, p.y - fish.y).distance;
          if (dist <= hitRadius) {
            usedProjectiles.add(p);
            fish.hp -= p.powerLevel;
            fish.hitFlashFrames = 4;

            if (fish.hp <= 0) {
              explodedFish.add(fish);
              // እያንዳንዱ አሳ ሲፈነዳ የተተመነለትን ቋሚ ኮይን (100 .. 10000) ይሰጣል
              final int reward = fish.species.bountyCoins;
              _localCoins += reward;
              _pendingCoinDelta += reward;
              HapticFeedback.mediumImpact();
              _bursts.add(
                _BurstEffect(
                  x: fish.x,
                  y: fish.y,
                  reward: reward,
                  fishName: fish.species.name,
                ),
              );
            }
            break;
          }
        }
      }

      _projectiles.removeWhere((p) => usedProjectiles.contains(p));
      _fishes.removeWhere((f) => explodedFish.contains(f));

      for (final b in _bursts) {
        b.life--;
      }
      _bursts.removeWhere((b) => b.life <= 0);
    });
  }

  void _showRulesDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0B1F3A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          "Sea Creatures (${_speciesList.length} Species)",
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: SizedBox(
          width: double.maxFinite,
          height: 320,
          child: ListView.separated(
            itemCount: _speciesList.length,
            separatorBuilder: (_, __) =>
                const Divider(color: Colors.white12, height: 10),
            itemBuilder: (_, i) {
              final s = _speciesList[i];
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      "${i + 1}. ${s.name}",
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                  Text(
                    "HP: ${s.maxHp}  |  +${s.bountyCoins} Coins",
                    style: const TextStyle(
                      color: Color(0xFFFACC15),
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              "Close",
              style: TextStyle(
                  color: Color(0xFF1ED7B5), fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final _ActiveFish? lockedTarget =
        _aimLock ? _getLockedOrHighestFish() : null;

    final Widget gameBoard = Scaffold(
      backgroundColor: const Color(0xFF06284C),
      body: LayoutBuilder(
        builder: (context, constraints) {
          _arenaSize = Size(constraints.maxWidth, constraints.maxHeight);
          return Stack(
            children: [
              // 1. ወርቃማ የሚያብረቀርቅ የባህር ወለል ዳራ (Sunlit Caustic Seabed ልክ እንደ ቪዲዮው)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _CausticSeabedPainter(_tickCount),
                  ),
                ),
              ),

              // 2. ሙሉ በሙሉ በእግራቸው፣ በክንፋቸውና በጅራታቸው የሚዋኙ 33 የባህር ፍጥረታት
              // እራሱኑ አሳው ላይ ሲነካ ብቻ እንዲተኩስ እያንዳንዱ አሳ ላይ GestureDetector ተደርጓል
              ..._fishes.map((fish) {
                final hpRatio =
                    (fish.hp / fish.species.maxHp).clamp(0.0, 1.0);
                final tiltAngle = (fish.vy / (fish.species.speed + 0.5))
                    .clamp(-0.32, 0.32);
                final double swimPhase =
                    (_tickCount * (0.24 + fish.species.speed * 0.08)) +
                        fish.waveOffset;
                final double bodyPitchWobble = sin(swimPhase * 0.5) * 0.035;
                final bool isLocked =
                    lockedTarget != null && lockedTarget.uid == fish.uid;

                return Positioned(
                  left: fish.x - fish.species.size / 2,
                  top: fish.y - fish.species.size / 2,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _onFishTapped(fish),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (fish.hp < fish.species.maxHp)
                          Container(
                            width: fish.species.size * 0.62,
                            height: 3.5,
                            margin: const EdgeInsets.only(bottom: 2),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: hpRatio,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xFF22C55E),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                          ),
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            // ለልዩ Boss ፍጥረታት የሚያበራ የውሃ አረፋ ጋሻ
                            if (fish.species.hasBubbleShield)
                              Container(
                                width: fish.species.size * 0.98,
                                height: fish.species.size * 0.98,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      Colors.transparent,
                                      const Color(0xFF38BDF8)
                                          .withOpacity(0.24),
                                      Colors.white.withOpacity(0.55),
                                    ],
                                    stops: const [0.65, 0.9, 1.0],
                                  ),
                                  border: Border.all(
                                    color: Colors.cyanAccent.withOpacity(0.75),
                                    width: 1.5,
                                  ),
                                ),
                              ),

                            // በእግራቸው፣ በክንፋቸውና በጅራታቸው የሚዋኙ ፍጥረታት
                            Transform.rotate(
                              angle:
                                  (fish.facingRight ? tiltAngle : -tiltAngle) +
                                      bodyPitchWobble,
                              child: Transform(
                                alignment: Alignment.center,
                                transform: Matrix4.identity()
                                  ..scale(
                                      fish.facingRight ? 1.0 : -1.0, 1.0, 1.0),
                                child: SizedBox(
                                  width: fish.species.size,
                                  height: fish.species.size * 0.78,
                                  child: CustomPaint(
                                    painter: _ArticulatedSwimmingCreaturePainter(
                                      species: fish.species,
                                      swimPhase: swimPhase,
                                      isHit: fish.hitFlashFrames > 0,
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            // Aim ሲበራ የሚታይ ቀይ የዒላማ መቆለፊያ ምልክት
                            if (isLocked)
                              Container(
                                width: fish.species.size * 0.78,
                                height: fish.species.size * 0.78,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                      color: const Color(0xFFFF1744),
                                      width: 2.2),
                                ),
                                child: const Center(
                                  child: Icon(Icons.gps_fixed,
                                      color: Color(0xFFFF1744), size: 22),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),

              // 3. የተተኮሱ ባለ 2 ወርቃማ ነበልባል ጥይቶች (Dual Golden Bullets ልክ እንደ ቪዲዮው)
              ..._projectiles.map((p) {
                final double bulletAngle = atan2(p.vx, -p.vy);
                return Positioned(
                  left: p.x - 10,
                  top: p.y - 12,
                  child: IgnorePointer(
                    child: Transform.rotate(
                      angle: bulletAngle,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _singleGoldenBolt(),
                          const SizedBox(width: 4),
                          _singleGoldenBolt(),
                        ],
                      ),
                    ),
                  ),
                );
              }),

              // 4. Coin Burst Popups
              ..._bursts.map((b) {
                final progress = 1.0 - (b.life / 32.0);
                return Positioned(
                  left: b.x - 50,
                  top: b.y - 22 - (progress * 32),
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: (1.0 - progress).clamp(0.0, 1.0),
                      child: Text(
                        "+${b.reward}",
                        style: const TextStyle(
                          color: Color(0xFFFACC15),
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          shadows: [
                            Shadow(color: Colors.black, blurRadius: 6),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),

              // 5. የላይኛው አነስተኛ ባር (Rules ?፣ መዝጊያ X)
              Positioned(
                top: 8,
                left: 10,
                right: 10,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        _topMiniBtn(Icons.menu_rounded, _showRulesDialog),
                        const SizedBox(width: 6),
                        _topMiniBtn(
                            Icons.help_outline_rounded, _showRulesDialog),
                      ],
                    ),
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white38,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    _topMiniBtn(
                        Icons.close_rounded, () => Navigator.pop(context)),
                  ],
                ),
              ),

              // 6. የታችኛው ባር፦ [Player & Coins] | [- Twin Cannon +] | [Aim | Fast | Auto]
              // መደመር እና መቀነስ ሲነካ ምንም ጥይት እንዳይተኮስ ተደርጓል
              Positioned(
                left: 6,
                right: 6,
                bottom: 6,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      flex: 3,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.62),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white24, width: 1),
                        ),
                        child: Row(
                          children: [
                            const CircleAvatar(
                              radius: 13,
                              backgroundColor: Color(0xFF0284C7),
                              child: Icon(Icons.person,
                                  color: Colors.white, size: 16),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _playerName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      const Icon(Icons.monetization_on,
                                          color: Color(0xFFFACC15), size: 13),
                                      const SizedBox(width: 3),
                                      Flexible(
                                        child: Text(
                                          "$_localCoins",
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFFFACC15),
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w900,
                                          ),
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
                    const SizedBox(width: 4),
                    // ባለ ሁለት አፈሙዝ 3D መድፍ (Twin-Barrel Royal Cannon ልክ እንደ ቪዲዮው)
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IgnorePointer(
                          child: SizedBox(
                            width: 82,
                            height: 62,
                            child: CustomPaint(
                              painter: _TwinBarrelRoyalCannonPainter(
                                angle: _cannonAngle,
                                level: _cannonLevelIdx + 1,
                              ),
                            ),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _miniStepBtn(Icons.remove, () {
                              setState(() {
                                _cannonLevelIdx = (_cannonLevelIdx - 1)
                                    .clamp(0, _cannonLevels.length - 1);
                              });
                            }),
                            Container(
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                    color: const Color(0xFFFACC15), width: 1.1),
                              ),
                              child: Text(
                                "$_currentBet",
                                style: const TextStyle(
                                  color: Color(0xFFFACC15),
                                  fontWeight: FontWeight.w900,
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                            _miniStepBtn(Icons.add, () {
                              setState(() {
                                _cannonLevelIdx = (_cannonLevelIdx + 1)
                                    .clamp(0, _cannonLevels.length - 1);
                              });
                            }),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      flex: 3,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _actionCircleToggle(
                            icon: Icons.gps_fixed_rounded,
                            label: "Aim",
                            active: _aimLock,
                            activeColor: const Color(0xFFFF1744),
                            onTap: () => setState(() => _aimLock = !_aimLock),
                          ),
                          const SizedBox(width: 5),
                          _actionCircleToggle(
                            icon: Icons.bolt_rounded,
                            label: "Fast",
                            active: _fastFire,
                            activeColor: const Color(0xFFFF9100),
                            onTap: () => setState(() => _fastFire = !_fastFire),
                          ),
                          const SizedBox(width: 5),
                          _actionCircleToggle(
                            icon: Icons.autorenew_rounded,
                            label: "Auto",
                            active: _autoFire,
                            activeColor: const Color(0xFF00E676),
                            onTap: () => setState(() => _autoFire = !_autoFire),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );

    if (widget.isEmbeddedInRoom) {
      return gameBoard;
    }

    final double halfHeight = MediaQuery.of(context).size.height * 0.54;
    return Scaffold(
      backgroundColor: Colors.black26,
      body: Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          height: halfHeight,
          decoration: const BoxDecoration(
            color: Color(0xFF06284C),
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            border: Border(
              top: BorderSide(color: Color(0xFFFACC15), width: 2.0),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black87,
                blurRadius: 18,
                offset: Offset(0, -4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: gameBoard,
          ),
        ),
      ),
    );
  }

  Widget _singleGoldenBolt() {
    return Container(
      width: 6,
      height: 18,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white,
            Color(0xFFFDE047),
            Color(0xFFF97316),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFFACC15).withOpacity(0.95),
            blurRadius: 8,
            spreadRadius: 1,
          ),
        ],
      ),
    );
  }

  Widget _topMiniBtn(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: Colors.black45,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white24),
        ),
        child: Icon(icon, color: Colors.white, size: 16),
      ),
    );
  }

  Widget _miniStepBtn(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: const Color(0xFF1E3A8A),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFFACC15), width: 1.3),
        ),
        child: Icon(icon, color: Colors.white, size: 15),
      ),
    );
  }

  Widget _actionCircleToggle({
    required IconData icon,
    required String label,
    required bool active,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? activeColor : Colors.black.withOpacity(0.65),
              border: Border.all(
                color: active ? Colors.white : Colors.white54,
                width: 1.5,
              ),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: activeColor.withOpacity(0.75),
                        blurRadius: 8,
                      ),
                    ]
                  : null,
            ),
            child: Icon(icon, color: Colors.white, size: 17),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              color: active ? activeColor : Colors.white,
              fontSize: 9.5,
              fontWeight: FontWeight.w900,
              shadows: const [Shadow(color: Colors.black, blurRadius: 3)],
            ),
          ),
        ],
      ),
    );
  }
}

/// ባለብዙ ክፍል የመዋኘት ሞተር (Articulated Multi-Part Swimming Engine)
class _ArticulatedSwimmingCreaturePainter extends CustomPainter {
  final _FishSpecies species;
  final double swimPhase;
  final bool isHit;

  _ArticulatedSwimmingCreaturePainter({
    required this.species,
    required this.swimPhase,
    required this.isHit,
  });

  Color _tint(Color c) {
    if (!isHit) return c;
    return Color.lerp(c, const Color(0xFFFF3B30), 0.65) ?? c;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final double cx = w / 2;
    final double cy = h / 2;

    canvas.save();
    canvas.translate(cx, cy);

    switch (species.shape) {
      case _CreatureShape.turtle:
        _drawSwimmingTurtle(canvas, w, h);
        break;
      case _CreatureShape.octopus:
        _drawSwimmingOctopus(canvas, w, h);
        break;
      case _CreatureShape.jellyfish:
        _drawSwimmingJellyfish(canvas, w, h);
        break;
      case _CreatureShape.ray:
        _drawFlappingRay(canvas, w, h);
        break;
      case _CreatureShape.shark:
        _drawSwimmingShark(canvas, w, h);
        break;
      case _CreatureShape.dolphin:
        _drawSwimmingDolphin(canvas, w, h);
        break;
      case _CreatureShape.koi:
        _drawSwimmingKoi(canvas, w, h);
        break;
      case _CreatureShape.reefFish:
        _drawSwimmingReefFish(canvas, w, h);
        break;
    }

    canvas.restore();
  }

  /// 1. ባለ 4 እግር ቀዛፊ የባህር ኤሊ (Paddling Sea Turtle)
  void _drawSwimmingTurtle(Canvas canvas, double w, double h) {
    final double strokeAngle = sin(swimPhase) * 0.58;
    final double rearKick = cos(swimPhase) * 0.35;
    final double headBob = sin(swimPhase) * 1.8;

    final flipperPaint = Paint()
      ..shader = LinearGradient(
        colors: [_tint(species.secondaryColor), _tint(species.primaryColor)],
      ).createShader(Rect.fromCenter(center: Offset.zero, width: w, height: h));

    for (final side in [-1.0, 1.0]) {
      canvas.save();
      canvas.translate(-w * 0.24, side * h * 0.22);
      canvas.rotate(side * (0.45 + rearKick));
      final rearPath = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(-w * 0.14, side * h * 0.18, -w * 0.22, side * h * 0.08)
        ..quadraticBezierTo(-w * 0.12, -side * h * 0.04, 0, 0)
        ..close();
      canvas.drawPath(rearPath, flipperPaint);
      canvas.restore();
    }

    for (final side in [-1.0, 1.0]) {
      canvas.save();
      canvas.translate(w * 0.12, side * h * 0.24);
      canvas.rotate(side * strokeAngle);
      final frontPath = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(w * 0.14, side * h * 0.36, -w * 0.12, side * h * 0.42)
        ..quadraticBezierTo(-w * 0.16, side * h * 0.20, 0, 0)
        ..close();
      canvas.drawPath(frontPath, flipperPaint);
      canvas.restore();
    }

    canvas.save();
    canvas.translate(w * 0.36, headBob * 0.3);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.22, height: h * 0.22),
      flipperPaint,
    );
    canvas.drawCircle(Offset(w * 0.05, -h * 0.05), 2.2, Paint()..color = Colors.black);
    canvas.drawCircle(Offset(w * 0.05, h * 0.05), 2.2, Paint()..color = Colors.black);
    canvas.restore();

    final shellRect = Rect.fromCenter(center: Offset.zero, width: w * 0.56, height: h * 0.58);
    canvas.drawOval(
      shellRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.2, -0.2),
          colors: [
            _tint(species.secondaryColor),
            _tint(species.primaryColor),
            const Color(0xFF1E293B),
          ],
        ).createShader(shellRect),
    );
    canvas.drawOval(
      shellRect,
      Paint()
        ..color = _tint(species.secondaryColor)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.32, height: h * 0.34),
      Paint()
        ..color = Colors.white.withOpacity(0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
  }

  /// 2. ባለ 8 እግር ተንቀሳቃሽ ኦክቶፐስ
  void _drawSwimmingOctopus(Canvas canvas, double w, double h) {
    final double pulse = sin(swimPhase) * 0.12;

    for (int i = 0; i < 8; i++) {
      final double spread = (i - 3.5) / 3.5;
      final double phaseShift = i * 0.75;
      final double wave1 = sin(swimPhase + phaseShift) * (h * 0.16);
      final double wave2 = cos(swimPhase * 1.2 + phaseShift) * (h * 0.22);

      final tentaclePaint = Paint()
        ..color = _tint(i.isEven ? species.primaryColor : species.secondaryColor)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (w * 0.048).clamp(2.4, 5.5)
        ..strokeCap = StrokeCap.round;

      final path = Path()
        ..moveTo(-w * 0.04, spread * h * 0.18)
        ..cubicTo(
          -w * 0.22,
          spread * h * 0.26 + wave1,
          -w * 0.36,
          spread * h * 0.22 - wave2,
          -w * 0.50,
          spread * h * 0.30 + wave2,
        );
      canvas.drawPath(path, tentaclePaint);
    }

    canvas.save();
    canvas.scale(1.0 + pulse * 0.5, 1.0 - pulse * 0.4);
    final headRect = Rect.fromCenter(
        center: Offset(w * 0.16, 0), width: w * 0.48, height: h * 0.56);
    canvas.drawOval(
      headRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.2, -0.3),
          colors: [
            _tint(species.secondaryColor),
            _tint(species.primaryColor),
          ],
        ).createShader(headRect),
    );
    canvas.drawCircle(Offset(w * 0.24, -h * 0.12), h * 0.075, Paint()..color = Colors.white);
    canvas.drawCircle(Offset(w * 0.26, -h * 0.12), h * 0.04, Paint()..color = Colors.black);
    canvas.drawCircle(Offset(w * 0.24, h * 0.12), h * 0.075, Paint()..color = Colors.white);
    canvas.drawCircle(Offset(w * 0.26, h * 0.12), h * 0.04, Paint()..color = Colors.black);
    canvas.restore();
  }

  /// 3. የሚንሳፈፍ ጄሊፊሽ
  void _drawSwimmingJellyfish(Canvas canvas, double w, double h) {
    final double bellContract = sin(swimPhase) * 0.15;

    for (int i = -3; i <= 3; i++) {
      final double wave = sin(swimPhase + i * 0.9) * (h * 0.14);
      final path = Path()
        ..moveTo(-w * 0.02, i * h * 0.09)
        ..quadraticBezierTo(-w * 0.26, i * h * 0.11 + wave, -w * 0.48, i * h * 0.12 - wave);
      canvas.drawPath(
        path,
        Paint()
          ..color = _tint(species.secondaryColor).withOpacity(0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
    }

    canvas.save();
    canvas.scale(1.0 + bellContract * 0.4, 1.0 - bellContract * 0.5);
    final domePath = Path()
      ..moveTo(w * 0.02, -h * 0.36)
      ..quadraticBezierTo(w * 0.46, -h * 0.36, w * 0.46, 0)
      ..quadraticBezierTo(w * 0.46, h * 0.36, w * 0.02, h * 0.36)
      ..quadraticBezierTo(w * 0.10, 0, w * 0.02, -h * 0.36)
      ..close();
    canvas.drawPath(
      domePath,
      Paint()
        ..shader = RadialGradient(
          colors: [_tint(species.secondaryColor), _tint(species.primaryColor)],
        ).createShader(Rect.fromCenter(center: Offset(w * 0.22, 0), width: w * 0.5, height: h * 0.7)),
    );
    canvas.restore();
  }

  /// 4. ክንፎቹን እያርገበገበ የሚዋኝ ስቲንግሬይ (Manta Ray ልክ እንደ ቪዲዮው)
  void _drawFlappingRay(Canvas canvas, double w, double h) {
    final double wingFlap = sin(swimPhase) * (h * 0.24);
    final double tailWave = cos(swimPhase) * (h * 0.16);

    final tailPath = Path()
      ..moveTo(-w * 0.22, 0)
      ..quadraticBezierTo(-w * 0.40, tailWave, -w * 0.55, -tailWave * 0.8);
    canvas.drawPath(
      tailPath,
      Paint()
        ..color = _tint(species.secondaryColor)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );

    final wingPath = Path()
      ..moveTo(w * 0.42, 0)
      ..quadraticBezierTo(w * 0.05, -h * 0.56 + wingFlap, -w * 0.28, -h * 0.10)
      ..lineTo(-w * 0.22, 0)
      ..lineTo(-w * 0.28, h * 0.10)
      ..quadraticBezierTo(w * 0.05, h * 0.56 - wingFlap, w * 0.42, 0)
      ..close();

    canvas.drawPath(
      wingPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _tint(species.secondaryColor),
            _tint(species.primaryColor),
            _tint(species.secondaryColor),
          ],
        ).createShader(Rect.fromCenter(center: Offset.zero, width: w, height: h)),
    );
    canvas.drawPath(
      wingPath,
      Paint()
        ..color = const Color(0xFFFACC15).withOpacity(0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    canvas.drawCircle(Offset(w * 0.24, -h * 0.09), 2.3, Paint()..color = Colors.white);
    canvas.drawCircle(Offset(w * 0.24, h * 0.09), 2.3, Paint()..color = Colors.white);
  }

  /// 5. ጅራቱን እና ክንፎቹን እያወዛወዘ የሚዋኝ ሻርክ
  void _drawSwimmingShark(Canvas canvas, double w, double h) {
    final double tailSwing = sin(swimPhase) * (h * 0.28);
    final double finRow = cos(swimPhase) * 0.35;

    canvas.save();
    canvas.translate(w * 0.05, h * 0.18);
    canvas.rotate(finRow);
    final pecFin = Path()
      ..moveTo(0, 0)
      ..lineTo(-w * 0.16, h * 0.28)
      ..lineTo(-w * 0.22, h * 0.06)
      ..close();
    canvas.drawPath(pecFin, Paint()..color = _tint(species.primaryColor));
    canvas.restore();

    final dorsalFin = Path()
      ..moveTo(w * 0.08, -h * 0.18)
      ..quadraticBezierTo(-w * 0.02, -h * 0.48, -w * 0.12, -h * 0.18)
      ..close();
    canvas.drawPath(dorsalFin, Paint()..color = _tint(species.primaryColor));

    final tailPath = Path()
      ..moveTo(-w * 0.26, 0)
      ..lineTo(-w * 0.52, -h * 0.38 + tailSwing)
      ..lineTo(-w * 0.42, tailSwing * 0.5)
      ..lineTo(-w * 0.50, h * 0.32 + tailSwing)
      ..close();
    canvas.drawPath(tailPath, Paint()..color = _tint(species.primaryColor));

    final bodyPath = Path()
      ..moveTo(w * 0.48, 0)
      ..quadraticBezierTo(w * 0.15, -h * 0.30, -w * 0.30, 0)
      ..quadraticBezierTo(w * 0.15, h * 0.28, w * 0.48, 0)
      ..close();
    canvas.drawPath(
      bodyPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_tint(species.primaryColor), _tint(species.secondaryColor)],
          stops: const [0.55, 0.95],
        ).createShader(Rect.fromCenter(center: Offset.zero, width: w, height: h * 0.6)),
    );

    canvas.drawCircle(Offset(w * 0.32, -h * 0.06), 2.6, Paint()..color = Colors.white);
    canvas.drawCircle(Offset(w * 0.33, -h * 0.06), 1.4, Paint()..color = Colors.black);
  }

  /// 6. የሚዘል እና የሚዋኝ ዶልፊን
  void _drawSwimmingDolphin(Canvas canvas, double w, double h) {
    final double tailBeat = sin(swimPhase) * (h * 0.26);
    final flukePath = Path()
      ..moveTo(-w * 0.28, 0)
      ..quadraticBezierTo(-w * 0.48, -h * 0.30 + tailBeat, -w * 0.52, -h * 0.22 + tailBeat)
      ..quadraticBezierTo(-w * 0.42, tailBeat * 0.5, -w * 0.52, h * 0.22 + tailBeat)
      ..quadraticBezierTo(-w * 0.48, h * 0.30 + tailBeat, -w * 0.28, 0)
      ..close();
    canvas.drawPath(flukePath, Paint()..color = _tint(species.primaryColor));

    final bodyPath = Path()
      ..moveTo(w * 0.48, h * 0.04)
      ..quadraticBezierTo(w * 0.36, -h * 0.02, w * 0.28, -h * 0.16)
      ..quadraticBezierTo(w * 0.02, -h * 0.32, -w * 0.32, 0)
      ..quadraticBezierTo(w * 0.05, h * 0.26, w * 0.48, h * 0.04)
      ..close();
    canvas.drawPath(
      bodyPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_tint(species.primaryColor), _tint(species.secondaryColor)],
        ).createShader(Rect.fromCenter(center: Offset.zero, width: w, height: h * 0.6)),
    );
    canvas.drawCircle(Offset(w * 0.28, -h * 0.04), 2.4, Paint()..color = Colors.black);
  }

  /// 7. ረጅም ሐር መሰል ጅራቱን እያወዛወዘ የሚዋኝ ኮይ አሳ
  void _drawSwimmingKoi(Canvas canvas, double w, double h) {
    final double tailSwing = sin(swimPhase) * (h * 0.30);
    final double finFlutter = cos(swimPhase) * 0.4;

    final tailPath = Path()
      ..moveTo(-w * 0.22, 0)
      ..cubicTo(
        -w * 0.38,
        -h * 0.48 + tailSwing,
        -w * 0.52,
        -h * 0.35 + tailSwing * 1.2,
        -w * 0.56,
        tailSwing * 0.8,
      )
      ..cubicTo(
        -w * 0.52,
        h * 0.35 + tailSwing * 1.2,
        -w * 0.38,
        h * 0.48 + tailSwing,
        -w * 0.22,
        0,
      )
      ..close();
    canvas.drawPath(
      tailPath,
      Paint()..color = _tint(species.secondaryColor).withOpacity(0.9),
    );

    for (final side in [-1.0, 1.0]) {
      canvas.save();
      canvas.translate(w * 0.06, side * h * 0.16);
      canvas.rotate(side * finFlutter);
      canvas.drawOval(
        Rect.fromCenter(
            center: Offset(-w * 0.06, side * h * 0.14),
            width: w * 0.18,
            height: h * 0.26),
        Paint()..color = _tint(species.secondaryColor).withOpacity(0.85),
      );
      canvas.restore();
    }

    final bodyPath = Path()
      ..moveTo(w * 0.44, 0)
      ..quadraticBezierTo(w * 0.14, -h * 0.36, -w * 0.26, 0)
      ..quadraticBezierTo(w * 0.14, h * 0.36, w * 0.44, 0)
      ..close();
    canvas.drawPath(
      bodyPath,
      Paint()
        ..shader = LinearGradient(
          colors: [_tint(species.primaryColor), _tint(species.secondaryColor)],
        ).createShader(Rect.fromCenter(center: Offset.zero, width: w * 0.7, height: h * 0.7)),
    );

    canvas.drawCircle(Offset(w * 0.28, -h * 0.10), 2.8, Paint()..color = Colors.white);
    canvas.drawCircle(Offset(w * 0.29, -h * 0.10), 1.5, Paint()..color = Colors.black);
  }

  /// 8. ባለቀለም የባህር አሳ
  void _drawSwimmingReefFish(Canvas canvas, double w, double h) {
    final double tailWag = sin(swimPhase) * (h * 0.26);
    final double finBeat = sin(swimPhase * 1.3) * 0.45;

    final tailPath = Path()
      ..moveTo(-w * 0.24, 0)
      ..lineTo(-w * 0.48, -h * 0.34 + tailWag)
      ..lineTo(-w * 0.42, tailWag * 0.5)
      ..lineTo(-w * 0.48, h * 0.34 + tailWag)
      ..close();
    canvas.drawPath(tailPath, Paint()..color = _tint(species.secondaryColor));

    final bodyRect = Rect.fromCenter(
        center: Offset(w * 0.06, 0), width: w * 0.68, height: h * 0.64);
    canvas.drawOval(
      bodyRect,
      Paint()
        ..shader = LinearGradient(
          colors: [_tint(species.primaryColor), _tint(species.secondaryColor)],
        ).createShader(bodyRect),
    );

    canvas.save();
    canvas.translate(w * 0.04, h * 0.06);
    canvas.rotate(finBeat);
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(-w * 0.05, h * 0.10),
          width: w * 0.16,
          height: h * 0.20),
      Paint()..color = Colors.white.withOpacity(0.8),
    );
    canvas.restore();

    canvas.drawCircle(Offset(w * 0.26, -h * 0.08), 2.8, Paint()..color = Colors.white);
    canvas.drawCircle(Offset(w * 0.27, -h * 0.08), 1.5, Paint()..color = Colors.black);
  }

  @override
  bool shouldRepaint(covariant _ArticulatedSwimmingCreaturePainter oldDelegate) =>
      true;
}

/// በቪዲዮው ላይ እንዳለው መሃሉ ወርቃማ/ብርቱካናማ የሚያበራ የባህር ወለል ዳራ (Sunlit Golden Coral Seabed)
class _CausticSeabedPainter extends CustomPainter {
  final int tick;
  _CausticSeabedPainter(this.tick);

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0.0, 0.05),
        radius: 0.95,
        colors: [
          Color(0xFFF59E0B), // ወርቃማ የመሃል ብርሃን
          Color(0xFFD97706),
          Color(0xFF3B5998),
          Color(0xFF1D4ED8), // ሰማያዊ የውሃ ጠርዝ
        ],
        stops: [0.0, 0.28, 0.68, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

    // የወርቅ የባህር ወለል መስመሮች (Golden Caustic Web)
    final causticPaint = Paint()
      ..color = const Color(0xFFFEF08A).withOpacity(0.26)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;

    for (int i = 0; i < 9; i++) {
      final double shiftX = sin(tick * 0.025 + i) * 14;
      final double shiftY = cos(tick * 0.02 + i) * 10;
      final Rect oval = Rect.fromCenter(
        center: Offset(
          size.width * (0.18 + (i % 3) * 0.32) + shiftX,
          size.height * (0.28 + (i ~/ 3) * 0.22) + shiftY,
        ),
        width: 95 + (i % 3) * 32,
        height: 58 + (i % 2) * 24,
      );
      canvas.drawOval(oval, causticPaint);
    }

    // የጎን አለቶች እና የባህር አረሞች
    final rockPaint = Paint()..color = const Color(0xFF1E293B).withOpacity(0.55);
    canvas.drawCircle(Offset(10, size.height * 0.48), 28, rockPaint);
    canvas.drawCircle(Offset(size.width - 8, size.height * 0.45), 32, rockPaint);

    final kelpPaint = Paint()
      ..color = const Color(0xFF34D399).withOpacity(0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.6
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 4; i++) {
      final sway = sin(tick * 0.06 + i) * 7;
      final baseX = (i < 2) ? 14.0 + i * 11 : size.width - 14.0 - (i - 2) * 11;
      final baseY = size.height * 0.56;
      final path = Path()
        ..moveTo(baseX, baseY)
        ..quadraticBezierTo(baseX + sway, baseY - 24, baseX - sway, baseY - 48);
      canvas.drawPath(path, kelpPaint);
    }

    // የውሃ አረፋዎች
    final bubblePaint = Paint()
      ..color = Colors.white.withOpacity(0.32)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    for (int i = 0; i < 14; i++) {
      final wobble = sin(tick * 0.05 + i) * 5;
      final bx = (((i * 67) % max(1, size.width.toInt())) + wobble).toDouble();
      final by = size.height - (((tick * 1.4) + i * 48) % size.height);
      canvas.drawCircle(Offset(bx, by), (i % 3 + 2.0).toDouble(), bubblePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _CausticSeabedPainter oldDelegate) =>
      oldDelegate.tick != tick;
}

/// በቪዲዮው ላይ እንዳለው ባለ ሁለት አፈሙዝ ወርቃማ/ወይንጠጅ 3D መድፍ (Twin-Barrel Royal Cannon)
class _TwinBarrelRoyalCannonPainter extends CustomPainter {
  final double angle;
  final int level;

  _TwinBarrelRoyalCannonPainter({required this.angle, required this.level});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height - 6);

    List<Color> barrelColors;
    Color rimColor;
    if (level <= 2) {
      barrelColors = const [Color(0xFFE879F9), Color(0xFF7E22CE), Color(0xFFD946EF)];
      rimColor = const Color(0xFFFACC15);
    } else if (level <= 4) {
      barrelColors = const [Color(0xFF38BDF8), Color(0xFF1D4ED8), Color(0xFF38BDF8)];
      rimColor = const Color(0xFF7DD3FC);
    } else {
      barrelColors = const [Color(0xFFFDE047), Color(0xFFD97706), Color(0xFFFDE047)];
      rimColor = const Color(0xFFFFFFFF);
    }

    // የመድፉ ጎን ወርቃማ ክንፎች (Side Wings)
    final wingPaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFFDE047), Color(0xFFB45309)],
      ).createShader(Rect.fromCircle(center: center, radius: 32));
    for (final side in [-1.0, 1.0]) {
      final wing = Path()
        ..moveTo(center.dx + side * 14, center.dy - 2)
        ..quadraticBezierTo(
            center.dx + side * 34, center.dy - 18, center.dx + side * 28, center.dy + 6)
        ..close();
      canvas.drawPath(wing, wingPaint);
    }

    // የመድፉ ክብ መሰረት (Turret Base)
    canvas.drawCircle(
      center,
      20,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFE879F9), Color(0xFF6B21A8), Color(0xFF3B0764)],
        ).createShader(Rect.fromCircle(center: center, radius: 20)),
    );
    canvas.drawCircle(
      center,
      20,
      Paint()
        ..color = const Color(0xFFFACC15)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // ባለ ሁለት አፈሙዝ መተኮሻዎች (Twin Barrels)
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);

    for (final offsetX in [-7.5, 7.5]) {
      final barrel = RRect.fromRectAndRadius(
        Rect.fromLTWH(offsetX - 4.2, -45, 8.4, 37),
        const Radius.circular(4),
      );
      canvas.drawRRect(
        barrel,
        Paint()
          ..shader = LinearGradient(
            colors: barrelColors,
          ).createShader(barrel.outerRect),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(offsetX - 5.2, -49, 10.4, 5.5),
          const Radius.circular(2.5),
        ),
        Paint()..color = rimColor,
      );
    }

    // መሃል ላይ የሚያበራ ክሪስታል (Center Core Gem)
    canvas.drawCircle(
      const Offset(0, -14),
      5.5,
      Paint()..color = const Color(0xFF38BDF8),
    );
    canvas.drawCircle(
      const Offset(0, -14),
      5.5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TwinBarrelRoyalCannonPainter oldDelegate) => true;
}
