import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../models/rent_model.dart';
import 'rent_form_screen.dart';
import 'rent_invoice_screen.dart';

class RentDetailScreen extends StatelessWidget {
  final RentModel rent;
  const RentDetailScreen({super.key, required this.rent});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('किराया #${rent.id}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => RentFormScreen(rent: rent)),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(rent.partyName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text('तारीख: ${rent.date}'),
                Text('वाहन: ${rent.vehicleName}'),
                Text('ड्राइवर: ${rent.driverName ?? "-"}'),
                Text('मोड: ${rent.billingMode.replaceAll('_', ' ').toUpperCase()}'),
                Text('मात्रा: ${rent.quantity} × ₹${rent.rate}'),
                if (rent.location != null) Text('साइट: ${rent.location}'),
                if (rent.notes != null) Text('नोट्स: ${rent.notes}'),
                const Divider(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('कुल राशि', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    Text('₹${rent.totalAmount.toStringAsFixed(2)}',
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.success)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text('इनवॉइस देखें / शेयर करें'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => RentInvoiceScreen(rent: rent)),
            ),
          ),
        ],
      ),
    );
  }
}
