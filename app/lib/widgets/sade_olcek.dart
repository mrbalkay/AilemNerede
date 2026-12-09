import 'package:material_ui/material_ui.dart';

/// Sade görünümde yazı ölçeği en az 1,3; telefonun ayarı daha büyükse o kullanılır, en çok 2,0
const sadeEnAzOlcek = 1.3;
const sadeEnCokOlcek = 2.0;

/// Sade ekranın ve oradan açılan pencerelerin yazı ölçeği (pencereler ekranın MediaQuery'sini almaz)
class SadeOlcek extends StatelessWidget {
  const SadeOlcek({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.withClampedTextScaling(minScaleFactor: sadeEnAzOlcek, maxScaleFactor: sadeEnCokOlcek, child: child);
}
