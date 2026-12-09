// data_plan.dart
// One purchasable data plan for a network (e.g. MTN 1.5GB, 30 days).
// In Phase 7 these come from the VTU provider via Supabase; for
// Phase 3 they are listed in mock_data.dart only.

class DataPlan {
  final String id;
  final String network; // MTN, Airtel, Glo, 9mobile
  final String name; // e.g. "1.5GB"
  final String planType; // e.g. "Corporate Gifting", "SME", "Direct"
  final double price; // selling price in naira
  final String validity; // e.g. "30 days"

  const DataPlan({
    required this.id,
    required this.network,
    required this.name,
    required this.planType,
    required this.price,
    required this.validity,
  });
}
