/// Rollout policy supplied by the app or an isolated test fixture.
class ProductionLifecycleCapabilities {
  const ProductionLifecycleCapabilities({
    this.canBrowse = true,
    this.canPrepareBatch = true,
    this.localMutationEnabled = false,
    this.provisionalInventoryEnabled = false,
    this.synchronizationEnabled = false,
  });
  static const controlledRollout = bool.fromEnvironment(
    'FEEDTRACK_PRODUCTION_LIFECYCLE',
    defaultValue: false,
  );

  static const rollout = ProductionLifecycleCapabilities(
    localMutationEnabled: controlledRollout,
    provisionalInventoryEnabled: controlledRollout,
    synchronizationEnabled: controlledRollout,
  );
  final bool canBrowse;
  final bool canPrepareBatch;
  final bool localMutationEnabled;
  final bool provisionalInventoryEnabled;
  final bool synchronizationEnabled;

  bool get operationalCreationEnabled =>
      canBrowse &&
      canPrepareBatch &&
      localMutationEnabled &&
      provisionalInventoryEnabled &&
      synchronizationEnabled;
}
