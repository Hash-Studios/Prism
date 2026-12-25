/// The one thing the coin balance means right now. The Rewards page leads with it.
sealed class CoinGoal {
  const CoinGoal();

  /// [price] and [freeSavesLeft] come from the same places as the price on the Set and Download buttons.
  /// Null when a wallpaper costs this user nothing, such as with Pro.
  static CoinGoal? of({required int balance, required int price, required int freeSavesLeft, required bool isPro}) {
    if (balance < 0) return CoinDebt(-balance);
    if (isPro || price <= 0) return null;
    if (freeSavesLeft > 0) return FreeSaves(freeSavesLeft, price: price);
    if (balance >= price) return CanAfford(balance ~/ price);
    return NextWallpaper(price - balance, progress: balance / price);
  }
}

/// A refunded coin pack took back coins that were already spent. Nothing else takes the balance below zero.
class CoinDebt extends CoinGoal {
  const CoinDebt(this.coins);
  final int coins;
}

class FreeSaves extends CoinGoal {
  const FreeSaves(this.left, {required this.price});
  final int left;
  final int price;
}

class CanAfford extends CoinGoal {
  const CanAfford(this.wallpapers);
  final int wallpapers;
}

class NextWallpaper extends CoinGoal {
  const NextWallpaper(this.missing, {required this.progress});
  final int missing;
  final double progress;
}
