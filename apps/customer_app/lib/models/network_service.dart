// network_service.dart
// The Nigerian mobile networks Zentra sells for, plus a best-effort
// helper that guesses a phone number's network from its prefix.
// Prefixes follow the NCC allocations; numbers that were ported to
// another network can fool this, so the user can always override it.

class NetworkService {
  final String name; // MTN, Airtel, Glo, 9mobile
  final List<String> prefixes; // e.g. ['0703', '0803', ...]

  const NetworkService({required this.name, required this.prefixes});
}

/// All supported networks and their known prefixes.
const List<NetworkService> kNetworks = [
  NetworkService(
    name: 'MTN',
    prefixes: [
      '0703', '0704', '0706', '0803', '0806', '0810', '0813', '0814',
      '0816', '0903', '0906', '0913', '0916', '07025', '07026',
    ],
  ),
  NetworkService(
    name: 'Airtel',
    prefixes: [
      '0701', '0708', '0802', '0808', '0812', '0901', '0902', '0904',
      '0907', '0912',
    ],
  ),
  NetworkService(
    name: 'Glo',
    prefixes: ['0705', '0805', '0807', '0811', '0815', '0905', '0915'],
  ),
  NetworkService(
    name: '9mobile',
    prefixes: ['0809', '0817', '0818', '0908', '0909'],
  ),
];

/// Returns the likely network name for [rawPhone], or null if unknown.
/// Accepts numbers typed as 0803..., +234803... or 234803...
String? detectNetwork(String rawPhone) {
  var digits = rawPhone.replaceAll(RegExp(r'[^0-9]'), '');
  // Normalise international formats to the local 0... format.
  if (digits.startsWith('234')) digits = '0${digits.substring(3)}';
  if (digits.length < 4) return null;

  // Longest prefixes first so 5-digit prefixes (07025) win over 4-digit.
  for (final network in kNetworks) {
    final sorted = [...network.prefixes]
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final prefix in sorted) {
      if (digits.startsWith(prefix)) return network.name;
    }
  }
  return null;
}
