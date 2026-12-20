import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../models/rent_model.dart';

class RentInvoiceScreen extends StatelessWidget {
  final RentModel rent;
  const RentInvoiceScreen({super.key, required this.rent});

  @override
  Widget build(BuildContext context) {
    final msg = 'Invoice #${rent.id}\nParty: ${rent.partyName}\nVehicle: ${rent.vehicleName}\nDate: ${rent.date}\nWork: ${rent.quantity} ${rent.billingMode.replaceAll('_', ' ')} x Rs.${rent.rate}\nTotal: Rs.${rent.totalAmount.toStringAsFixed(2)}';

    return Scaffold(
      appBar: AppBar(title: Text('इनवॉइस #${rent.id}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('TAX / RENTAL INVOICE',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.darkNavy)),
                const Divider(height: 20),
                Text('बिल नंबर: #INV-${rent.id}'),
                Text('तारीख: ${rent.date}'),
                const SizedBox(height: 12),
                Text('पार्टी: ${rent.partyName}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                if (rent.partyVillage != null) Text('गाँव: ${rent.partyVillage}'),
                const SizedBox(height: 12),
                Text('वाहन: ${rent.vehicleName} (${rent.registrationNo ?? ""})'),
                Text('विवरण: ${rent.quantity} ${rent.billingMode.replaceAll('_', ' ')} × ₹${rent.rate}'),
                const Divider(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('कुल देय राशि', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    Text('₹${rent.totalAmount.toStringAsFixed(2)}',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22, color: AppColors.primary)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
            icon: const Icon(Icons.share),
            label: const Text('WhatsApp पर इनवॉइस भेजें'),
            onPressed: () async {
              final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(msg)}');
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            },
          ),
        ],
      ),
    );
  }
}
