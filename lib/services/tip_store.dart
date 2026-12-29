import '../core/tip_tiers.dart';

/// A tip product as the store priced it. [price] is the displayed price:
/// the localised string, never a hardcoded amount.
class TipOffer {
  final String id;
  final String price;
  const TipOffer({required this.id, required this.price});
}

/// What came back from asking the store for the tip products.
class TipCatalog {
  final List<TipOffer> offers;
  final List<String> notFound;
  final String? error;
  const TipCatalog({
    this.offers = const [],
    this.notFound = const [],
    this.error,
  });
}

/// Where a purchase is, as the sheet needs it.
enum TipPurchaseStatus { pending, purchased, restored, canceled, error }

/// One update from the store about a tip purchase.
class TipPurchaseEvent {
  final String productId;
  final TipPurchaseStatus status;
  final bool pendingComplete;
  final bool userCanceled;
  final String? errorMessage;

  /// The store's own purchase object, handed back to [TipStore.completePurchase].
  final Object token;

  const TipPurchaseEvent({
    required this.productId,
    required this.status,
    required this.pendingComplete,
    required this.token,
    this.userCanceled = false,
    this.errorMessage,
  });
}

/// The store, behind an interface so tests can fake availability, products,
/// purchases, cancellation and errors.
abstract interface class TipStore {
  /// Whether this phone can talk to the App Store or Google Play.
  Future<bool> isAvailable();

  /// Ask the store for [ids]. Prices in the result are the store's own.
  Future<TipCatalog> queryProducts(Set<String> ids);

  /// Purchases as they happen, including ones unfinished from last time.
  Stream<List<TipPurchaseEvent>> get purchaseUpdates;

  /// Start a consumable purchase of [productId]. False if the store refused
  /// to start it. The result arrives later on [purchaseUpdates].
  Future<bool> buyConsumable(String productId);

  /// Tell the store the purchase has been delivered.
  Future<void> completePurchase(TipPurchaseEvent purchase);
}

/// A store that is never there: widget tests, and any build without a plugin.
class NoTipStore implements TipStore {
  const NoTipStore();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<TipCatalog> queryProducts(Set<String> ids) async =>
      TipCatalog(notFound: ids.toList());

  @override
  Stream<List<TipPurchaseEvent>> get purchaseUpdates => const Stream.empty();

  @override
  Future<bool> buyConsumable(String productId) async => false;

  @override
  Future<void> completePurchase(TipPurchaseEvent purchase) async {}
}

/// The tip ids the store should be asked for.
Set<String> get tipStoreIds => tipProductIds;
