/// How the goods travel: optional details on an invoice or a challan.
///
/// They are kept in the document's category column, which documents with
/// items don't use otherwise, one "Label: value" per line.
class Transport {
  const Transport({this.vehicle = '', this.transporter = ''});

  final String vehicle;
  final String transporter;

  static const vehicleLabel = 'Vehicle no.';
  static const transporterLabel = 'Transporter';

  factory Transport.parse(String text) {
    String read(String label) => text
        .split('\n')
        .firstWhere((l) => l.startsWith('$label: '), orElse: () => '')
        .replaceFirst('$label: ', '')
        .trim();
    return Transport(vehicle: read(vehicleLabel), transporter: read(transporterLabel));
  }

  List<(String, String)> get rows => [
        if (vehicle.isNotEmpty) (vehicleLabel, vehicle),
        if (transporter.isNotEmpty) (transporterLabel, transporter),
      ];

  @override
  String toString() => [for (final (k, v) in rows) '$k: ${v.replaceAll('\n', ' ')}'].join('\n');
}
