import 'dart:math';
import 'models.dart';

class ValueGame {
  final List<Player> pool;
  final Random random;
  late Player left, right;
  int streak = 0;
  bool? correct;
  ValueGame(Iterable<Player> players, {Random? random})
    : pool = players
          .where((p) => p.marketValue != null && p.marketValue! > 0)
          .toList(),
      random = random ?? Random() {
    if (pool.map((p) => p.marketValue).toSet().length < 2) {
      throw ArgumentError('Two distinct market values required');
    }
    _pair();
  }
  void _pair() {
    left = pool[random.nextInt(pool.length)];
    final candidates = pool
        .where((p) => p.id != left.id && p.marketValue != left.marketValue)
        .toList();
    right = candidates[random.nextInt(candidates.length)];
    correct = null;
  }

  bool choose(bool higher) {
    if (correct != null) return correct!;
    correct = higher
        ? right.marketValue! > left.marketValue!
        : right.marketValue! < left.marketValue!;
    if (correct!) streak++;
    return correct!;
  }

  void next() {
    if (correct == null) return;
    if (!correct!) streak = 0;
    _pair();
  }
}
