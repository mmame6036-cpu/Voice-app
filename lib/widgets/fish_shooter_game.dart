import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class FishShooterGamePage extends StatefulWidget {
  const FishShooterGamePage({super.key});

  @override
  State<FishShooterGamePage> createState() => _FishShooterGamePageState();
}

class _FishSpecies {
  final String id;
  final String name;
  final String assetPath;
  final int maxHp;
  final int multiplier;
  final double size;
  final double speed;
  final Color fallbackColor;

  const _FishSpecies({
    required this.id,
    required this.name,
    required this.assetPath,
    required this.maxHp,
    required this.multiplier,
    required this.size,
    required this.speed,
    required this.fallbackColor,
  });
}

class _ActiveFish {
  final String uid;
  final _FishSpecies species;
  double x;
  double y;
  int hp;
  final bool movingRight;
  final double waveOffset;
  int hitFlashFrames = 0;

  _ActiveFish({
    required this.uid,
    required this.species,
    required this.x,
    required this.y,
    required this.movingRight,
    required this.waveOffset,
  }) : hp = species.maxHp;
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
    this.life = 28,
  });
}

class _FishShooterGamePageState extends State<FishShooterGamePage> {
  final User? _user = FirebaseAuth.instance.currentUser;
  final Random _rng = Random();

  static const List<_FishSpecies> _speciesList = [
    _FishSpecies(
      id: 'starfish',
      name: 'Blue Starfish',
      assetPath: 'assets/fish/starfish.png',
      maxHp: 2,
      multiplier: 2,
      size: 56,
      speed: 1.4,
      fallbackColor: Color(0xFF1D4ED8),
    ),
    _FishSpecies(
      id: 'baby_fish',
      name: 'Baby Reef Fish',
      assetPath: 'assets/fish/baby_fish.png',
      maxHp: 3,
      multiplier: 3,
      size: 62,
      speed: 2.1,
      fallbackColor: Color(0xFF38BDF8),
    ),
    _FishSpecies(
      id: 'cute_blue',
      name: 'Blue Cartoon Fish',
      assetPath: 'assets/fish/cute_blue.png',
      maxHp: 4,
      multiplier: 4,
      size: 68,
      speed: 2.0,
      fallbackColor: Color(0xFF2563EB),
    ),
    _FishSpecies(
      id: 'blue_tang',
      name: 'Blue Tang',
      assetPath: 'assets/fish/blue_tang.png',
      maxHp: 5,
      multiplier: 5,
      size: 72,
      speed: 1.9,
      fallbackColor: Color(0xFF0284C7),
    ),
    _FishSpecies(
      id: 'goldfish',
      name: 'Red-Blue Goldfish',
      assetPath: 'assets/fish/goldfish.png',
      maxHp: 7,
      multiplier: 8,
      size: 80,
      speed: 1.7,
      fallbackColor: Color(0xFFEA580C),
    ),
    _FishSpecies(
      id: 'silver_carp',
      name: 'Silver Carp',
      assetPath: 'assets/fish/silver_carp.png',
      maxHp: 9,
      multiplier: 10,
      size: 88,
      speed: 1.6,
      fallbackColor: Color(0xFF94A3B8),
    ),
    _FishSpecies(
      id: 'rainbow_fish',
      name: 'Rainbow Fish',
      assetPath: 'assets/fish/rainbow_fish.png',
      maxHp: 12,
      multiplier: 15,
      size: 92,
      speed: 1.5,
      fallbackColor: Color(0xFFF59E0B),
    ),
    _FishSpecies(
      id: 'golden_koi',
      name: 'Golden Koi',
      assetPath: 'assets/fish/golden_koi.png',
      maxHp: 18,
      multiplier: 20,
      size: 102,
      speed: 1.35,
      fallbackColor: Color(0xFFD97706),
    ),
    _FishSpecies(
      id: 'sea_turtle',
      name: 'Blue Sea Turtle',
      assetPath: 'assets/fish/sea_turtle.png',
      maxHp: 24,
      multiplier: 30,
      size: 114,
      speed: 1.15,
      fallbackColor: Color(0xFF0369A1),
    ),
    _FishSpecies(
      id: 'blue_shark',
      name: 'Blue Shark',
      assetPath: 'assets/fish/blue_shark.png',
      maxHp: 36,
      multiplier: 50,
      size: 138,
      speed: 1.05,
      fallbackColor: Color(0xFF1E3A8A),
    ),
  ];

  static const List<int> _cannonLevels = [10, 50, 100, 500];
  int _cannonLevelIdx = 0;

  final List<_ActiveFish> _fishes = [];
  final List<_Projectile> _projectiles = [];
  final List<_BurstEffect> _bursts = [];

  Timer? _loopTimer;
  Timer? _spawnTimer;
  double _cannonAngle = 0.0; // 0 = straight up
  Size _arenaSize = Size.zero;
  int _tickCount = 0;

  int _localCoins = 5000;
  int _sessionWon = 0;
  bool _autoFire = false;
  Offset? _lastAimTarget;
  int _pendingCoinDelta = 0;
  Timer? _syncTimer;

  int get _currentBet => _cannonLevels[_cannonLevelIdx];
  int get _cannonDamage => _cannonLevelIdx + 1;

  @override
  void initState() {
    super.initState();
    _loadInitialCoins();
    _loopTimer = Timer.periodic(const Duration(milliseconds: 30), (_) {
      _updateGameTick();
    });
    _spawnTimer = Timer.periodic(const Duration(milliseconds: 1100), (_) {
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
        setState(() {
          _localCoins = (raw is num) ? raw.toInt() : 5000;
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
    if (_arenaSize == Size.zero || _fishes.length >= 14) return;
    // Weighted pick: smaller fish appear more frequently than shark/turtle
    final roll = _rng.nextInt(100);
    int idx;
    if (roll < 16) {
      idx = 0; // Starfish
    } else if (roll < 32) {
      idx = 1; // Baby Fish
    } else if (roll < 47) {
      idx = 2; // Cute Blue
    } else if (roll < 61) {
      idx = 3; // Blue Tang
    } else if (roll < 73) {
      idx = 4; // Goldfish
    } else if (roll < 83) {
      idx = 5; // Silver Carp
    } else if (roll < 90) {
      idx = 6; // Rainbow Fish
    } else if (roll < 95) {
      idx = 7; // Golden Koi
    } else if (roll < 98) {
      idx = 8; // Sea Turtle
    } else {
      idx = 9; // Blue Shark
    }

    final species = _speciesList[idx];
    final bool movingRight = _rng.nextBool();
    final double minY = 75;
    final double maxY = max(140, _arenaSize.height - 170);
    final double y = minY + _rng.nextDouble() * (maxY - minY);
    final double startX =
        movingRight ? -species.size : _arenaSize.width + species.size;

    _fishes.add(
      _ActiveFish(
        uid: "${DateTime.now().microsecondsSinceEpoch}_${_rng.nextInt(999)}",
        species: species,
        x: startX,
        y: y,
        movingRight: movingRight,
        waveOffset: _rng.nextDouble() * pi * 2,
      ),
    );
  }

  void _aimAndShoot(Offset target) {
    if (_arenaSize == Size.zero) return;
    _lastAimTarget = target;
    final cannonOrigin = Offset(_arenaSize.width / 2, _arenaSize.height - 46);
    final dx = target.dx - cannonOrigin.dx;
    final dy = target.dy - cannonOrigin.dy;
    double angle = atan2(dx, -dy);
    angle = angle.clamp(-1.32, 1.32);

    if (_localCoins < _currentBet) {
      setState(() => _autoFire = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Not enough Coins to fire!"),
          duration: Duration(seconds: 1),
        ),
      );
      return;
    }

    HapticFeedback.selectionClick();
    const double speed = 15.0;
    final vx = sin(angle) * speed;
    final vy = -cos(angle) * speed;

    setState(() {
      _cannonAngle = angle;
      _localCoins -= _currentBet;
      _pendingCoinDelta -= _currentBet;
      _projectiles.add(
        _Projectile(
          x: cannonOrigin.dx + sin(angle) * 34,
          y: cannonOrigin.dy - cos(angle) * 34,
          vx: vx,
          vy: vy,
          powerLevel: _cannonDamage,
          betCost: _currentBet,
        ),
      );
    });
  }

  void _updateGameTick() {
    if (!mounted || _arenaSize == Size.zero) return;
    _tickCount++;

    if (_autoFire && _tickCount % 7 == 0) {
      final target = _lastAimTarget ??
          Offset(_arenaSize.width / 2, _arenaSize.height * 0.35);
      _aimAndShoot(target);
    }

    setState(() {
      // Move fish
      for (final fish in _fishes) {
        fish.x += fish.movingRight ? fish.species.speed : -fish.species.speed;
        fish.y += sin((_tickCount * 0.06) + fish.waveOffset) * 0.55;
        if (fish.hitFlashFrames > 0) fish.hitFlashFrames--;
      }
      _fishes.removeWhere((f) =>
          (f.movingRight && f.x > _arenaSize.width + f.species.size + 20) ||
          (!f.movingRight && f.x < -f.species.size - 20));

      // Move projectiles & check collisions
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
          final hitRadius = fish.species.size * 0.42;
          final dist = Offset(p.x - fish.x, p.y - fish.y).distance;
          if (dist <= hitRadius) {
            usedProjectiles.add(p);
            fish.hp -= p.powerLevel;
            fish.hitFlashFrames = 4;

            if (fish.hp <= 0) {
              explodedFish.add(fish);
              final int reward = p.betCost * fish.species.multiplier;
              _localCoins += reward;
              _sessionWon += reward;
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

      // Update burst effects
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
        title: const Text(
          "Fish Multiplier & HP Guide",
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: _speciesList.length,
            separatorBuilder: (_, __) =>
                const Divider(color: Colors.white12, height: 10),
            itemBuilder: (_, i) {
              final s = _speciesList[i];
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    s.name,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  ),
                  Text(
                    "HP: ${s.maxHp}  |  ${s.multiplier}x",
                    style: const TextStyle(
                      color: Color(0xFFFACC15),
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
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
    return Scaffold(
      backgroundColor: const Color(0xFF041326),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            _arenaSize = Size(constraints.maxWidth, constraints.maxHeight);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _aimAndShoot(d.localPosition),
              onPanUpdate: (d) => _aimAndShoot(d.localPosition),
              child: Stack(
                children: [
                  // Ocean background gradient
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xFF0A4D8C),
                          Color(0xFF062A54),
                          Color(0xFF03142B),
                        ],
                      ),
                    ),
                  ),

                  // Decorative light rays & bubbles
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _OceanBackdropPainter(_tickCount),
                    ),
                  ),

                  // Swimming Fish
                  ..._fishes.map((fish) {
                    final hpRatio =
                        (fish.hp / fish.species.maxHp).clamp(0.0, 1.0);
                    return Positioned(
                      left: fish.x - fish.species.size / 2,
                      top: fish.y - fish.species.size / 2,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Mini HP bar when damaged
                          if (fish.hp < fish.species.maxHp)
                            Container(
                              width: fish.species.size * 0.65,
                              height: 4,
                              margin: const EdgeInsets.only(bottom: 3),
                              decoration: BoxDecoration(
                                color: Colors.black45,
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
                          Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.identity()
                              ..scale(fish.movingRight ? -1.0 : 1.0, 1.0, 1.0),
                            child: ColorFiltered(
                              colorFilter: fish.hitFlashFrames > 0
                                  ? const ColorFilter.mode(
                                      Color(0x88FF3B30),
                                      BlendMode.srcATop,
                                    )
                                  : const ColorFilter.mode(
                                      Colors.transparent,
                                      BlendMode.dst,
                                    ),
                              child: Image.asset(
                                fish.species.assetPath,
                                width: fish.species.size,
                                height: fish.species.size,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => Container(
                                  width: fish.species.size * 0.85,
                                  height: fish.species.size * 0.6,
                                  decoration: BoxDecoration(
                                    color: fish.species.fallbackColor,
                                    borderRadius: BorderRadius.circular(30),
                                    border: Border.all(
                                        color: Colors.white54, width: 1.5),
                                  ),
                                  child: Center(
                                    child: Text(
                                      "${fish.species.multiplier}x",
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),

                  // Projectiles
                  ..._projectiles.map((p) {
                    return Positioned(
                      left: p.x - 8,
                      top: p.y - 8,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const RadialGradient(
                            colors: [Colors.white, Color(0xFF38BDF8)],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF38BDF8).withOpacity(0.85),
                              blurRadius: 10,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                      ),
                    );
                  }),

                  // Coin Burst Popups
                  ..._bursts.map((b) {
                    final progress = 1.0 - (b.life / 28.0);
                    return Positioned(
                      left: b.x - 55,
                      top: b.y - 25 - (progress * 36),
                      child: Opacity(
                        opacity: (1.0 - progress).clamp(0.0, 1.0),
                        child: Column(
                          children: [
                            Text(
                              "+${b.reward}",
                              style: const TextStyle(
                                color: Color(0xFFFACC15),
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                shadows: [
                                  Shadow(color: Colors.black, blurRadius: 6),
                                ],
                              ),
                            ),
                            Text(
                              b.fishName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),

                  // Top HUD Bar
                  Positioned(
                    top: 10,
                    left: 12,
                    right: 12,
                    child: Row(
                      children: [
                        InkWell(
                          onTap: () => Navigator.pop(context),
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.black45,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: const Icon(Icons.arrow_back_ios_new,
                                color: Colors.white, size: 18),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Coin Balance Pill
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                                color: const Color(0xFFFACC15), width: 1.2),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.monetization_on_rounded,
                                  color: Color(0xFFFACC15), size: 18),
                              const SizedBox(width: 6),
                              Text(
                                "$_localCoins",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Session Won Pill
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black45,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: Text(
                            "Won: +$_sessionWon",
                            style: const TextStyle(
                              color: Color(0xFF4ADE80),
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                        const Spacer(),
                        // Info / Multiplier Table
                        InkWell(
                          onTap: _showRulesDialog,
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.black45,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: const Icon(Icons.info_outline_rounded,
                                color: Colors.white, size: 20),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Bottom Turret Cannon & Bet Controls
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 10,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        // Decrease Bet Button
                        _circleControlBtn(
                          icon: Icons.remove_rounded,
                          onTap: () {
                            setState(() {
                              _cannonLevelIdx = (_cannonLevelIdx - 1)
                                  .clamp(0, _cannonLevels.length - 1);
                            });
                          },
                        ),
                        const SizedBox(width: 14),

                        // Rotating Turret Cannon
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Transform.rotate(
                              angle: _cannonAngle,
                              alignment: Alignment.bottomCenter,
                              child: Container(
                                width: 46,
                                height: 68,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFFFACC15),
                                      Color(0xFFD97706),
                                      Color(0xFF0284C7),
                                    ],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                      color: Colors.white70, width: 2),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF38BDF8)
                                          .withOpacity(0.6),
                                      blurRadius: 12,
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: Container(
                                    width: 14,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF38BDF8),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                    color: const Color(0xFFFACC15), width: 1.3),
                              ),
                              child: Text(
                                "$_currentBet Coins (PWR ${_cannonDamage}x)",
                                style: const TextStyle(
                                  color: Color(0xFFFACC15),
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(width: 14),
                        // Increase Bet Button
                        _circleControlBtn(
                          icon: Icons.add_rounded,
                          onTap: () {
                            setState(() {
                              _cannonLevelIdx = (_cannonLevelIdx + 1)
                                  .clamp(0, _cannonLevels.length - 1);
                            });
                          },
                        ),
                        const SizedBox(width: 14),
                        // Auto-Fire Toggle Button
                        InkWell(
                          onTap: () => setState(() => _autoFire = !_autoFire),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: _autoFire
                                  ? const Color(0xFF1ED7B5)
                                  : Colors.black54,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: _autoFire
                                    ? Colors.white
                                    : const Color(0xFF1ED7B5),
                              ),
                            ),
                            child: Text(
                              _autoFire ? "AUTO ON" : "AUTO",
                              style: TextStyle(
                                color: _autoFire ? Colors.black : Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _circleControlBtn({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: const Color(0xFF0F294A),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFFACC15), width: 1.5),
        ),
        child: Icon(icon, color: Colors.white, size: 22),
      ),
    );
  }
}

class _OceanBackdropPainter extends CustomPainter {
  final int tick;
  _OceanBackdropPainter(this.tick);

  @override
  void paint(Canvas canvas, Size size) {
    final rayPaint = Paint()
      ..color = Colors.white.withOpacity(0.05)
      ..style = PaintingStyle.fill;

    for (int i = 0; i < 4; i++) {
      final startX = size.width * (0.15 + i * 0.22);
      final path = Path()
        ..moveTo(startX, 0)
        ..lineTo(startX + 45, 0)
        ..lineTo(startX + 120, size.height * 0.75)
        ..lineTo(startX - 40, size.height * 0.75)
        ..close();
      canvas.drawPath(path, rayPaint);
    }

    final bubblePaint = Paint()
      ..color = Colors.white.withOpacity(0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    for (int i = 0; i < 12; i++) {
      final bx = ((i * 73) % size.width.toInt()).toDouble();
      final by = size.height - (((tick * 1.4) + i * 65) % size.height);
      canvas.drawCircle(Offset(bx, by), (i % 3 + 3).toDouble(), bubblePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _OceanBackdropPainter oldDelegate) =>
      oldDelegate.tick != tick;
}
