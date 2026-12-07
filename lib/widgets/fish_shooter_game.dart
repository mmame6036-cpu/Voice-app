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
    this.life = 30,
  });
}

class _FishShooterGamePageState extends State<FishShooterGamePage> {
  final User? _user = FirebaseAuth.instance.currentUser;
  final Random _rng = Random();

  static const List<_FishSpecies> _speciesList = [
    // Tier 1: Smallest / Fast Reef Creatures (HP 2 - 4)
    _FishSpecies(
      id: 'starfish',
      name: 'Blue Starfish',
      assetPath: 'assets/fish/starfish.png',
      maxHp: 2,
      multiplier: 2,
      size: 52,
      speed: 1.5,
      fallbackColor: Color(0xFF1D4ED8),
    ),
    _FishSpecies(
      id: 'pink_shell',
      name: 'Royal Pink Conch',
      assetPath: 'assets/fish/pink_shell.png',
      maxHp: 3,
      multiplier: 3,
      size: 54,
      speed: 1.3,
      fallbackColor: Color(0xFFF472B6),
    ),
    _FishSpecies(
      id: 'baby_fish',
      name: 'Baby Reef Fish',
      assetPath: 'assets/fish/baby_fish.png',
      maxHp: 3,
      multiplier: 3,
      size: 58,
      speed: 2.3,
      fallbackColor: Color(0xFF38BDF8),
    ),
    _FishSpecies(
      id: 'cute_blue',
      name: 'Blue Cartoon Fish',
      assetPath: 'assets/fish/cute_blue.png',
      maxHp: 4,
      multiplier: 4,
      size: 62,
      speed: 2.2,
      fallbackColor: Color(0xFF2563EB),
    ),
    _FishSpecies(
      id: 'blue_tang',
      name: 'Blue Tang',
      assetPath: 'assets/fish/blue_tang.png',
      maxHp: 4,
      multiplier: 4,
      size: 64,
      speed: 2.1,
      fallbackColor: Color(0xFF0284C7),
    ),
    _FishSpecies(
      id: 'cute_jelly',
      name: 'Baby Blue Jellyfish',
      assetPath: 'assets/fish/cute_jelly.png',
      maxHp: 5,
      multiplier: 5,
      size: 66,
      speed: 1.6,
      fallbackColor: Color(0xFF60A5FA),
    ),

    // Tier 2: Colorful & Betta Species (HP 6 - 10)
    _FishSpecies(
      id: 'goldfish',
      name: 'Red-Blue Goldfish',
      assetPath: 'assets/fish/goldfish.png',
      maxHp: 6,
      multiplier: 6,
      size: 72,
      speed: 1.9,
      fallbackColor: Color(0xFFEA580C),
    ),
    _FishSpecies(
      id: 'electric_cichlid',
      name: 'Electric Blue Cichlid',
      assetPath: 'assets/fish/electric_cichlid.png',
      maxHp: 7,
      multiplier: 7,
      size: 74,
      speed: 2.0,
      fallbackColor: Color(0xFF1E40AF),
    ),
    _FishSpecies(
      id: 'silver_carp',
      name: 'Silver Carp',
      assetPath: 'assets/fish/silver_carp.png',
      maxHp: 8,
      multiplier: 8,
      size: 78,
      speed: 1.8,
      fallbackColor: Color(0xFF94A3B8),
    ),
    _FishSpecies(
      id: 'red_betta',
      name: 'Crimson Crown Betta',
      assetPath: 'assets/fish/red_betta.png',
      maxHp: 8,
      multiplier: 9,
      size: 78,
      speed: 1.7,
      fallbackColor: Color(0xFFDC2626),
    ),
    _FishSpecies(
      id: 'pink_betta',
      name: 'Sakura Pink Betta',
      assetPath: 'assets/fish/pink_betta.png',
      maxHp: 9,
      multiplier: 10,
      size: 80,
      speed: 1.7,
      fallbackColor: Color(0xFFEC4899),
    ),
    _FishSpecies(
      id: 'purple_betta',
      name: 'Violet Silk Betta',
      assetPath: 'assets/fish/purple_betta.png',
      maxHp: 9,
      multiplier: 10,
      size: 82,
      speed: 1.75,
      fallbackColor: Color(0xFF9333EA),
    ),
    _FishSpecies(
      id: 'rainbow_fish',
      name: 'Rainbow Coral Fish',
      assetPath: 'assets/fish/rainbow_fish.png',
      maxHp: 10,
      multiplier: 12,
      size: 82,
      speed: 1.85,
      fallbackColor: Color(0xFFF59E0B),
    ),

    // Tier 3: Exotic Glowing Bettas, Jellyfish & Koi (HP 12 - 18)
    _FishSpecies(
      id: 'sticker_betta',
      name: 'Prism Fin Betta',
      assetPath: 'assets/fish/sticker_betta.png',
      maxHp: 12,
      multiplier: 14,
      size: 86,
      speed: 1.65,
      fallbackColor: Color(0xFF10B981),
    ),
    _FishSpecies(
      id: 'neon_betta',
      name: 'Galaxy Neon Betta',
      assetPath: 'assets/fish/neon_betta.png',
      maxHp: 14,
      multiplier: 16,
      size: 90,
      speed: 1.6,
      fallbackColor: Color(0xFF6366F1),
    ),
    _FishSpecies(
      id: 'twin_betta',
      name: 'Twin Rainbow Bettas',
      assetPath: 'assets/fish/twin_betta.png',
      maxHp: 15,
      multiplier: 18,
      size: 94,
      speed: 1.55,
      fallbackColor: Color(0xFFE11D48),
    ),
    _FishSpecies(
      id: 'white_coral_betta',
      name: 'Pearl Coral Betta',
      assetPath: 'assets/fish/white_coral_betta.png',
      maxHp: 15,
      multiplier: 18,
      size: 92,
      speed: 1.5,
      fallbackColor: Color(0xFFE2E8F0),
    ),
    _FishSpecies(
      id: 'cyan_jelly',
      name: 'Cyan Glow Jellyfish',
      assetPath: 'assets/fish/cyan_jelly.png',
      maxHp: 16,
      multiplier: 20,
      size: 96,
      speed: 1.4,
      fallbackColor: Color(0xFF06B6D4),
    ),
    _FishSpecies(
      id: 'rainbow_jelly',
      name: 'Aurora Jellyfish',
      assetPath: 'assets/fish/rainbow_jelly.png',
      maxHp: 17,
      multiplier: 22,
      size: 98,
      speed: 1.35,
      fallbackColor: Color(0xFFA855F7),
    ),
    _FishSpecies(
      id: 'golden_koi',
      name: 'Imperial Golden Koi',
      assetPath: 'assets/fish/golden_koi.png',
      maxHp: 18,
      multiplier: 25,
      size: 100,
      speed: 1.5,
      fallbackColor: Color(0xFFD97706),
    ),
    _FishSpecies(
      id: 'tricolor_koi',
      name: 'Lotus Tricolor Koi',
      assetPath: 'assets/fish/tricolor_koi.png',
      maxHp: 18,
      multiplier: 25,
      size: 100,
      speed: 1.5,
      fallbackColor: Color(0xFFEF4444),
    ),

    // Tier 4: Rays, Turtles & Octopuses (HP 20 - 30)
    _FishSpecies(
      id: 'cute_red_octopus',
      name: 'Ruby Reef Octopus',
      assetPath: 'assets/fish/cute_red_octopus.png',
      maxHp: 20,
      multiplier: 28,
      size: 104,
      speed: 1.45,
      fallbackColor: Color(0xFFF43F5E),
    ),
    _FishSpecies(
      id: 'purple_ray',
      name: 'Amethyst Smile Ray',
      assetPath: 'assets/fish/purple_ray.png',
      maxHp: 21,
      multiplier: 30,
      size: 106,
      speed: 1.55,
      fallbackColor: Color(0xFF8B5CF6),
    ),
    _FishSpecies(
      id: 'blue_spot_ray',
      name: 'Emerald Spot Stingray',
      assetPath: 'assets/fish/blue_spot_ray.png',
      maxHp: 22,
      multiplier: 32,
      size: 108,
      speed: 1.5,
      fallbackColor: Color(0xFF0D9488),
    ),
    _FishSpecies(
      id: 'leopard_ray',
      name: 'Leopard Stingray',
      assetPath: 'assets/fish/leopard_ray.png',
      maxHp: 24,
      multiplier: 35,
      size: 112,
      speed: 1.45,
      fallbackColor: Color(0xFFB45309),
    ),
    _FishSpecies(
      id: 'eagle_ray',
      name: 'Starlight Eagle Ray',
      assetPath: 'assets/fish/eagle_ray.png',
      maxHp: 25,
      multiplier: 38,
      size: 116,
      speed: 1.6,
      fallbackColor: Color(0xFF1D4ED8),
    ),
    _FishSpecies(
      id: 'green_turtle',
      name: 'Emerald Sea Turtle',
      assetPath: 'assets/fish/green_turtle.png',
      maxHp: 26,
      multiplier: 40,
      size: 114,
      speed: 1.3,
      fallbackColor: Color(0xFF16A34A),
    ),
    _FishSpecies(
      id: 'blue_turtle',
      name: 'Sapphire Sea Turtle',
      assetPath: 'assets/fish/blue_turtle.png',
      maxHp: 28,
      multiplier: 45,
      size: 118,
      speed: 1.3,
      fallbackColor: Color(0xFF0369A1),
    ),
    _FishSpecies(
      id: 'cute_blue_turtle',
      name: 'Ocean Prince Turtle',
      assetPath: 'assets/fish/cute_blue_turtle.png',
      maxHp: 28,
      multiplier: 45,
      size: 116,
      speed: 1.35,
      fallbackColor: Color(0xFF0284C7),
    ),
    _FishSpecies(
      id: 'dolphin',
      name: 'Azure Dolphin',
      assetPath: 'assets/fish/dolphin.png',
      maxHp: 30,
      multiplier: 50,
      size: 124,
      speed: 1.9,
      fallbackColor: Color(0xFF2563EB),
    ),

    // Tier 5: Mega Bosses (HP 32 - 55)
    _FishSpecies(
      id: 'orange_octopus',
      name: 'Coral Tentacle Octopus',
      assetPath: 'assets/fish/orange_octopus.png',
      maxHp: 32,
      multiplier: 55,
      size: 126,
      speed: 1.25,
      fallbackColor: Color(0xFFEA580C),
    ),
    _FishSpecies(
      id: 'spotted_octopus',
      name: 'Golden Spot Octopus',
      assetPath: 'assets/fish/spotted_octopus.png',
      maxHp: 35,
      multiplier: 60,
      size: 128,
      speed: 1.2,
      fallbackColor: Color(0xFFC2410C),
    ),
    _FishSpecies(
      id: 'cosmic_octopus',
      name: 'Abyssal Cosmic Octopus',
      assetPath: 'assets/fish/cosmic_octopus.png',
      maxHp: 38,
      multiplier: 70,
      size: 132,
      speed: 1.15,
      fallbackColor: Color(0xFF4C1D95),
    ),
    _FishSpecies(
      id: 'giant_kraken',
      name: 'Colossal Kraken',
      assetPath: 'assets/fish/giant_kraken.png',
      maxHp: 42,
      multiplier: 80,
      size: 138,
      speed: 1.1,
      fallbackColor: Color(0xFFD97706),
    ),
    _FishSpecies(
      id: 'blue_shark',
      name: 'Great Blue Shark',
      assetPath: 'assets/fish/blue_shark.png',
      maxHp: 46,
      multiplier: 90,
      size: 142,
      speed: 1.35,
      fallbackColor: Color(0xFF1E3A8A),
    ),
    _FishSpecies(
      id: 'whale_shark',
      name: 'Titan Whale Shark',
      assetPath: 'assets/fish/whale_shark.png',
      maxHp: 55,
      multiplier: 120,
      size: 156,
      speed: 1.0,
      fallbackColor: Color(0xFF0F766E),
    ),
  ];

  static const List<int> _cannonLevels = [10, 50, 100, 500];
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
    _loopTimer = Timer.periodic(const Duration(milliseconds: 28), (_) {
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
    if (_arenaSize == Size.zero || _fishes.length >= 24) return;

    // Weighted selection across all 36 species
    final roll = _rng.nextInt(100);
    int idx;
    if (roll < 32) {
      // Tier 1 (0..5)
      idx = _rng.nextInt(6);
    } else if (roll < 62) {
      // Tier 2 (6..12)
      idx = 6 + _rng.nextInt(7);
    } else if (roll < 82) {
      // Tier 3 (13..20)
      idx = 13 + _rng.nextInt(8);
    } else if (roll < 94) {
      // Tier 4 (21..29)
      idx = 21 + _rng.nextInt(9);
    } else {
      // Tier 5 Bosses (30..35)
      idx = 30 + _rng.nextInt(6);
    }

    final species = _speciesList[idx];
    final patterns = _SwimPattern.values;
    final pattern = patterns[_rng.nextInt(patterns.length)];

    final double minY = 75;
    final double maxY = max(160, _arenaSize.height - 165);
    double startX = 0;
    double startY = minY + _rng.nextDouble() * (maxY - minY);
    double vx = species.speed;
    double vy = 0;

    switch (pattern) {
      case _SwimPattern.leftToRight:
        startX = -species.size * 0.7;
        vx = species.speed * (0.9 + _rng.nextDouble() * 0.35);
        vy = (_rng.nextDouble() - 0.5) * 0.7;
        break;
      case _SwimPattern.rightToLeft:
        startX = _arenaSize.width + species.size * 0.7;
        vx = -species.speed * (0.9 + _rng.nextDouble() * 0.35);
        vy = (_rng.nextDouble() - 0.5) * 0.7;
        break;
      case _SwimPattern.topDiagonal:
        final goRight = _rng.nextBool();
        startX = goRight
            ? _rng.nextDouble() * (_arenaSize.width * 0.45)
            : _arenaSize.width * (0.55 + _rng.nextDouble() * 0.45);
        startY = 65;
        vx = (goRight ? 1 : -1) * species.speed * 0.85;
        vy = species.speed * (0.55 + _rng.nextDouble() * 0.45);
        break;
      case _SwimPattern.bottomDiagonal:
        final goRight = _rng.nextBool();
        startX = goRight
            ? _rng.nextDouble() * (_arenaSize.width * 0.45)
            : _arenaSize.width * (0.55 + _rng.nextDouble() * 0.45);
        startY = maxY;
        vx = (goRight ? 1 : -1) * species.speed * 0.85;
        vy = -species.speed * (0.55 + _rng.nextDouble() * 0.45);
        break;
      case _SwimPattern.zigzagChaos:
        final goRight = _rng.nextBool();
        startX = goRight ? -species.size * 0.6 : _arenaSize.width + species.size * 0.6;
        vx = (goRight ? 1 : -1) * species.speed * 1.05;
        vy = (_rng.nextBool() ? 1 : -1) * species.speed * 0.75;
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
        waveAmp: 0.6 + _rng.nextDouble() * 1.1,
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
    angle = angle.clamp(-1.35, 1.35);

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
    const double speed = 16.0;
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

    // Keep ocean lively with initial crowd
    if (_fishes.length < 14 && _tickCount % 6 == 0) {
      _spawnFish();
    }

    if (_autoFire && _tickCount % 6 == 0) {
      final target = _lastAimTarget ??
          Offset(_arenaSize.width / 2, _arenaSize.height * 0.35);
      _aimAndShoot(target);
    }

    final double minY = 68;
    final double maxY = max(165, _arenaSize.height - 155);

    setState(() {
      for (final fish in _fishes) {
        fish.x += fish.vx;
        fish.y += fish.vy + sin((_tickCount * fish.waveFreq) + fish.waveOffset) * fish.waveAmp;

        // Bounce vertically within safe ocean zone so diagonal/zigzag fish weave smoothly
        if (fish.y < minY) {
          fish.y = minY;
          fish.vy = fish.vy.abs();
        } else if (fish.y > maxY) {
          fish.y = maxY;
          fish.vy = -fish.vy.abs();
        }

        // Chaotic zigzag direction shifts inside the screen
        if (fish.pattern == _SwimPattern.zigzagChaos) {
          if (fish.turnCooldown > 0) {
            fish.turnCooldown--;
          } else if (_rng.nextInt(100) < 2 &&
              fish.x > 60 &&
              fish.x < _arenaSize.width - 60) {
            fish.vy = (_rng.nextDouble() - 0.5) * fish.species.speed * 1.8;
            if (_rng.nextInt(100) < 35) {
              fish.vx = -fish.vx;
            }
            fish.turnCooldown = 45;
          }
        }

        if (fish.hitFlashFrames > 0) fish.hitFlashFrames--;
      }

      // Remove fish once they swim completely past left or right edges
      _fishes.removeWhere((f) =>
          (f.vx > 0 && f.x > _arenaSize.width + f.species.size + 30) ||
          (f.vx < 0 && f.x < -f.species.size - 30));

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
          "All 36 Sea Creatures (HP & Multiplier)",
          style: TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: SizedBox(
          width: double.maxFinite,
          height: 360,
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
                      style:
                          const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                  Text(
                    "HP: ${s.maxHp}  |  ${s.multiplier}x",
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
    return Scaffold(
      backgroundColor: const Color(0xFF03152E),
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
                  // Vibrant turquoise & deep-sea gradient water
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xFF0EA5E9),
                          Color(0xFF0369A1),
                          Color(0xFF082F49),
                          Color(0xFF03152E),
                        ],
                        stops: [0.0, 0.32, 0.72, 1.0],
                      ),
                    ),
                  ),

                  // Sunbeams, water caustics, coral reef & rising bubbles
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _OceanBackdropPainter(_tickCount),
                    ),
                  ),

                  // Swimming Fish
                  ..._fishes.map((fish) {
                    final hpRatio =
                        (fish.hp / fish.species.maxHp).clamp(0.0, 1.0);
                    final tiltAngle =
                        (fish.vy / (fish.species.speed + 0.5)).clamp(-0.35, 0.35);

                    return Positioned(
                      left: fish.x - fish.species.size / 2,
                      top: fish.y - fish.species.size / 2,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (fish.hp < fish.species.maxHp)
                            Container(
                              width: fish.species.size * 0.65,
                              height: 4,
                              margin: const EdgeInsets.only(bottom: 3),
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
                          Transform.rotate(
                            angle: fish.facingRight ? tiltAngle : -tiltAngle,
                            child: Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.identity()
                                ..scale(
                                    fish.facingRight ? -1.0 : 1.0, 1.0, 1.0),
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
                                    height: fish.species.size * 0.62,
                                    decoration: BoxDecoration(
                                      color: fish.species.fallbackColor,
                                      borderRadius: BorderRadius.circular(30),
                                      border: Border.all(
                                          color: Colors.white70, width: 1.5),
                                      boxShadow: [
                                        BoxShadow(
                                          color: fish.species.fallbackColor
                                              .withOpacity(0.5),
                                          blurRadius: 8,
                                        ),
                                      ],
                                    ),
                                    child: Center(
                                      child: Text(
                                        "${fish.species.multiplier}x",
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 11.5,
                                        ),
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

                  // Glowing Projectiles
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
                              color: const Color(0xFF38BDF8).withOpacity(0.9),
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
                    final progress = 1.0 - (b.life / 30.0);
                    return Positioned(
                      left: b.x - 60,
                      top: b.y - 26 - (progress * 38),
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
                                shadows: [
                                  Shadow(color: Colors.black, blurRadius: 4),
                                ],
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
                                          .withOpacity(0.65),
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
    // Shimmering sunlight rays from surface
    final rayPaint = Paint()
      ..color = Colors.white.withOpacity(0.07)
      ..style = PaintingStyle.fill;

    for (int i = 0; i < 5; i++) {
      final sway = sin(tick * 0.02 + i) * 14;
      final startX = size.width * (0.08 + i * 0.21) + sway;
      final path = Path()
        ..moveTo(startX, 0)
        ..lineTo(startX + 42, 0)
        ..lineTo(startX + 135, size.height * 0.8)
        ..lineTo(startX - 45, size.height * 0.8)
        ..close();
      canvas.drawPath(path, rayPaint);
    }

    // Seabed coral & kelp silhouettes along the bottom
    final coralPaint1 = Paint()..color = const Color(0xFF075985).withOpacity(0.55);
    final coralPaint2 = Paint()..color = const Color(0xFF0F766E).withOpacity(0.45);
    for (int i = 0; i < 9; i++) {
      final cx = size.width * (i / 8.0);
      final radius = 34.0 + (i % 3) * 16.0;
      canvas.drawCircle(
        Offset(cx, size.height - 6),
        radius,
        i.isEven ? coralPaint1 : coralPaint2,
      );
    }

    // Floating rising bubbles
    final bubblePaint = Paint()
      ..color = Colors.white.withOpacity(0.24)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;

    for (int i = 0; i < 18; i++) {
      final wobble = sin(tick * 0.05 + i) * 8;
      final bx = (((i * 67) % max(1, size.width.toInt())) + wobble).toDouble();
      final by = size.height - (((tick * 1.5) + i * 58) % size.height);
      canvas.drawCircle(Offset(bx, by), (i % 4 + 2.5).toDouble(), bubblePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _OceanBackdropPainter oldDelegate) =>
      oldDelegate.tick != tick;
}
