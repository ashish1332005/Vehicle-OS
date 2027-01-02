import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/app_data_provider.dart';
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
    final data = context.watch<AppDataProvider>();
    final matched = data.rentEntries.where((r) => r.id == rent.id);
    final currentRent = matched.isNotEmpty ? matched.first : rent;
    return Scaffold(
      appBar: AppBar(
        title: Text('किराया #${currentRent.id}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => RentFormScreen(rent: currentRent)),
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
                Text(currentRent.partyName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text('तारीख: ${currentRent.date}'),
                Text('वाहन: ${currentRent.vehicleName}'),
                Text('ड्राइवर: ${currentRent.driverName ?? "-"}'),
                Text('मोड: ${currentRent.billingMode.replaceAll('_', ' ').toUpperCase()}'),
                Text('काम व रेट: ${currentRent.formattedWorkSummary}'),
                if (currentRent.location != null) Text('साइट: ${currentRent.location}'),
                if (currentRent.notes != null) Text('नोट्स: ${currentRent.notes}'),
                const Divider(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('कुल राशि', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    Text('₹${currentRent.totalAmount.toStringAsFixed(2)}',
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
              MaterialPageRoute(builder: (_) => RentInvoiceScreen(rent: currentRent)),
            ),
          ),
        ],
      ),
    );
  }
}
